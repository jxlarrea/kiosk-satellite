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

/**
 * Streaming directional air-swipe detector backed by Online TSM-MobileNetV2
 * (UINT8 static-QDQ ONNX on XNNPACK, 224x224 over a face-anchored 4:3 gesture
 * window, 10 causal temporal-shift buffers) fused with adaptive-noise-gated,
 * contrast-invariant 16x12 swept-area kinematics, 1-step + 2-step ballistic
 * centroid velocity and a two-state hand displacement + reset shield tracker.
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
        private const val QUIET_RESET_FRAMES = 4

        private const val MIN_GLOBAL_COOLDOWN_NS = 480_000_000L
        private const val MIN_SAME_DIR_GAP_NS = 720_000_000L
        private const val MIN_REVERSAL_GAP_NS = 720_000_000L
        private const val COMMITTED_DISPLACED_NS = 3_200_000_000L
        private const val UNCOMMITTED_DISPLACED_NS = 1_200_000_000L
        private const val RESET_SHIELD_NS = 950_000_000L
        private const val COMMITTED_DECAY_AGE_NS = 1_600_000_000L
        private const val IDLE_RESET_NS = 1_800_000_000L
        private const val BURST_GAP_NS = 550_000_000L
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

        private fun stepAlong(dir: Int, sx: Float, sy: Float): Float = when (dir) {
            DIR_LEFT -> sx
            DIR_RIGHT -> -sx
            DIR_UP -> -sy
            DIR_DOWN -> sy
            else -> 0f
        }

        private fun chordAlong(dir: Int, dx: Float, dy: Float): Float = when (dir) {
            DIR_LEFT -> dx
            DIR_RIGHT -> -dx
            DIR_UP -> -dy
            DIR_DOWN -> dy
            else -> 0f
        }
    }

    private var handle = 0L
    private var failed = false
    private val outBuf = FloatArray(OUT_FLOATS)
    private val rawProbs = FloatArray(NUM_CLASSES)

    // Peak-hold envelope probabilities across the 4 directions (index 1..4).
    private val envDirs = FloatArray(5)
    private val rawDirs = FloatArray(5)
    private val steps1 = FloatArray(5)
    private val steps2 = FloatArray(5)

    // Fixed-size ring buffer of the last HIST_LEN frames' centroid, swept area & smoothed flow.
    private val histCx = FloatArray(HIST_LEN) { -1f }
    private val histCy = FloatArray(HIST_LEN) { -1f }
    private val histArea = FloatArray(HIST_LEN)
    private val histSvx = FloatArray(HIST_LEN)
    private val histSvy = FloatArray(HIST_LEN)
    private var histCount = 0
    private var histWrite = 0

    private var smoothVx = 0f
    private var smoothVy = 0f
    private var streakDir = DIR_NONE
    private var streakCount = 0
    private var lastFeedNs = 0L

    private var lastCommitNs = 0L
    private var lastCommitDir = DIR_NONE
    private var latchedDir = DIR_NONE
    private var latchedRearmed = true
    private var rearmLowStreak = 0

    // Two-state physical hand displacement tracker (NEUTRAL vs DISPLACED) + reset shield.
    private var dispDir = DIR_NONE
    private var dispCommitted = false
    private var dispAtNs = 0L
    private var dispUntilNs = 0L
    private var dispArea = 0f
    private var dispStep = 0f
    private var disp2Step = 0f
    private var dispChord = 0f
    private var returnTravel = 0f
    private var returnPeakStep = 0f
    private var returnPeak2Step = 0f
    private var returnPeakArea = 0f
    private var absorbingRetDir = DIR_NONE
    private var absorbingUntilNs = 0L
    private var shieldDir = DIR_NONE
    private var shieldUntilNs = 0L
    private var shieldRefStep = 0f
    private var shieldRef2Step = 0f
    private var shieldRefArea = 0f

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
        resetMotionWindow()
        quietStreak = 0
    }

    private fun resetMotionWindow() {
        envDirs.fill(0f)
        histCount = 0
        histWrite = 0
        smoothVx = 0f
        smoothVy = 0f
        streakDir = DIR_NONE
        streakCount = 0
        latchedRearmed = true
        rearmLowStreak = 0
    }

    private fun clearDisplaced() {
        dispDir = DIR_NONE
        returnTravel = 0f
        returnPeakStep = 0f
        returnPeak2Step = 0f
        returnPeakArea = 0f
    }

    /** Reverts commit state when CameraMotion vetoes an unconfirmed gaze check. */
    fun cancelLastCommit() {
        lastCommitNs = 0L
        lastCommitDir = DIR_NONE
        clearDisplaced()
        absorbingRetDir = DIR_NONE
        shieldDir = DIR_NONE
        latchedDir = DIR_NONE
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
        lastFeedNs = 0L
        cancelLastCommit()
    }

    fun onMotionActivity(active: Boolean, nowNs: Long) {
        // Activity gating is handled directly by CameraMotion burst windows.
    }

    private fun pushHistory(cx: Float, cy: Float, area: Float, svx: Float, svy: Float) {
        histCx[histWrite] = cx
        histCy[histWrite] = cy
        histArea[histWrite] = area
        histSvx[histWrite] = svx
        histSvy[histWrite] = svy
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

        val prevFeedNs = lastFeedNs
        lastFeedNs = nowNs
        if (prevFeedNs != 0L) {
            val gapNs = nowNs - prevFeedNs
            if (gapNs > IDLE_RESET_NS) {
                clearDisplaced()
                absorbingRetDir = DIR_NONE
                shieldDir = DIR_NONE
            } else if (gapNs > BURST_GAP_NS && dispDir != DIR_NONE &&
                (nowNs >= dispUntilNs || !dispCommitted || returnTravel >= 0.80f)
            ) {
                clearDisplaced()
            }
        }

        val vx = outBuf[NUM_CLASSES]
        val vy = outBuf[NUM_CLASSES + 1]
        val area = outBuf[NUM_CLASSES + 4]
        val cx = outBuf[NUM_CLASSES + 5]
        val cy = outBuf[NUM_CLASSES + 6]

        if (area < 2.2f) {
            quietStreak++
        } else {
            quietStreak = 0
        }

        smoothVx = 0.40f * smoothVx + 0.60f * vx
        smoothVy = 0.40f * smoothVy + 0.60f * vy
        pushHistory(cx, cy, area, smoothVx, smoothVy)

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

        rawDirs[DIR_LEFT] = rawLeft
        rawDirs[DIR_RIGHT] = rawRight
        rawDirs[DIR_UP] = rawUp
        rawDirs[DIR_DOWN] = rawDown

        envDirs[DIR_LEFT] = max(0.72f * envDirs[DIR_LEFT], rawLeft)
        envDirs[DIR_RIGHT] = max(0.72f * envDirs[DIR_RIGHT], rawRight)
        envDirs[DIR_UP] = max(0.72f * envDirs[DIR_UP], rawUp)
        envDirs[DIR_DOWN] = max(0.72f * envDirs[DIR_DOWN], rawDown)

        val sens = sensitivity.coerceIn(1, 100)
        val tSens = (sens - 1) / 99f
        val minProb = 0.66f - tSens * 0.20f
        val minAreaH = 9.8f - tSens * 1.6f
        val minAreaUp = 10.8f - tSens * 1.6f
        val minAreaDn = 9.6f - tSens * 1.6f
        val minStepH = 1.38f - tSens * 0.20f
        val min2StepH = 2.08f - tSens * 0.28f
        val minStepUp = 1.38f - tSens * 0.22f
        val min2StepUp = 2.58f - tSens * 0.28f
        val minStepDn = 1.38f - tSens * 0.22f
        val min2StepDn = 2.42f - tSens * 0.32f

        val win = minOf(histCount, WINDOW_LEN)
        var peakArea = 0f
        var secondArea = 0f
        var peakPosVx = 0f
        var peakNegVx = 0f
        var peakPosVy = 0f
        var peakNegVy = 0f
        var firstX = -1f
        var firstY = -1f
        var lastX = -1f
        var lastY = -1f
        var prevValidX = -1f
        var prevValidY = -1f
        var prev2ValidX = -1f
        var prev2ValidY = -1f
        var maxPosStepX = 0f
        var maxNegStepX = 0f
        var maxPosStepY = 0f
        var maxNegStepY = 0f
        var max2PosStepX = 0f
        var max2NegStepX = 0f
        var max2PosStepY = 0f
        var max2NegStepY = 0f
        var curStepX = 0f
        var curStepY = 0f
        var validPts = 0
        for (k in 0 until win) {
            val idx = (histWrite - win + k + HIST_LEN) % HIST_LEN
            val a = histArea[idx]
            if (a >= peakArea) {
                secondArea = peakArea
                peakArea = a
            } else if (a > secondArea) {
                secondArea = a
            }
            val svxK = histSvx[idx]
            val svyK = histSvy[idx]
            if (svxK > peakPosVx) peakPosVx = svxK
            if (-svxK > peakNegVx) peakNegVx = -svxK
            if (svyK > peakPosVy) peakPosVy = svyK
            if (-svyK > peakNegVy) peakNegVy = -svyK
            if (histCx[idx] >= 0f) {
                if (validPts == 0) {
                    firstX = histCx[idx]
                    firstY = histCy[idx]
                }
                if (prevValidX >= 0f) {
                    val sx = histCx[idx] - prevValidX
                    val sy = histCy[idx] - prevValidY
                    if (k == win - 1) {
                        curStepX = sx
                        curStepY = sy
                    }
                    if (sx > maxPosStepX) maxPosStepX = sx
                    if (-sx > maxNegStepX) maxNegStepX = -sx
                    if (sy > maxPosStepY) maxPosStepY = sy
                    if (-sy > maxNegStepY) maxNegStepY = -sy
                }
                if (prev2ValidX >= 0f) {
                    val s2x = histCx[idx] - prev2ValidX
                    val s2y = histCy[idx] - prev2ValidY
                    if (s2x > max2PosStepX) max2PosStepX = s2x
                    if (-s2x > max2NegStepX) max2NegStepX = -s2x
                    if (s2y > max2PosStepY) max2PosStepY = s2y
                    if (-s2y > max2NegStepY) max2NegStepY = -s2y
                }
                prev2ValidX = prevValidX
                prev2ValidY = prevValidY
                prevValidX = histCx[idx]
                prevValidY = histCy[idx]
                lastX = histCx[idx]
                lastY = histCy[idx]
                validPts++
            } else {
                prev2ValidX = -1f
                prev2ValidY = -1f
                prevValidX = -1f
                prevValidY = -1f
            }
        }
        val dx = if (validPts >= 2) lastX - firstX else 0f
        val dy = if (validPts >= 2) lastY - firstY else 0f
        steps1[DIR_LEFT] = maxPosStepX
        steps1[DIR_RIGHT] = maxNegStepX
        steps1[DIR_UP] = maxNegStepY
        steps1[DIR_DOWN] = maxPosStepY
        steps2[DIR_LEFT] = max2PosStepX
        steps2[DIR_RIGHT] = max2NegStepX
        steps2[DIR_UP] = max2NegStepY
        steps2[DIR_DOWN] = max2PosStepY

        if (absorbingRetDir != DIR_NONE) {
            if (quietStreak >= QUIET_RESET_FRAMES || nowNs >= absorbingUntilNs) {
                absorbingRetDir = DIR_NONE
            } else if (area >= 3.2f && stepAlong(absorbingRetDir, curStepX, curStepY) >= 0.15f) {
                absorbingUntilNs = max(absorbingUntilNs, nowNs + 280_000_000L)
            }
        }

        if (dispDir != DIR_NONE) {
            val retDir = oppositeOf(dispDir)
            val minWaitNs = if (dispCommitted) 240_000_000L else 100_000_000L
            if (nowNs >= dispUntilNs) {
                clearDisplaced()
            } else if (nowNs - dispAtNs >= minWaitNs) {
                val along = stepAlong(retDir, curStepX, curStepY)
                if (area >= 3.2f && along >= 0.18f) {
                    returnTravel += along
                    returnPeakStep = max(returnPeakStep, steps1[retDir])
                    returnPeak2Step = max(returnPeak2Step, steps2[retDir])
                    returnPeakArea = max(returnPeakArea, peakArea)
                    absorbingRetDir = retDir
                    absorbingUntilNs = max(absorbingUntilNs, nowNs + 300_000_000L)
                } else if (returnTravel >= 0.95f && (area < 3.5f || along <= -0.15f)) {
                    if (dispCommitted &&
                        returnPeak2Step >= max(2.00f, disp2Step * 0.82f) &&
                        returnPeakArea >= max(9.0f, dispArea * 0.78f)
                    ) {
                        shieldDir = dispDir
                        shieldUntilNs = nowNs + RESET_SHIELD_NS
                        shieldRefStep = returnPeakStep
                        shieldRef2Step = returnPeak2Step
                        shieldRefArea = returnPeakArea
                    }
                    absorbingRetDir = retDir
                    absorbingUntilNs = max(absorbingUntilNs, nowNs + 280_000_000L)
                    clearDisplaced()
                }
            }
        }

        if (quietStreak >= QUIET_RESET_FRAMES) {
            resetMotionWindow()
            return null
        }

        if (!latchedRearmed && latchedDir != DIR_NONE) {
            val oppStep = stepAlong(oppositeOf(latchedDir), curStepX, curStepY) > 0.20f
            if (rawDirs[latchedDir] < 0.20f && (area < minAreaH * 0.60f || oppStep)) {
                rearmLowStreak++
                if (rearmLowStreak >= 2) {
                    latchedRearmed = true
                }
            } else {
                rearmLowStreak = 0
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
        if (abs(dx) >= 1.8f || abs(dy) >= 1.8f) {
            if (abs(dx) >= abs(dy) * 1.25f) {
                trajDir = if (dx > 0f) DIR_LEFT else DIR_RIGHT
            } else if (abs(dy) >= abs(dx) * 1.15f) {
                trajDir = if (dy > 0f) DIR_DOWN else DIR_UP
            }
        }

        val uDir = if (trajDir != DIR_NONE) trajDir else bestDir
        val uForward = stepAlong(uDir, curStepX, curStepY)
        val sinceLastCommitNs = if (lastCommitNs != 0L) nowNs - lastCommitNs else Long.MAX_VALUE
        if (dispDir == DIR_NONE &&
            uDir != DIR_NONE &&
            uDir != absorbingRetDir &&
            sinceLastCommitNs >= 450_000_000L &&
            area >= 4.8f &&
            uForward >= 0.35f
        ) {
            val uS1 = steps1[uDir]
            val uS2 = steps2[uDir]
            val uCh = chordAlong(uDir, dx, dy)
            val tsmBacked = envDirs[uDir] >= 0.48f &&
                rawDirs[uDir] >= 0.30f &&
                peakArea >= 7.2f &&
                uCh >= 1.45f &&
                uS1 >= 1.00f &&
                uS2 >= 1.55f
            val kinBacked = trajDir == uDir &&
                peakArea >= 8.4f &&
                uCh >= 1.75f &&
                uS1 >= 1.15f &&
                uS2 >= 1.80f &&
                (((uDir == DIR_LEFT || uDir == DIR_RIGHT) && abs(dx) >= abs(dy) * 1.35f) ||
                    ((uDir == DIR_UP || uDir == DIR_DOWN) && abs(dy) >= abs(dx) * 1.25f))
            if ((tsmBacked || kinBacked) && !(uDir == shieldDir && nowNs < shieldUntilNs)) {
                dispDir = uDir
                dispCommitted = false
                dispAtNs = nowNs
                dispUntilNs = nowNs + UNCOMMITTED_DISPLACED_NS
                dispArea = peakArea
                dispStep = uS1
                disp2Step = uS2
                dispChord = uCh
                returnTravel = 0f
                returnPeakStep = 0f
                returnPeak2Step = 0f
                returnPeakArea = 0f
            }
        } else if (dispDir != DIR_NONE &&
            !dispCommitted &&
            uDir == dispDir &&
            area >= 4.5f &&
            uForward >= 0.20f
        ) {
            dispAtNs = nowNs
            dispUntilNs = nowNs + UNCOMMITTED_DISPLACED_NS
            dispArea = max(dispArea, peakArea)
            dispStep = max(dispStep, steps1[dispDir])
            disp2Step = max(disp2Step, steps2[dispDir])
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

        val horizRatio = if (dy > 0.55f) 1.55f else 0.90f
        val reqArea: Float
        val reqStep: Float
        val req2Step: Float
        val trajOk: Boolean
        when (candDir) {
            DIR_LEFT -> {
                reqArea = minAreaH
                reqStep = minStepH
                req2Step = min2StepH
                trajOk = dx >= 1.60f &&
                    peakPosVx >= 0.14f &&
                    abs(dx) >= abs(dy) * horizRatio &&
                    maxPosStepX >= minStepH &&
                    max2PosStepX >= min2StepH
            }
            DIR_RIGHT -> {
                reqArea = minAreaH
                reqStep = minStepH
                req2Step = min2StepH
                trajOk = dx <= -1.60f &&
                    peakNegVx >= 0.14f &&
                    abs(dx) >= abs(dy) * horizRatio &&
                    maxNegStepX >= minStepH &&
                    max2NegStepX >= min2StepH
            }
            DIR_DOWN -> {
                reqArea = minAreaDn
                reqStep = minStepDn
                req2Step = min2StepDn
                trajOk = dy >= 1.60f &&
                    peakPosVy >= 0.12f &&
                    abs(dy) >= abs(dx) * 0.88f &&
                    maxPosStepY >= minStepDn &&
                    max2PosStepY >= min2StepDn
            }
            DIR_UP -> {
                reqArea = minAreaUp
                reqStep = minStepUp
                req2Step = min2StepUp
                trajOk = dy <= -1.60f &&
                    peakNegVy >= 0.12f &&
                    abs(dy) >= abs(dx) * 0.88f &&
                    maxNegStepY >= minStepUp &&
                    max2NegStepY >= min2StepUp
            }
            else -> {
                reqArea = 99f
                reqStep = 99f
                req2Step = 99f
                trajOk = false
            }
        }
        val peakStep = steps1[candDir]
        val peak2Step = steps2[candDir]

        if (!trajOk || peakArea < reqArea || secondArea < reqArea * 0.58f) {
            streakCount = 0
            return null
        }

        if (lastCommitNs != 0L && sinceLastCommitNs < MIN_GLOBAL_COOLDOWN_NS) {
            if (candDir == lastCommitDir && dispDir == candDir) {
                dispUntilNs = max(dispUntilNs, nowNs + COMMITTED_DISPLACED_NS)
            }
            streakCount = 0
            return null
        }
        if (candDir == latchedDir && !latchedRearmed) {
            streakCount = 0
            return null
        }
        if (candDir == lastCommitDir && lastCommitNs != 0L && sinceLastCommitNs < MIN_SAME_DIR_GAP_NS) {
            if (dispDir == candDir) {
                dispUntilNs = max(dispUntilNs, nowNs + COMMITTED_DISPLACED_NS)
            }
            streakCount = 0
            return null
        }

        val horizontal = candDir == DIR_LEFT || candDir == DIR_RIGHT
        val chord = if (horizontal) abs(dx) else abs(dy)
        val dropping = horizontal && dy > 0.45f

        if (candDir == shieldDir && nowNs < shieldUntilNs) {
            if (dropping ||
                peakStep < max(reqStep * 1.18f, shieldRefStep * 0.82f) ||
                peak2Step < max(req2Step * 1.22f, shieldRef2Step * 0.96f) ||
                peakArea < max(reqArea * 1.12f, shieldRefArea * 0.90f)
            ) {
                streakCount = 0
                return null
            }
        }

        if (dispDir == oppositeOf(candDir) && nowNs < dispUntilNs) {
            val ageNs = nowNs - dispAtNs
            if (dispCommitted) {
                val fresh = ageNs <= COMMITTED_DECAY_AGE_NS
                val relS2 = if (fresh) 0.92f else 0.80f
                val floorS2 = if (fresh) 1.22f else 1.14f
                val relArea = if (fresh) 0.86f else 0.78f
                val relChord = if (fresh) 0.82f else 0.72f
                if (ageNs < MIN_REVERSAL_GAP_NS ||
                    dropping ||
                    peakStep < max(reqStep * 1.16f, dispStep * 0.76f) ||
                    peak2Step < max(req2Step * floorS2, disp2Step * relS2) ||
                    peakArea < max(reqArea * 1.12f, dispArea * relArea) ||
                    chord < max(2.60f, dispChord * relChord)
                ) {
                    returnTravel = max(returnTravel, chord)
                    returnPeakStep = max(returnPeakStep, peakStep)
                    returnPeak2Step = max(returnPeak2Step, peak2Step)
                    returnPeakArea = max(returnPeakArea, peakArea)
                    absorbingRetDir = candDir
                    absorbingUntilNs = max(absorbingUntilNs, nowNs + 300_000_000L)
                    streakCount = 0
                    return null
                }
            } else {
                if (dropping ||
                    peakStep < max(reqStep * 1.16f, dispStep * 0.98f) ||
                    peak2Step < max(req2Step * 1.24f, disp2Step * 1.15f) ||
                    peakArea < max(reqArea * 1.14f, dispArea * 1.05f)
                ) {
                    returnTravel = max(returnTravel, chord)
                    absorbingRetDir = candDir
                    absorbingUntilNs = max(absorbingUntilNs, nowNs + 300_000_000L)
                    streakCount = 0
                    return null
                }
            }
        }

        if (candProb >= minProb && pIdle <= 0.25f) {
            if (streakDir == candDir) {
                streakCount++
            } else {
                streakDir = candDir
                streakCount = 1
            }
            val fastSnap = rawDirs[candDir] >= max(0.86f, minProb + 0.16f) &&
                pIdle <= 0.06f &&
                peakStep >= reqStep * 1.04f &&
                peak2Step >= req2Step * 1.12f &&
                peakArea >= reqArea * 1.10f
            if (streakCount >= CONFIRM_STREAK || fastSnap) {
                val chosen = dirName(candDir)
                lastCommitNs = nowNs
                lastCommitDir = candDir
                latchedDir = candDir
                latchedRearmed = false
                rearmLowStreak = 0
                dispDir = candDir
                dispCommitted = true
                dispAtNs = nowNs
                dispUntilNs = nowNs + COMMITTED_DISPLACED_NS
                dispArea = peakArea
                dispStep = peakStep
                disp2Step = peak2Step
                dispChord = chord
                returnTravel = 0f
                returnPeakStep = 0f
                returnPeak2Step = 0f
                returnPeakArea = 0f
                absorbingRetDir = DIR_NONE
                shieldDir = DIR_NONE
                envDirs.fill(0f)
                streakDir = DIR_NONE
                streakCount = 0
                Log.i(
                    TAG,
                    "air swipe: $chosen (p=${"%.2f".format(candProb)}, " +
                        "area=${"%.1f".format(peakArea)}, " +
                        "s1=${"%.2f".format(peakStep)}, s2=${"%.2f".format(peak2Step)}, " +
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
