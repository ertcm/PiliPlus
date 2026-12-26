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
 * remains available for windowed layouts and dialogs.
 * SurfaceHolder serializes destruction with a locked canvas on the worker.
 */
internal class TvDmOverlay(
    private val activity: Activity,
    private val changed: (SurfaceHolder?) -> Unit
) : SurfaceHolder.Callback {
    private var view: SurfaceView? = null
    // Keep using the native rasterizer but present through its Flutter texture.
    private var disabled = tvTextureWorkaround
    private var lastWidth = 0
    private var lastHeight = 0
    private var generation = 0
    private var retried = false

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
                if (lastWidth != bufferWidth || lastHeight != bufferHeight) {
                    current.holder.setFixedSize(bufferWidth, bufferHeight)
                    lastWidth = bufferWidth
                    lastHeight = bufferHeight
                }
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
            lastWidth = bufferWidth
            lastHeight = bufferHeight
            next.holder.addCallback(this)
            view = next
            content.addView(next, FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, displayHeight, Gravity.TOP
            ))
        } catch (_: RuntimeException) {
            disable()
        }
    }

    // A callback from a retiring surface must not tear down its successor.
    fun unavailable(holder: SurfaceHolder) {
        val old = view ?: return
        if (old.holder !== holder) return
        val height = old.layoutParams.height
        detach()
        if (retried) return
        retried = true
        val token = generation
        // Allow one compositor recovery after a run of failed buffer locks.
        // Closing the route, opening a panel or a new surface cancels it.
        activity.window.decorView.postDelayed({
            if (token == generation && view == null && !activity.isFinishing &&
                !activity.isDestroyed && activity.hasWindowFocus()) {
                configure(height, lastWidth, lastHeight)
            }
        }, 500)
    }

    private fun disable() {
        disabled = true
        detach()
    }

    fun detach() {
        generation++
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
