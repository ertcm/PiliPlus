package com.example.piliplus

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import androidx.core.net.toUri
import java.io.File
import java.util.Locale
import java.util.concurrent.Executors

/** The Activity and the Flutter dialog may both go away while this service runs. */
@Suppress("DEPRECATION")
class TvUpdateService : Service() {
    companion object {
        const val OPEN = "com.example.piliplus.tv.OPEN_UPDATE"
        private const val PROGRESS = 24014
        private const val FINISHED = 24015
        private const val CHANNEL = "tv_updates"

        @Volatile var state: Map<String, Any> = emptyMap()
            private set
        @Volatile private var transfer: TvApkTransfer? = null
        @Volatile private var stopping = false
        private var queued: Map<*, *>? = null

        fun begin(context: Context, args: Map<*, *>) {
            check(state["phase"] != "active")
            val code = (args["code"] as Number).toLong()
            require(code > 0 && (args["sha"] as String).matches(Regex("[a-f0-9]{64}")))
            val urls = args["urls"] as List<*>
            require(urls.size in 1..10 && urls.all { it is String && it.startsWith("https://") })
            dismiss(context)
            stopping = false
            queued = args
            state = mapOf("phase" to "active", "message" to "准备下载", "code" to code)
            try {
                ContextCompat.startForegroundService(context, Intent(context, TvUpdateService::class.java))
            } catch (ex: Exception) {
                queued = null
                state = emptyMap()
                throw ex
            }
        }

        fun pause() {
            stopping = true
            transfer?.pause()
        }

        fun dismiss(context: Context) {
            runCatching { context.getSystemService(NotificationManager::class.java).cancel(FINISHED) }
            if (state["phase"] != "active") state = emptyMap()
        }
    }

    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val notifications by lazy { getSystemService(NotificationManager::class.java) }
    private val open by lazy {
        PendingIntent.getActivity(this, PROGRESS,
            Intent(this, MainActivity::class.java).setAction(OPEN)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }
    private fun notification(text: String, percent: Int? = null, finished: Boolean = false): Notification {
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL)
            else Notification.Builder(this)
        builder.setSmallIcon(if (finished) android.R.drawable.stat_sys_download_done
            else android.R.drawable.stat_sys_download)
            .setContentTitle("PiliPlus TV · 版本更新").setContentText(text)
            .setOnlyAlertOnce(true).setShowWhen(false).setOngoing(!finished)
            .setAutoCancel(finished).setContentIntent(open)
        if (!finished) builder.setCategory(Notification.CATEGORY_PROGRESS)
            .setProgress(100, percent ?: 0, percent == null)
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return builder.build()
    }

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val args = queued ?: run {
            if (state["phase"] != "active") stopSelf(startId)
            return START_NOT_STICKY
        }
        queued = null
        try {
            if (Build.VERSION.SDK_INT >= 26) notifications.createNotificationChannel(
                NotificationChannel(CHANNEL, "版本更新", NotificationManager.IMPORTANCE_LOW))
            startForeground(PROGRESS, notification("准备下载"))
            worker.execute { download(args, startId) }
        } catch (_: Exception) {
            state = mapOf("phase" to "error", "message" to "系统未允许启动下载服务")
            stopSelf(startId)
        }
        return START_NOT_STICKY
    }

    private fun download(args: Map<*, *>, startId: Int) {
        val sha = args["sha"] as String
        val code = (args["code"] as Number).toLong()
        val urls = (args["urls"] as List<*>).filterIsInstance<String>()
        val size = (args["size"] as? Number)?.toLong() ?: 0
        val dir = File(cacheDir, "tv-updates")
        val partial = File(dir, "resume-$sha.apk")
        val target = File(dir, "next.apk")
        val result = try {
            check(dir.isDirectory || dir.mkdirs()) { "无法创建下载目录" }
            dir.listFiles()?.filter { it != partial && it.name.matches(Regex("resume-[a-f0-9]{64}\\.apk")) }
                ?.forEach { it.delete() }
            val visible = runCatching {
                notifications.areNotificationsEnabled() && (Build.VERSION.SDK_INT < 26 ||
                    notifications.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)
            }.getOrDefault(false)
            val job = TvApkTransfer(urls, size, partial, { bytes, total, speed, index, message ->
                val percent = if (total > 0) (bytes * 100 / total).toInt().coerceIn(0,100) else null
                val text = message.ifEmpty {
                    val mb = String.format(Locale.ROOT, "%.1f MB", bytes / 1048576.0)
                    val rate = if (speed > 0) " · ${speed / 1024} KB/s" else ""
                    (percent?.let { "$it% · " } ?: "") + mb + rate
                }
                state = mapOf("phase" to "active", "code" to code, "bytes" to bytes,
                    "total" to total, "speed" to speed, "source" to urls[index].toUri().host.orEmpty(),
                    "message" to message, "notifications" to visible)
                runCatching { notifications.notify(PROGRESS, notification(text, percent)) }
            })
            transfer = job
            if (stopping) job.pause()
            job.run { tvApkDigest(it) == sha }
            val details = try {
                inspectTvApk(this, partial, sha).also {
                    require(it["code"] == code) { "版本与更新清单不一致" }
                }
            } catch (e: Exception) {
                partial.delete()
                throw e
            }
            if (stopping) throw InterruptedException()
            check(partial.renameTo(target)) { "无法保存安装包" }
            val path = runCatching { exportTvApk(this, target) }.getOrDefault(target.path)
            details + mapOf("phase" to "done", "path" to path, "message" to "更新已下载，点击安装")
        } catch (e: Exception) {
            if (stopping || e is InterruptedException) mapOf("phase" to "paused", "message" to "已暂停，进度已保存")
            else {
                val reason = e.message?.takeIf { it.firstOrNull()?.code?.let { c -> c > 127 } == true }
                mapOf("phase" to "error", "message" to (reason ?: "下载失败，请检查网络和存储空间"))
            }
        }
        main.post {
            transfer = null
            stopForeground(STOP_FOREGROUND_REMOVE)
            if (result["phase"] != "paused") runCatching {
                notifications.notify(FINISHED, notification(result["message"].toString(), finished = true))
            }
            state = result
            stopSelf(startId)
        }
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        pause()
        stopSelf(startId)
    }

    override fun onDestroy() {
        transfer?.pause()
        worker.shutdownNow()
        super.onDestroy()
    }
}
