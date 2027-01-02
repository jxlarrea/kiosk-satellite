package me.jxl.kiosk_satellite

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * PCM16 conversion for a capture opened at the sound card's own format
 * rather than the 16 kHz mono the wake word engines, the stop word, speech
 * to text and the RTSP tap all consume.
 *
 * Some sound cards record at 48 kHz stereo and nothing else (an I2S codec
 * on a Raspberry Pi, most USB interfaces), and an audio HAL that hands the
 * app's requested format straight to ALSA either refuses the 16 kHz mono
 * open or delivers the card's frames misread as 16 kHz mono, which sounds
 * like crackle. Opening at the card's format and converting here sidesteps
 * both, so the conversion has to be good enough for a genuinely 48 kHz
 * microphone: a proper low-pass ahead of the 3:1 decimation, not a boxcar,
 * or everything the mic hears above 8 kHz folds into the speech band.
 */
object CaptureConvert {
    /** Interleaved PCM16 of [channels] to mono by averaging every channel. */
    fun downmix(buf: ByteArray, length: Int, channels: Int): ByteArray {
        val frames = length / 2 / channels
        val out = ByteArray(frames * 2)
        var si = 0
        var oi = 0
        repeat(frames) {
            var acc = 0
            repeat(channels) {
                acc += ((buf[si + 1].toInt() shl 8) or (buf[si].toInt() and 0xFF)).toShort().toInt()
                si += 2
            }
            val v = acc / channels
            out[oi] = (v and 0xFF).toByte()
            out[oi + 1] = ((v shr 8) and 0xFF).toByte()
            oi += 2
        }
        return out
    }

    /**
     * 48 kHz mono PCM16 to 16 kHz: a windowed-sinc low-pass at 7 kHz, then
     * every third sample. Stateful, so chunk boundaries and reads that are
     * not a multiple of three samples carry over instead of dropping
     * samples. One instance per capture.
     *
     * 63 taps with a Hamming window puts the stopband (about -50 dB) from
     * 8.3 kHz up, so what aliases into the top of the speech band is a
     * narrow sliver just above 8 kHz. Q15 integer taps: the Echo Show
     * class of device runs this on every microphone frame.
     */
    class Decimator3 {
        private val ring = IntArray(RING)
        private var pos = 0
        private var phase = 0

        fun process(buf: ByteArray, length: Int): ByteArray {
            val n = length / 2
            val out = ByteArray((phase + n) / 3 * 2)
            var si = 0
            var oi = 0
            repeat(n) {
                ring[pos] = ((buf[si + 1].toInt() shl 8) or (buf[si].toInt() and 0xFF)).toShort().toInt()
                si += 2
                pos = (pos + 1) and (RING - 1)
                if (++phase == 3) {
                    phase = 0
                    var acc = 0L
                    var p = (pos - 1) and (RING - 1)
                    for (k in 0 until TAPS.size) {
                        acc += TAPS[k].toLong() * ring[p]
                        p = (p - 1) and (RING - 1)
                    }
                    var v = ((acc + (1L shl 14)) shr 15).toInt()
                    if (v > Short.MAX_VALUE) v = Short.MAX_VALUE.toInt()
                    if (v < Short.MIN_VALUE) v = Short.MIN_VALUE.toInt()
                    out[oi] = (v and 0xFF).toByte()
                    out[oi + 1] = ((v shr 8) and 0xFF).toByte()
                    oi += 2
                }
            }
            return out
        }

        companion object {
            private const val N = 63
            private const val RING = 64
            private const val CUTOFF_HZ = 7000.0
            private const val INPUT_HZ = 48000.0

            /** Hamming-windowed sinc, unity DC gain, in Q15. */
            val TAPS: IntArray = run {
                val wc = 2 * PI * CUTOFF_HZ / INPUT_HZ
                val m = (N - 1) / 2
                val h = DoubleArray(N) { i ->
                    val k = i - m
                    val sinc = if (k == 0) wc / PI else sin(wc * k) / (PI * k)
                    sinc * (0.54 - 0.46 * cos(2 * PI * i / (N - 1)))
                }
                val sum = h.sum()
                IntArray(N) { (h[it] / sum * 32768).roundToInt() }
            }
        }
    }

