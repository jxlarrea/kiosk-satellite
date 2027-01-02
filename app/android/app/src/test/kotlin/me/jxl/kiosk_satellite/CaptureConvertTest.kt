package me.jxl.kiosk_satellite

import kotlin.math.PI
import kotlin.math.sin
import kotlin.math.sqrt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CaptureConvertTest {
    private fun pcm(samples: IntArray): ByteArray {
        val out = ByteArray(samples.size * 2)
        samples.forEachIndexed { i, v ->
            out[i * 2] = (v and 0xFF).toByte()
            out[i * 2 + 1] = ((v shr 8) and 0xFF).toByte()
        }
        return out
    }

    private fun samples(buf: ByteArray): IntArray = IntArray(buf.size / 2) { i ->
        ((buf[i * 2 + 1].toInt() shl 8) or (buf[i * 2].toInt() and 0xFF)).toShort().toInt()
    }

    private fun tone(hz: Double, rate: Int, seconds: Double, amp: Int): IntArray =
        IntArray((rate * seconds).toInt()) { (amp * sin(2 * PI * hz * it / rate)).toInt() }

    private fun rms(s: IntArray, from: Int): Double {
        var acc = 0.0
        for (i in from until s.size) acc += s[i].toDouble() * s[i]
        return sqrt(acc / (s.size - from))
    }

    private fun zeroCrossings(s: IntArray, from: Int): Int {
        var n = 0
        for (i in from + 1 until s.size) if ((s[i - 1] < 0) != (s[i] < 0)) n++
        return n
    }

    @Test fun downmixAveragesInterleavedChannels() {
        val stereo = pcm(intArrayOf(1000, 3000, -2000, -4000, 32767, 32767, 7, 8))
        assertEquals(listOf(2000, -3000, 32767, 7), samples(CaptureConvert.downmix(stereo, stereo.size, 2)).toList())
        val quad = pcm(intArrayOf(4, 8, 12, 16))
        assertEquals(listOf(10), samples(CaptureConvert.downmix(quad, quad.size, 4)).toList())
    }

    @Test fun speechBandToneComesThroughAtOneThirdTheRate() {
        val input = tone(1000.0, 48000, 0.5, 10000)
        val out = samples(CaptureConvert.Decimator3().process(pcm(input), input.size * 2))
        assertEquals(input.size / 3, out.size)
        val expected = 10000 / sqrt(2.0)
        assertEquals(expected, rms(out, 200), expected * 0.03)
        // 1 kHz over the last 0.4 s at 16 kHz is 800 zero crossings.
        val crossings = zeroCrossings(out, 1600)
        assertTrue("zero crossings $crossings", crossings in 796..804)
    }

    @Test fun contentAboveTheNewNyquistIsRejected() {
        val input = tone(15000.0, 48000, 0.5, 10000)
        val out = samples(CaptureConvert.Decimator3().process(pcm(input), input.size * 2))
        // Better than -40 dB: a boxcar would leave this at about -10 dB.
        assertTrue("aliased rms ${rms(out, 200)}", rms(out, 200) < 10000 / sqrt(2.0) / 100)
    }

    @Test fun chunkBoundariesAndOddReadsCarryOver() {
        val input = tone(1000.0, 48000, 0.5, 10000)
        val whole = samples(CaptureConvert.Decimator3().process(pcm(input), input.size * 2))
        val d = CaptureConvert.Decimator3()
        val pieces = ArrayList<Int>()
        var at = 0
        var size = 1
        while (at < input.size) {
            val end = minOf(input.size, at + size)
            pieces += samples(d.process(pcm(input.copyOfRange(at, end)), (end - at) * 2)).toList()
            at = end
            size = size % 7 + 1 // 1..7 samples, so most reads are not a multiple of three
        }
        assertEquals(whole.toList(), pieces)
    }

    @Test fun upsampledSixteenKilohertzAudioSurvivesTheRoundTrip() {
        // The deafness fallback on a 16 kHz device: AudioFlinger's 3x
        // upsample, approximated by sample repetition, then our decimation.
        val original = tone(1500.0, 16000, 0.5, 8000)
        val held = IntArray(original.size * 3) { original[it / 3] }
        val out = samples(CaptureConvert.Decimator3().process(pcm(held), held.size * 2))
        val expected = 8000 / sqrt(2.0)
        assertEquals(expected, rms(out, 200), expected * 0.05)
    }

    @Test fun fullScaleInputDoesNotWrap() {
        val input = IntArray(4800) { if (it % 2 == 0) 32767 else -32768 }
        val out = samples(CaptureConvert.Decimator3().process(pcm(input), input.size * 2))
        assertTrue(out.all { it in -32768..32767 })
        val dc = IntArray(4800) { 32767 }
        val flat = samples(CaptureConvert.Decimator3().process(pcm(dc), dc.size * 2))
        assertEquals(32767.0, flat.drop(100).average(), 2.0)
    }

    private fun tripletS24Bytes(frames: Int, slot1: (Int) -> Int, slot2: (Int) -> Int, slot3: (Int) -> Int): ByteArray {
        val out = ByteArray(frames * 12)
        for (i in 0 until frames) {
            writeS32Le(out, i * 12, slot1(i))
            writeS32Le(out, i * 12 + 4, slot2(i))
            writeS32Le(out, i * 12 + 8, slot3(i))
        }
        return out
    }

    private fun writeS32Le(buf: ByteArray, at: Int, v: Int) {
        buf[at] = (v and 0xFF).toByte()
        buf[at + 1] = ((v shr 8) and 0xFF).toByte()
        buf[at + 2] = ((v shr 16) and 0xFF).toByte()
        buf[at + 3] = ((v shr 24) and 0xFF).toByte()
    }

    private fun feedInChunks(probe: CaptureConvert.S24TripletProbe, data: ByteArray, chunkBytes: Int) {
        var at = 0
        while (at < data.size) {
            val len = minOf(chunkBytes, data.size - at)
            val slice = data.copyOfRange(at, at + len)
            probe.feed(slice, len)
            at += len
        }
    }

    @Test fun probeRecognizesTripletS24AcrossMisalignedReadsInQuietAndPlayback() {
        val frames = 32000 // 2 seconds at 16 kHz
        // Quiet room + speech: slot 1 speech/floor exceeding s16, slot 2 zero, slot 3 -15.5 dB.
        val quietSpeech = tripletS24Bytes(
            frames,
            slot1 = { i ->
                val env = if (i in 8000..24000) 170000.0 else 6000.0
                (env * sin(2 * PI * 320.0 * i / 16000) + 2500.0 * sin(2 * PI * 1150.0 * i / 16000)).toInt()
            },
            slot2 = { 0 },
            slot3 = { i ->
                val env = if (i in 8000..24000) 30000.0 else 1100.0
                (env * sin(2 * PI * 320.0 * i / 16000) + 500.0 * sin(2 * PI * 1150.0 * i / 16000)).toInt()
            },
        )
        val probeQuiet = CaptureConvert.S24TripletProbe()
        // 2560 bytes is CHUNK_BYTES (not divisible by 12), matching 16000Hz x1 reads.
        feedInChunks(probeQuiet, quietSpeech, 2560)
        assertFalse(probeQuiet.allZero)
        assertTrue(probeQuiet.isTripletS24())

        // Loud speaker playback + speech: slot 2 carries active speaker loopback, slot 1 peaks at 858,000.
        val loudPlayback = tripletS24Bytes(
            frames,
            slot1 = { i ->
                (520000.0 * sin(2 * PI * 240.0 * i / 16000) +
                    338000.0 * sin(2 * PI * 910.0 * i / 16000)).toInt()
            },
            slot2 = { i ->
                (285000.0 * sin(2 * PI * 440.0 * i / 16000) +
                    90000.0 * sin(2 * PI * 1320.0 * i / 16000)).toInt()
            },
            slot3 = { i ->
                (310000.0 * sin(2 * PI * 240.0 * i / 16000) +
                    70000.0 * sin(2 * PI * 910.0 * i / 16000)).toInt()
            },
        )
        val probeLoud = CaptureConvert.S24TripletProbe()
        feedInChunks(probeLoud, loudPlayback, 2560)
        assertTrue(probeLoud.isTripletS24())
    }

    @Test fun probeRejectsGenuine48kHzStereoAndMutedStreams() {
        val frames48k = 96000 // 2 seconds of 48 kHz stereo = 384,000 bytes
        // 1. Stereo speech/music tone.
        val stereoTone = IntArray(frames48k * 2) { idx ->
            val f = idx / 2
            val hz = if (idx % 2 == 0) 440.0 else 660.0
            (9000.0 * sin(2 * PI * hz * f / 48000)).toInt()
        }
        val pTone = CaptureConvert.S24TripletProbe()
        feedInChunks(pTone, pcm(stereoTone), 2560)
        assertFalse(pTone.isTripletS24())

        // 2. Quiet low-amplitude 48 kHz stereo room hiss fitting inside [-128, 127].
        var lfsr = 0xACE1
        fun nextNoise(): Int {
            val bit = ((lfsr shr 0) xor (lfsr shr 2) xor (lfsr shr 3) xor (lfsr shr 5)) and 1
            lfsr = (lfsr shr 1) or (bit shl 15)
            return (lfsr % 121) - 60
        }
        var prevL = 0
        var prevR = 0
        val quietHiss = IntArray(frames48k * 2) { idx ->
            if (idx % 2 == 0) {
                prevL = (prevL + nextNoise()) / 2
                prevL
            } else {
                prevR = (prevR + nextNoise()) / 2
                prevR
            }
        }
        val pHiss = CaptureConvert.S24TripletProbe()
        feedInChunks(pHiss, pcm(quietHiss), 2560)
        assertFalse(pHiss.isTripletS24())

        // 3. Dead right channel (R = 0), DC-offset right channel (R = -1) and loud left with quiet right.
        for (deadRight in intArrayOf(0, -1)) {
            val halfDead = quietHiss.copyOf()
            for (i in 1 until halfDead.size step 2) halfDead[i] = deadRight
            val pDead = CaptureConvert.S24TripletProbe()
            feedInChunks(pDead, pcm(halfDead), 2560)
            assertFalse("deadRight=$deadRight should not match triplet S24", pDead.isTripletS24())
        }
        val loudLeftQuietRight = IntArray(frames48k * 2) { idx ->
            if (idx % 2 == 0) (20000.0 * sin(2 * PI * 300.0 * (idx / 2) / 48000)).toInt()
            else quietHiss[idx] / 8
        }
        val pAsym = CaptureConvert.S24TripletProbe()
        feedInChunks(pAsym, pcm(loudLeftQuietRight), 2560)
        assertFalse(pAsym.isTripletS24())

        // 4. Muted stream (all zeros): allZero is true and isTripletS24 is false.
        val muted = ByteArray(frames48k * 4)
        val pMuted = CaptureConvert.S24TripletProbe()
        feedInChunks(pMuted, muted, 2560)
        assertTrue(pMuted.allZero)
        assertFalse(pMuted.isTripletS24())
    }

    @Test fun unpackerExtractsScaledSlot1CarriesOddReadsAndSaturates() {
        val raw = tripletS24Bytes(
            frames = 600,
            slot1 = { i ->
                when (i) {
                    0 -> 0
                    1 -> 64 * 1000
                    2 -> -64 * 1000
                    3 -> 5_000_000   // saturates to +32767
                    4 -> -5_000_000  // saturates to -32768
                    else -> (256000.0 * sin(2 * PI * 500.0 * i / 16000)).toInt()
                }
            },
            slot2 = { 285000 },
            slot3 = { -380000 },
        )
        val whole = samples(CaptureConvert.S24TripletUnpacker().process(raw, raw.size))
        assertEquals(600, whole.size)
        assertEquals(0, whole[0])
        assertEquals(1000, whole[1])
        assertEquals(-1000, whole[2])
        assertEquals(32767, whole[3])
        assertEquals(-32768, whole[4])

        // Arbitrary 1..17-byte slices and 2560-byte slices must match whole-buffer unpack bit-for-bit.
        for (stepMode in listOf(0, 2560)) {
            val u = CaptureConvert.S24TripletUnpacker()
            val pieces = ArrayList<Int>()
            var at = 0
            var size = 1
            while (at < raw.size) {
                val len = if (stepMode == 0) minOf(size, raw.size - at) else minOf(stepMode, raw.size - at)
                val slice = raw.copyOfRange(at, at + len)
                pieces += samples(u.process(slice, len)).toList()
                at += len
                size = size % 17 + 1
            }
            assertEquals(whole.toList(), pieces)
        }
    }
}
