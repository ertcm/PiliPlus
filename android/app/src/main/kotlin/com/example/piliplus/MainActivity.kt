package com.example.piliplus

import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.view.WindowManager.LayoutParams
import com.ryanheise.audioservice.AudioServiceActivity

@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
class MainActivity : AudioServiceActivity() {
    // This firmware crashed in libgui BLASTBufferQueue on rapid re-entry.
    // Keep Flutter off a second SurfaceView on the affected platform only.
    override fun getRenderMode(): io.flutter.embedding.android.RenderMode =
        if (tvTextureWorkaround) io.flutter.embedding.android.RenderMode.texture
        else super.getRenderMode()

    private var tvDevice: TvDevice? = null
    private var updateChannel: io.flutter.plugin.common.MethodChannel? = null
    private var tvMedia: TvMedia? = null
    private var tvDanmaku: TvDanmaku? = null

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