    /**
     * Streaming detector for an audio HAL that reports PCM16 while delivering
     * 16 kHz three-channel signed 24-bit PCM in 32-bit little-endian words
     * (12 bytes per frame, 192,000 bytes/s, the same byte rate as 48 kHz
     * stereo PCM16). Seen on the Echo Show 15 Gen 2 (AEOCY, Fire OS 7), where
     * slot 1 carries the far-field ASR stream, slot 2 carries speaker loopback
     * and slot 3 carries a secondary post-filtered tap.
     *
     * Carries partial frames across read boundaries so 2560-byte reads (not a
     * multiple of 12) stay locked to frame 0.
     */
    class S24TripletProbe {
        private val carry = ByteArray(FRAME_BYTES)
        private var carryLen = 0

        var triplets = 0L
            private set
        var nonZeroWords = 0L
            private set
        private var s24ValidWords = 0L
        private var nonNegHiWords = 0L
        private var negHiWords = 0L

        private var havePrev = false
        private var prevL = 0
        private var prevR = 0
        private var prevW0 = 0
        private var prevW1 = 0
        private var prevW2 = 0
        private var energy16 = 0.0
        private var diff16 = 0.0
        private var energy32 = 0.0
        private var diff32 = 0.0

        val allZero: Boolean get() = triplets > 0L && nonZeroWords == 0L

        fun feed(buf: ByteArray, length: Int) {
            var offset = 0
            if (carryLen > 0) {
                val take = minOf(FRAME_BYTES - carryLen, length)
                System.arraycopy(buf, 0, carry, carryLen, take)
                carryLen += take
                offset += take
                if (carryLen < FRAME_BYTES) return
                inspectFrame(carry, 0)
                carryLen = 0
            }
            while (offset + FRAME_BYTES <= length) {
                inspectFrame(buf, offset)
                offset += FRAME_BYTES
            }
            if (offset < length) {
                carryLen = length - offset
                System.arraycopy(buf, offset, carry, 0, carryLen)
            }
        }

        private fun inspectFrame(b: ByteArray, at: Int) {
            val lo0 = readS16(b, at)
            val hi0 = readS16(b, at + 2)
            val lo1 = readS16(b, at + 4)
            val hi1 = readS16(b, at + 6)
            val lo2 = readS16(b, at + 8)
            val hi2 = readS16(b, at + 10)

            val w0 = (hi0 shl 16) or (lo0 and 0xFFFF)
            val w1 = (hi1 shl 16) or (lo1 and 0xFFFF)
            val w2 = (hi2 shl 16) or (lo2 and 0xFFFF)

            triplets++
            inspectWord(w0, hi0)
            inspectWord(w1, hi1)
            inspectWord(w2, hi2)

            energy16 += lo0.toDouble() * lo0 + hi0.toDouble() * hi0 +
                lo1.toDouble() * lo1 + hi1.toDouble() * hi1 +
                lo2.toDouble() * lo2 + hi2.toDouble() * hi2
            energy32 += w0.toDouble() * w0 + w1.toDouble() * w1 + w2.toDouble() * w2

            if (havePrev) {
                val dl0 = (lo0 - prevL).toDouble()
                val dr0 = (hi0 - prevR).toDouble()
                diff16 += dl0 * dl0 + dr0 * dr0
                val dw0 = (w0 - prevW0).toDouble()
                val dw1 = (w1 - prevW1).toDouble()
                val dw2 = (w2 - prevW2).toDouble()
                diff32 += dw0 * dw0 + dw1 * dw1 + dw2 * dw2
            }
            val dl1 = (lo1 - lo0).toDouble()
            val dr1 = (hi1 - hi0).toDouble()
            val dl2 = (lo2 - lo1).toDouble()
            val dr2 = (hi2 - hi1).toDouble()
            diff16 += dl1 * dl1 + dr1 * dr1 + dl2 * dl2 + dr2 * dr2

            prevL = lo2
            prevR = hi2
            prevW0 = w0
            prevW1 = w1
            prevW2 = w2
            havePrev = true
        }

