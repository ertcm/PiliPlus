package com.example.piliplus

import kotlin.math.max

// Logical pixels, independent of the texture resolution. Durations have
// already been adjusted for the player's speed by DanmakuOptions.
internal data class TvDmRules(
    val width: Float, val rows: Int, val scrollMs: Float, val staticMs: Float,
    val fixedVelocity: Boolean, val massive: Boolean, val staticToScroll: Boolean,
    val hideScroll: Boolean, val hideTop: Boolean, val hideBottom: Boolean
) {
    fun pixelsPerMs(itemWidth: Float): Float {
        if (scrollMs < 0f) return -scrollMs
        val distance = if (fixedVelocity) width else width + itemWidth
        return distance / scrollMs.coerceAtLeast(1f)
    }

    fun hidden(type: Int) = when (type) {
        0 -> hideScroll
        1 -> hideTop
        2 -> hideBottom
        else -> true
    }
}

/** Single writer on the render looper. Never retain a bitmap for a rejected item. */
internal class TvDmTracks<T>(var rules: TvDmRules) {
    class Item<T>(
        val row: Int, val type: Int, val width: Float, val own: Boolean,
        var x: Float, var age: Float, val image: T, val bytes: Int
    )
    val items = ArrayList<Item<T>>()
    private var bytes = 0
    private var scrollDemandMs = 0f
    // Per session, monotonic even across seeks. A reset (seek, filters,
    // viewport change) can now be distinguished from a normal left-edge exit.
    var scrollAdded = 0
        private set
    var scrollExited = 0
        private set
    var scrollRemoved = 0
        private set
    var blockedFixed = 0
        private set
    var moving = 0
        private set
    var revision = 0L
        private set
    private var lastFrame = 0L
    private var tails = arrayOfNulls<Item<T>>(rules.rows)
    private var fixed = BooleanArray(rules.rows)
    private var conflicts = BooleanArray(rules.rows)

    fun clear() {
        scrollRemoved += moving
        items.clear()
        bytes = 0
        moving = 0
        scrollDemandMs = 0f
        revision++
        freeze()
        reindex()
    }

    fun freeze() { lastFrame = 0L }

    fun update(next: TvDmRules) {
        if (rules == next) return
        val oldWidth = rules.width
        rules = next
        if (tails.size != next.rows) {
            tails = arrayOfNulls(next.rows)
            fixed = BooleanArray(next.rows)
            conflicts = BooleanArray(next.rows)
        }
        for (i in items.lastIndex downTo 0) {
            val item = items[i]
            if (item.row >= next.rows || next.hidden(item.type)) {
                remove(i)
            } else if (item.type == 0) {
                if (oldWidth != next.width) {
                    // Preserve progress over the entire journey, including
                    // the trailing edge after the first glyph crosses x=0.
                    val remaining = (item.x + item.width) / (oldWidth + item.width)
                    item.x = remaining * (next.width + item.width) - item.width
                }
            } else {
                item.x = (next.width - item.width) / 2
            }
        }
        reindex()
    }

    private fun remove(i: Int, exited: Boolean = false) {
        val item = items.removeAt(i)
        bytes -= item.bytes
        if (item.type == 0) {
            moving--
            if (exited) scrollExited++ else scrollRemoved++
        }
        revision++
    }

    private fun reindex() {
        fixed.fill(false)
        tails.fill(null)
        for (i in items.indices) {
            val item = items[i]
            if (item.type == 0) tails[item.row] = item else fixed[item.row] = true
        }
    }

    // No per-frame text measurement, allocations or wall-clock jumps on resume.
    fun advance(frameNanos: Long) {
        val ms = if (lastFrame == 0L) 0f else max(0L, frameNanos - lastFrame) / 1_000_000f
        lastFrame = frameNanos
        scrollDemandMs = max(0f, scrollDemandMs - ms)
        val n = items.size
        for (i in items.lastIndex downTo 0) {
            val item = items[i]
            item.age += ms
            if (item.type == 0) {
                item.x -= ms * rules.pixelsPerMs(item.width)
                if (item.x + item.width <= 0f) remove(i, exited = true)
            } else if (item.age >= rules.staticMs) remove(i)
        }
        if (n != items.size) reindex()
    }

