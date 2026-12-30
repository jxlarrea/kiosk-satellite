package me.jxl.kiosk_satellite.visualizer

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.PI
import kotlin.math.sin
import me.jxl.kiosk.plugins.AudioFrame
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30], application = android.app.Application::class)
class PlaybackAudioTest {
    private val closing = mutableListOf<() -> Unit>()

    @After fun tearDown() {
        PlaybackAudio.microphone = false
        closing.forEach { it() }
    }

    private fun pcm(frames: Int, bytes: Int = 2, sample: (Int) -> Pair<Double, Double>): ByteBuffer {
        val out = ByteBuffer.allocateDirect(frames * 2 * bytes).order(ByteOrder.LITTLE_ENDIAN)
        for (i in 0 until frames) {
            val (l, r) = sample(i)
            if (bytes == 4) { out.putInt((l * Int.MAX_VALUE).toInt()); out.putInt((r * Int.MAX_VALUE).toInt()) }
            else { out.putShort((l * 32767).toInt().toShort()); out.putShort((r * 32767).toInt().toShort()) }
        }
        out.flip()
        return out
    }

    @Test fun `the ring gives back what was written at a frame`() {
        val ring = SoundRing(48_000)
        ring.put(pcm(4800) { it / 4800.0 to -it / 4800.0 }, 1000, 4800, 2, 2)
        val left = FloatArray(4)
        val right = FloatArray(4)
        ring.copy(3400, left, right)
        assertArrayEquals(floatArrayOf(2396f, 2397f, 2398f, 2399f).map { it / 4800 }.toFloatArray(), left, 0.001f)
        assertArrayEquals(left.map { -it }.toFloatArray(), right, 0.001f)
        // Before the first frame it knows and long after the last there is silence.
        ring.copy(900, left, right)
        assertArrayEquals(FloatArray(4), left, 0f)
        ring.copy(50_000, left, right)
        assertArrayEquals(FloatArray(4), left, 0f)
    }

    @Test fun `a jump starts over`() {
        val ring = SoundRing(48_000)
        ring.put(pcm(480) { 0.5 to 0.5 }, 0, 480, 2, 2)
        ring.put(pcm(480) { 0.25 to 0.25 }, 96_000, 480, 2, 2)
        val left = FloatArray(500)
        val right = FloatArray(500)
        ring.copy(96_480, left, right)
        assertEquals(0f, left[0], 0f)
        assertEquals(0.25f, left[499], 0.001f)
    }

    @Test fun `high resolution sound is brought down`() {
        val ring = SoundRing(96_000)
        assertEquals(48_000, ring.rate)
        ring.put(pcm(960, 4) { 0.5 to -0.5 }, 0, 960, 2, 4)
        assertEquals(480L, ring.written)
        val left = FloatArray(8)
        val right = FloatArray(8)
        ring.copy(ring.frame(960), left, right)
        assertEquals(0.5f, left[7], 0.001f)
        assertEquals(-0.5f, right[7], 0.001f)
        assertEquals(44_100, SoundRing(44_100).rate)
        assertEquals(48_000, SoundRing(192_000).rate)
    }

    private fun listen(microphone: Boolean = false, sound: Boolean = false, fps: Int = 60, take: (AudioFrame) -> Unit) {
        val listener = PlaybackAudio.Listener(32, fps, waveform = true, fft = false, microphone = microphone,
            microphoneSound = sound, post = { it.run(); true }, onFrame = take)
        PlaybackAudio.add(listener)
        closing.add { PlaybackAudio.remove(listener) }
    }

    private fun waitFor(what: String, test: () -> Boolean) {
        val until = System.nanoTime() + 5_000_000_000L
        while (!test()) { assertTrue(what, System.nanoTime() < until); Thread.sleep(5) }
    }

    @Test fun `a listener gets the sound that is heard`() {
        val heard = AtomicLong(0)
        val tap = PlaybackAudio.open(48_000, 2, 2) { heard.get() }
        closing.add { tap.close() }
        val loud = CopyOnWriteArrayList<Float>()
        listen { if (it.source() == AudioFrame.PLAYBACK) loud.add(it.peakLeft()) }
        // Two seconds are written at once: the first is silent.
        val sound = pcm(96_000) { i -> (if (i < 48_000) 0.0 else 0.5 * sin(2 * PI * 440 * i / 48_000)).let { it to it } }
        tap.wrote(sound, sound.remaining(), 0)
        heard.set(24_000)
        waitFor("frames") { loud.size > 5 }
        assertTrue(loud.last() < 0.01f)
        heard.set(72_000)
        waitFor("the tone") { loud.last() > 0.45f }
    }

    @Test fun `the frame rate is capped`() {
        val tap = PlaybackAudio.open(48_000, 2, 2) { 24_000 }
        closing.add { tap.close() }
        val fast = AtomicLong()
        val slow = AtomicLong()
        listen(fps = 60) { fast.incrementAndGet() }
        listen(fps = 10) { slow.incrementAndGet() }
        val sound = pcm(48_000) { i -> (0.5 * sin(2 * PI * 440 * i / 48_000)).let { it to it } }
        tap.wrote(sound, sound.remaining(), 0)
        waitFor("frames") { fast.get() >= 40 }
        assertTrue("${slow.get()} of ${fast.get()}", slow.get() in 3..fast.get() / 2)
    }

    @Test fun `the microphone stands in only when it may`() {
        val chunk = pcm(640) { i -> (0.01 * sin(2 * PI * 440 * i / 16_000)).let { it to it } }
        val mono = ByteArray(1280).also { for (i in 0 until 640) { it[i * 2] = chunk.get(i * 4); it[i * 2 + 1] = chunk.get(i * 4 + 1) } }
        val levels = CopyOnWriteArrayList<AudioFrame.Values>()
        val playbackOnly = AtomicLong()
        listen(microphone = true) { f ->
            levels.add(AudioFrame.Values().apply { source = f.source(); peakLeft = f.peakLeft(); gain = f.gain(); waveformLeft = f.waveformLeft().clone() })
        }
        listen { playbackOnly.incrementAndGet() }
        repeat(5) { PlaybackAudio.offerMicrophone(mono); Thread.sleep(20) }
        assertTrue(levels.isEmpty())
        PlaybackAudio.microphone = true
        val until = System.nanoTime() + 3_000_000_000L
        while (System.nanoTime() < until && levels.none { it.peakLeft > 0.1f }) { PlaybackAudio.offerMicrophone(mono); Thread.sleep(40) }
        val heard = levels.first { it.peakLeft > 0.1f }
        assertEquals(AudioFrame.MICROPHONE, heard.source)
        assertTrue(heard.gain > 5f)
        // Its waveform would be a recording of the room.
        assertTrue(heard.waveformLeft.all { it == 0f })
        assertEquals(0L, playbackOnly.get())
    }
}
