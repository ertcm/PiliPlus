package com.example.piliplus

import java.nio.ByteBuffer
import kotlin.math.abs
import kotlin.math.min

/** Stereo-linked, zero-lookahead gain control. Keeps the channel balance intact.
 * The audio thread owns gain/envelope. UI updates only the requested level. */
internal class TvAudioBalance {
    @Volatile var level = 0
    private var gain = 1f
    private var envelope = 0f

    fun reset() {
        gain = 1f
        envelope = 0f
    }

    fun process(input: ByteBuffer, output: ByteBuffer, channels: Int, sampleRate: Int) {
        if (!input.hasRemaining()) return
        val strength = level.coerceIn(0, 3)
        if (strength == 0 || channels <= 0 || sampleRate <= 0) {
            reset()
            output.put(input)
            return
        }
        val mix = strength * .25f
        val release = 1f - 3f / sampleRate
        val rise = 4f / sampleRate
        val attack = 200f / sampleRate
        val frameBytes = 2 * channels
        while (input.remaining() >= frameBytes) {
            var peak = 0
            for (ch in 0 until channels) {
                peak = maxOf(peak, abs(input.getShort(input.position() + 2 * ch).toInt()))
            }
            envelope = maxOf(peak.toFloat(), envelope * release)
            // Limit lift in quiet passages, avoid bringing up the noise floor.
            val target = 1f + mix * (min(2f, 12000f / maxOf(1f, envelope)) - 1f) *
                min(1f, envelope / 1600f)
            gain += (target - gain) * if (gain > target) attack else rise
            if (peak * gain > 32767f) gain = 32767f / peak
            for (ch in 0 until channels) {
                output.putShort((input.short * gain).toInt().toShort())
            }
        }
        if (input.hasRemaining()) output.put(input)
    }
}
