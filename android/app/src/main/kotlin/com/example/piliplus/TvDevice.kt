package com.example.piliplus

import android.app.Activity
import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.media.MediaCodecList
import android.net.Uri
import android.os.Build
import android.os.StatFs
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors
import kotlin.math.floor

@Suppress("DEPRECATION")
internal class TvDevice(private val activity: Activity) {
    private val worker = Executors.newSingleThreadExecutor()
    private val notifications = activity.getSystemService(NotificationManager::class.java)
    private val updateId = 24014
    private var progress: Notification.Builder? = null
    private fun clearProgress() {
        progress = null
        runCatching { notifications.cancel(updateId) }
    }
    fun close() {
        clearProgress()
        worker.shutdownNow()
    }

    private fun reportProgress(message: String, percent: Int?) {
        val channelId = "tv_updates"
        val builder = progress ?: run {
            val builder = if (Build.VERSION.SDK_INT >= 26) {
                notifications.createNotificationChannel(NotificationChannel(
                    channelId, "版本更新", NotificationManager.IMPORTANCE_LOW))
                Notification.Builder(activity, channelId)
            } else Notification.Builder(activity)
            builder.setSmallIcon(android.R.drawable.stat_sys_download)
                .setContentTitle("PiliPlus TV · 版本更新")
                .setOngoing(true).setOnlyAlertOnce(true).setShowWhen(false)
                .setCategory(Notification.CATEGORY_PROGRESS)
            progress = builder
            builder
        }
        notifications.notify(updateId, builder.setContentText(message)
            .setProgress(100, percent ?: 0, percent == null).build())
    }

    fun bind(channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            when(call.method) {
                "updateProgress" -> {
                    // TV firmware may disable notifications. Keep the in-app download usable.
                    val message = call.argument<String>("message")
                    if (message == null) clearProgress()
                    else runCatching { reportProgress(message, call.argument<Int>("percent")) }
                    result.success(null)
                }
                "networkDiagnostic" -> {
                    // Only receive the bounded, redacted summary from the TV diagnostic build.
                    val line = (call.arguments as? String)?.take(1000)
                    if (!line.isNullOrBlank()) {
                        android.util.Log.i("PiliPlusNet", line.replace('\n', ' ').replace('\r', ' '))
                    }
                    result.success(null)
                }
                "capabilities", "decoders" -> {
                    val screen = screenInfo()
                    worker.execute {
                        val data = runCatching {
                            if (call.method == "decoders") decoders()
                            else screen + capabilities()
                        }
                        activity.runOnUiThread {
                            data.fold(result::success) {result.error("DEVICE","无法获取硬件能力",null)}
                        }
                    }
                }
                "checkPackage", "installPackage" -> worker.execute {
                    val staged = call.method == "checkPackage" && call.argument<Boolean>("staged") == true
                    val file = File(activity.cacheDir, if (staged) "tv-updates/incoming.apk" else "tv-updates/next.apk")
                    val data = runCatching { inspect(file) }
                    activity.runOnUiThread {
                        data.fold({ details ->
                            if (call.method == "checkPackage") result.success(details)
                            else if (details["sha256"] != call.argument<String>("sha256")) {
                                result.error("CHANGED","安装包已更改，请重新检查",null)
                            } else {
                                try {
                                    val choose = call.argument<Boolean>("chooser") == true
                                    // Always let the manual action show the system picker. Android
                                    // enforces the install permission when installation is requested.
                                    if (!choose && Build.VERSION.SDK_INT >= 26 && !activity.packageManager.canRequestPackageInstalls()) {
                                        activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                            Uri.parse("package:" + activity.packageName)))
                                        result.success("请在系统授权后返回，再次选择安装")
                                    } else {
                                        val uri = FileProvider.getUriForFile(activity, activity.packageName+".tvupdates",file)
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

    private fun inspect(file:File): Map<String,Any> {
        require(file.isFile && file.length() in 1..536870912L) {"安装包不存在或过大"}
        val pm=activity.packageManager
        val flags=if(Build.VERSION.SDK_INT>=28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
        val app=pm.getPackageInfo(activity.packageName,flags)
        val apk=pm.getPackageArchiveInfo(file.absolutePath,flags) ?: error("无法读取 APK")
        fun signers(info:PackageInfo) = if(Build.VERSION.SDK_INT>=28)
            info.signingInfo?.apkContentsSigners?.toSet() else info.signatures?.toSet()
        fun code(info:PackageInfo) = if(Build.VERSION.SDK_INT>=28) info.longVersionCode else info.versionCode.toLong()
        require(apk.packageName==app.packageName) {"此安装包不属于本电视版"}
        require(!signers(app).isNullOrEmpty() && signers(apk)==signers(app)) {"签名不一致，已停止更新"}
        require(code(apk)>code(app)) {"安装包没有比当前版本更新"}
        require((apk.applicationInfo?.minSdkVersion ?: 24)<=Build.VERSION.SDK_INT) {"此版本需要更高版本的 Android"}
        val sha=MessageDigest.getInstance("SHA-256")
        file.inputStream().buffered().use {stream ->
            val buf=ByteArray(65536)
            while(true) {
                val n=stream.read(buf)
                if(n<=0) break
                sha.update(buf,0,n)
            }
        }
        return mapOf("code" to code(apk), "version" to (apk.versionName?:""),
            "sha256" to sha.digest().joinToString("") {"%02x".format(it)})
    }

    private fun screenInfo():List<String> {
        val display=activity.windowManager.defaultDisplay
        val mode=display.mode
        val hdr=runCatching { (display.hdrCapabilities?.supportedHdrTypes ?: intArrayOf()).map {
            when(it) { 1->"Dolby Vision"; 2->"HDR10"; 3->"HLG"; 4->"HDR10+"; else -> "HDR $it" }
        }}.getOrDefault(emptyList())
        val info=ActivityManager.MemoryInfo()
        activity.getSystemService(ActivityManager::class.java).getMemoryInfo(info)
        val rates=display.supportedModes.map { it.refreshRate.toInt() }.distinct().sorted()
        val soc = (if (Build.VERSION.SDK_INT >= 31) {
            listOf(Build.SOC_MANUFACTURER, Build.SOC_MODEL)
        } else listOf(Build.HARDWARE)).filter { it.isNotBlank() && !it.equals("unknown", true) }
            .distinct().joinToString(" ").ifEmpty { "芯片未报告" }
        val rotated = display.rotation == android.view.Surface.ROTATION_90 ||
            display.rotation == android.view.Surface.ROTATION_270
        val width = if (rotated) mode.physicalHeight else mode.physicalWidth
        val height = if (rotated) mode.physicalWidth else mode.physicalHeight
        return listOf(
            "设备    ${Build.MANUFACTURER} ${Build.MODEL}   ·   $soc",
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