    private fun fits(row: Int, width: Float): Boolean {
        if (fixed[row] && !rules.massive) return false
        val last = tails[row] ?: return true
        val right = last.x + last.width
        // A wider item moves faster. Check both entry and exit for collisions.
        return right <= rules.width && (rules.fixedVelocity || rules.scrollMs < 0 ||
            width <= last.width || right * width <= rules.width * (rules.width - last.x))
    }

    private fun fixedRow(bottom: Boolean, left: Float, own: Boolean): Int {
        // Fixed comments should not continually evict every rolling line in
        // a mixed burst. A static-only scene can still use the entire area.
        if (!own && !rules.massive && rules.rows > 1 && (moving > 0 || scrollDemandMs > 0) &&
            fixed.count { it } >= (rules.rows + 1) / 2) return -1
        // Prefer an empty row. If all lanes are busy, test every moving
        // glyph once, including long tails and self-sends in the same lane.
        for (i in fixed.indices) {
            val row = if (bottom) fixed.lastIndex - i else i
            if (!fixed[row] && (rules.massive || tails[row] == null)) return row
        }
        conflicts.fill(false)
        val right = rules.width - left
        for (i in items.indices) {
            val item = items[i]
            if (item.type != 0 || fixed[item.row] || conflicts[item.row]) continue
            // Already passed, or still to the right when the fixed item expires.
            if (item.x + item.width <= left) continue
            if (item.x - rules.pixelsPerMs(item.width) * rules.staticMs >= right) continue
            conflicts[item.row] = true
        }
        for (i in fixed.indices) {
            val row = if (bottom) fixed.lastIndex - i else i
            if (!fixed[row] && !conflicts[row]) return row
        }
        return -1
    }

    private fun Item<T>.canYield(): Boolean = !own && type == 0 && x >= rules.width

    private fun reserve(size: Int, own: Boolean): Boolean {
        val limit = 20 * 1024 * 1024
        if (size !in 0..limit) return false
        if (items.size < 256 && bytes + size <= limit) return true
        if (!own) return false
        // Own messages may displace queued glyphs, but never an on-screen one.
        var available = limit - bytes
        for (i in items.lastIndex downTo 0) {
            val item = items[i]
            if (item.canYield()) {
                available += item.bytes
                if (available >= size) {
                    for (j in items.lastIndex downTo i) {
                        if (items[j].canYield()) remove(j)
                    }
                    reindex()
                    return true
                }
            }
        }
        return false
    }

    fun add(source: Int, width: Float, own: Boolean, size: Int, raster: () -> T): Boolean {
        if (rules.rows == 0 || rules.hidden(source) || !width.isFinite() || width <= 0) return false
        val left = (rules.width - width) / 2
        var row = -1
        var type = source
        if (type != 0) {
            if (left >= 0 || !rules.staticToScroll) row = fixedRow(type == 2, left, own)
            if (row < 0) {
                blockedFixed++
                if (!rules.staticToScroll || rules.hideScroll) return false
                type = 0
            }
        }
        if (type == 0) {
            scrollDemandMs = 1200f
            row = tails.indices.firstOrNull { fits(it, width) } ?: when {
                own -> 0
                rules.massive -> items.size % rules.rows
                else -> return false
            }
        }
        if (!reserve(size, own)) return false
        val item = Item(row, type, width, own, if (type == 0) rules.width else left, 0f, raster(), size)
        items.add(item)
        revision++
        if (type == 0) {
            moving++
            scrollAdded++
        }
        bytes += size
        if (type == 0) tails[row] = item else fixed[row] = true
        return true
    }
}
