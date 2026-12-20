package com.example.piliplus

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PorterDuff
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.Process
import android.util.Log
import android.view.Choreographer
import android.view.Surface
import android.view.SurfaceHolder
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.util.ArrayDeque
import kotlin.math.min
import kotlin.math.roundToInt

private const val TAG = "PiliPlusDm"
private typealias Args = Map<*, *>
private fun Args.num(key: String) = (get(key) as Number).toFloat()

/** Only lifecycle, settings and batches of messages cross the channel. */
internal class TvDanmaku(activity: Activity, engine: FlutterEngine) {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "piliplus.tv/danmaku")
    private val sessions = mutableMapOf<Long, DmSurface>()
    private var foreground = true

    init {
        channel.setMethodCallHandler { call, result ->
            val args = call.arguments as Args
            if (call.method == "create") {
                if (Build.VERSION.SDK_INT < 23) {
                    result.error("unsupported", null, null)
                    return@setMethodCallHandler
                }
                val entry = engine.renderer.createSurfaceTexture()
                val id = entry.id()
                val session = DmSurface(activity, entry) {
                    if (sessions.remove(id) != null) channel.invokeMethod("failed", id)
                }
                sessions[id] = session
                session.foreground(foreground)
                session.configure(args)
                result.success(id)
            } else {
                val id = (args["id"] as Number).toLong()
                val session = sessions[id]
                when (call.method) {
                    "configure" -> session?.configure(args)
                    "add" -> session?.add(args["items"] as List<*>)
                    "pause" -> session?.pause(true)
                    "resume" -> session?.pause(false)
                    "clear" -> session?.clear()
                    "dispose" -> sessions.remove(id)?.close()
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(null)
            }
        }
    }

    fun foreground(value: Boolean) {
        foreground = value
        sessions.values.forEach { it.foreground(value) }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        sessions.values.forEach { it.close() }
        sessions.clear()
    }
}

