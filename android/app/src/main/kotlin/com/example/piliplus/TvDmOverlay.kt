package com.example.piliplus

import android.app.Activity
import android.graphics.PixelFormat
import android.view.Gravity
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout

/**
 * Fullscreen motion goes directly to the system compositor. The texture
 * remains available for windowed layouts, dialogs and Flutter controls.
 * SurfaceHolder serializes destruction with a locked canvas on the worker.
 */
internal class TvDmOverlay(
    private val activity: Activity,
    private val changed: (SurfaceHolder?) -> Unit
) : SurfaceHolder.Callback {
    private var view: SurfaceView? = null
    // Keep using the native rasterizer but present through its Flutter texture.
    private var disabled = tvTextureWorkaround

    fun configure(displayHeight: Int, bufferWidth: Int, bufferHeight: Int) {
        if (disabled) return
        if (displayHeight <= 0 || activity.isFinishing || activity.isDestroyed) {
            detach()
            return
        }
        val content = activity.findViewById<View>(android.R.id.content) as? FrameLayout ?: return
        if (content.width <= 0 || displayHeight > content.height + 1) {
            detach()
            return
        }
        try {
            val current = view
            if (current != null && current.layoutParams.height == displayHeight) {
                current.holder.setFixedSize(bufferWidth, bufferHeight)
                return
            }
            detach()
            val next = SurfaceView(activity)
            next.setZOrderOnTop(true)
            next.isFocusable = false
            next.isClickable = false
            next.importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            next.holder.setFormat(PixelFormat.TRANSLUCENT)
            next.holder.setFixedSize(bufferWidth, bufferHeight)
            next.holder.addCallback(this)
            view = next
            content.addView(next, FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, displayHeight, Gravity.TOP
            ))
        } catch (_: RuntimeException) {
            disable()
        }
    }

    fun disable() {
        disabled = true
        detach()
    }

    fun detach() {
        val old = view ?: return
        view = null
        old.holder.removeCallback(this)
        changed(null)
        (old.parent as? ViewGroup)?.removeView(old)
    }

    override fun surfaceCreated(holder: SurfaceHolder) = Unit

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        if (view?.holder === holder) changed(holder)
    }

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        if (view?.holder === holder) changed(null)
    }
}
