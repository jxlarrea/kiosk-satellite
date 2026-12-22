package me.jxl.kiosk_satellite

import android.content.Context
import android.content.res.AssetManager
import android.os.Process
import android.os.SystemClock
import android.util.Log
import androidx.camera.core.ImageProxy
import java.nio.ByteBuffer
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Streaming directional air-swipe detector backed by Online TSM-MobileNetV2
 * (UINT8 static-QDQ ONNX on XNNPACK, 224x224, 10 causal temporal-shift
 * buffers) fused with upright 16x12 luma kinetic energy and centroid
 * trajectory checks.
 *
 * TSM distinguishes intentional hand/finger swipe gestures from background or
 * body motion, while stroke kinetic energy and 4-frame centroid displacement
 * reject slower cocking wind-ups, return strokes and elbow-arc axis cross-talk.
 */
class AirSwipeTracker(private val context: Context) {
    companion object {
        private const val TAG = "AirSwipeTracker"
        private const val MODEL_ASSET = "air_swipe_tsm_int8.onnx"
        private const val INPUT_SIZE = 224
        private const val NUM_CLASSES = 27
        private const val OUT_FLOATS = NUM_CLASSES + 7
        private const val CONFIRM_STREAK = 2
        private const val HIST_LEN = 5
        private const val WINDOW_LEN = 4

        private const val MIN_GLOBAL_COOLDOWN_NS = 480_000_000L
        private const val MIN_SAME_DIR_GAP_NS = 720_000_000L
        private const val RETURN_DEBT_NS = 2_600_000_000L
        private const val MIN_REVERSAL_GAP_NS = 750_000_000L
        private const val TRACE_EVERY = 60

        private const val DIR_NONE = 0
        private const val DIR_LEFT = 1
        private const val DIR_RIGHT = 2
        private const val DIR_UP = 3
        private const val DIR_DOWN = 4

        // 20BN-Jester directional class indices (full-hand swipe + two-finger slide).
        private const val CLS_SLIDE_DOWN = 10
        private const val CLS_SLIDE_LEFT = 11
        private const val CLS_SLIDE_RIGHT = 12
        private const val CLS_SLIDE_UP = 13
        private const val CLS_SWIPE_DOWN = 15
        private const val CLS_SWIPE_LEFT = 16
        private const val CLS_SWIPE_RIGHT = 17
        private const val CLS_SWIPE_UP = 18
        private const val CLS_OTHER = 0
        private const val CLS_NO_GESTURE = 2

        private var libLoaded = false
        private var libFailed = false

        @Synchronized
        private fun ensureLibrary(): Boolean {
            if (libLoaded) return true
            if (libFailed) return false
            return try {
                System.loadLibrary("kiosk_air_swipe")
                libLoaded = true
                true
            } catch (t: Throwable) {
                libFailed = true
                Log.e(TAG, "libkiosk_air_swipe unavailable: $t")
                false
            }
        }

        @JvmStatic
        private external fun nativeCreate(
            assetManager: AssetManager,
            modelName: String,
            numThreads: Int,
            inputSize: Int,
        ): Long

        @JvmStatic
        private external fun nativeReset(handle: Long)

        @JvmStatic
        private external fun nativeCachePrewake(
            handle: Long,
            yBuf: ByteBuffer,
            uBuf: ByteBuffer,
            vBuf: ByteBuffer,
            imgW: Int,
            imgH: Int,
            yRowStride: Int,
            yPixStride: Int,
            uRowStride: Int,
            uPixStride: Int,
            vRowStride: Int,
            vPixStride: Int,
            rotation: Int,
            mirrorX: Boolean,
            cropU: Float,
            cropV: Float,
            cropSide: Float,
        )

        @JvmStatic
        private external fun nativePrimePrewake(handle: Long)

        @JvmStatic
        private external fun nativeStep(
            handle: Long,
            yBuf: ByteBuffer,
            uBuf: ByteBuffer,
            vBuf: ByteBuffer,
            imgW: Int,
            imgH: Int,
            yRowStride: Int,
            yPixStride: Int,
            uRowStride: Int,
            uPixStride: Int,
            vRowStride: Int,
            vPixStride: Int,
            rotation: Int,
            mirrorX: Boolean,
            cropU: Float,
            cropV: Float,
            cropSide: Float,
            outLogitsAndMetrics: FloatArray,
        ): Boolean

        @JvmStatic
        private external fun nativeClose(handle: Long)

        private fun dirName(dir: Int): String = when (dir) {
            DIR_LEFT -> "left"
            DIR_RIGHT -> "right"
            DIR_UP -> "up"
            DIR_DOWN -> "down"
            else -> ""
        }

        private fun oppositeOf(dir: Int): Int = when (dir) {
            DIR_LEFT -> DIR_RIGHT
            DIR_RIGHT -> DIR_LEFT
            DIR_UP -> DIR_DOWN
            DIR_DOWN -> DIR_UP
            else -> DIR_NONE
        }
    }

