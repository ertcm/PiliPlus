package com.example.piliplus

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import android.util.LruCache
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

internal data class TvDmMessage(
    val text: String, val color: Int, val type: Int, val own: Boolean, val colorful: Boolean, val count: Int
)

internal data class TvDmStyle(val scale: Float, val font: Float, val weight: Int, val stroke: Float)

/** The render thread shapes each distinct accepted line once, at texture resolution. */
internal class TvDmGlyphs(val style: TvDmStyle) {
    private val cache = object : LruCache<TvDmMessage, Bitmap>(6 * 1024 * 1024) {
        override fun sizeOf(key: TvDmMessage, value: Bitmap) = value.byteCount
    }
    private val font = (style.font * style.scale).coerceIn(1f, 192f)
    private val stroke = style.stroke * style.scale
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
        typeface = if (Build.VERSION.SDK_INT >= 28) {
            Typeface.create(Typeface.DEFAULT, (this@TvDmGlyphs.style.weight + 1) * 100, false)
        } else if (this@TvDmGlyphs.style.weight >= 5) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        textSize = font
        strokeJoin = Paint.Join.ROUND
    }
    private val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = max(1f, this@TvDmGlyphs.style.scale)
        color = Color.GREEN
    }
    private val metrics = paint.fontMetrics
    private val height = ceil(metrics.descent - metrics.ascent + stroke + 4).toInt()
    private val baseline = 2 + stroke / 2 - metrics.ascent

    fun place(m: TvDmMessage, tracks: TvDmTracks<Bitmap>) {
        if (tracks.rules.hidden(m.type) || m.text.isBlank()) return
        val hit = cache.get(m)
        if (hit != null) {
            tracks.add(m.type, hit.width / style.scale, m.own, hit.byteCount) { hit }
            return
        }
        val pad = 2 + stroke / 2 + if (m.own) 2 * style.scale else 0f
        val count = if (m.count > 1) "(${m.count})" else ""
        paint.textSize = font * 0.6f
        val offset = paint.measureText(count)
        paint.textSize = font
        val measured = paint.measureText(m.text) + offset + pad * 2
        // Keep unusually long messages within the maximum texture size of older GPUs.
        val width = min(4096, ceil(measured).toInt())
        tracks.add(m.type, width / style.scale, m.own, width * height * 4) {
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            bitmap.density = Bitmap.DENSITY_NONE
            val canvas = Canvas(bitmap)
            if (measured > width) canvas.scale(width / measured, 1f)
            fun text() {
                if (count.isNotEmpty()) {
                    paint.textSize = font * 0.6f
                    canvas.drawText(count, pad, baseline, paint)
                }
                paint.textSize = font
                canvas.drawText(m.text, pad + offset, baseline, paint)
            }
            if (stroke > 0f) {
                paint.style = Paint.Style.STROKE
                paint.strokeWidth = stroke
                paint.color = Color.BLACK
                text()
                paint.shader = null
            }
            paint.style = Paint.Style.FILL
            paint.color = m.color
            // Keep the outline dark and apply the gradient to the glyph fill.
            if (m.colorful) paint.shader = LinearGradient(
                0f, 0f, measured, 0f, 0xfff2509e.toInt(), 0xff308bcd.toInt(), Shader.TileMode.CLAMP
            )
            text()
            paint.shader = null
            if (m.own) {
                val inset = border.strokeWidth / 2
                canvas.drawRect(inset, inset, measured - inset, height - inset, border)
            }
            cache.put(m, bitmap)
            bitmap
        }
    }
}
