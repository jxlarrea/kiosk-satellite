package me.jxl.kiosk_satellite

import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.YuvImage
import androidx.camera.core.ImageProxy
import me.jxl.kiosk_satellite.plugins.PluginCameraFrames
import java.io.ByteArrayOutputStream
import kotlin.math.max

/**
 * Vision Match: the face and hand looks of [CameraMotion] done by
 * Kiosk Satellite Ground Control instead of the models on this device.
 *
 * The analyzer decides when a look is due exactly as it does for its own
 * models (the motion gate, the activity window, the hand pacing). Here the
 * due frame becomes a JPEG that the Dart side sends to Ground Control's
 * vision socket, and the answer comes back through [CameraMotion]'s control
 * channel. One look is in flight at a time: a frame due while one waits is
 * skipped, so a slow or busy Ground Control slows the looks down instead of
 * queueing them. A look that gets no answer within [ANSWER_TIMEOUT_NS] is
 * given up on, which also covers a Ground Control that is gone.
 *
 * Ground Control tells the kiosk how many looks a second it keeps up with
 * ([setMaxLooks]). Looks are never more frequent than that, on top of the
 * analyzer's own pacing.
 *
 * With Face Recognition, a face that comes into view and is not named yet
 * gets its looks [UNNAMED_INTERVAL_NS] apart for [UNNAMED_SPRINT_NS] (see
 * [hurried]): a name takes two looks at the face more often than not, and
 * at the usual pace that is over a second before the kiosk can act on it.
 */