    private var handle = 0L
    private var failed = false
    private val outBuf = FloatArray(OUT_FLOATS)
    private val rawProbs = FloatArray(NUM_CLASSES)

    // Peak-hold envelope probabilities across the 4 directions (index 1..4).
    private val envDirs = FloatArray(5)

    // Fixed-size ring buffer of the last HIST_LEN frames' centroid & energy.
    private val histCx = FloatArray(HIST_LEN) { -1f }
    private val histCy = FloatArray(HIST_LEN) { -1f }
    private val histEnergy = FloatArray(HIST_LEN)
    private val histC8 = IntArray(HIST_LEN)
    private var histCount = 0
    private var histWrite = 0

    private var smoothVx = 0f
    private var smoothVy = 0f
    private var streakDir = DIR_NONE
    private var streakCount = 0

    private var lastCommitNs = 0L
    private var lastCommitDir = DIR_NONE
    private var lastCommitEnergy = 0f
    private var returnDebtDir = DIR_NONE
    private var returnDebtUntilNs = 0L
    private var returnDebtMotionSeen = false
    private var returnDebtSettleStreak = 0
    private var latchedDir = DIR_NONE
    private var latchedRearmed = true
    private var rearmLowStreak = 0

    private var runs = 0
    private var avgMs = 0f
    private var quietStreak = 0

    /** Measured single-frame inference latency in milliseconds. */
    val costMs: Float get() = avgMs

    /** True once motion has remained completely still for 4 frames (~265 ms). */
    val settledQuiet: Boolean get() = quietStreak >= 4

    fun warmUp(): Boolean = ensureHandle() != 0L

    private fun ensureHandle(): Long {
        if (handle != 0L) return handle
        if (failed || !ensureLibrary()) {
            failed = true
            return 0L
        }
        return try {
            val is64 = Process.is64Bit()
            val cores = Runtime.getRuntime().availableProcessors()
            val threads = when {
                !is64 && cores >= 4 -> 3
                cores >= 4 -> 2
                else -> 1
            }
            val created = nativeCreate(context.assets, MODEL_ASSET, threads, INPUT_SIZE)
            if (created == 0L) {
                failed = true
                Log.e(TAG, "air swipe model failed to initialize")
            } else {
                handle = created
                Log.i(TAG, "air swipe model loaded (${INPUT_SIZE}x$INPUT_SIZE, threads=$threads)")
            }
            created
        } catch (t: Throwable) {
            failed = true
            Log.e(TAG, "air swipe load error: $t")
            0L
        }
    }

    /** Caches a quiet resting frame without running ONNX inference (~0.08 ms). */
    fun cachePrewake(
        image: ImageProxy,
        rotation: Int,
        frontCamera: Boolean,
        cropU: Float,
        cropV: Float,
        cropSide: Float,
    ) {
        val ptr = ensureHandle()
        if (ptr == 0L) return
        val planes = image.planes
        if (planes.size < 3) return
        try {
            nativeCachePrewake(
                ptr,
                planes[0].buffer,
                planes[1].buffer,
                planes[2].buffer,
                image.width,
                image.height,
                planes[0].rowStride,
                planes[0].pixelStride,
                planes[1].rowStride,
                planes[1].pixelStride,
                planes[2].rowStride,
                planes[2].pixelStride,
                rotation,
                !frontCamera,
                cropU,
                cropV,
                cropSide,
            )
        } catch (_: Throwable) {}
    }