private class DmSurface(
    activity: Activity,
    private val entry: TextureRegistry.SurfaceTextureEntry,
    private val failed: () -> Unit
) : Choreographer.FrameCallback {
    private val main = Handler(Looper.getMainLooper())
    private val thread = HandlerThread("PiliPlusDm", Process.THREAD_PRIORITY_DISPLAY).apply { start() }
    private val handler = Handler(thread.looper)
    private val choreographer by lazy { Choreographer.getInstance() }
    private val pending = ArrayDeque<TvDmMessage>()
    private val paint = Paint()
    private var surface: Surface? = null
    private var holder: SurfaceHolder? = null
    private var directFrames = 0
    private val overlay = TvDmOverlay(activity) { next ->
        dispatch {
            if (next != null && holder == null && active) clearTexture()
            holder = next
            if (::tracks.isInitialized) request(redraw = true)
        }
    }

    private fun clearTexture() {
        val texture = surface ?: return
        val canvas = texture.lockCanvas(null)
        try {
            canvas.drawColor(Color.TRANSPARENT, PorterDuff.Mode.CLEAR)
        } finally {
            texture.unlockCanvasAndPost(canvas)
        }
    }
    private lateinit var tracks: TvDmTracks<Bitmap>
    private lateinit var glyphs: TvDmGlyphs
    private var rowHeight = 0f
    private var width = 0
    private var height = 0
    private var active = true
    private var paused = false
    private var posted = false
    private var dirty = false
    private var closed = false
    private var frames = 0
    private var sampled = false
    private var peak = 0
    private var workNs = 0L
    private var over16 = 0

    private inline fun safely(block: () -> Unit) {
        if (closed) return
        try {
            block()
        } catch (e: Exception) {
            shutdown(e)
        } catch (e: OutOfMemoryError) {
            shutdown(e)
        }
    }

    private fun dispatch(block: () -> Unit) {
        handler.post { safely(block) }
    }

    fun configure(a: Args) {
        val w = a.num("width")
        val h = a.num("height")
        val scale = min(a.num("scale"), min(1920f / w, 1080f / h))
        val newWidth = (w * scale).roundToInt().coerceAtLeast(1)
        val newHeight = (h * scale).roundToInt().coerceAtLeast(1)
        dispatch { applyConfig(a, w, scale, newWidth, newHeight) }
        overlay.configure(a.num("directHeight").toInt(), newWidth, newHeight)
    }

    private fun applyConfig(a: Args, w: Float, scale: Float, newWidth: Int, newHeight: Int) {
        if (newWidth != width || newHeight != height) {
            width = newWidth
            height = newHeight
            surface?.release()
            val texture = entry.surfaceTexture()
            texture.setDefaultBufferSize(width, height)
            surface = Surface(texture)
        }
        rowHeight = a.num("row") * scale
        paint.alpha = (a.num("opacity") * 255).roundToInt().coerceIn(0, 255)
        val rules = TvDmRules(
            w, a.num("rows").toInt().coerceIn(0, 256), a.num("duration"), a.num("staticDuration"),
            a["fixed"] == true, a["massive"] == true, a["staticToScroll"] == true,
            a["hideScroll"] == true, a["hideTop"] == true, a["hideBottom"] == true
        )
        val style = TvDmStyle(scale, a.num("font"), a.num("weight").toInt().coerceIn(0, 8), a.num("stroke"))
        if (!::tracks.isInitialized) tracks = TvDmTracks(rules) else tracks.update(rules)
        if (!::glyphs.isInitialized || style != glyphs.style) {
            if (::glyphs.isInitialized && glyphs.style.scale != scale) tracks.clear()
            glyphs = TvDmGlyphs(style)
        }
        request(redraw = true)
    }

    fun add(batch: List<*>) = dispatch {
        for (raw in batch) {
            val r = raw as List<*>
            val own = r[3] == true
            if (paused && !own) continue
            if (pending.size >= 96) {
                if (pending.peekLast()?.own == true && !own) continue
                pending.removeLast()
            }
            val message = TvDmMessage(
                (r[0] as String).replace('\n', ' '), (r[1] as Number).toInt(), r[2] as Int,
                own, r[4] == true, r[5] as Int
            )
            if (own) pending.addFirst(message) else pending.addLast(message)
        }
        request()
    }

    fun clear() = dispatch {
        pending.clear()
        tracks.clear()
        request(redraw = true)
    }

    fun pause(value: Boolean) = dispatch {
        if (paused != value) {
            paused = value
            tracks.freeze()
            request()
        }
    }

    fun foreground(value: Boolean) = dispatch {
        active = value
        if (::tracks.isInitialized) {
            tracks.freeze()
            request(redraw = value)
        }
    }

    private fun request(redraw: Boolean = false) {
        if (redraw) dirty = true
        if (!active || posted || closed) return
        if (!dirty && pending.peekFirst()?.own != true &&
            (paused || (pending.isEmpty() && tracks.items.isEmpty()))) {
            tracks.freeze()
            return
        }
        posted = true
        choreographer.postFrameCallback(this)
    }

    override fun doFrame(frameTimeNanos: Long) = safely {
        posted = false
        if (!active) return@safely
        val start = System.nanoTime()
        val revision = tracks.revision
        if (!paused) tracks.advance(frameTimeNanos)
        // Bound shaping cost in a dense burst. A seek or clear can cancel queued work.
        var budget = 6
        while (pending.isNotEmpty() && (!paused || pending.first.own)) {
            glyphs.place(pending.removeFirst(), tracks)
            if (--budget == 0 || System.nanoTime() - start >= 2_000_000L) break
        }
        // No texture upload if only stationary text remains. Continue the
        // expiry clock so the final clear is submitted even without new items.
        if (!dirty && revision == tracks.revision && (paused || tracks.moving == 0)) {
            request()
            return@safely
        }
        // Ask for the next vsync before waiting on a back buffer. Otherwise
        // a late dequeue can miss the registration deadline for a whole frame.
        dirty = false
        request()
        val target = checkNotNull(surface)
        // All glyphs are already rasterized at buffer resolution. A CPU
        // canvas avoids HWUI's extra RenderThread queue and GPU uploads.
        val direct = holder
        val buffer = try {
            direct?.lockCanvas()
        } catch (_: Exception) {
            null
        }
        if (direct != null && buffer == null) {
            holder = null
            main.post { overlay.disable() }
        }
        val canvas = buffer ?: target.lockCanvas(null)
        try {
            canvas.drawColor(Color.TRANSPARENT, PorterDuff.Mode.CLEAR)
            val scale = glyphs.style.scale
            val items = tracks.items
            for (i in items.indices) {
                val item = items[i]
                val image = item.image
                val y = 4f * scale + item.row * rowHeight + (rowHeight - image.height) / 2
                // Both buffers match the raster size. Integer translations let
                // the software canvas blit without resampling every glyph.
                canvas.drawBitmap(image, (item.x * scale).roundToInt().toFloat(),
                    y.roundToInt().toFloat(), paint)
            }
        } finally {
            if (direct != null && buffer != null) {
                direct.unlockCanvasAndPost(canvas)
                directFrames++
            } else {
                target.unlockCanvasAndPost(canvas)
            }
        }
        val work = System.nanoTime() - start
        workNs += work
        if (work > 16_666_667L) over16++
        peak = maxOf(peak, tracks.items.size)
        // One warm-up sample plus an aggregate on release, never comment content.
        if (++frames == 600 && !sampled) {
            sampled = true
            report()
        }
    }

    private fun report() {
        if (frames == 0) return
        Log.i(TAG, "native ${width}x$height frames=$frames direct=$directFrames peak=$peak avgUs=${workNs / frames / 1000} over16ms=$over16")
        frames = 0
        directFrames = 0
        peak = 0
        workNs = 0
        over16 = 0
    }

    fun close() {
        overlay.detach()
        dispatch { shutdown(null) }
    }

    private fun shutdown(error: Throwable?) {
        closed = true
        if (posted) choreographer.removeFrameCallback(this)
        handler.removeCallbacksAndMessages(null)
        report()
        surface?.release()
        thread.quitSafely()
        main.post {
            overlay.detach()
            entry.release()
            if (error != null) {
                Log.w(TAG, "Using Canvas fallback: ${error.javaClass.simpleName}")
                failed()
            }
        }
    }
}
