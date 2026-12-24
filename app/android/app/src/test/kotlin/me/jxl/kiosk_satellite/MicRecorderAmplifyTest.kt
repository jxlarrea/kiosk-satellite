package me.jxl.kiosk_satellite

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder

class MicRecorderAmplifyTest {
    private fun runAmplify(samples: ShortArray, gain: Double): ShortArray {
        val bytes = ByteArray(samples.size * 2)
        ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().put(samples)
        MicRecorder.amplifyPcm16(bytes, bytes.size, gain)
        val out = ShortArray(samples.size)
        ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(out)
        return out
    }

    @Test
    fun linearBelowMinusSixDbfsAndSmoothAboveKnee() {
        val input = shortArrayOf(0, 100, -100, 4000, -4000, 4096, 6000, 10000, 20000, -20000, 32767, -32768)
        val out = runAmplify(input, 4.0) // +12 dB

        // Linear region (|sample * 4.0| <= 16384)
        assertEquals(0, out[0].toInt())
        assertEquals(400, out[1].toInt())
        assertEquals(-400, out[2].toInt())
        assertEquals(16000, out[3].toInt())
        assertEquals(-16000, out[4].toInt())
        assertEquals(16384, out[5].toInt())

        // Soft-limited region stays monotonic, symmetric and below -0.5 dBFS (30935)
        assertTrue(out[6] > out[5])
        assertTrue(out[7] > out[6])
        assertTrue(out[8] > out[7])
        assertTrue(out[10] >= out[8])
        assertTrue("expected soft ceiling below -0.5 dBFS, got ${out[10]}", out[10] < 30935)
        assertEquals(-out[8].toInt(), out[9].toInt())
        assertTrue(out[11] > -30935)
    }

    @Test
    fun attenuationStaysLinearAcrossFullScale() {
        val input = shortArrayOf(20000, -20000, 32000, -32000)
        val out = runAmplify(input, 0.9)
        assertEquals(18000, out[0].toInt())
        assertEquals(-18000, out[1].toInt())
        assertEquals(28800, out[2].toInt())
        assertEquals(-28800, out[3].toInt())
    }
}
