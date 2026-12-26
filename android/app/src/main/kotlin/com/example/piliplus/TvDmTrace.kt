package com.example.piliplus

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.os.*
import android.provider.MediaStore
import android.widget.Toast
import java.io.File
import java.io.OutputStream
import java.text.SimpleDateFormat
import java.util.*
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/** Enabled only by -PtvDmTrace=true. One bounded public file per process.
 * Callers supply only counters, renderer state and device capabilities. */
internal object TvDmTrace {
    private val main = Handler(Looper.getMainLooper())
    private val writer = ThreadPoolExecutor(1, 1, 30L, TimeUnit.SECONDS,
        ArrayBlockingQueue(128), ThreadPoolExecutor.DiscardPolicy()).apply {
        allowCoreThreadTimeOut(true)
    }
    private var asked = false
    private var started = false
    @Volatile private var running = false
    private var stream: OutputStream? = null
    private var size = 0
    private var start = 0L
    private lateinit var app: Context
    private fun notifyUser(text: String) = main.post {
        Toast.makeText(app, text, Toast.LENGTH_LONG).show()
    }

    @Suppress("DEPRECATION")
    fun start(activity: Activity) {
        if (started) return
        app = activity.applicationContext
        val permission = Manifest.permission.WRITE_EXTERNAL_STORAGE
        if (Build.VERSION.SDK_INT in 23..28 &&
            activity.checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) {
            if (!asked) {
                asked = true
                activity.requestPermissions(arrayOf(permission), 6841)
            } else notifyUser("弹幕日志未开启，请在系统设置中允许存储权限后重新打开应用")
            return
        }
        val metrics = activity.resources.displayMetrics
        val hz = activity.windowManager.defaultDisplay.refreshRate
        val lowRam = (app.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).isLowRamDevice
        start = SystemClock.elapsedRealtime()
        started = true
        running = true
        writer.execute {
            try {
                val stamp = SimpleDateFormat("yyyyMMdd-HHmmss-SSS", Locale.US).format(Date())
                val name = "PiliPlus-DM-$stamp.txt"
                stream = if (Build.VERSION.SDK_INT >= 29) {
                    val values = ContentValues().apply {
                        put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                        put(MediaStore.MediaColumns.MIME_TYPE, "text/plain")
                        put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                    }
                    val resolver = app.contentResolver
                    val uri = checkNotNull(resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values))
                    checkNotNull(resolver.openOutputStream(uri, "w"))
                } else {
                    val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                    check(dir.isDirectory || dir.mkdirs())
                    val file = File(dir, name)
                    check(file.createNewFile())
                    file.outputStream()
                }
                write("PiliPlus TV ${BuildConfig.VERSION_NAME} DM trace v6 $stamp  t=elapsedMs\n" +
                    "device=${Build.MANUFACTURER} ${Build.MODEL} api=${Build.VERSION.SDK_INT} " +
                    "screen=${metrics.widthPixels}x${metrics.heightPixels} hz=$hz lowRam=$lowRam textureGuard=$tvTextureWorkaround\n")
                notifyUser("弹幕诊断已开启：Download/$name")
            } catch (e: Exception) { fail(e) }
        }
    }

    fun segment(args: Map<*, *>) {
        val part = (args["part"] as? Number)?.toInt() ?: return
        val status = (args["status"] as? Number)?.toInt()
        when {
            status != null -> {
                val bytes = (args["bytes"] as? Number)?.toInt() ?: 0
                val text = args["text"] == true
                val coding = when (args["encoding"]) {
                    "gzip" -> "gzip"
                    "br" -> "br"
                    "", "identity" -> "identity"
                    else -> "other"
                }
                event("segmentWeb part=$part status=$status bytes=$bytes text=$text encoding=$coding")
            }
            args["web"] == true -> event("segmentFallback part=$part route=web")
            else -> {
                val ms = (args["ms"] as? Number)?.toInt() ?: 0
                val rows = (args["rows"] as? Number)?.toInt()
                val result = when {
                    args["timeout"] == true -> "timeout"
                    rows == null -> "failed"
                    else -> "ok"
                }
                event("segment part=$part ms=$ms result=$result rows=${rows ?: 0}")
            }
        }
    }

    fun event(text: String) {
        if (!running) return
        val t = SystemClock.elapsedRealtime() - start
        writer.execute {
            if (stream != null) try { write("$t $text\n") } catch (e: Exception) { fail(e) }
        }
    }

    private fun write(line: String) {
        val out = checkNotNull(stream)
        val bytes = line.toByteArray()
        out.write(bytes)
        out.flush()
        size += bytes.size
        if (size >= 4 * 1024 * 1024) {
            running = false
            out.close()
            stream = null
            notifyUser("弹幕诊断文件已满，完全退出并重新启动可继续记录")
        }
    }

    private fun fail(e: Exception) {
        running = false
        runCatching { stream?.close() }
        stream = null
        notifyUser("弹幕日志写入失败：${e.javaClass.simpleName}，请检查存储权限和剩余空间")
    }
}

