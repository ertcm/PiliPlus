package com.example.piliplus

import android.app.Activity
import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.ClipData
import android.content.Intent
import android.media.MediaCodecList
import android.os.Build
import android.os.StatFs
import android.provider.Settings
import androidx.core.content.FileProvider
import androidx.core.net.toUri
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.floor

@Suppress("DEPRECATION")
internal class TvDevice(private val activity: Activity) {
    private val worker = Executors.newSingleThreadExecutor()
    // Never pass a media identifier, URL, stack trace or arbitrary text
    // into a system exit record. The only supported values are two tags.
    private var marked = false
    private fun markPlayer(name: String?) {
        if (Build.VERSION.SDK_INT < 30) return
        runCatching {
            val tag = when (name) {
                "exo" -> "pptv1:exo"
                "mpv" -> "pptv1:mpv"
                else -> null
            }
            activity.getSystemService(ActivityManager::class.java)
                .setProcessStateSummary(tag?.toByteArray())
            marked = tag != null
        }
    }
    fun close() {
        worker.shutdownNow()
        if (marked) markPlayer(null)
    }

    fun bind(channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            when(call.method) {
                "interfaceProfile" -> worker.execute {
                    // Avoid probing codecs, enumerating apps or measuring
                    // transient free RAM on the cold start path.
                    val profile = runCatching {
                        val am = activity.getSystemService(ActivityManager::class.java)
                        val info = ActivityManager.MemoryInfo()
                        am.getMemoryInfo(info)
                        mapOf(
                            "sdk" to Build.VERSION.SDK_INT,
                            "memoryMB" to (info.totalMem / 1048576L).toInt(),
                            "heapMB" to am.memoryClass,
                            "lowRam" to am.isLowRamDevice,
                        )
                    }.getOrNull()
                    activity.runOnUiThread { result.success(profile) }
                }
                "updateStart" -> {
                    try {
                        TvUpdateService.begin(activity, call.arguments as Map<*, *>)
                        result.success(null)
                    } catch (_: Exception) {
                        result.error("UPDATE","无法启动下载，请在前台重试",null)
                    }
                }
                "updateTarget" -> result.success(mapOf(
                    "sdk" to Build.VERSION.SDK_INT, "abis" to Build.SUPPORTED_ABIS.toList()
                ))
                "updateState" -> result.success(TvUpdateService.state)
                "updatePause" -> {
                    TvUpdateService.pause()
                    result.success(null)
                }
                "updateDismiss" -> {
                    TvUpdateService.dismiss(activity)
                    result.success(null)
                }
                "consumeUpdateTap" -> {
                    val open = activity.intent?.action == TvUpdateService.OPEN
                    if (open) activity.intent.action = Intent.ACTION_MAIN
                    result.success(open)
                }
                "networkDiagnostic" -> {
                    // Only receive the bounded, redacted summary from the TV diagnostic build.
                    val line = (call.arguments as? String)?.take(1000)
                    if (!line.isNullOrBlank()) {
                        android.util.Log.i("PiliPlusNet", line.replace('\n', ' ').replace('\r', ' '))
                    }
                    result.success(null)
                }
                "exitPlayer" -> {
                    // One update on entry and one on exit, never per frame.
                    markPlayer(call.arguments as? String)
                    result.success(null)
                }
                "exitHistory" -> worker.execute {
                    // Android retains a small, cross-version history. No traces, names or
                    // free-form descriptions leave this process through this channel.
                    val rows = runCatching {
                        if (Build.VERSION.SDK_INT < 30) return@runCatching null
                        val manager = activity.getSystemService(ActivityManager::class.java)
                        manager.getHistoricalProcessExitReasons(activity.packageName, 0, 64)
                            .asSequence()
                            .filter { it.processName == activity.packageName && it.timestamp > 0 }
                            .mapNotNull { info ->
                                val kind = when (info.reason) {
                                    ApplicationExitInfo.REASON_CRASH -> "crash"
                                    ApplicationExitInfo.REASON_CRASH_NATIVE -> "native"
                                    ApplicationExitInfo.REASON_ANR -> "anr"
                                    ApplicationExitInfo.REASON_LOW_MEMORY -> "memory"
                                    ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "init"
                                    else -> return@mapNotNull null
                                }
                                val engine = when (runCatching { info.processStateSummary?.decodeToString() }.getOrNull()) {
                                    "pptv1:exo" -> "exo"
                                    "pptv1:mpv" -> "mpv"
                                    else -> null
                                }
                                mapOf("kind" to kind, "time" to info.timestamp, "engine" to engine)
                            }.take(12).toList()
                    }.getOrNull()
                    activity.runOnUiThread { result.success(rows) }
                }
                "capabilities", "decoders" -> {
                    worker.execute {
                        val data = runCatching {
                            if (call.method == "decoders") decoders()
                            else {
                                val screen = runCatching { screenInfo() }
                                    .getOrDefault(listOf("显示信息暂不可用"))
                                screen + runCatching { capabilities() }
                                    .getOrDefault(listOf("解码能力暂不可用"))
                            }
                        }
                        activity.runOnUiThread {
                            data.fold(result::success) {result.error("DEVICE","无法获取硬件能力",null)}
                        }
                    }
                }
                "exportPackage" -> worker.execute {
                    val file = File(activity.cacheDir, "tv-updates/next.apk")
                    val exported = runCatching { exportTvApk(activity, file) }
                    activity.runOnUiThread {
                        exported.fold(result::success) {
                            result.error("EXPORT", it.message ?: "无法导出安装包", null)
                        }
                    }
                }
                "checkPackage", "installPackage" -> worker.execute {
                    val staged = call.method == "checkPackage" && call.argument<Boolean>("staged") == true
                    val file = File(activity.cacheDir, if (staged) "tv-updates/incoming.apk" else "tv-updates/next.apk")
                    val data = runCatching { inspectTvApk(activity, file) }
                    val published = if (staged) null else data.getOrNull()?.let {
                        publicTvApk(activity, it["sha256"] as String)
                    }
                    activity.runOnUiThread {
                        data.fold({ details ->
                            if (call.method == "checkPackage") result.success(details + ("path" to (published?.first ?: file.path)))
                            else if (details["sha256"] != call.argument<String>("sha256")) {
                                result.error("CHANGED","安装包已更改，请重新检查",null)
                            } else {
                                try {
                                    val choose = call.argument<Boolean>("chooser") == true
                                    // Always let the manual action show the system picker. Android
                                    // enforces the install permission when installation is requested.
                                    if (!choose && Build.VERSION.SDK_INT >= 26 && !activity.packageManager.canRequestPackageInstalls()) {
                                        activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                            ("package:" + activity.packageName).toUri()))
                                        result.success("请在系统授权后返回，再次选择安装")
                                    } else {
                                        val uri = published?.second ?: FileProvider.getUriForFile(activity, activity.packageName+".tvupdates",file)
                                        val install = Intent(Intent.ACTION_VIEW)
                                            .setDataAndType(uri,"application/vnd.android.package-archive")
                                            .apply { clipData = ClipData.newRawUri("PiliPlus TV", uri) }
                                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                        activity.startActivity(if (choose) Intent.createChooser(install,"选择安装器") else install)
                                        result.success("请在系统安装界面确认")
                                    }
                                } catch (_: Exception) { result.error("INSTALL","系统无法启动安装程序",null) }
                            }
                        }, { result.error("PACKAGE",it.message ?: "安装包检查失败",null) })
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun screenInfo():List<String> {
        val display=activity.windowManager.defaultDisplay
        val mode=display.mode
        val hdr=runCatching { (display.hdrCapabilities?.supportedHdrTypes ?: intArrayOf()).map {
            when(it) { 1->"Dolby Vision"; 2->"HDR10"; 3->"HLG"; 4->"HDR10+"; else -> "HDR $it" }
        }}.getOrDefault(emptyList())
        val info=ActivityManager.MemoryInfo()
        activity.getSystemService(ActivityManager::class.java).getMemoryInfo(info)
        val rates=display.supportedModes.map { it.refreshRate }.sorted()
            .map { "%.2f".format(java.util.Locale.ROOT,it).trimEnd('0').trimEnd('.') }.distinct()
        val soc = (if (Build.VERSION.SDK_INT >= 31) {
            listOf(Build.SOC_MANUFACTURER, Build.SOC_MODEL)
        } else listOf(Build.HARDWARE)).filter { it.isNotBlank() && !it.equals("unknown", true) }
            .distinct().joinToString(" ").ifEmpty {
                Build.HARDWARE.takeIf { it.isNotBlank() && !it.equals("unknown",true) }
                    ?.let { "硬件平台 $it" } ?: "芯片未报告"
            }
        val rotated = display.rotation == android.view.Surface.ROTATION_90 ||
            display.rotation == android.view.Surface.ROTATION_270
        val width = if (rotated) mode.physicalHeight else mode.physicalWidth
        val height = if (rotated) mode.physicalWidth else mode.physicalHeight
        return listOf(
            "设备    ${Build.MANUFACTURER} ${Build.MODEL}   ·   $soc",
            "主板    ${Build.BOARD}   ·   硬件平台    ${Build.HARDWARE}",
            "当前输出    $width × $height   ${"%.2f".format(mode.refreshRate)} Hz",
            "显示模式刷新率    ${rates.joinToString(" / ")} Hz",
            "显示器 HDR    ${hdr.joinToString(" / ").ifEmpty { "系统未报告" }}",
            "可用内存    ${info.availMem shr 20} / ${info.totalMem shr 20} MB",
            "可用存储    ${StatFs(activity.cacheDir.path).availableBytes shr 20} MB",
            ""
        )
    }
    private fun codecs()=MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.filter { !it.isEncoder }
    private fun decoders()=codecs().flatMap { codec ->
        codec.supportedTypes.filter {it.startsWith("video/")}.map {"$it    ${codec.name}"}
    }.sorted()

    private fun capabilities():List<String> {
        val entries=codecs()
        val types=listOf("AVC" to "video/avc", "HEVC" to "video/hevc", "VP9" to "video/x-vnd.on2.vp9",
            "AV1" to "video/av01", "Dolby Vision" to "video/dolby-vision")
        return buildList {
            for ((title,mime) in types) {
                val list=entries.filter { mime in it.supportedTypes }
                add("◆ $title    "+ if(list.isEmpty()) "未报告支持" else "${list.size} 个解码器")
                for(codec in list) {
                    val kind=when {
                        Build.VERSION.SDK_INT<29 -> "类型未知"
                        codec.isHardwareAccelerated -> "硬解"
                        codec.isSoftwareOnly -> "软解"
                        else -> "未分类"
                    }
                    add("$kind    ${codec.name}")
                    val caps=runCatching { codec.getCapabilitiesForType(mime).videoCapabilities }.getOrNull()
                    if(caps==null) {add("尺寸与帧率未知");continue}
                    val formats=listOf(1280 to 720,1920 to 1080,3840 to 2160,7680 to 4320)
                    val supported=formats.mapIndexedNotNull { i,(w,h) ->
                        runCatching {
                            if(!caps.isSizeSupported(w,h)) null else {
                                val max=floor(caps.getSupportedFrameRatesFor(w,h).upper).toInt()
                                listOf("720p","1080p","4K","8K")[i]+" ≤ "+max+" fps"
                            }
                        }.getOrNull()
                    }
                    add(supported.joinToString("    ").ifEmpty {"未报告常用尺寸"})
                }
                add("")
            }
        }
    }
}