class GroundControlVision {
    companion object {
        private const val JPEG_QUALITY = 80
        private const val SWIPE_JPEG_QUALITY = 78
        private const val MAX_SWIPE_IN_FLIGHT = 6
        private const val SWIPE_YAW_MAX_DEG = 32.5f
        private const val SWIPE_PITCH_MIN_DEG = -35f
        private const val SWIPE_PITCH_MAX_DEG = 20f
        const val ANSWER_TIMEOUT_NS = 2_000_000_000L

        // The face looks while someone in view has no name yet: five a
        // second for two seconds, measured from the first look that found
        // the face. Whoever is still not named after that is a guest and
        // gets the usual pace. A face gone this long starts over.
        const val UNNAMED_INTERVAL_NS = 200_000_000L
        const val UNNAMED_SPRINT_NS = 2_000_000_000L
        const val UNNAMED_GONE_NS = 1_000_000_000L

        /**
         * Whether Ground Control's answer to a face look names nobody while
         * Face Recognition is on. An answer says who is in view ("person"
         * and "people") only with Face Recognition, so one without them is
         * never waiting for a name.
         */
        fun nobodyNamed(answer: Map<*, *>): Boolean {
            if (!answer.containsKey("person")) return false
            if ((answer["person"] as? Map<*, *>)?.get("id") != null) return false
            val people = answer["people"] as? List<*> ?: return true
            return people.none { (it as? Map<*, *>)?.get("id") != null }
        }

        /**
         * The width of the largest face looking at the kiosk, as a fraction
         * of the frame's longer side (the face sensitivity's measure), from
         * Ground Control's faces: boxes as fractions of the upright frame,
         * largest first. Null when no face looks at the kiosk.
         */
        fun frontalWidth(faces: List<*>, uprightWidth: Int, uprightHeight: Int): Float? {
            val longer = max(uprightWidth, uprightHeight).toFloat()
            if (longer <= 0f) return null
            var best: Float? = null
            for (face in faces) {
                val f = face as? Map<*, *> ?: continue
                if (f["frontal"] != true) continue
                val w = ((f["box"] as? List<*>)?.getOrNull(2) as? Number)?.toFloat() ?: continue
                val width = w * uprightWidth / longer
                if (best == null || width > best) best = width
            }
            return best
        }

        /**
         * Width of the largest face looking toward the kiosk within Air Swipes'
         * wider desk-glance cone (up to 40 degrees yaw), matching Ground
         * Control's `swipe_facing` check so a side-desk tablet at 30 to 40
         * degrees yaw does not snooze air swipes on 2 Hz face looks.
         */
        fun swipeFacingWidth(faces: List<*>, uprightWidth: Int, uprightHeight: Int): Float? {
            val longer = max(uprightWidth, uprightHeight).toFloat()
            if (longer <= 0f) return null
            var best: Float? = null
            for (face in faces) {
                val f = face as? Map<*, *> ?: continue
                if (f["frontal"] != true) {
                    val yaw = (f["yaw"] as? Number)?.toFloat() ?: continue
                    val pitch = (f["pitch"] as? Number)?.toFloat() ?: continue
                    if (yaw > SWIPE_YAW_MAX_DEG || pitch < SWIPE_PITCH_MIN_DEG || pitch > SWIPE_PITCH_MAX_DEG) {
                        continue
                    }
                    val pts = f["points"] as? List<*>
                    if (pts != null && pts.any { pt ->
                        val coords = pt as? List<*> ?: return@any true
                        val px = (coords.getOrNull(0) as? Number)?.toFloat() ?: return@any true
                        val py = (coords.getOrNull(1) as? Number)?.toFloat() ?: return@any true
                        px < -0.02f || px > 1.02f || py < -0.02f || py > 1.02f
                    }) continue
                }
                val w = ((f["box"] as? List<*>)?.getOrNull(2) as? Number)?.toFloat() ?: continue
                val width = w * uprightWidth / longer
                if (best == null || width > best) best = width
            }
            return best
        }

        /** A face as [nearest] reads it: the box center, width and height
         *  as fractions of the upright frame, as the camera sees it. */
        class Box(
            val x: Float,
            val y: Float,
            val width: Float,
            val height: Float,
            val frontal: Boolean,
            val score: Float,
        )

        /**
         * The largest face in Ground Control's answer, looking at the kiosk
         * or not, for the face position. Boxes are [left, top, width,
         * height]; the list comes largest first, but the area decides here.
         */
        fun nearest(faces: List<*>): Box? {
            var best: Box? = null
            for (face in faces) {
                val f = face as? Map<*, *> ?: continue
                val box = (f["box"] as? List<*>)?.map { (it as? Number)?.toFloat() } ?: continue
                if (box.size < 4 || box.any { it == null }) continue
                val (left, top, w, h) = box.map { it!! }
                if (best != null && w * h <= best.width * best.height) continue
                best = Box(
                    x = (left + w / 2f).coerceIn(0f, 1f),
                    y = (top + h / 2f).coerceIn(0f, 1f),
                    width = w.coerceIn(0f, 1f),
                    height = h.coerceIn(0f, 1f),
                    frontal = f["frontal"] == true,
                    score = (f["score"] as? Number)?.toFloat() ?: 0f,
                )
            }
            return best
        }

        /**
         * Ground Control's hand as the hand leg's report: how many hands (0
         * or 1, the shown one) and its reading when the gesture holds up a
         * number of fingers. A hand whose gesture has no count is a hand
         * with no reading, like a hand the landmark stage could not judge.
         */
        fun handReport(hand: Map<*, *>?): Pair<Int, HandRead?> {
            if (hand == null) return 0 to null
            val fingers = (hand["fingers"] as? Number)?.toInt() ?: return 1 to null
            val gesture = hand["gesture"] as? String ?: "?"
            return 1 to HandRead(fingers, emptyList(), 0f, "ground control: $gesture")
        }
    }

    /** One look sent and not answered yet. */
    class Look(
        val id: Int,
        val sentAtNs: Long,
        val face: Boolean,
        val hands: Boolean,
        val swipes: Boolean = false,
        val uprightWidth: Int,
        val uprightHeight: Int,
    )

    @Volatile var faceIntervalNs = 0L
        private set
    @Volatile var handIntervalNs = 0L
        private set
    @Volatile var swipeIntervalNs = 0L
        private set
    @Volatile var swipesReady = false
        private set
    @Volatile var fallbackLocalSwipes = false
        private set

    private var nextId = 0
    private var inFlight: Look? = null
    private val swipeInFlight = ArrayDeque<Look>()
    private var timedOut = 0
    private var unnamedSinceNs = 0L
    private var lastFaceNs = 0L
    private var prewakeNv21: ByteArray? = null
    private var prewakeWidth = 0
    private var prewakeHeight = 0
    private var prewakeRotation = 0
    private var hasPrewake = false

