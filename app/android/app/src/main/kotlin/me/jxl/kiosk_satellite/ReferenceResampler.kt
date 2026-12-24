package me.jxl.kiosk_satellite

import java.nio.ByteBuffer
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * Streaming conversion of playback PCM to the echo reference's sample rate.
 * A low-pass filter removes frequencies above the capture band before reducing
 * the rate. Otherwise those frequencies fold into speech that the microphone
 * never heard, so the canceller learns from a different signal.
 */
internal class ReferenceResampler(private val from: Int, private val to: Int) {
    init {
        require(from > 0 && to > 0)
    }

    private var position = 0.0
    private var last = 0f
    private val coefficients = if (from > to) {
        // Keep the transition width and delay similar across input rates.
        // At 48 kHz this is a 63-tap Hamming filter with a 7 kHz cutoff.
        val count = (21.0 * from / to).roundToInt().coerceAtLeast(3) or 1
        val middle = (count - 1) / 2
        val cutoff = .4375 * to / from
        val taps = DoubleArray(count) { i ->
            val k = i - middle
            val sinc = if (k == 0) 2 * cutoff else sin(2 * PI * cutoff * k) / (PI * k)
            sinc * (.54 - .46 * cos(2 * PI * i / (count - 1)))
        }
        val sum = taps.sum()
        FloatArray(count) { (taps[it] / sum).toFloat() }
    } else {
        floatArrayOf(1f)
    }

    // Double-mirrored delay line so each FIR dot product reads a contiguous
    // slice [historyAt .. historyAt + tapCount) with no per-tap wrap branch.
    private val tapCount = coefficients.size
    private val history = FloatArray(tapCount * 2)
    private var historyAt = 0

    private var nativeHandle: Long = if (nativeAvailable) {
        try {
            nativeCreate(from, to)
        } catch (_: UnsatisfiedLinkError) {
            0L
        }
    } else {
        0L
    }

    val hasNative: Boolean get() = nativeHandle != 0L

    fun reset() {
        position = 0.0
        last = 0f
        history.fill(0f)
        historyAt = 0
        val h = nativeHandle
        if (h != 0L) nativeReset(h)
    }

    fun close() {
        val h = nativeHandle
        if (h != 0L) {
            nativeHandle = 0L
            nativeDestroy(h)
        }
    }

    fun maxNativeOutput(frames: Int): Int {
        val h = nativeHandle
        return if (h != 0L) nativeMaxOutput(h, frames) else 0
    }

    fun processDirectIntoRing(
        directBuf: ByteBuffer,
        byteOffset: Int,
        frames: Int,
        channels: Int,
        bytesPerSample: Int,
        ring: ShortArray,
        ringWriteAt: Int,
        ringCap: Int,
    ): Int {
        val h = nativeHandle
        if (h == 0L) return -1
        return nativeProcessDirect(
            h, directBuf, byteOffset, frames, channels, bytesPerSample,
            ring, ringWriteAt, ringCap,
        )
    }

    fun processBytesIntoRing(
        bytes: ByteArray,
        byteOffset: Int,
        frames: Int,
        channels: Int,
        bytesPerSample: Int,
        ring: ShortArray,
        ringWriteAt: Int,
        ringCap: Int,
    ): Int {
        val h = nativeHandle
        if (h == 0L) return -1
        return nativeProcessBytes(
            h, bytes, byteOffset, frames, channels, bytesPerSample,
            ring, ringWriteAt, ringCap,
        )
    }

    fun process(input: FloatArray): FloatArray {
        if (from == to) return input
        if (input.isEmpty()) return FloatArray(0)
        val step = from.toDouble() / to
        val out = FloatArray(((input.size - position) / step).toInt() + 2)
        var size = 0
        if (from <= to) {
            while (position < input.size - 1) {
                val i = floor(position).toInt()
                val fraction = (position - i).toFloat()
                val a = if (i < 0) last else input[i]
                out[size++] = if (fraction == 0f) a else a + (input[i + 1] - a) * fraction
                position += step
            }
            position -= input.size
            last = input.last()
            return out.copyOf(size)
        }
        // Push every input sample into the double-mirrored delay line in order,
        // running the symmetric FIR dot product only at decimated indices.
        var pushed = 0
        var cachedIndex = -1
        var cachedValue = 0f
        fun push(s: Float) {
            history[historyAt] = s
            history[historyAt + tapCount] = s
            if (++historyAt == tapCount) historyAt = 0
        }
        fun sampleAt(index: Int): Float {
            if (index == cachedIndex) return cachedValue
            while (pushed <= index) {
                push(input[pushed++])
            }
            val base = historyAt
            var sum = 0f
            for (t in 0 until tapCount) {
                sum += coefficients[t] * history[base + t]
            }
            cachedIndex = index
            cachedValue = sum
            return sum
        }
        while (position < input.size - 1) {
            val i = floor(position).toInt()
            val fraction = (position - i).toFloat()
            val a = if (i < 0) last else sampleAt(i)
            out[size++] = if (fraction == 0f) a else a + (sampleAt(i + 1) - a) * fraction
            position += step
        }
        position -= input.size
        if (position < 0.0) {
            last = sampleAt(input.lastIndex)
        } else {
            while (pushed < input.size) {
                push(input[pushed++])
            }
        }
        return out.copyOf(size)
    }

    companion object {
        private val nativeAvailable: Boolean = try {
            System.loadLibrary("kiosk_echo")
            true
        } catch (_: Throwable) {
            false
        }

        @JvmStatic private external fun nativeCreate(fromRate: Int, toRate: Int): Long
        @JvmStatic private external fun nativeReset(handle: Long)
        @JvmStatic private external fun nativeDestroy(handle: Long)
        @JvmStatic private external fun nativeMaxOutput(handle: Long, frames: Int): Int
        @JvmStatic private external fun nativeProcessDirect(
            handle: Long,
            directBuf: ByteBuffer,
            byteOffset: Int,
            frames: Int,
            channels: Int,
            bytesPerSample: Int,
            ring: ShortArray,
            ringWriteAt: Int,
            ringCap: Int,
        ): Int
        @JvmStatic private external fun nativeProcessBytes(
            handle: Long,
            pcmBytes: ByteArray,
            byteOffset: Int,
            frames: Int,
            channels: Int,
            bytesPerSample: Int,
            ring: ShortArray,
            ringWriteAt: Int,
            ringCap: Int,
        ): Int
    }
}
