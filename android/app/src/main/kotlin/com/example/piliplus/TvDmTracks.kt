package com.example.piliplus

import kotlin.math.max

// Logical pixels, independent of the texture resolution. Durations have
// already been adjusted for the player's speed by DanmakuOptions.
internal data class TvDmRules(
    val width: Float, val rows: Int, val scrollMs: Float, val staticMs: Float,
    val fixedVelocity: Boolean, val massive: Boolean, val staticToScroll: Boolean,
    val hideScroll: Boolean, val hideTop: Boolean, val hideBottom: Boolean
) {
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
    var moving = 0
        private set
    var revision = 0L
        private set
    private var lastFrame = 0L
    private var tails = arrayOfNulls<Item<T>>(rules.rows)
    private var fixed = BooleanArray(rules.rows)

    fun clear() {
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
        val scale = next.width / rules.width
        rules = next
        if (tails.size != next.rows) {
            tails = arrayOfNulls(next.rows)
            fixed = BooleanArray(next.rows)
        }
        for (i in items.lastIndex downTo 0) {
            val item = items[i]
            if (item.row >= next.rows || next.hidden(item.type)) {
                remove(i)
            } else if (item.type == 0) {
                item.x *= scale
            } else {
                item.x = (next.width - item.width) / 2
            }
        }
        reindex()
    }

    private fun remove(i: Int) {
        val item = items.removeAt(i)
        bytes -= item.bytes
        if (item.type == 0) moving--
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
                val distance = if (rules.fixedVelocity) rules.width else rules.width + item.width
                item.x -= ms * when {
                    rules.scrollMs < 0 -> -rules.scrollMs
                    else -> distance / rules.scrollMs.coerceAtLeast(1f)
                }
                if (item.x + item.width <= 0f) remove(i)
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
        var best = -1
        var bestCost = Int.MAX_VALUE
        for (i in fixed.indices) {
            val row = if (bottom) fixed.lastIndex - i else i
            if (fixed[row]) continue
            if (rules.massive || tails[row] == null) return row
            var cost = 0
            for (j in items.indices) {
                val item = items[j]
                if (item.row == row && item.x + item.width > left) {
                    if (item.own && !own) { cost = Int.MAX_VALUE; break }
                    cost += if (item.own) 10000 else 1
                }
            }
            if (cost == 0) return row
            if (cost < bestCost) { bestCost = cost; best = row }
        }
        if (best >= 0) {
            for (i in items.lastIndex downTo 0) {
                val item = items[i]
                if (item.row == best && !item.own && item.x + item.width > left) remove(i)
            }
            reindex()
        }
        return best
    }

    fun add(source: Int, width: Float, own: Boolean, size: Int, raster: () -> T): Boolean {
        if (rules.rows == 0 || rules.hidden(source) || width <= 0) return false
        // Bound both on-screen work and the images still referenced after LRU eviction.
        if (items.size >= 256 || bytes + size > 20 * 1024 * 1024) {
            if (!own) return false
            while (items.isNotEmpty() && (items.size >= 256 || bytes + size > 20 * 1024 * 1024)) {
                remove(items.indexOfFirst { !it.own }.coerceAtLeast(0))
            }
            reindex()
        }
        val left = (rules.width - width) / 2
        var row = -1
        var type = source
        if (type != 0) {
            if (left >= 0 || !rules.staticToScroll) row = fixedRow(type == 2, left, own)
            if (row < 0) {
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
        val item = Item(row, type, width, own, if (type == 0) rules.width else left, 0f, raster(), size)
        items.add(item)
        revision++
        if (type == 0) moving++
        bytes += size
        if (type == 0) tails[row] = item else fixed[row] = true
        return true
    }
}
