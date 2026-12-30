package me.jxl.kiosk_satellite

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class IntercomAudioDecodeTest {

    @Test
    fun maxDecodedPcmBytesScalesWithHeapAndStaysEven() {
        val show5 = maxDecodedPcmBytes(80L * 1024 * 1024)
        assertTrue(show5 in (12 * 1024 * 1024)..(14 * 1024 * 1024))
        assertEquals(0, show5 and 1)

        val tiny = maxDecodedPcmBytes(8L * 1024 * 1024)
        assertEquals(4 * 1024 * 1024, tiny)

        val huge = maxDecodedPcmBytes(512L * 1024 * 1024)
        assertEquals(32 * 1024 * 1024, huge)
    }

    @Test
    fun streamingStereoFloatDownmixAndResampleMatchesSinglePassAndSpansPages() {
        // 40,000 stereo float frames at 48 kHz -> ~20,000 mono PCM16 frames at 24 kHz (~40 KB)
        // and at 48 kHz -> 80,000 bytes (spans multiple 64 KB pages).
        val frames = 40_000
        val left = FloatArray(frames) { i -> (0.6 * sin(2.0 * PI * 440.0 * i / 48000.0)).toFloat() }
        val right = FloatArray(frames) { i -> (0.2 * sin(2.0 * PI * 880.0 * i / 48000.0)).toFloat() }

        // Reference single-pass downmix + resample to 24 kHz.
        val mono = FloatArray(frames) { i -> (left[i] + right[i]) * 0.5f }
        val refResampler = ReferenceResampler(48000, 24000)
        val refFloats = try {
            refResampler.process(mono)
        } finally {
            refResampler.close()
        }
        val expected24k = ByteBuffer.allocate(refFloats.size * 2).order(ByteOrder.LITTLE_ENDIAN).apply {
            for (v in refFloats) putShort((v * 32767f).toInt().coerceIn(-32768, 32767).toShort())
        }.array()

        // Feed in irregular chunks with a non-zero ByteBuffer offset.
        val converter24k = StreamingPcmConverter(wantedRate = 24000, maxPcmBytes = 4 * 1024 * 1024)
        val got24k = converter24k.use { conv ->
            conv.configure(rate = 48000, channels = 2, isFloat = true)
            var cursor = 0
            val chunkSizes = intArrayOf(257, 1024, 1152, 513, 2048)
            var step = 0
            while (cursor < frames) {
                val take = minOf(chunkSizes[step++ % chunkSizes.size], frames - cursor)
                val padOffset = 12
                val byteLen = take * 2 * 4
                val buf = ByteBuffer.allocate(padOffset + byteLen + 8).order(ByteOrder.LITTLE_ENDIAN)
                buf.position(padOffset)
                for (i in 0 until take) {
                    buf.putFloat(left[cursor + i])
                    buf.putFloat(right[cursor + i])
                }
                assertTrue(conv.push(buf, padOffset, byteLen))
                cursor += take
            }
            conv.finish()
        }
        assertNotNull(got24k)
        assertEquals(24000, got24k.second)
        assertContentEquals(expected24k, got24k.first)

        // Multi-page pass-through at 48 kHz (> 64 KB output across 2 pages).
        val converter48k = StreamingPcmConverter(wantedRate = 0, maxPcmBytes = 4 * 1024 * 1024)
        val got48k = converter48k.use { conv ->
            // Simulate HE-AAC container header reporting 24 kHz mono before
            // INFO_OUTPUT_FORMAT_CHANGED switches to 48 kHz stereo PCM16 prior to sample 0.
            conv.configure(rate = 24000, channels = 1, isFloat = false)
            conv.configure(rate = 48000, channels = 2, isFloat = false)
            var cursor = 0
            while (cursor < frames) {
                val take = minOf(1024, frames - cursor)
                val byteLen = take * 2 * 2
                val buf = ByteBuffer.allocate(byteLen).order(ByteOrder.LITTLE_ENDIAN)
                for (i in 0 until take) {
                    val l = (left[cursor + i] * 32767f).toInt().coerceIn(-32768, 32767).toShort()
                    val r = (right[cursor + i] * 32767f).toInt().coerceIn(-32768, 32767).toShort()
                    buf.putShort(l)
                    buf.putShort(r)
                }
                assertTrue(conv.push(buf, 0, byteLen))
                cursor += take
            }
            conv.finish()
        }
        assertNotNull(got48k)
        assertEquals(48000, got48k.second)
        assertEquals(frames * 2, got48k.first.size)
    }

    @Test
    fun refusesRunawayStreamExceedingMaxPcmBytes() {
        val cap = 4096
        StreamingPcmConverter(wantedRate = 16000, maxPcmBytes = cap).use { conv ->
            conv.configure(rate = 16000, channels = 1, isFloat = false)
            val chunk = ByteBuffer.allocate(2048).order(ByteOrder.LITTLE_ENDIAN)
            assertTrue(conv.push(chunk, 0, 2048))
            assertTrue(conv.push(chunk, 0, 2048))
            // Next chunk pushes totalBytes past 4096.
            assertFalse(conv.push(chunk, 0, 2048))
        }

        StreamingPcmConverter(wantedRate = 16000, maxPcmBytes = cap).use { empty ->
            empty.configure(rate = 16000, channels = 1, isFloat = false)
            assertNull(empty.finish())
        }
    }
}
