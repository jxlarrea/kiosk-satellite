package me.jxl.kiosk_satellite.visualizer

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.log10
import kotlin.math.log2
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/** The spectrum of a stereo window, both channels from one complex transform. */
internal class StereoFft(private val size: Int) {
    private val cosine = FloatArray(size / 2) { cos(2 * PI * it / size).toFloat() }
    private val sine = FloatArray(size / 2) { sin(2 * PI * it / size).toFloat() }
    private val window = FloatArray(size) { (0.5 - 0.5 * cos(2 * PI * it / size)).toFloat() }
    private val reversed = IntArray(size) { Integer.reverse(it) ushr (Integer.numberOfLeadingZeros(size) + 1) }
    private val re = FloatArray(size)
    private val im = FloatArray(size)

    /** Magnitudes of [left] and [right], 1 for a full scale tone. */
    fun magnitudes(left: FloatArray, right: FloatArray, outLeft: FloatArray, outRight: FloatArray) {
        for (i in 0 until size) {
            val to = reversed[i]
            re[to] = left[i] * window[i]
            im[to] = right[i] * window[i]
        }
        var half = 1
        while (half < size) {
            val stride = size / (half * 2)
            var start = 0
            while (start < size) {
                for (k in 0 until half) {
                    val wr = cosine[k * stride]
                    val wi = -sine[k * stride]
                    val a = start + k
                    val b = a + half
                    val xr = re[b] * wr - im[b] * wi
                    val xi = re[b] * wi + im[b] * wr
                    re[b] = re[a] - xr
                    im[b] = im[a] - xi
                    re[a] += xr
                    im[a] += xi
                }
                start += half * 2
            }
            half *= 2
        }
        // Left was the real part and right the imaginary one: the two
        // spectra come apart by symmetry.
        val scale = 2f / size
        outLeft[0] = 0f
        outRight[0] = 0f
        for (k in 1 until size / 2) {
            val m = size - k
            val lr = re[k] + re[m]
            val li = im[k] - im[m]
            val rr = im[k] + im[m]
            val ri = re[m] - re[k]
            outLeft[k] = sqrt(lr * lr + li * li) * scale
            outRight[k] = sqrt(rr * rr + ri * ri) * scale
        }
    }
}

/**
 * How far the music is lifted or lowered so its loud parts reach the top of
 * the range (automatic leveling). It follows louder music at once and quieter
 * music slowly, so a soft passage stays soft for a while. The microphone gets
 * a much larger ceiling than playback: a speaker across the room arrives
 * 40 dB down.
 */
internal class AutoLevel {
    private var peakDb = START_PLAYBACK
    private var ceiling = MAX_PLAYBACK

    fun reset(microphone: Boolean) {
        peakDb = if (microphone) START_MICROPHONE else START_PLAYBACK
        ceiling = if (microphone) MAX_MICROPHONE else MAX_PLAYBACK
    }

    /** The loudest band of this moment, in dB with the tilt. */
    fun heard(db: Float, dt: Float) {
        if (db < SILENCE_DB) return
        peakDb = if (db > peakDb) peakDb + (db - peakDb) * min(1f, dt * 6f) else max(db, peakDb - dt * FALL_DB_PER_SECOND)
    }

    val boostDb: Float get() = (TARGET_DB - peakDb).coerceIn(-12f, ceiling)

    companion object {
        /** Where the loudest band sits when it fills the range. */
        const val TARGET_DB = -5f
        const val MAX_PLAYBACK = 24f
        const val MAX_MICROPHONE = 46f
        const val START_PLAYBACK = -20f
        const val START_MICROPHONE = -45f
        const val FALL_DB_PER_SECOND = 2.5f
        /** Below this there is nothing to level. */
        const val SILENCE_DB = -90f
    }
}

/** What one listener sees of the spectrum: its own number of bands, smoothed and leveled. */
internal class Bands(val count: Int) {
    val left = FloatArray(count)
    val right = FloatArray(count)
    private var rate = 0
    private val from = FloatArray(count)
    private val to = FloatArray(count)
    private val tilt = FloatArray(count)