    /** Primes TSM's shift pipeline from the cached pre-motion frame at burst wake. */
    fun primeBurst() {
        val ptr = ensureHandle()
        if (ptr != 0L) {
            try {
                nativePrimePrewake(ptr)
            } catch (_: Throwable) {}
        }
        endBurst()
    }

    /** Ends an active burst while preserving steady-state background shift tensors. */
    fun endBurst() {
        envDirs.fill(0f)
        histCount = 0
        histWrite = 0
        smoothVx = 0f
        smoothVy = 0f
        streakDir = DIR_NONE
        streakCount = 0
        quietStreak = 0
        latchedRearmed = true
        rearmLowStreak = 0
    }

    /** Full reset only when camera session or hold state resets completely. */
    fun resetSession() {
        if (handle != 0L) {
            try {
                nativeReset(handle)
            } catch (_: Throwable) {}
        }
        endBurst()
        returnDebtDir = DIR_NONE
        returnDebtMotionSeen = false
        returnDebtSettleStreak = 0
        latchedDir = DIR_NONE
        latchedRearmed = true
        rearmLowStreak = 0
    }

    fun onMotionActivity(active: Boolean, nowNs: Long) {
        // Activity gating is handled directly by CameraMotion burst windows.
    }

    private fun pushHistory(cx: Float, cy: Float, energy: Float, c8: Int) {
        histCx[histWrite] = cx
        histCy[histWrite] = cy
        histEnergy[histWrite] = energy
        histC8[histWrite] = c8
        histWrite = (histWrite + 1) % HIST_LEN
        if (histCount < HIST_LEN) histCount++
    }

