package com.example.piliplus

import android.content.Context
import android.graphics.Color
import android.media.MediaCodec
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Surface
import android.view.SurfaceView
import android.view.TextureView
import android.view.View
import android.widget.FrameLayout
import androidx.core.net.toUri
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import java.nio.ByteBuffer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.source.ConcatenatingMediaSource2
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MergingMediaSource
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import io.flutter.view.TextureRegistry
import java.util.concurrent.atomic.AtomicLong

/** Native video output only. Flutter owns playback controls, subtitles and danmaku. */
@UnstableApi
internal class TvMedia(private val context: Context, engine: FlutterEngine) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "piliplus.tv/media")
    private val handler = Handler(Looper.getMainLooper())
    private var player: ExoPlayer? = null
    private val clients = TvPlaybackHttp()
    private val renderer = engine.renderer
    private var texture: TextureRegistry.SurfaceTextureEntry? = null
    private var textureSurface: Surface? = null
    private var frameReady = false
    private var output: View? = null
    private var shutter: View? = null
    private var outputId: Long = 0
    private var session: Long = 0
    private var generation: Long = 0
    private var decoder = ""
    private var balance = TvAudioBalance()
    private var avcCompatibility = false
    private var bytes = AtomicLong()
    private var previousTime = 0L
    private var previousFrames = 0
    private var fps = 0.0
    private var speed = 0L
    private var host = ""
    private var videoTrack = TvTrack("video")
    private var audioTrack = TvTrack("audio")
    private var firstFrameMs = -1L
    private var diagnostic = false

    init {
        engine.platformViewsController.registry.registerViewFactory("piliplus.tv/video", this)
        channel.setMethodCallHandler { call, result ->
            if (call.method == "codecSupport") {
                // Use Media3's own decoder list, including the same vendor guards
                // as playback. Failed queries are unknown, not negative results.
                TvRoutes.io.execute {
                    val support = mutableMapOf<String, Boolean>()
                    for ((key, mime) in mapOf("AVC" to MimeTypes.VIDEO_H264,
                        "HEVC" to MimeTypes.VIDEO_H265, "AV1" to MimeTypes.VIDEO_AV1)) {
                        runCatching { decoderCandidates(mime, false, false).isNotEmpty() }
                            .onSuccess { support[key] = it }
                    }
                    handler.post { result.success(support) }
                }
                return@setMethodCallHandler
            }
            if (call.method == "preheat") {
                val client = clients.get(call.argument<Boolean>("ipv4") == true,
                    call.argument<String>("proxyHost"), call.argument<Int>("proxyPort"))
                TvRoutes.warm(client, call.argument<List<String>>("urls").orEmpty())
                TvRoutes.io.execute {
                    // Populate Media3 codec query caches without reserving a decoder or surface.
                    for (mime in listOf(MimeTypes.VIDEO_H264, MimeTypes.VIDEO_H265, MimeTypes.VIDEO_AV1)) {
                        runCatching { decoderCandidates(mime, false, false) }
                    }
                }
                result.success(null)
                return@setMethodCallHandler
            }
            if (call.method == "routeReset") {
                TvRoutes.clear()
                result.success(null)
                return@setMethodCallHandler
            }
            if (call.method == "cacheClear" || call.method == "cacheSize") {
                TvRoutes.io.execute {
                    val value = runCatching {
                        if (call.method == "cacheClear") TvVodCache.clear(context) else TvVodCache.size(context)
                    }
                    handler.post { value.fold({ result.success(it) }, { result.error("CACHE", it.javaClass.simpleName, null) }) }
                }
                return@setMethodCallHandler
            }
            val id = call.argument<Number>("id")?.toLong() ?: 0L
            val requestGeneration = call.argument<Number>("generation")?.toLong() ?: 0L
            if (call.method != "open" && (id != session || requestGeneration != generation)) {
                result.success(null)
                return@setMethodCallHandler
            }
            try {
                when (call.method) {
                    "open" -> {
                        val live = call.argument<Boolean>("live") == true
                        val sec = (call.argument<Int>("buffer") ?: 0).takeIf { it > 0 } ?: if (live) 8 else 40
                        val vod = call.argument<Map<String, Any>>("vod")
                        val config = PlaybackConfig(
                            live, call.argument<Int>("render") ?: 0,
                            call.argument<Boolean>("software") == true,
                            call.argument<Boolean>("compatibility") == true,
                            sec.coerceIn(3, 300) * 1000,
                            (call.argument<Int>("mb") ?: 0).coerceIn(0, 256),
                            call.argument<String>("preferredDecoder"),
                            call.argument<String>("videoCodec"),
                            vod != null, (vod?.get("bitrate") as? Number)?.toLong() ?: 0
                        )
                        val old = player
                        if (old != null && session == id && requestGeneration <= generation) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        // On the guarded Android 16 vendor stack a source change
                        // can crash CCodec while flushing the previous audio track.
                        // Finish releasing both renderers before preparing a new item.
                        val reuse = old?.takeIf {
                            !guardAvc && id == session && !live && playbackConfig == config &&
                                it.playerError == null &&
                                (it.playbackState == Player.STATE_READY || it.playbackState == Player.STATE_ENDED)
                        }
                        handler.removeCallbacks(tick)
                        if (reuse == null) release()
                        session = id
                        generation = requestGeneration
                        if (BuildConfig.TV_DM_TRACE) {
                            val codec = when (config.videoCodec) {
                                "avc1", "av01", "hev1", "hvc1", "dvh1" -> config.videoCodec
                                null -> "none"
                                else -> "other"
                            }
                            TvDmTrace.event("video open live=$live reuse=${reuse != null} " +
                                "codec=$codec requested=${call.argument<Boolean>("play") == true} " +
                                "vod=${config.vod} bufferMs=${config.maxMs} targetMb=${config.mb}")
                        }
                        mediaKey = "$session/$generation"
                        openedAt = SystemClock.elapsedRealtime()
                        previousFrames = 0
                        previousTime = openedAt
                        speed = 0
                        fps = 0.0
                        frameReady = false
                        firstFrameMs = -1L
                        diagnostic = vod?.get("diagnostic") == true
                        videoTrack = TvTrack("video")
                        audioTrack = TvTrack("audio")
                        if (diagnostic) android.util.Log.i("PiliPlusFlow", "prepare $mediaKey")
                        if (outputId == id) shutter?.visibility = View.VISIBLE
                        val ipv4 = call.argument<Boolean>("ipv4") == true
                        val client = clients.get(
                            ipv4, call.argument<String>("proxyHost"), call.argument<Int>("proxyPort")
                        )
                        val mediaClient = if (vod == null) client else client.newBuilder()
                            .connectTimeout(4, java.util.concurrent.TimeUnit.SECONDS)
                            .readTimeout(4, java.util.concurrent.TimeUnit.SECONDS).build()
                        fun httpFor(c: okhttp3.OkHttpClient) = OkHttpDataSource.Factory(c)
                            .setUserAgent(call.argument<String>("ua")!!)
                            .setDefaultRequestProperties(mapOf("Referer" to "https://www.bilibili.com/"))
                        val http = httpFor(mediaClient)
                        // Limit a cold first mirror only. Single-URL sources, warm readers and
                        // the remaining candidates retain the normal connection/read allowance.
                        val initialHttp by lazy {
                            httpFor(mediaClient.newBuilder()
                                .connectTimeout(1600, java.util.concurrent.TimeUnit.MILLISECONDS)
                                .readTimeout(1800, java.util.concurrent.TimeUnit.MILLISECONDS)
                                .retryOnConnectionFailure(false).build())
                        }
                        val counter = AtomicLong()
                        bytes = counter
                        val listener = object : androidx.media3.datasource.TransferListener {
                                override fun onTransferInitializing(source: androidx.media3.datasource.DataSource, dataSpec: androidx.media3.datasource.DataSpec, isNetwork: Boolean) {}
                                override fun onTransferStart(source: androidx.media3.datasource.DataSource, dataSpec: androidx.media3.datasource.DataSpec, isNetwork: Boolean) {}
                                override fun onBytesTransferred(source: androidx.media3.datasource.DataSource, dataSpec: androidx.media3.datasource.DataSpec, isNetwork: Boolean, bytesTransferred: Int) {
                                    if (isNetwork) counter.addAndGet(bytesTransferred.toLong())
                                }
                                override fun onTransferEnd(source: androidx.media3.datasource.DataSource, dataSpec: androidx.media3.datasource.DataSpec, isNetwork: Boolean) {}
                            }
                        val factory = DefaultMediaSourceFactory(DefaultDataSource.Factory(context, http)
                            .setTransferListener(listener))
                        val p = reuse ?: createPlayer(config)
                        balance.level = call.argument<Int>("balance") ?: 0
                        val url = call.argument<String>("url")!!
                        host = url.toUri().host.orEmpty()
                        if (vod != null) TvRoutes.network(context, "$ipv4/${mediaClient.proxy}")
                        fun source(s: String, track: TvTrack = videoTrack): androidx.media3.exoplayer.source.MediaSource {
                            val item = MediaItem.Builder().setMediaId(mediaKey).setUri(s).apply {
                                if (s.substringBefore('?').endsWith(".m3u8")) setMimeType(MimeTypes.APPLICATION_M3U8)
                            }.build()
                            if (vod == null || !s.startsWith("http") || s.contains(".m3u8")) return factory.createMediaSource(item)
                            val mirrors = (vod["urls"] as? Map<*, *>)?.get(s) as? List<*>
                            val original = mirrors.orEmpty().filterIsInstance<String>().filter {
                                it.startsWith("https://") || it.startsWith("http://")
                            }.distinct()
                            val smart = vod["smart"] == true && !(track === audioTrack && vod["originalAudio"] == true)
                            val ordered = TvRoutes.order(if (smart && original.isNotEmpty()) original else
                                (listOf(s) + original).distinct(), smart, if (track === videoTrack) config.bitrate else 0)
                            val canSwitch = vod["failover"] == true && (track !== audioTrack || vod["audioFallback"] == true)
                            val avoid = (vod["avoid"] as? List<*>).orEmpty()
                            val urls = if (!canSwitch) ordered.take(1) else ordered.sortedBy {
                                val host = it.toUri().host
                                when {
                                    host in avoid -> 1
                                    host == vod["preferredHost"] && (track !== audioTrack || vod["originalAudio"] != true) -> -1
                                    else -> 0
                                }
                            }
                            if (vod["warm"] == true) TvRoutes.warm(mediaClient, urls)
                            val upstream = DefaultDataSource.Factory(context, http).setTransferListener(listener)
                            val routed = TvVodFactory(context, upstream, track, urls,
                                (vod["cache"] as? Number)?.toInt() ?: 0, diagnostic,
                                if (urls.size > 1) DefaultDataSource.Factory(context, initialHttp)
                                    .setTransferListener(listener) else upstream)
                            return androidx.media3.exoplayer.source.ProgressiveMediaSource.Factory(routed)
                                .setLoadErrorHandlingPolicy(androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy(0))
                                .createMediaSource(item)
                        }
                        val audio = call.argument<String>("audio")
                        val parts = call.argument<List<Map<String, Any>>>("parts")
                        val src = when {
                            !parts.isNullOrEmpty() -> ConcatenatingMediaSource2.Builder().apply {
                                    setMediaItem(MediaItem.Builder().setMediaId(mediaKey).build())
                                for (part in parts) {
                                    val clip = source(part["url"] as String)
                                    val duration = (part["durationMs"] as Number).toLong()
                                    add(clip, duration.coerceAtLeast(1L))
                                }
                            }.build()
                            !audio.isNullOrBlank() -> MergingMediaSource(true, source(url), source(audio, audioTrack))
                            else -> source(url)
                        }
                        // Retain the owner, display surface and listeners while changing
                        // compatible on-demand items. A paused item must stay paused.
                        p.playWhenReady = call.argument<Boolean>("play") == true
                        // A zero offset on a live HLS timeline starts at its oldest segment.
                        if (live) p.setMediaSource(src)
                        else p.setMediaSource(src, call.argument<Number>("offset")?.toLong()?.coerceAtLeast(0) ?: 0L)
                        p.volume = (call.argument<Number>("volume")?.toFloat() ?: 1f).coerceIn(0f, 1f)
                        p.setPlaybackSpeed(call.argument<Number>("rate")?.toFloat() ?: 1f)
                        p.prepare()
                        handler.removeCallbacks(tick)
                        handler.post(tick)
                    }
                    "decoders" -> {
                        val format = player?.videoFormat
                        val names = format?.sampleMimeType?.let { mime ->
                            decoderCandidates(mime, false, false)
                                .filter { it.name == decoder || runCatching { it.isFormatSupported(format) }.getOrDefault(false) }
                                .map { it.name }.distinct()
                        }
                        result.success(names.orEmpty())
                        return@setMethodCallHandler
                    }
                    "play", "pause", "stop" -> {
                        if (BuildConfig.TV_DM_TRACE) TvDmTrace.event("video command=${call.method}")
                        when (call.method) {
                            "play" -> player?.play()
                            "pause" -> player?.pause()
                            else -> player?.stop()
                        }
                    }
                    "seek" -> player?.let { p ->
                        val target = call.argument<Number>("value")!!.toLong()
                        if (BuildConfig.TV_DM_TRACE) {
                            // A seek intentionally clears the old comments. Log only a
                            // relative jump, never the media identity or play position.
                            TvDmTrace.event("video seek deltaMs=${target - p.currentPosition}")
                        }
                        p.seekTo(target)
                    }
                    "rate" -> player?.setPlaybackSpeed(call.argument<Number>("value")!!.toFloat())
                    "balance" -> balance.level = call.argument<Int>("value") ?: 0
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

    private data class PlaybackConfig(
        val live: Boolean, val render: Int, val software: Boolean,
        val synchronous: Boolean, val maxMs: Int, val mb: Int,
        val preferredDecoder: String?, val videoCodec: String?,
        val vod: Boolean, val bitrate: Long
    )
    private var playbackConfig: PlaybackConfig? = null
    private var mediaKey = ""
    private var openedAt = 0L
    private val guardAvc = tvTextureWorkaround

    // Use the same device guard in the picker and during playback.
    private fun decoderCandidates(mime: String, secure: Boolean, tunnel: Boolean) =
        MediaCodecSelector.DEFAULT.getDecoderInfos(mime, secure, tunnel).let { all ->
            if (guardAvc && mime == MimeTypes.VIDEO_H264) {
                all.filterNot { it.name == "c2.android.avc.decoder" ||
                    it.name == "OMX.google.h264.decoder" }.ifEmpty { all }
            } else all
        }

    private fun createPlayer(config: PlaybackConfig): ExoPlayer {
        val sessionBalance = TvAudioBalance()
        balance = sessionBalance
        val renderers = object : DefaultRenderersFactory(context) {
            override fun buildAudioSink(
                context: Context,
                enableFloatOutput: Boolean,
                enableAudioTrackPlaybackParams: Boolean
            ): AudioSink {
                val processor = object : BaseAudioProcessor() {
                    override fun onConfigure(input: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat =
                        if (input.encoding == C.ENCODING_PCM_16BIT) input else AudioProcessor.AudioFormat.NOT_SET

                    override fun onFlush() = sessionBalance.reset()

                    override fun queueInput(inputBuffer: ByteBuffer) {
                        // Media3 can supply the same empty sentinel used for output.
                        if (!inputBuffer.hasRemaining()) return
                        val dst = replaceOutputBuffer(inputBuffer.remaining())
                        sessionBalance.process(inputBuffer, dst, inputAudioFormat.channelCount, inputAudioFormat.sampleRate)
                        dst.flip()
                    }
                }
                return DefaultAudioSink.Builder(context)
                    .setEnableFloatOutput(enableFloatOutput)
                    .setEnableAudioTrackPlaybackParams(enableAudioTrackPlaybackParams)
                    .setAudioProcessors(arrayOf(processor))
                    .build()
            }
        }.setEnableDecoderFallback(true)
        val software = config.software
        // Also serialize MediaCodec on the guarded vendor stack during
        // format changes. PlaybackConfig prevents reuse across codec families.
        if (software || config.synchronous || guardAvc) {
            renderers.forceDisableMediaCodecAsynchronousQueueing()
        }
        // On the tested Android 16 build, software AVC and its alias can
        // render corrupt frames. Avoid making assumptions from MODEL alone.
        if (software || guardAvc || config.preferredDecoder != null) {
            renderers.setMediaCodecSelector { mime, secure, tunnel ->
                val candidates = decoderCandidates(mime, secure, tunnel)
                when {
                    !mime.startsWith("video/") -> candidates
                    software -> candidates.filter { it.softwareOnly }.ifEmpty { candidates }
                    // Keep fallback decoders if a vendor codec fails to initialize.
                    config.preferredDecoder != null -> candidates.sortedByDescending {
                        it.name == config.preferredDecoder
                    }
                    else -> candidates
                }
            }
        }
        val maxMs = config.maxMs
        val live = config.live
        val mb = config.mb
        val control = DefaultLoadControl.Builder()
            .apply {
                if (config.vod) {
                    val slow = context.getSystemService(android.net.ConnectivityManager::class.java)?.isActiveNetworkMetered == true
                    val reserve = if (slow || config.bitrate >= 8000000) 16000 else 12000
                    setBufferDurationsMs(minOf(maxMs, reserve), maxMs,
                        if (slow) 1500 else 1000, minOf(maxMs, if (slow) 3500 else 3000))
                    setPrioritizeTimeOverSizeThresholds(true)
                } else setBufferDurationsMs(minOf(maxMs, if (live) 2000 else 6000), maxMs, 600, 1250)
            }
        if (mb > 0) control.setTargetBufferBytes(mb.coerceIn(2,256) * 1024 * 1024)
        val p = ExoPlayer.Builder(context, renderers)
            .setLoadControl(control.build())
            .build()
        player = p
        playbackConfig = config
        avcCompatibility = guardAvc && software
        decoder = ""
        p.addListener(object : Player.Listener {
            override fun onEvents(player: Player, events: Player.Events) {
                if (this@TvMedia.player === p) {
                    publish()
                    if (events.contains(Player.EVENT_IS_PLAYING_CHANGED) ||
                        events.contains(Player.EVENT_PLAYBACK_STATE_CHANGED)) {
                        handler.removeCallbacks(tick)
                        if (p.playbackState != Player.STATE_IDLE && p.playbackState != Player.STATE_ENDED) {
                            handler.postDelayed(tick, if (p.isPlaying) 200L else 1000L)
                        }
                    }
                }
            }
        })
        p.addAnalyticsListener(object : AnalyticsListener {
            // Media3 can dispatch events for an old timeline after replacing the
            // item. Never reveal an earlier frame or attribute its error to a
            // new video, even if the surface and ExoPlayer are the same.
            private fun current(event: AnalyticsListener.EventTime): Boolean {
                if (player !== p || p.currentMediaItem?.mediaId != mediaKey) return false
                val timeline = event.timeline
                val index = event.windowIndex
                if (index !in 0 until timeline.windowCount) return event.realtimeMs >= openedAt
                return timeline.getWindow(index, Timeline.Window()).mediaItem.mediaId == mediaKey
            }

            override fun onPlayerError(eventTime: AnalyticsListener.EventTime, error: PlaybackException) {
                if (current(eventTime) || (player === p && p.playerError === error)) {
                    // A vendor codec may throw directly during a seek/flush.
                    // Media3 reports it as an unexpected runtime error rather
                    // than a renderer error. Only a real codec exception should
                    // enter the existing one-shot on-demand recovery path.
                    val code = if (error.errorCode == PlaybackException.ERROR_CODE_UNSPECIFIED &&
                        error.cause is MediaCodec.CodecException) {
                        "ERROR_CODE_DECODING_FAILED"
                    } else error.errorCodeName
                    if (BuildConfig.TV_DM_TRACE) TvDmTrace.event("video failure=$code")
                    channel.invokeMethod("failure", mapOf("id" to session, "generation" to generation,
                        "position" to p.currentPosition.coerceAtLeast(0L), "error" to code,
                        "frameMs" to firstFrameMs))
                }
            }

            override fun onVideoDecoderInitialized(eventTime: AnalyticsListener.EventTime, decoderName: String, initializedTimestampMs: Long, initializationDurationMs: Long) {
                if (current(eventTime)) decoder = decoderName
            }

            override fun onRenderedFirstFrame(eventTime: AnalyticsListener.EventTime, output: Any, renderTimeMs: Long) {
                if (!current(eventTime) || renderTimeMs < openedAt) return
                if (firstFrameMs < 0) {
                    firstFrameMs = renderTimeMs - openedAt
                    if (BuildConfig.TV_DM_TRACE) TvDmTrace.event("video firstFrameMs=$firstFrameMs")
                    if (diagnostic) android.util.Log.i("PiliPlusFlow", "frame $mediaKey ms=$firstFrameMs")
                }
                if (texture != null) {
                    frameReady = true
                    publish()
                } else if (outputId == session) {
                    shutter?.visibility = View.INVISIBLE
                }
            }
        })
        // Direct textures avoid the HWUI overlay path on the affected build.
        if (config.render == 2 || (config.render == 0 && guardAvc)) attachTexture(p)
        if (texture == null && outputId == session) attach(output)
        return p
    }

    private val tick = object : Runnable {
        override fun run() {
            if (player == null) return
            publish()
            val p = player ?: return
            // Events already publish play/pause, seek, end and buffer transitions.
            if (p.playbackState != Player.STATE_IDLE && p.playbackState != Player.STATE_ENDED) {
                handler.postDelayed(this, if (p.isPlaying) 200L else 1000L)
            }
        }
    }

    private fun publish() {
        val p = player ?: return
        if (p.currentMediaItem?.mediaId != mediaKey) return
        val counters = p.videoDecoderCounters
        counters?.ensureUpdated()
        val frames = counters?.renderedOutputBufferCount ?: 0
        val now = SystemClock.elapsedRealtime()
        val elapsed = now - previousTime
        if (elapsed >= 1000) {
            fps = (frames - previousFrames).coerceAtLeast(0) * 1000.0 / elapsed
            speed = bytes.getAndSet(0) * 1000L / elapsed
            videoTrack.sample(elapsed)
            audioTrack.sample(elapsed)
            if (BuildConfig.TV_DM_TRACE) {
                TvDmTrace.event("video playing=${p.isPlaying} buffering=${p.playbackState == Player.STATE_BUFFERING} " +
                    "render=${if (texture != null) "texture" else "view"} size=${p.videoSize.width}x${p.videoSize.height} " +
                    "fps=${fps.toInt()} droppedTotal=${counters?.droppedBufferCount ?: 0} decoder=$decoder " +
                    "requested=${p.playWhenReady} aheadMs=${p.totalBufferedDuration} videoBps=${videoTrack.speed} " +
                    "audioBps=${audioTrack.speed} videoError=${videoTrack.error.replace(' ', '_')} " +
                    "audioError=${audioTrack.error.replace(' ', '_')} switches=${videoTrack.switches + audioTrack.switches} " +
                    "videoSelected=${p.currentTracks.isTypeSelected(C.TRACK_TYPE_VIDEO)} " +
                    "videoSupported=${p.currentTracks.isTypeSupported(C.TRACK_TYPE_VIDEO)}")
            }
            previousFrames = frames
            previousTime = now
        }
        // A merged DASH source can be READY with only audio playing. Wait for
        // actual video tracks before deciding, as the initial timeline is empty.
        val unsupportedVideo = playbackConfig?.vod == true && firstFrameMs < 0 &&
            p.playbackState == Player.STATE_READY && p.currentTracks.containsType(C.TRACK_TYPE_VIDEO) &&
            !p.currentTracks.isTypeSelected(C.TRACK_TYPE_VIDEO) &&
            !p.currentTracks.isTypeSupported(C.TRACK_TYPE_VIDEO)
        channel.invokeMethod("state", mapOf(
            "id" to session, "generation" to generation,
            "videoUnsupported" to unsupportedVideo,
            "videoBuffered" to (p.playbackState == Player.STATE_BUFFERING &&
                p.playWhenReady && p.playbackSuppressionReason == 0 &&
                p.totalBufferedDuration >= 5000L && counters != null &&
                p.currentTracks.isTypeSelected(C.TRACK_TYPE_VIDEO)),
            "playing" to (p.playWhenReady && p.playbackState != Player.STATE_ENDED && p.playbackState != Player.STATE_IDLE),
            "ended" to (p.playbackState == Player.STATE_ENDED),
            "buffering" to (p.playbackState == Player.STATE_BUFFERING),
            "position" to p.currentPosition.coerceAtLeast(0L),
            "buffer" to p.bufferedPosition.coerceAtLeast(0L),
            "duration" to p.duration.coerceAtLeast(0L),
            "width" to p.videoSize.width, "height" to p.videoSize.height,
            "textureId" to (texture?.id() ?: -1L), "frameReady" to frameReady,
            "avcCompatibility" to (avcCompatibility &&
                p.videoFormat?.sampleMimeType == MimeTypes.VIDEO_H264 &&
                decoder.isNotEmpty() && decoder != "c2.android.avc.decoder" &&
                decoder != "OMX.google.h264.decoder"),
            "decoder" to decoder, "dropped" to (counters?.droppedBufferCount ?: 0),
            "fps" to fps, "bps" to speed, "host" to videoTrack.host.ifEmpty { host },
            "ready" to (p.playbackState == Player.STATE_READY && p.playWhenReady && p.playbackSuppressionReason == 0),
            "frameMs" to firstFrameMs, "audioHost" to audioTrack.host,
            "videoBps" to videoTrack.speed, "audioBps" to audioTrack.speed,
            "audioMs" to audioTrack.firstByte, "videoMs" to videoTrack.firstByte,
            "switches" to videoTrack.switches + audioTrack.switches,
            "videoError" to videoTrack.error, "audioError" to audioTrack.error,
            "cacheBytes" to videoTrack.hits.get() + audioTrack.hits.get()
        ))
    }

    private fun attachTexture(p: ExoPlayer) {
        try {
            val entry = renderer.createSurfaceTexture()
            texture = entry
            val surface = Surface(entry.surfaceTexture())
            textureSurface = surface
            p.setVideoSurface(surface)
        } catch (_: RuntimeException) {
            // Give devices with no usable external texture a platform view.
            p.clearVideoSurface()
            releaseTexture()
        }
    }

    private fun releaseTexture() {
        frameReady = false
        textureSurface?.release()
        textureSurface = null
        texture?.release()
        texture = null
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
        if (outputId == session && texture == null) attach(view)
        return object : PlatformView {
            override fun getView(): View = container
            override fun dispose() {
                if (output === view) {
                    if (session == outputId && texture == null) player?.clearVideoSurface()
                    output = null
                    shutter = null
                }
            }
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        try {
            release()
        } finally {
            clients.close()
        }
    }

    private fun release() {
        handler.removeCallbacks(tick)
        val old = player
        player = null
        playbackConfig = null
        mediaKey = ""
        try {
            old?.release()
        } finally {
            // ExoPlayer must stop feeding buffers before their consumer is freed.
            releaseTexture()
        }
    }
}
