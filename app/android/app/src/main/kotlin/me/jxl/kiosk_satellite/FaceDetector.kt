package me.jxl.kiosk_satellite

import android.content.Context
import android.util.Log
import androidx.camera.core.ImageProxy
import org.tensorflow.lite.Interpreter
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.MappedByteBuffer
import java.nio.channels.FileChannel
import android.os.SystemClock
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.ln

/**
 * On-device face detection for the screensaver's "Dismiss on face" (issue
 * #304): is someone looking at the kiosk, as opposed to merely moving
 * through the room? Runs inside [CameraMotion]'s analyzer, on the same
 * throttled, smallest-resolution frames the motion grid samples, so the
 * camera is opened once. A run costs a few milliseconds on a mid-range
 * CPU and about 180 ms on an Echo Show 8's armv7 cores; CameraMotion
 * decides when a run is worth it at all (its motion grid is the trigger)
 * and paces runs by the cost measured here, so an idle room costs
 * nothing and a busy one a bounded slice of a single core.
 *
 * The model is MediaPipe's BlazeFace full-range detector (Apache 2.0), a
 * 192x192 single-shot detector tuned for faces up to a few meters from a
 * front camera. It answers with 2304 anchor boxes and their scores; this
 * class decodes them just far enough to find the largest face facing the
 * camera, and reports its width as a fraction of the frame's longer side.
 * That width is the sensitivity metric: a face fills more of the frame the
 * closer it is, so a minimum width is a maximum distance. There is no
 * non-maximum suppression, because nothing here needs the face count.
 *
 * "Facing the camera" uses the model's keypoints: the nose tip projected
 * onto the line between the eyes lands near their midpoint for a frontal
 * face and drifts toward one eye as the head turns away, so a bound on
 * that offset (in eye-distance units) rejects profiles and glances past
 * the screen. The projection makes it roll-invariant.
 *
 * Detection is not recognition: nothing is identified, stored or compared.
 * The runtime is LiteRT, which the wake word engine already brings into
 * the APK, so the only addition is the model file itself.
 */
class FaceDetector(private val context: Context) {
    companion object {
        private const val TAG = "FaceDetector"
        private const val MODEL = "blazeface_full_range.tflite"

        /** Model input edge, and the coordinate scale of its outputs. */
        const val INPUT = 192

        // The anchor layout of the full-range model: one fixed-size anchor
        // per cell of a stride-4 grid, centered in the cell. Boxes and
        // keypoints are offsets from the anchor center in input pixels.
        private const val GRID = INPUT / 4
        private const val ANCHORS = GRID * GRID
        private const val COORDS = 16

        /** Sigmoid score below which an anchor is background. MediaPipe's
         *  own threshold for this model. Compared in logit space so the
         *  2304-anchor sweep never computes a sigmoid for background. */
        private const val MIN_SCORE = 0.6f
        private val MIN_LOGIT = ln(MIN_SCORE / (1f - MIN_SCORE))

        /** Frontal bound: the nose's offset along the eye line, in eye
         *  distances. 0 is dead center; around 0.5 the head is turned far
         *  enough that only one eye still sees the screen. */
        private const val FRONTAL_MAX = 0.6f

        /** Score a face turned away from the screen needs before it counts
         *  for [Sighting.nearest]. The frontal check is what keeps the dark
         *  room noise out (an Echo Show 8 in a dark bedroom scores up to
         *  0.65 with nobody there), so a face that fails it needs a score
         *  well above that noise instead. */
        private const val TURNED_MIN_SCORE = 0.75f
        private val TURNED_MIN_LOGIT = ln(TURNED_MIN_SCORE / (1f - TURNED_MIN_SCORE))

        /** Keypoint order in the 16 coords: box (cx, cy, w, h), then right
         *  eye, left eye, nose tip, mouth, right ear, left ear as (x, y). */
        private const val KP_RIGHT_EYE = 4
        private const val KP_LEFT_EYE = 6
        private const val KP_NOSE = 8

        /** One thread: the model is small enough that a second one buys
         *  little, and the kiosks this runs on are low-powered devices
         *  already running a wake word engine that wants the other cores.
         *  The inference gate in CameraMotion keeps the call count low;
         *  this keeps each call from spreading. */
        private const val THREADS = 1

        /** Inference-cost trace: the first run at info, then every this
         *  many runs at debug, as a running average. */
        private const val TRACE_EVERY = 100
    }

