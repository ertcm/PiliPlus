package com.example.piliplus

import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.view.WindowManager.LayoutParams
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
class MainActivity : AudioServiceActivity() {
    // Keep the video on a direct texture. On PLZ110, compositing Flutter
    // through another TextureView hit HWUI ClipStack during replay/seek.
    // Use one Flutter surface there and keep the older BLAST workaround
    // for the other affected devices.
    override fun getRenderMode(): io.flutter.embedding.android.RenderMode =
        if (tvTextureWorkaround && Build.MODEL != "PLZ110") io.flutter.embedding.android.RenderMode.texture
        else super.getRenderMode()

    private var tvDevice: TvDevice? = null
    private var updateChannel: io.flutter.plugin.common.MethodChannel? = null
    private var tvMedia: TvMedia? = null
    private var tvDanmaku: TvDanmaku? = null
    private var communityChannel: MethodChannel? = null
    private var community: TvCommunityHttp? = null

    override fun onPause() {
        tvDanmaku?.foreground(false)
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        if (BuildConfig.TV_DM_TRACE) TvDmTrace.start(this)
        tvDanmaku?.foreground(true)
    }
    private var lifecycleChannel: io.flutter.plugin.common.MethodChannel? = null

    override fun cleanUpFlutterEngine(flutterEngine: io.flutter.embedding.engine.FlutterEngine) {
        communityChannel?.setMethodCallHandler(null)
        communityChannel = null
        community?.close()
        community = null
        tvDevice?.close()
        tvDevice = null
        updateChannel = null
        lifecycleChannel = null
        tvDanmaku?.close()
        tvDanmaku = null
        tvMedia?.close()
        tvMedia = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: io.flutter.embedding.engine.FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val api = TvCommunityHttp()
        community = api
        communityChannel = MethodChannel(messenger, "piliplus.tv/community",
            StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue(
                BinaryMessenger.TaskQueueOptions().setIsSerial(false))).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method != "request") return@setMethodCallHandler result.notImplemented()
                try {
                    result.success(api.execute(
                        call.argument<String>("url").orEmpty(),
                        call.argument<Boolean>("post") == true,
                        call.argument<String>("body"),
                        BuildConfig.VERSION_NAME,
                        call.argument<Boolean>("probe") == true,
                        call.argument<Boolean>("preferV6") == true))
                } catch (_: Exception) {
                    // No URL, credentials or exception string in platform logs.
                    result.error("community", "请求未确认", null)
                }
            }
        }
        tvMedia = TvMedia(applicationContext, flutterEngine)
        tvDanmaku = TvDanmaku(this, flutterEngine)
        lifecycleChannel = io.flutter.plugin.common.MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "piliplus.tv/lifecycle")
        tvDevice = TvDevice(this).also {
            val channel = io.flutter.plugin.common.MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger, "piliplus.tv/device")
            updateChannel = channel
            it.bind(channel)
        }
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        if (intent.action == TvUpdateService.OPEN) {
            setIntent(intent)
            updateChannel?.invokeMethod("updateTap", null)
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (AndroidHelper.isFoldable) {
            AndroidHelper.ToDart.onConfigurationChanged?.run()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes.layoutInDisplayCutoutMode =
                LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // onStop can be deferred until the launcher animation has finished.
        // Distinguish an explicit departure from a transient focus change.
        lifecycleChannel?.invokeMethod("leaving", null)
        AndroidHelper.ToDart.onUserLeaveHint?.run()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration?) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        AndroidHelper.isPipMode = isInPictureInPictureMode
    }
}


internal val tvTextureWorkaround: Boolean
    get() = Build.VERSION.SDK_INT == 36 && Build.BOARD.equals("raphael", ignoreCase = true) &&
        Build.HARDWARE == "qcom"