    /**
     * Analyzer thread: a face look was answered. [faces] is whether it
     * found any face, also one cut off by the frame or turned away, and
     * [unnamed] whether Face Recognition has named nobody (see
     * [nobodyNamed]).
     */
    fun faceLook(faces: Boolean, unnamed: Boolean, now: Long) {
        if (!faces) return
        if (!unnamed) {
            unnamedSinceNs = 0L
        } else if (unnamedSinceNs == 0L || now - lastFaceNs > UNNAMED_GONE_NS) {
            unnamedSinceNs = now
        }
        lastFaceNs = now
    }

    /**
     * Analyzer thread. True while a face in view waits for its name and
     * the faster looks still apply.
     */
    fun hurried(now: Long): Boolean =
        unnamedSinceNs != 0L && now - unnamedSinceNs <= UNNAMED_SPRINT_NS &&
            now - lastFaceNs <= UNNAMED_GONE_NS

    /** Analyzer thread. True while a look waits for its answer. */
    fun busy(now: Long): Boolean {
        val look = inFlight ?: return false
        if (now - look.sentAtNs < ANSWER_TIMEOUT_NS) return true
        inFlight = null
        timedOut++
        return false
    }

    /** Looks that got no answer in time since the session started, for the log. */
    val unanswered: Int get() = timedOut

    fun setMaxLooks(
        face: Double?,
        hands: Double?,
        swipes: Double? = null,
        swipesSupported: Boolean = false,
        fallbackLocal: Boolean = false,
    ) {
        faceIntervalNs = if (face != null && face > 0) (1e9 / face).toLong() else 0L
        handIntervalNs = if (hands != null && hands > 0) (1e9 / hands).toLong() else 0L
        swipeIntervalNs = if (swipes != null && swipes > 0) (1e9 / swipes).toLong() else 0L
        swipesReady = swipesSupported
        fallbackLocalSwipes = fallbackLocal
        if (!swipesSupported) {
            swipeInFlight.clear()
        }
    }

    /** Analyzer thread. True while pipelined swipe frames hit backpressure. */
    fun swipeBusy(now: Long): Boolean {
        while (swipeInFlight.isNotEmpty() && now - swipeInFlight.first().sentAtNs >= ANSWER_TIMEOUT_NS) {
            swipeInFlight.removeFirst()
            timedOut++
        }
        return swipeInFlight.size >= MAX_SWIPE_IN_FLIGHT
    }

    /** Analyzer thread: copy raw NV21 bytes without encoding JPEG while idle (~0.08 ms). */
    fun cachePrewakeRaw(image: ImageProxy, rotation: Int) {
        try {
            prewakeNv21 = PluginCameraFrames.copy(image, true, prewakeNv21)
            prewakeWidth = image.width
            prewakeHeight = image.height
            prewakeRotation = rotation
            hasPrewake = true
        } catch (_: Exception) {
            hasPrewake = false
        }
    }

    /** Analyzer thread: drop a stale cached prewake frame when resuming within 1.8 s. */
    fun discardPrewake() {
        hasPrewake = false
    }

    /** Analyzer thread: encode the cached resting frame once a motion burst actually wakes. */
    fun prepareSwipePrewake(
        mirror: Boolean,
        sensitivity: Int,
        requireLooking: Boolean,
        now: Long,
    ): Map<String, Any>? {
        if (!hasPrewake || prewakeWidth <= 0 || prewakeHeight <= 0) return null
        val nv21 = prewakeNv21 ?: return null
        hasPrewake = false
        val started = System.nanoTime()
        val bytes = try {
            jpegOut.reset()
            YuvImage(nv21, ImageFormat.NV21, prewakeWidth, prewakeHeight, null)
                .compressToJpeg(Rect(0, 0, prewakeWidth, prewakeHeight), SWIPE_JPEG_QUALITY, jpegOut)
            jpegOut.toByteArray()
        } catch (e: Exception) {
            android.util.Log.w("GroundControlVision", "prewake frame not encoded: $e")
            return null
        }
        val turned = prewakeRotation == 90 || prewakeRotation == 270
        val look = Look(
            id = ++nextId,
            sentAtNs = now,
            face = false,
            hands = false,
            swipes = true,
            uprightWidth = if (turned) prewakeHeight else prewakeWidth,
            uprightHeight = if (turned) prewakeWidth else prewakeHeight,
        )
        swipeInFlight.addLast(look)
        val encodeMs = Math.round((System.nanoTime() - started) / 1e5) / 10.0
        return mapOf(
            "vision" to bytes,
            "id" to look.id,
            "rotation" to prewakeRotation,
            "want" to listOf("swipes"),
            "encode_ms" to encodeMs,
            "burst_start" to true,
            "prewake" to true,
            "mirror" to mirror,
            "sensitivity" to sensitivity,
            "require_looking" to requireLooking,
        )
    }