    /** One face in a frame. [width] is relative to the frame's longer side
     *  (the sensitivity measure); [turn] is the frontal measure (see
     *  [FRONTAL_MAX]), for the log. [x], [y] (the box center), [boxWidth]
     *  and [boxHeight] are fractions of the upright frame's own width and
     *  height, as the camera sees it (not mirrored). */
    class Face(
        val width: Float,
        val score: Float,
        val turn: Float,
        val frontal: Boolean,
        val x: Float,
        val y: Float,
        val boxWidth: Float,
        val boxHeight: Float,
    )

    /** What one run found: [frontal] is the largest face looking at the
     *  camera (what Dismiss on face acts on), [nearest] the largest face
     *  of any kind (a turned one only with [TURNED_MIN_SCORE]), for pages
     *  that follow where the person is. */
    class Sighting(val frontal: Face?, val nearest: Face?)

    private var interpreter: Interpreter? = null
    private var regIndex = 0
    private var scoreIndex = 1
    private var failed = false

    /** True once the LiteRT interpreter permanently failed to load on this OS. */
    val isUnavailable: Boolean get() = failed

    // Reused across frames: the 192x192 RGB float input (the whole frame
    // letterboxed, mid-gray bars, -1..1) and the two outputs.
    private val input = VisionInput(INPUT, -1f, 1f)
    private val regressors: ByteBuffer =
        ByteBuffer.allocateDirect(ANCHORS * COORDS * 4).order(ByteOrder.nativeOrder())
    private val scores: ByteBuffer =
        ByteBuffer.allocateDirect(ANCHORS * 4).order(ByteOrder.nativeOrder())

    // Cost trace (see TRACE_EVERY).
    private var runs = 0
    private var avgMs = 0f

    /**
     * Find the faces in [image] (YUV_420_888) worth reporting, or null when
     * there are none. [rotation] is the frame's rotationDegrees (see
     * [VisionInput.fill]). Null also when the model could not be loaded
     * (logged once); the caller then simply never sees a face.
     */
    fun detect(image: ImageProxy, rotation: Int): Sighting? {
        val engine = interpreter ?: load() ?: return null
        // Nothing in here may take the kiosk down: this runs on the camera
        // analyzer's thread, where an uncaught exception is a process
        // crash. A failing frame is a missed face, logged and moved past.
        return try {
            val startNs = SystemClock.elapsedRealtimeNanos()
            input.fill(image, rotation)
            regressors.rewind()
            scores.rewind()
            engine.runForMultipleInputsOutputs(
                arrayOf<Any>(input.buffer),
                mapOf<Int, Any>(regIndex to regressors, scoreIndex to scores),
            )
            // The share of the letterboxed input the upright frame covers
            // on each axis, to map boxes back onto the frame.
            val turned = rotation == 90 || rotation == 270
            val rw = (if (turned) image.height else image.width).toFloat()
            val rh = (if (turned) image.width else image.height).toFloat()
            val longer = maxOf(rw, rh, 1f)
            val sighting = decode(rw / longer, rh / longer)
            trace((SystemClock.elapsedRealtimeNanos() - startNs) / 1_000_000f)
            sighting
        } catch (e: Exception) {
            Log.w(TAG, "inference failed: $e")
            null
        }
    }