    private fun map(rate: Int) {
        if (this.rate == rate) return
        this.rate = rate
        val hz = rate / AudioAnalyzer.SIZE.toFloat()
        val high = min(16_000f, rate * 0.46f)
        val span = high / LOW_HZ
        for (i in 0 until count) {
            val f0 = LOW_HZ * span.pow(i / count.toFloat())
            val f1 = LOW_HZ * span.pow((i + 1) / count.toFloat())
            from[i] = f0 / hz
            to[i] = f1 / hz
            tilt[i] = TILT_DB * log2(sqrt(f0 * f1) / 1000f)
        }
    }

    private fun db(mags: FloatArray, i: Int): Float {
        val a = from[i]
        val b = to[i]
        val level = if (b - a < 1.5f) {
            val middle = (a + b) / 2
            val k = middle.toInt().coerceIn(0, mags.size - 2)
            mags[k] + (mags[k + 1] - mags[k]) * (middle - k)
        } else {
            var top = 0f
            for (k in a.toInt()..min(b.toInt(), mags.size - 1)) top = max(top, mags[k])
            top
        }
        return if (level < 1e-7f) -140f else 20f * log10(level) + tilt[i]
    }

    /** The loudest band of both channels, in dB. */
    fun loudest(left: FloatArray, right: FloatArray, rate: Int): Float {
        map(rate)
        var top = -140f
        for (i in 0 until count) top = max(top, max(db(left, i), db(right, i)))
        return top
    }

    fun update(magLeft: FloatArray, magRight: FloatArray, rate: Int, boostDb: Float, dt: Float) {
        map(rate)
        for (i in 0 until count) {
            left[i] = follow(left[i], value(db(magLeft, i) + boostDb), dt)
            right[i] = follow(right[i], value(db(magRight, i) + boostDb), dt)
        }
    }

    /** Lets go of the last sound. */
    fun settle(dt: Float) {
        val keep = exp(-dt * 5f)
        for (i in 0 until count) { left[i] *= keep; right[i] *= keep }
    }

    private fun value(db: Float): Float = ((db - AutoLevel.TARGET_DB + RANGE_DB) / RANGE_DB).coerceIn(0f, 1f).pow(2.4f)

    private fun follow(old: Float, new: Float, dt: Float): Float =
        old + (new - old) * min(1f, dt * if (new > old) 38f else 9f)

    companion object {
        const val LOW_HZ = 40f
        /** Music loses about this much per octave, so the bands even it out. */
        const val TILT_DB = 3.6f
        const val RANGE_DB = 48f
    }
}

/** Hits, beats and tempo from the low end. */
internal class BeatFinder {
    /** 1 on a hit, falling to 0. */
    var onset = 0f; private set
    /** This frame starts a beat. */
    var beat = false; private set
    var downbeat = false; private set
    var bpm = 0f; private set
    var count = 0; private set

    private var floor = 0f
    private var strongest = 0f
    private var clock = 0.0
    private var last = -9.0
    private val gaps = FloatArray(12)
    private var gapCount = 0
    private val sorted = FloatArray(12)
    /** How strong the beats at each place in a bar of four have been. */
    private val places = FloatArray(4)

    fun reset() {
        onset = 0f; beat = false; downbeat = false; bpm = 0f
        floor = 0f; strongest = 0f; last = -9.0; gapCount = 0
        places.fill(0f)
    }

    val phase: Float
        get() = if (bpm <= 0f || last < 0) 0f else (((clock - last) * bpm / 60.0) % 1.0).toFloat()

    fun settle(dt: Float) {
        clock += dt
        beat = false
        downbeat = false
        onset *= exp(-dt * 5.5f)
    }

    /** [low] is the level of the low end, leveled like the spectrum. */
    fun update(low: Float, dt: Float) {
        settle(dt)
        val rise = max(0f, low - floor)
        floor += (low - floor) * min(1f, dt * 14f)
        if (rise > strongest * 0.55f && rise > MIN_RISE && clock - last > MIN_GAP) {
            val gap = (clock - last).toFloat()
            last = clock
            onset = 1f
            beat = true
            count++
            if (gap < MAX_GAP) tempo(gap) else gapCount = 0
            val place = count and 3
            places[place] = places[place] * 0.8f + rise * 0.2f
            downbeat = (0..3).all { places[it] <= places[place] }
        }
        // The strongest hit of the last few seconds sets the bar.
        strongest = max(rise, strongest * exp(-dt * 0.35f))
    }

