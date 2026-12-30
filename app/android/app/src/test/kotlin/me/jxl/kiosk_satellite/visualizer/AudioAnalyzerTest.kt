package me.jxl.kiosk_satellite.visualizer

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AudioAnalyzerTest {
    private val rate = 48_000

    private fun tone(hz: Double, level: Double, phase: Int = 0) =
        FloatArray(AudioAnalyzer.SIZE) { (level * sin(2 * PI * hz * (it + phase) / rate)).toFloat() }

    private fun peak(values: FloatArray) = values.indices.maxByOrNull { values[it] }!!

    @Test fun `a tone reads its own level in its own channel`() {
        val fft = StereoFft(AudioAnalyzer.SIZE)
        val left = FloatArray(AudioAnalyzer.SIZE / 2)
        val right = FloatArray(AudioAnalyzer.SIZE / 2)
        val hz = rate / AudioAnalyzer.SIZE.toDouble()
        fft.magnitudes(tone(hz * 40, 0.5), tone(hz * 200, 0.25), left, right)
        assertEquals(40, peak(left))
        assertEquals(200, peak(right))
        assertEquals(0.5f, left[40], 0.01f)
        assertEquals(0.25f, right[200], 0.01f)
        assertTrue(left[200] < 0.001f)
        assertTrue(right[40] < 0.001f)
    }

    private fun levels(level: Double, microphone: Boolean, seconds: Int = 8): Bands {
        val a = AudioAnalyzer()
        val bands = Bands(64)
        a.reset(microphone)
        val dt = 1 / 60f
        for (i in 0 until seconds * 60) {
            tone(220.0, level, i * 800).copyInto(a.left)
            tone(220.0, level, i * 800).copyInto(a.right)
            a.measure(rate, microphone, dt)
            bands.update(a.fftLeft, a.fftRight, rate, a.boostDb, dt)
        }
        return bands
    }

    @Test fun `quiet and loud playback fill the same range`() {
        val loud = levels(0.8, false).left.maxOrNull()!!
        val quiet = levels(0.12, false).left.maxOrNull()!!
        assertTrue("loud $loud", loud > 0.8f)
        assertEquals(loud, quiet, 0.1f)
    }

    @Test fun `a faint pickup is boosted and silence is not`() {
        assertTrue(levels(0.004, true).left.maxOrNull()!! > 0.7f)
        assertTrue(levels(0.0, true).left.maxOrNull()!! < 0.01f)
        // The noise of an idle room stays low.
        assertTrue(levels(0.00002, true).left.maxOrNull()!! < 0.35f)
    }

    @Test fun `a tone lands in the band of its pitch`() {
        val bands = Bands(64)
        val fft = StereoFft(AudioAnalyzer.SIZE)
        val left = FloatArray(AudioAnalyzer.SIZE / 2)
        val right = FloatArray(AudioAnalyzer.SIZE / 2)
        var before = -1
        for (hz in listOf(60.0, 250.0, 1000.0, 4000.0, 12000.0)) {
            fft.magnitudes(tone(hz, 0.5), tone(hz, 0.5), left, right)
            bands.settle(10f)
            bands.update(left, right, rate, 0f, 1f)
            val at = peak(bands.left)
            assertTrue("$hz at $at after $before", at > before)
            before = at
        }
    }

    @Test fun `every rate and band count maps inside the spectrum`() {
        val mags = FloatArray(AudioAnalyzer.SIZE / 2) { 0.01f }
        for (rate in listOf(16_000, 32_000, 44_100, 48_000)) for (count in listOf(16, 64, 256)) {
            val bands = Bands(count)
            bands.update(mags, mags, rate, 0f, 0.016f)
            assertTrue(bands.left.all { it in 0f..1f })
        }
    }

    /** A kick on every beat over a bass line, as the low end level. */
    private fun tempo(bpm: Int): BeatFinder {
        val finder = BeatFinder()
        val dt = 1 / 60f
        var beats = 0
        for (i in 0 until 60 * 20) {
            val t = i * dt
            val into = t % (60f / bpm)
            val low = 0.08f + 0.03f * sin(t * 9f) + 0.35f * exp(-into * 14f)
            finder.update(low, dt)
            if (finder.beat) beats++
        }
        assertEquals(20f * bpm / 60, beats.toFloat(), 3f)
        return finder
    }

    @Test fun `the tempo of a kick is found`() {
        for (bpm in listOf(84, 104, 124, 150)) assertEquals(bpm.toFloat(), tempo(bpm).bpm, bpm * 0.05f)
    }

    @Test fun `no kick is no beat`() {
        val finder = BeatFinder()
        repeat(600) { finder.update(0.1f, 1 / 60f); if (it > 30) assertTrue(!finder.beat) }
        assertEquals(0f, finder.bpm, 0f)
    }

    @Test fun `silence comes to rest`() {
        val a = AudioAnalyzer()
        a.reset(false)
        repeat(60) {
            tone(100.0, 0.5, it * 800).copyInto(a.left)
            a.measure(rate, false, 1 / 60f)
        }
        assertTrue(!a.resting)
        repeat(180) { a.settle(1 / 60f) }
        assertTrue(a.resting)
        assertTrue(abs(a.loudness) < 0.01f)
    }
}
