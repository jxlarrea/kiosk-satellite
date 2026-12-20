package me.jxl.kiosk_satellite.plugins

import me.jxl.kiosk.plugins.MicrophoneFrame
import org.junit.Assert.*
import org.junit.Test

class PluginMicrophoneTest {
    @Test fun microphoneOptionsDefaultAndStayInRange() {
        assertEquals(PluginMicrophoneRequest(passive = false, timeoutMs = 0), PluginMicrophoneRequest.parse(emptyMap()))
        assertEquals(
            PluginMicrophoneRequest(passive = true, timeoutMs = 30_000),
            PluginMicrophoneRequest.parse(mapOf("passive" to true, "timeoutSeconds" to 30)),
        )
        assertEquals(3600_000L, PluginMicrophoneRequest.parse(mapOf("timeoutSeconds" to 3600.0)).timeoutMs)
        for (bad in listOf(
            mapOf("passive" to "yes"),
            mapOf("passive" to 1),
            mapOf("timeoutSeconds" to -1),
            mapOf("timeoutSeconds" to 3601),
            mapOf("timeoutSeconds" to 1.5),
            mapOf("timeoutSeconds" to "30"),
            mapOf("sampleRate" to 48000),
        )) rejects { PluginMicrophoneRequest.parse(bad) }
    }

    @Test fun frameUnpacksLittleEndianSignedSamples() {
        val pcm = byteArrayOf(
            0x00, 0x00, // 0
            0x01, 0x00, // 1
            0xff.toByte(), 0x7f, // 32767
            0x00, 0x80.toByte(), // -32768
            0xff.toByte(), 0xff.toByte(), // -1
        )
        val frame = MicrophoneFrame(16000, 1, 123_456_789L, pcm)
        assertEquals(16000, frame.sampleRate())
        assertEquals(1, frame.channels())
        assertEquals(5, frame.sampleCount())
        assertEquals(123_456_789L, frame.timestampNanos())
        assertSame(pcm, frame.data())
        assertArrayEquals(shortArrayOf(0, 1, 32767, -32768, -1), frame.samples())
    }

    @Test fun frameSinkForwardsNonEmptyChunksOnly() {
        val seen = mutableListOf<Pair<ByteArray, Long>>()
        try {
            PluginMicrophoneFrames.sink = { bytes, ts -> seen.add(bytes to ts) }
            PluginMicrophoneFrames.offer(ByteArray(0), 100L)
            assertTrue(seen.isEmpty())
            PluginMicrophoneFrames.offer(byteArrayOf(2, 4), 500L)
            assertEquals(1, seen.size)
            assertArrayEquals(byteArrayOf(2, 4), seen.single().first)
            assertEquals(500L, seen.single().second)
        } finally {
            PluginMicrophoneFrames.sink = null
        }
    }

    private fun rejects(action: () -> Unit) {
        try {
            action()
            fail("Expected rejection")
        } catch (_: IllegalArgumentException) {
        }
    }
}
