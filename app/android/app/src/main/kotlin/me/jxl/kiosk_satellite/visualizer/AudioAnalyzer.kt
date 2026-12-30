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

/** Fast float32 log10 and x^2.4 tables so 60 Hz band updates stay out of double libm. */
private object FastMath {
    private const val LOG10_2 = 0.3010299956639812f
    private const val LOG_SLOTS = 512
    private const val POW_SLOTS = 1024

    private val log10Mantissa = FloatArray(LOG_SLOTS + 1) { i ->
        log10(1.0 + i.toDouble() / LOG_SLOTS).toFloat()
    }
    private val pow24Table = FloatArray(POW_SLOTS + 1) { i ->
        (i.toDouble() / POW_SLOTS).pow(2.4).toFloat()
    }

    /** Base-10 logarithm for positive finite [x], accurate to within 3e-7. */
    fun log10Positive(x: Float): Float {
        val bits = x.toRawBits()
        val exp = ((bits ushr 23) and 0xFF) - 127
        val mantissa = bits and 0x7FFFFF
        val idx = mantissa ushr 14
        val frac = (mantissa and 0x3FFF) * (1f / 16384f)
        val a = log10Mantissa[idx]
        return exp * LOG10_2 + a + (log10Mantissa[idx + 1] - a) * frac
    }