        private fun inspectWord(w: Int, hi: Int) {
            if (w != 0) {
                nonZeroWords++
                if (hi >= 0) nonNegHiWords++ else negHiWords++
            }
            if (w in S24_MIN..S24_MAX) s24ValidWords++
        }

        fun isTripletS24(): Boolean {
            if (triplets < MIN_TRIPLETS || nonZeroWords < MIN_NONZERO_WORDS) return false
            if (s24ValidWords.toDouble() / (triplets * 3.0) < MIN_S24_VALID_RATIO) return false
            if (nonNegHiWords < MIN_POLARITY_WORDS || negHiWords < MIN_POLARITY_WORDS) return false
            if (energy16 <= 0.0 || energy32 <= 0.0) return false
            val d16Ratio = diff16 / energy16
            val d32Ratio = diff32 / energy32
            return d32Ratio < d16Ratio * MAX_D32_TO_D16_RATIO
        }

        companion object {
            const val FRAME_BYTES = 12
            private const val S24_MIN = -8_388_608
            private const val S24_MAX = 8_388_607
            private const val MIN_TRIPLETS = 2_000L
            private const val MIN_NONZERO_WORDS = 200L
            private const val MIN_POLARITY_WORDS = 50L
            private const val MIN_S24_VALID_RATIO = 0.999
            private const val MAX_D32_TO_D16_RATIO = 0.35
        }
    }

    /**
     * Unpacks slot 1 (bytes 0..3) of interleaved 16 kHz three-channel signed
     * 24-bit PCM in 32-bit little-endian frames into 16 kHz mono PCM16.
     *
     * Shifting right by 6 bits maps normal speech near 0.06 RMS at 0 dB user
     * gain while keeping nearly 8 dB of linear headroom above loud speaker
     * playback so KS-AEC sees an unclipped echo path. Stateful across chunk
     * boundaries for reads that are not a multiple of 12 bytes.
     */
    class S24TripletUnpacker {
        private val carry = ByteArray(FRAME_BYTES)
        private var carryLen = 0

        fun process(buf: ByteArray, length: Int): ByteArray {
            val total = carryLen + length
            val frames = total / FRAME_BYTES
            if (frames == 0) {
                System.arraycopy(buf, 0, carry, carryLen, length)
                carryLen += length
                return ByteArray(0)
            }
            val out = ByteArray(frames * 2)
            var oi = 0
            var offset = 0
            if (carryLen > 0) {
                val take = FRAME_BYTES - carryLen
                System.arraycopy(buf, 0, carry, carryLen, take)
                offset = take
                carryLen = 0
                oi = writeSlot1(carry, 0, out, oi)
            }
            while (offset + FRAME_BYTES <= length) {
                oi = writeSlot1(buf, offset, out, oi)
                offset += FRAME_BYTES
            }
            if (offset < length) {
                carryLen = length - offset
                System.arraycopy(buf, offset, carry, 0, carryLen)
            }
            return out
        }

        private fun writeSlot1(src: ByteArray, at: Int, out: ByteArray, oi: Int): Int {
            val w0 = (src[at].toInt() and 0xFF) or
                ((src[at + 1].toInt() and 0xFF) shl 8) or
                ((src[at + 2].toInt() and 0xFF) shl 16) or
                (src[at + 3].toInt() shl 24)
            var s = (w0 + ROUND) shr SHIFT
            if (s > Short.MAX_VALUE.toInt()) s = Short.MAX_VALUE.toInt()
            if (s < Short.MIN_VALUE.toInt()) s = Short.MIN_VALUE.toInt()
            out[oi] = (s and 0xFF).toByte()
            out[oi + 1] = ((s shr 8) and 0xFF).toByte()
            return oi + 2
        }

        companion object {
            const val FRAME_BYTES = 12
            const val SHIFT = 6
            private const val ROUND = 1 shl (SHIFT - 1)
        }
    }

    private fun readS16(b: ByteArray, at: Int): Int =
        ((b[at + 1].toInt() shl 8) or (b[at].toInt() and 0xFF)).toShort().toInt()
}