    private fun tempo(gap: Float) {
        gaps[gapCount % gaps.size] = gap
        gapCount++
        val n = min(gapCount, gaps.size)
        if (n < 4) return
        System.arraycopy(gaps, 0, sorted, 0, n)
        java.util.Arrays.sort(sorted, 0, n)
        var value = 60f / sorted[n / 2]
        while (value < 70f) value *= 2
        while (value > 180f) value /= 2
        bpm = value
    }

    private companion object {
        const val MIN_GAP = 0.29
        const val MAX_GAP = 1.6f
        const val MIN_RISE = 0.02f
    }
}

/** Measures one window of sound for every listener. */
internal class AudioAnalyzer {
    val left = FloatArray(SIZE)
    val right = FloatArray(SIZE)
    val fftLeft = FloatArray(SIZE / 2)
    val fftRight = FloatArray(SIZE / 2)
    val level = AutoLevel()
    val beats = BeatFinder()
    var rmsLeft = 0f; private set
    var rmsRight = 0f; private set
    var peakLeft = 0f; private set
    var peakRight = 0f; private set
    var loudness = 0f; private set
    /** What the microphone's levels are multiplied by, 1 for playback. */
    var gain = 1f; private set
    var boostDb = 0f; private set
    private val fft = StereoFft(SIZE)
    private val probe = Bands(48)

    fun reset(microphone: Boolean) {
        level.reset(microphone)
        beats.reset()
    }

    /** [left] and [right] hold the newest [SIZE] samples at [rate]. */
    fun measure(rate: Int, microphone: Boolean, dt: Float) {
        fft.magnitudes(left, right, fftLeft, fftRight)
        level.heard(probe.loudest(fftLeft, fftRight, rate), dt)
        boostDb = level.boostDb
        val lift = 10f.pow(boostDb / 20f)
        gain = if (microphone) max(1f, lift) else 1f
        var sl = 0f; var sr = 0f; var pl = 0f; var pr = 0f
        for (i in SIZE - WAVE until SIZE) {
            val l = left[i]; val r = right[i]
            sl += l * l; sr += r * r
            pl = max(pl, abs(l)); pr = max(pr, abs(r))
        }
        rmsLeft = min(1f, sqrt(sl / WAVE) * gain)
        rmsRight = min(1f, sqrt(sr / WAVE) * gain)
        peakLeft = min(1f, pl * gain)
        peakRight = min(1f, pr * gain)
        val rms = sqrt((sl + sr) / (2 * WAVE)) * lift
        val now = if (rms < 1e-6f) 0f else ((20f * log10(rms) + 48f) / 48f).coerceIn(0f, 1f)
        loudness += (now - loudness) * min(1f, dt * 12f)
        val hz = rate / SIZE.toFloat()
        var low = 0f
        var n = 0
        var k = (BEAT_LOW / hz).toInt() + 1
        while (k * hz < BEAT_HIGH) { low += fftLeft[k] + fftRight[k]; n++; k++ }
        beats.update(if (n == 0) 0f else low / n * lift, dt)
    }

    /** No sound: everything falls to rest. */
    fun settle(dt: Float) {
        val keep = exp(-dt * 5f)
        rmsLeft *= keep; rmsRight *= keep; peakLeft *= keep; peakRight *= keep; loudness *= keep
        for (i in fftLeft.indices) { fftLeft[i] *= keep; fftRight[i] *= keep }
        left.fill(0f)
        right.fill(0f)
        beats.settle(dt)
    }

    val resting: Boolean get() = loudness < 0.002f && beats.onset < 0.002f && peakLeft < 0.002f && peakRight < 0.002f

    companion object {
        /** Samples in one look, 43 ms at 48 kHz. */
        const val SIZE = 2048
        /** The newest samples the levels and the waveform cover. */
        const val WAVE = 1024
        private const val BEAT_LOW = 40f
        private const val BEAT_HIGH = 140f
    }
}