/** Render-thread counters. No allocation or file access per frame. */
internal class TvDmSample(private val id: Long) {
    private var since = System.nanoTime()
    private var previous = 0L
    private var lastEnd = 0L
    private var count = 0
    private var direct = 0
    private var late25 = 0
    private var late50 = 0
    private var maxGap = 0L
    private var maxWork = 0L
    private var lock = 0L
    private var draw = 0L
    private var post = 0L
    private var maxLock = 0L
    private var moving = 0
    private var queue = 0
    private var lastTracks: TvDmTracks<*>? = null
    private var hud = false

    fun state(message: String, controls: Boolean = hud) {
        report(if (previous == 0L && count > 0) lastEnd else System.nanoTime())
        hud = controls
        previous = 0
        TvDmTrace.event("dm=$id $message hud=$hud")
    }

    private fun totals(): String {
        val t = lastTracks ?: return ""
        return "active=${t.moving} scrollIn=${t.scrollAdded} exited=${t.scrollExited} " +
            "removed=${t.scrollRemoved} fixedConflictsTotal=${t.blockedFixed}"
    }

    fun frame(start: Long, beforeLock: Long, locked: Long, drawn: Long, end: Long,
               overlay: Boolean, tracks: TvDmTracks<*>, pending: Int, paused: Boolean) {
        // Pausing or running out of moving items can leave the layer idle for
        // minutes. A single redraw must not absorb that idle interval.
        if (previous == 0L) {
            // Exclude even short idle periods when motion resumes. Group
            // consecutive static redraws so they do not flood the log.
            if (count > 0 && (moving > 0 || tracks.moving > 0 ||
                start - lastEnd >= 1_000_000_000L)) report(lastEnd)
            if (count == 0) since = start
        }
        lastEnd = end
        lastTracks = tracks
        val scrolling = tracks.moving
        count++
        if (overlay) direct++
        if (previous != 0L) {
            val gap = end - previous
            maxGap = maxOf(maxGap, gap)
            if (gap > 25_000_000) late25++
            if (gap > 50_000_000) late50++
        }
        previous = if (!paused && scrolling > 0) end else 0L
        moving = maxOf(moving, scrolling)
        queue = maxOf(queue, pending)
        lock += locked - beforeLock
        maxLock = maxOf(maxLock, locked - beforeLock)
        draw += drawn - locked
        post += end - drawn
        maxWork = maxOf(maxWork, end - start)
        if (end - since >= 1_000_000_000L) report(end)
    }

    private fun report(now: Long) {
        if (count > 0) {
            TvDmTrace.event("dm=$id hud=$hud spanMs=${(now-since)/1000000} frames=$count direct=$direct " +
                "movingPeak=$moving ${totals()} queuedPeak=$queue gap25=$late25 gap50=$late50 maxGapUs=${maxGap/1000} " +
                "lockUs=${lock/count/1000} maxLockUs=${maxLock/1000} drawUs=${draw/count/1000} " +
                "postUs=${post/count/1000} maxWorkUs=${maxWork/1000}")
        }
        since = now
        count = 0
        direct = 0
        late25 = 0
        late50 = 0
        maxGap = 0
        maxWork = 0
        maxLock = 0
        lock = 0
        draw = 0
        post = 0
        moving = 0
        queue = 0
    }
}