    /**
     * Feeds one YUV_420_888 camera frame and returns `"left"`, `"right"`,
     * `"down"` or `"up"` in the user's physical wave direction when a
     * directional gesture commits, or null otherwise.
     */
    fun feed(
        image: ImageProxy,
        rotation: Int,
        frontCamera: Boolean,
        cropU: Float,
        cropV: Float,
        cropSide: Float,
        sensitivity: Int,
        nowNs: Long,
    ): String? {
        val ptr = ensureHandle()
        if (ptr == 0L) return null
        val planes = image.planes
        if (planes.size < 3) return null

        val t0 = SystemClock.elapsedRealtimeNanos()
        val ok = try {
            nativeStep(
                ptr,
                planes[0].buffer,
                planes[1].buffer,
                planes[2].buffer,
                image.width,
                image.height,
                planes[0].rowStride,
                planes[0].pixelStride,
                planes[1].rowStride,
                planes[1].pixelStride,
                planes[2].rowStride,
                planes[2].pixelStride,
                rotation,
                !frontCamera,
                cropU,
                cropV,
                cropSide,
                outBuf,
            )
        } catch (t: Throwable) {
            Log.w(TAG, "air swipe step failed: $t")
            false
        }
        if (!ok) return null
        trace((SystemClock.elapsedRealtimeNanos() - t0) / 1_000_000f)

        val vx = outBuf[NUM_CLASSES]
        val vy = outBuf[NUM_CLASSES + 1]
        val c8 = outBuf[NUM_CLASSES + 3].roundToInt()
        val energy = outBuf[NUM_CLASSES + 4]
        val cx = outBuf[NUM_CLASSES + 5]
        val cy = outBuf[NUM_CLASSES + 6]

        if (c8 <= 2 && energy < 0.95f) {
            quietStreak++
        } else {
            quietStreak = 0
        }

        smoothVx = 0.40f * smoothVx + 0.60f * vx
        smoothVy = 0.40f * smoothVy + 0.60f * vy
        pushHistory(cx, cy, energy, c8)

        var maxLogit = outBuf[0]
        for (i in 1 until NUM_CLASSES) {
            if (outBuf[i] > maxLogit) maxLogit = outBuf[i]
        }
        var sumExp = 0f
        for (i in 0 until NUM_CLASSES) {
            val e = exp((outBuf[i] - maxLogit).coerceIn(-40f, 0f))
            rawProbs[i] = e
            sumExp += e
        }
        if (sumExp <= 0f) return null
        val invSum = 1f / sumExp
        for (i in 0 until NUM_CLASSES) rawProbs[i] *= invSum

        val rawLeft = rawProbs[CLS_SWIPE_LEFT] + rawProbs[CLS_SLIDE_LEFT]
        val rawRight = rawProbs[CLS_SWIPE_RIGHT] + rawProbs[CLS_SLIDE_RIGHT]
        val rawUp = rawProbs[CLS_SWIPE_UP] + rawProbs[CLS_SLIDE_UP]
        val rawDown = rawProbs[CLS_SWIPE_DOWN] + rawProbs[CLS_SLIDE_DOWN]
        val pIdle = rawProbs[CLS_OTHER] + rawProbs[CLS_NO_GESTURE]

        envDirs[DIR_LEFT] = max(0.72f * envDirs[DIR_LEFT], rawLeft)
        envDirs[DIR_RIGHT] = max(0.72f * envDirs[DIR_RIGHT], rawRight)
        envDirs[DIR_UP] = max(0.72f * envDirs[DIR_UP], rawUp)
        envDirs[DIR_DOWN] = max(0.72f * envDirs[DIR_DOWN], rawDown)

        val sens = sensitivity.coerceIn(1, 100)
        val tSens = (sens - 1) / 99f
        val minProb = 0.72f - tSens * 0.24f
        val minEnergy = 2.85f - tSens * 0.65f
        val minC8 = (16f - tSens * 4f).roundToInt()
        val minStepH = 1.65f - tSens * 0.35f
        val minStepV = 1.25f - tSens * 0.25f

        // Compute recent 4-frame peak kinetic energy, c8 area, centroid chord
        // (dx, dy) and peak single-frame ballistic centroid velocity.
        val win = minOf(histCount, WINDOW_LEN)
        var peakEn = 0f
        var peakC8 = 0
        var firstX = -1f
        var firstY = -1f
        var lastX = -1f
        var lastY = -1f
        var prevValidX = -1f
        var prevValidY = -1f
        var maxPosStepX = 0f
        var maxNegStepX = 0f
        var maxPosStepY = 0f
        var maxNegStepY = 0f
        var validPts = 0
        for (k in 0 until win) {
            val idx = (histWrite - win + k + HIST_LEN) % HIST_LEN
            if (histEnergy[idx] > peakEn) peakEn = histEnergy[idx]
            if (histC8[idx] > peakC8) peakC8 = histC8[idx]
            if (histCx[idx] >= 0f) {
                if (validPts == 0) {
                    firstX = histCx[idx]
                    firstY = histCy[idx]
                } else if (prevValidX >= 0f) {
                    val sx = histCx[idx] - prevValidX
                    val sy = histCy[idx] - prevValidY
                    if (sx > maxPosStepX) maxPosStepX = sx
                    if (-sx > maxNegStepX) maxNegStepX = -sx
                    if (sy > maxPosStepY) maxPosStepY = sy
                    if (-sy > maxNegStepY) maxNegStepY = -sy
                }
                prevValidX = histCx[idx]
                prevValidY = histCy[idx]
                lastX = histCx[idx]
                lastY = histCy[idx]
                validPts++
            } else {
                prevValidX = -1f
                prevValidY = -1f
            }
        }
        val dx = if (validPts >= 2) lastX - firstX else 0f
        val dy = if (validPts >= 2) lastY - firstY else 0f

        if (!latchedRearmed && latchedDir != DIR_NONE) {
            val rawLatched = when (latchedDir) {
                DIR_LEFT -> rawLeft
                DIR_RIGHT -> rawRight
                DIR_UP -> rawUp
                DIR_DOWN -> rawDown
                else -> 0f
            }
            if (energy < minEnergy * 0.55f && rawLatched < 0.25f) {
                rearmLowStreak++
                if (rearmLowStreak >= 2) {
                    latchedRearmed = true
                }
            } else {
                rearmLowStreak = 0
            }
        }

        // One-shot return-to-rest debt: every swipe creates an opposite-direction
        // return debt lasting up to 2.6 s (covering watching the 500 ms stage
        // transition before lowering the hand). Once an opposite return glide
        // starts and settles back to rest, the debt is paid off immediately.
        if (returnDebtDir != DIR_NONE) {
            if (nowNs >= returnDebtUntilNs) {
                returnDebtDir = DIR_NONE
                returnDebtMotionSeen = false
                returnDebtSettleStreak = 0
            } else if (nowNs - lastCommitNs >= 220_000_000L) {
                val movingInDebt = when (returnDebtDir) {
                    DIR_LEFT -> dx >= 0.8f || smoothVx >= 0.20f
                    DIR_RIGHT -> dx <= -0.8f || smoothVx <= -0.20f
                    DIR_DOWN -> dy >= 0.8f || smoothVy >= 0.20f
                    DIR_UP -> dy <= -0.8f || smoothVy <= -0.20f
                    else -> false
                }
                if (movingInDebt && energy >= 0.95f) {
                    returnDebtMotionSeen = true
                    returnDebtSettleStreak = 0
                } else if (returnDebtMotionSeen && energy < 1.05f) {
                    returnDebtSettleStreak++
                    if (returnDebtSettleStreak >= 2) {
                        returnDebtDir = DIR_NONE
                        returnDebtMotionSeen = false
                        returnDebtSettleStreak = 0
                    }
                }
            }
        }

        var bestDir = DIR_LEFT
        var bestProb = envDirs[DIR_LEFT]
        for (d in DIR_RIGHT..DIR_DOWN) {
            if (envDirs[d] > bestProb) {
                bestProb = envDirs[d]
                bestDir = d
            }
        }

        var trajDir = DIR_NONE
        if (abs(dx) >= 1.6f || abs(dy) >= 1.6f) {
            if (abs(dx) >= abs(dy) * 1.25f) {
                trajDir = if (dx > 0f) DIR_LEFT else DIR_RIGHT
            } else if (abs(dy) >= abs(dx) * 1.15f) {
                trajDir = if (dy > 0f) DIR_DOWN else DIR_UP
            }
        }

        var candDir = bestDir
        var candProb = bestProb
        if (trajDir != DIR_NONE && candDir != trajDir) {
            if (envDirs[trajDir] >= minProb * 0.75f) {
                candDir = trajDir
                candProb = envDirs[trajDir]
            } else {
                streakCount = 0
                return null
            }
        }

        // Allow natural upward elbow-pivot arcs (dy <= 0) while rejecting
        // diagonal downward hand-lowering drops back to a lap, mouse or desk.
        val horizRatio = if (dy > 0.35f) 1.65f else 0.92f
        val trajOk = when (candDir) {
            DIR_LEFT ->
                dx >= 1.2f &&
                    smoothVx >= 0.12f &&
                    abs(dx) >= abs(dy) * horizRatio &&
                    maxPosStepX >= minStepH
            DIR_RIGHT ->
                dx <= -1.2f &&
                    smoothVx <= -0.12f &&
                    abs(dx) >= abs(dy) * horizRatio &&
                    maxNegStepX >= minStepH
            DIR_DOWN ->
                ((dy >= 1.05f && smoothVy >= 0.10f) || dy >= 1.8f) &&
                    abs(dy) >= abs(dx) * 0.88f &&
                    maxPosStepY >= minStepV
            DIR_UP ->
                ((dy <= -1.05f && smoothVy <= -0.10f) || dy <= -1.8f) &&
                    abs(dy) >= abs(dx) * 0.88f &&
                    maxNegStepY >= minStepV
            else -> false
        }

        val reqEn = when (candDir) {
            DIR_UP -> minEnergy * 1.08f
            DIR_DOWN -> minEnergy * 0.94f
            else -> minEnergy
        }
        val reqC8 = when (candDir) {
            DIR_UP -> minC8 + 1
            DIR_DOWN -> max(8, minC8 - 1)
            else -> minC8
        }
        if (!trajOk || peakEn < reqEn || peakC8 < reqC8) {
            streakCount = 0
            return null
        }

        val sinceCommitNs = nowNs - lastCommitNs
        if (lastCommitNs != 0L && sinceCommitNs < MIN_GLOBAL_COOLDOWN_NS) {
            streakCount = 0
            return null
        }
        if (candDir == latchedDir && !latchedRearmed) {
            streakCount = 0
            return null
        }
        if (candDir == lastCommitDir && lastCommitNs != 0L && sinceCommitNs < MIN_SAME_DIR_GAP_NS) {
            streakCount = 0
            return null
        }
        if (candDir == returnDebtDir && nowNs < returnDebtUntilNs) {
            val horizontal = candDir == DIR_LEFT || candDir == DIR_RIGHT
            val peakStep = when (candDir) {
                DIR_LEFT -> maxPosStepX
                DIR_RIGHT -> maxNegStepX
                DIR_UP -> maxNegStepY
                DIR_DOWN -> maxPosStepY
                else -> 0f
            }
            val chord = if (horizontal) abs(dx) else abs(dy)
            val reqWhipStep = if (horizontal) 2.25f else 1.65f
            val reqChord = if (horizontal) 3.20f else 2.40f
            val droppingToRest = horizontal && (dy > 0.80f || lastY > 8.5f)
            if (sinceCommitNs < MIN_REVERSAL_GAP_NS ||
                droppingToRest ||
                peakStep < reqWhipStep ||
                chord < reqChord ||
                peakEn < max(reqEn * 1.16f, lastCommitEnergy * 0.90f)
            ) {
                streakCount = 0
                return null
            }
        }

        if (candProb >= minProb && pIdle <= 0.26f) {
            if (streakDir == candDir) {
                streakCount++
            } else {
                streakDir = candDir
                streakCount = 1
            }
            if (streakCount >= CONFIRM_STREAK) {
                val chosen = dirName(candDir)
                lastCommitNs = nowNs
                lastCommitDir = candDir
                lastCommitEnergy = peakEn
                latchedDir = candDir
                latchedRearmed = false
                rearmLowStreak = 0
                returnDebtDir = oppositeOf(candDir)
                returnDebtUntilNs = nowNs + RETURN_DEBT_NS
                returnDebtMotionSeen = false
                returnDebtSettleStreak = 0
                envDirs.fill(0f)
                streakDir = DIR_NONE
                streakCount = 0
                Log.i(
                    TAG,
                    "air swipe: $chosen (p=${"%.2f".format(candProb)}, " +
                        "en=${"%.2f".format(peakEn)}, c8=$peakC8, " +
                        "d=(${"%.1f".format(dx)},${"%.1f".format(dy)}), " +
                        "avg=${"%.1f".format(avgMs)}ms)",
                )
                return chosen
            }
        } else {
            streakDir = DIR_NONE
            streakCount = 0
        }
        return null
    }

    private fun trace(ms: Float) {
        runs++
        if (runs == 1) {
            Log.i(TAG, "air swipe inference ${"%.1f".format(ms)} ms (first run)")
            return
        }
        avgMs += (ms - avgMs) / minOf(runs - 1, 20).toFloat()
        if (runs == 10) {
            Log.i(TAG, "air swipe inference avg ${"%.1f".format(avgMs)} ms (steady state)")
        } else if (runs % TRACE_EVERY == 0) {
            Log.d(TAG, "air swipe inference avg ${"%.1f".format(avgMs)} ms over $runs runs")
        }
    }

    fun close() {
        val ptr = handle
        handle = 0L
        if (ptr != 0L) {
            try {
                nativeClose(ptr)
            } catch (_: Throwable) {}
        }
    }
}