    /** Analyzer thread: encode one pipelined 15 fps 640x480 air-swipe burst frame. */
    fun prepareSwipe(
        image: ImageProxy,
        burstStart: Boolean,
        mirror: Boolean,
        sensitivity: Int,
        requireLooking: Boolean,
        now: Long,
    ): Map<String, Any>? {
        val started = System.nanoTime()
        val bytes = try {
            val nv21 = PluginCameraFrames.copy(image, true, nv21Scratch).also { nv21Scratch = it }
            jpegOut.reset()
            YuvImage(nv21, ImageFormat.NV21, image.width, image.height, null)
                .compressToJpeg(Rect(0, 0, image.width, image.height), SWIPE_JPEG_QUALITY, jpegOut)
            jpegOut.toByteArray()
        } catch (e: Exception) {
            android.util.Log.w("GroundControlVision", "swipe frame not encoded: $e")
            return null
        }
        val rotation = CameraRotation.of(image)
        val turned = rotation == 90 || rotation == 270
        val look = Look(
            id = ++nextId,
            sentAtNs = now,
            face = false,
            hands = false,
            swipes = true,
            uprightWidth = if (turned) image.height else image.width,
            uprightHeight = if (turned) image.width else image.height,
        )
        swipeInFlight.addLast(look)
        val encodeMs = Math.round((System.nanoTime() - started) / 1e5) / 10.0
        return mapOf(
            "vision" to bytes,
            "id" to look.id,
            "rotation" to rotation,
            "want" to listOf("swipes"),
            "encode_ms" to encodeMs,
            "burst_start" to burstStart,
            "prewake" to false,
            "mirror" to mirror,
            "sensitivity" to sensitivity,
            "require_looking" to requireLooking,
        )
    }

    private var nv21Scratch: ByteArray? = null
    private val jpegOut = ByteArrayOutputStream(48 * 1024)

    /**
     * Analyzer thread: encode [image] for a look and say which. Returns the
     * event for the Dart side, or null when the frame can't be encoded.
     */
    fun prepare(image: ImageProxy, face: Boolean, hands: Boolean, now: Long): Map<String, Any>? {
        val started = System.nanoTime()
        val bytes = try {
            val nv21 = PluginCameraFrames.copy(image, true, nv21Scratch).also { nv21Scratch = it }
            jpegOut.reset()
            YuvImage(nv21, ImageFormat.NV21, image.width, image.height, null)
                .compressToJpeg(Rect(0, 0, image.width, image.height), JPEG_QUALITY, jpegOut)
            jpegOut.toByteArray()
        } catch (e: Exception) {
            android.util.Log.w("GroundControlVision", "frame not encoded: $e")
            return null
        }
        val rotation = CameraRotation.of(image)
        val turned = rotation == 90 || rotation == 270
        val look = Look(
            id = ++nextId,
            sentAtNs = now,
            face = face,
            hands = hands,
            uprightWidth = if (turned) image.height else image.width,
            uprightHeight = if (turned) image.width else image.height,
        )
        inFlight = look
        val want = buildList {
            if (face) add("face")
            if (hands) add("hands")
        }
        // How long the frame took to encode, for the vision session on Ground Control.
        val encodeMs = Math.round((System.nanoTime() - started) / 1e5) / 10.0
        return mapOf("vision" to bytes, "id" to look.id, "rotation" to rotation, "want" to want, "encode_ms" to encodeMs)
    }

    /** Analyzer thread: the look [id] was answered or failed. The look, or null when it is not waiting. */
    fun answered(id: Int): Look? {
        val look = inFlight
        if (look != null && look.id == id) {
            inFlight = null
            return look
        }
        val idx = swipeInFlight.indexOfFirst { it.id == id }
        if (idx >= 0) {
            return swipeInFlight.removeAt(idx)
        }
        return null
    }

    /** Analyzer thread: forget any look in flight, for a new session or a reset gate. */
    fun reset() {
        inFlight = null
        swipeInFlight.clear()
        hasPrewake = false
        timedOut = 0
        unnamedSinceNs = 0L
        lastFaceNs = 0L
    }
}