    /** [spanX] and [spanY] are the shares of the input the frame covers
     *  (1 on its longer side), the rest being letterbox bars. */
    private fun decode(spanX: Float, spanY: Float): Sighting? {
        // The interpreter leaves each output buffer positioned at its end;
        // a float view starts at the position, so rewind first or the view
        // is empty (limit 0).
        regressors.rewind()
        scores.rewind()
        val reg = regressors.asFloatBuffer()
        val cls = scores.asFloatBuffer()
        var best: Face? = null
        var nearest: Face? = null
        var topRaw = -100f
        for (i in 0 until ANCHORS) {
            val raw = cls.get(i)
            if (raw > topRaw) topRaw = raw
            if (raw < MIN_LOGIT) continue
            val score = 1f / (1f + exp(-raw.coerceIn(-100f, 100f)))
            val base = i * COORDS
            val ax = ((i % GRID) + 0.5f) / GRID
            val ay = ((i / GRID) + 0.5f) / GRID
            val width = reg.get(base + 2) / INPUT
            // Nothing at or under the best frontal width can win either
            // slot: the nearest face is never smaller than it.
            if (best != null && width <= best.width) continue
            val rex = reg.get(base + KP_RIGHT_EYE) / INPUT + ax
            val rey = reg.get(base + KP_RIGHT_EYE + 1) / INPUT + ay
            val lex = reg.get(base + KP_LEFT_EYE) / INPUT + ax
            val ley = reg.get(base + KP_LEFT_EYE + 1) / INPUT + ay
            val nx = reg.get(base + KP_NOSE) / INPUT + ax
            val ny = reg.get(base + KP_NOSE + 1) / INPUT + ay
            val ex = lex - rex
            val ey = ley - rey
            val eyeDist2 = ex * ex + ey * ey
            if (eyeDist2 <= 0f) continue
            val mx = (lex + rex) / 2f
            val my = (ley + rey) / 2f
            val turn = ((nx - mx) * ex + (ny - my) * ey) / eyeDist2
            val frontal = abs(turn) <= FRONTAL_MAX
            if (!frontal && raw < TURNED_MIN_LOGIT) continue
            val face = Face(
                width = width,
                score = score,
                turn = turn,
                frontal = frontal,
                x = ((reg.get(base) / INPUT + ax - (1f - spanX) / 2f) / spanX).coerceIn(0f, 1f),
                y = ((reg.get(base + 1) / INPUT + ay - (1f - spanY) / 2f) / spanY).coerceIn(0f, 1f),
                boxWidth = (width / spanX).coerceIn(0f, 1f),
                boxHeight = (reg.get(base + 3) / INPUT / spanY).coerceIn(0f, 1f),
            )
            if (nearest == null || width > nearest.width) nearest = face
            if (frontal && (best == null || width > best.width)) best = face
        }
        // Debug-level trace of the strongest candidate even when nothing
        // passes: the way to tell "no face in frame" from "the frame is not
        // reaching the model right" when tuning on a device.
        if (best == null && topRaw > -1.4f) {
            val topScore = 1f / (1f + exp(-topRaw.coerceIn(-100f, 100f)))
            Log.d(TAG, "no face: top score ${"%.2f".format(topScore)}")
        }
        return if (nearest == null) null else Sighting(best, nearest)
    }

    /** Running average cost of one [detect] call in milliseconds, 0 until
     *  measured. The caller paces itself by it. The first run is logged
     *  but kept out of the average: it carries the delegate's warm-up
     *  (274 ms on an Echo Show 8 against a steady state well under 100). */
    val costMs: Float get() = avgMs

    private fun trace(ms: Float) {
        runs++
        // A plain mean until the window fills, an EMA after, so the pacing
        // settles within a few runs instead of trusting the second one.
        if (runs == 1) {
            Log.i(TAG, "face inference ${"%.1f".format(ms)} ms (first run)")
            return
        }
        avgMs += (ms - avgMs) / minOf(runs - 1, 20).toFloat()
        if (runs == 10) {
            Log.i(TAG, "face inference avg ${"%.1f".format(avgMs)} ms (steady state)")
        } else if (runs % TRACE_EVERY == 0) {
            Log.d(TAG, "face inference avg ${"%.1f".format(avgMs)} ms over $runs runs")
        }
    }

    private fun load(): Interpreter? {
        if (failed) return null
        return try {
            val model = mapModel()
            val engine = try {
                Interpreter(
                    model,
                    Interpreter.Options().setNumThreads(THREADS).setUseXNNPACK(true),
                )
            } catch (_: Throwable) {
                Interpreter(model, Interpreter.Options().setNumThreads(THREADS))
            }
            // The two outputs are told apart by shape, not by the order
            // the converter happened to emit them in.
            for (i in 0 until engine.outputTensorCount) {
                val shape = engine.getOutputTensor(i).shape()
                val last = shape.last()
                if (last == COORDS) regIndex = i
                if (last == 1) scoreIndex = i
            }
            interpreter = engine
            Log.i(TAG, "face model loaded")
            engine
        } catch (e: Throwable) {
            // Throwable, not Exception: the runtime's native library
            // failing to link is an UnsatisfiedLinkError, an Error, and
            // this runs on the camera analyzer's thread, where anything
            // uncaught takes the whole process down. That was issue #331:
            // LiteRT imports strtod_l, which bionic only grew at API 26,
            // so on Android 7 the first face run killed the kiosk.
            // [VisionRuntime] keeps the feature off on such devices before
            // it gets here; this is the net under it.
            failed = true
            Log.e(TAG, "face model unavailable: $e")
            null
        }
    }

    private fun mapModel(): MappedByteBuffer {
        val fd = context.assets.openFd(MODEL)
        fd.createInputStream().use { stream ->
            return stream.channel.map(
                FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.declaredLength)
        }
    }

    fun close() {
        interpreter?.close()
        interpreter = null
    }
}