    /** [u]^2.4 for [u] clamped to 0..1, accurate to within 4e-7. */
    fun pow24Unit(u: Float): Float {
        if (u <= 0f) return 0f
        if (u >= 1f) return 1f
        val scaled = u * POW_SLOTS
        val idx = scaled.toInt()
        val a = pow24Table[idx]
        return a + (pow24Table[idx + 1] - a) * (scaled - idx)
    }
}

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
        val n = size
        val re = this.re
        val im = this.im
        val win = this.window
        val rev = this.reversed
        for (i in 0 until n) {
            val to = rev[i]
            val w = win[i]
            re[to] = left[i] * w
            im[to] = right[i] * w
        }
        // Stage 1 (half = 1): twiddle is (1, 0), so no multiplications or table loads.
        var idx = 0
        while (idx < n) {
            val b = idx + 1
            val xr = re[b]
            val xi = im[b]
            re[b] = re[idx] - xr
            im[b] = im[idx] - xi
            re[idx] += xr
            im[idx] += xi
            idx += 2
        }
        // Stage 2 (half = 2): k = 0 uses (1, 0) and k = 1 uses (0, -1).
        if (n >= 4) {
            var s = 0
            while (s < n) {
                val b0 = s + 2
                val xr0 = re[b0]
                val xi0 = im[b0]
                re[b0] = re[s] - xr0
                im[b0] = im[s] - xi0
                re[s] += xr0
                im[s] += xi0

                val a1 = s + 1
                val b1 = s + 3
                val xr1 = im[b1]
                val xi1 = -re[b1]
                re[b1] = re[a1] - xr1
                im[b1] = im[a1] - xi1
                re[a1] += xr1
                im[a1] += xi1
                s += 4
            }
        }
        // Remaining stages: hoist twiddle factors outside the block walk (16 KB fits in L1).
        val cosTable = this.cosine
        val sinTable = this.sine
        var half = 4
        while (half < n) {
            val step = half * 2
            val stride = n / step
            for (k in 0 until half) {
                val wr = cosTable[k * stride]
                val wi = -sinTable[k * stride]
                var a = k
                while (a < n) {
                    val b = a + half
                    val rb = re[b]
                    val ib = im[b]
                    val xr = rb * wr - ib * wi
                    val xi = rb * wi + ib * wr
                    re[b] = re[a] - xr
                    im[b] = im[a] - xi
                    re[a] += xr
                    im[a] += xi
                    a += step
                }
            }
            half = step
        }
        // Left was the real part and right the imaginary one: the two
        // spectra come apart by symmetry.
        val scale = 2f / n
        outLeft[0] = 0f
        outRight[0] = 0f
        val halfN = n / 2
        for (k in 1 until halfN) {
            val m = n - k
            val rk = re[k]
            val rm = re[m]
            val ik = im[k]
            val imM = im[m]
            val lr = rk + rm
            val li = ik - imM
            val rr = ik + imM
            val ri = rm - rk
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
    private val narrow = BooleanArray(count)
    private val fromIdx = IntArray(count)
    private val toIdx = IntArray(count)
    private val midIdx = IntArray(count)
    private val midFrac = FloatArray(count)
    private val tilt = FloatArray(count)
    private val tiltLinear = FloatArray(count)

    private fun map(rate: Int) {
        if (this.rate == rate) return
        this.rate = rate
        val maxBin = AudioAnalyzer.SIZE / 2 - 1
        val hz = rate / AudioAnalyzer.SIZE.toFloat()
        val high = min(16_000f, rate * 0.46f)
        val span = high / LOW_HZ
        for (i in 0 until count) {
            val f0 = LOW_HZ * span.pow(i / count.toFloat())
            val f1 = LOW_HZ * span.pow((i + 1) / count.toFloat())
            val a = f0 / hz
            val b = f1 / hz
            val isNarrow = b - a < 1.5f
            narrow[i] = isNarrow
            if (isNarrow) {
                val middle = (a + b) * 0.5f
                val k = middle.toInt().coerceIn(0, maxBin - 1)
                midIdx[i] = k
                midFrac[i] = middle - k
            } else {
                fromIdx[i] = a.toInt().coerceIn(0, maxBin)
                toIdx[i] = min(b.toInt(), maxBin)
            }
            val t = TILT_DB * log2(sqrt(f0 * f1) / 1000f)
            tilt[i] = t
            tiltLinear[i] = 10f.pow(t / 20f)
        }
    }

    private fun level(mags: FloatArray, i: Int): Float {
        if (narrow[i]) {
            val k = midIdx[i]
            val base = mags[k]
            return base + (mags[k + 1] - base) * midFrac[i]
        }
        var top = 0f
        val end = min(toIdx[i], mags.size - 1)
        for (k in fromIdx[i]..end) {
            val m = mags[k]
            if (m > top) top = m
        }
        return top
    }

    private fun db(mags: FloatArray, i: Int): Float {
        val lv = level(mags, i)
        return if (lv < 1e-7f) -140f else 20f * FastMath.log10Positive(lv) + tilt[i]
    }

    /** The loudest band of both channels, in dB. */
    fun loudest(left: FloatArray, right: FloatArray, rate: Int): Float {
        map(rate)
        var topTilted = 0f
        val scale = this.tiltLinear
        for (i in 0 until count) {
            val l = level(left, i)
            val r = level(right, i)
            val peak = if (l >= r) l else r
            if (peak >= 1e-7f) {
                val tilted = peak * scale[i]
                if (tilted > topTilted) topTilted = tilted
            }
        }
        return if (topTilted <= 0f) -140f else 20f * FastMath.log10Positive(topTilted)
    }

    fun update(magLeft: FloatArray, magRight: FloatArray, rate: Int, boostDb: Float, dt: Float) {
        map(rate)
        val up = min(1f, dt * 38f)
        val down = min(1f, dt * 9f)
        val offset = boostDb - AutoLevel.TARGET_DB + RANGE_DB
        val invRange = 1f / RANGE_DB
        val outL = this.left
        val outR = this.right
        for (i in 0 until count) {
            val nl = FastMath.pow24Unit((db(magLeft, i) + offset) * invRange)
            val ol = outL[i]
            outL[i] = ol + (nl - ol) * if (nl > ol) up else down

            val nr = FastMath.pow24Unit((db(magRight, i) + offset) * invRange)
            val or0 = outR[i]
            outR[i] = or0 + (nr - or0) * if (nr > or0) up else down
        }
    }

    /** Lets go of the last sound. */
    fun settle(dt: Float) {
        val keep = exp(-dt * 5f)
        for (i in 0 until count) { left[i] *= keep; right[i] *= keep }
    }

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
