package com.example.piliplus

import android.content.Context
import android.graphics.Color
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.SurfaceView
import android.view.TextureView
import android.view.View
import android.widget.FrameLayout
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MergingMediaSource
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import okhttp3.Dns
import okhttp3.OkHttpClient
import java.net.Inet4Address
import java.net.UnknownHostException
import java.util.concurrent.atomic.AtomicLong

/** Native video output only. Flutter owns playback controls, subtitles and danmaku. */
@UnstableApi
internal class TvMedia(private val context: Context, engine: FlutterEngine) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "piliplus.tv/media")
    private val handler = Handler(Looper.getMainLooper())
    private var player: ExoPlayer? = null
    private var output: View? = null
    private var shutter: View? = null
    private var outputId: Long = 0
    private var session: Long = 0
    private var generation: Long = 0
    private var decoder = ""
    private var bytes = AtomicLong()
    private var previousTime = 0L
    private var previousFrames = 0
    private var fps = 0.0
    private var speed = 0L
    private var host = ""

    init {
        engine.platformViewsController.registry.registerViewFactory("piliplus.tv/video", this)
        channel.setMethodCallHandler { call, result ->
            val id = call.argument<Number>("id")?.toLong() ?: 0L
            if (call.method != "open" && id != session) {
                result.success(null)
                return@setMethodCallHandler
            }
            try {
                when (call.method) {
                    "open" -> {
                        release()
                        session = id
                        generation = call.argument<Number>("generation")!!.toLong()
                        val live = call.argument<Boolean>("live") == true
                        val ipv4 = call.argument<Boolean>("ipv4") == true
                        val client = OkHttpClient.Builder().apply {
                            if (ipv4) dns(object : Dns {
                                override fun lookup(hostname: String) =
                                Dns.SYSTEM.lookup(hostname).filterIsInstance<Inet4Address>()
                                    .ifEmpty { throw UnknownHostException("No IPv4 address") }
                            })
                        }.build()
                        val http = OkHttpDataSource.Factory(client)
                            .setUserAgent(call.argument<String>("ua")!!)
                            .setDefaultRequestProperties(mapOf("Referer" to "https://www.bilibili.com/"))
                        val counter = AtomicLong()
                        bytes = counter
                        val factory = DefaultMediaSourceFactory(DefaultDataSource.Factory(context, http)
                            .setTransferListener(object : androidx.media3.datasource.TransferListener {
                                override fun onTransferInitializing(source: androidx.media3.datasource.DataSource, dataSpec: androidx.media3.datasource.DataSpec, isNetwork: Boolean) {}
                                override fun onTransferStart(source: androidx.media3.datasource.DataSource, dataSpec: androidx.media3.datasource.DataSpec, isNetwork: Boolean) {}
                                override fun onBytesTransferred(source: androidx.media3.datasource.DataSource, dataSpec: androidx.media3.datasource.DataSpec, isNetwork: Boolean, bytesTransferred: Int) {
                                    if (isNetwork) counter.addAndGet(bytesTransferred.toLong())
                                }
                                override fun onTransferEnd(source: androidx.media3.datasource.DataSource, dataSpec: androidx.media3.datasource.DataSpec, isNetwork: Boolean) {}
                            }))
                        val renderers = DefaultRenderersFactory(context).setEnableDecoderFallback(true)
                        if (call.argument<Boolean>("software") == true) {
                            // Keep software codec input buffers on the playback thread.
                            // The asynchronous AVC adapter on PLZ110 crashed while
                            // filling a codec buffer. Leave the hardware path alone.
                            renderers.forceDisableMediaCodecAsynchronousQueueing()
                            renderers.setMediaCodecSelector { mime, secure, tunnel ->
                                val all = MediaCodecSelector.DEFAULT.getDecoderInfos(mime, secure, tunnel)
                                if (!mime.startsWith("video/")) all else all.filter { it.softwareOnly }.ifEmpty { all }
                            }
                        }
                        val sec = (call.argument<Int>("buffer") ?: 0).takeIf { it > 0 } ?: if (live) 8 else 40
                        val maxMs = (sec * 1000).coerceIn(3000, 300000)
                        val mb = call.argument<Int>("mb") ?: 0
                        val control = DefaultLoadControl.Builder()
                            .setBufferDurationsMs(minOf(maxMs, if (live) 2000 else 6000), maxMs, 600, 1250)
                        if (mb > 0) control.setTargetBufferBytes(mb.coerceIn(2,256) * 1024 * 1024)
                        val p = ExoPlayer.Builder(context, renderers)
                            .setLoadControl(control.build())
                            .build()
                        player = p
                        decoder = ""
                        previousFrames = 0
                        previousTime = SystemClock.elapsedRealtime()
                        speed = 0
                        fps = 0.0
                        p.addListener(object : Player.Listener {
                            override fun onRenderedFirstFrame() {
                                if (this@TvMedia.player === p && outputId == session) {
                                    shutter?.visibility = View.INVISIBLE
                                }
                            }

                            override fun onEvents(player: Player, events: Player.Events) {
                                if (this@TvMedia.player === p) publish()
                            }
                            override fun onPlayerError(error: PlaybackException) {
                                if (this@TvMedia.player === p) {
                                    channel.invokeMethod("failure", mapOf("id" to session, "generation" to generation, "error" to error.errorCodeName))
                                }
                            }
                        })
                        p.addAnalyticsListener(object : AnalyticsListener {
                            override fun onVideoDecoderInitialized(eventTime: AnalyticsListener.EventTime, decoderName: String, initializedTimestampMs: Long, initializationDurationMs: Long) {
                                if (player === p) decoder = decoderName
                            }
                        })
                        if (outputId == id) attach(output)
                        val url = call.argument<String>("url")!!
                        host = Uri.parse(url).host.orEmpty()
                        fun source(s:String) = factory.createMediaSource(MediaItem.Builder().setUri(s).apply {
                            if (s.substringBefore('?').endsWith(".m3u8", true)) setMimeType(MimeTypes.APPLICATION_M3U8)
                        }.build())
                        val audio = call.argument<String>("audio")
                        val src = if (audio.isNullOrBlank()) source(url) else MergingMediaSource(true, source(url), source(audio))
                        p.setMediaSource(src, call.argument<Number>("offset")?.toLong() ?: 0L)
                        p.volume = (call.argument<Number>("volume")?.toFloat() ?: 1f).coerceIn(0f, 1f)
                        p.setPlaybackSpeed(call.argument<Number>("rate")?.toFloat() ?: 1f)
                        p.prepare()
                        p.playWhenReady = call.argument<Boolean>("play") == true
                        handler.post(tick)
                    }
                    "play" -> player?.play()
                    "pause" -> player?.pause()
                    "stop" -> player?.stop()
                    "seek" -> player?.seekTo(call.argument<Number>("value")!!.toLong())
                    "rate" -> player?.setPlaybackSpeed(call.argument<Number>("value")!!.toFloat())
                    "volume" -> player?.volume = call.argument<Number>("value")!!.toFloat().coerceIn(0f, 1f)
                    "dispose" -> release()
                    else -> {
                        result.notImplemented()
                        return@setMethodCallHandler
                    }
                }
                result.success(null)
            } catch (e: Exception) {
                if (call.method == "open") release()
                result.error("MEDIA", e.javaClass.simpleName, null)
            }
        }
    }

    private val tick = object : Runnable {
        override fun run() {
            if (player == null) return
            publish()
            handler.postDelayed(this, 200)
        }
    }

    private fun publish() {
        val p = player ?: return
        val counters = p.videoDecoderCounters
        counters?.ensureUpdated()
        val frames = counters?.renderedOutputBufferCount ?: 0
        val now = SystemClock.elapsedRealtime()
        val elapsed = now - previousTime
        if (elapsed >= 1000) {
            fps = (frames - previousFrames).coerceAtLeast(0) * 1000.0 / elapsed
            previousFrames = frames
            speed = bytes.getAndSet(0) * 1000L / elapsed
            previousTime = now
        }
        channel.invokeMethod("state", mapOf(
            "id" to session, "generation" to generation,
            "playing" to (p.playWhenReady && p.playbackState != Player.STATE_ENDED && p.playbackState != Player.STATE_IDLE),
            "ended" to (p.playbackState == Player.STATE_ENDED),
            "buffering" to (p.playbackState == Player.STATE_BUFFERING),
            "position" to p.currentPosition.coerceAtLeast(0L),
            "buffer" to p.bufferedPosition.coerceAtLeast(0L),
            "duration" to p.duration.coerceAtLeast(0L),
            "width" to p.videoSize.width, "height" to p.videoSize.height,
            "decoder" to decoder, "dropped" to (counters?.droppedBufferCount ?: 0),
            "fps" to fps, "bps" to speed, "host" to host
        ))
    }

    private fun attach(view: View?) {
        // Flutter can leave a snapshot of the previous route behind an empty
        // surface. Hide it until this player actually renders its first frame.
        shutter?.visibility = View.VISIBLE
        when(view) {
            is SurfaceView -> player?.setVideoSurfaceView(view)
            is TextureView -> player?.setVideoTextureView(view)
        }
    }

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val options = args as Map<*, *>
        val view = if (options["texture"] == true) TextureView(context) else SurfaceView(context)
        view.isFocusable = false
        view.isFocusableInTouchMode = false
        val cover = View(context).apply { setBackgroundColor(Color.BLACK) }
        val container = FrameLayout(context).apply {
            addView(view)
            addView(cover)
        }
        outputId = (options["id"] as Number).toLong()
        output = view
        shutter = cover
        if (outputId == session) attach(view)
        return object : PlatformView {
            override fun getView(): View = container
            override fun dispose() {
                if (output === view) {
                    if (session == outputId) player?.clearVideoSurface()
                    output = null
                    shutter = null
                }
            }
        }
    }

    fun release() {
        handler.removeCallbacks(tick)
        val old = player
        player = null
        old?.release()
    }
}
