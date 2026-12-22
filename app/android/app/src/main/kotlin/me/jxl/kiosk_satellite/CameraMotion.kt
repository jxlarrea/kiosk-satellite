package me.jxl.kiosk_satellite

import android.content.Context
import android.graphics.Bitmap
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CaptureRequest
import android.hardware.display.DisplayManager
import android.view.Surface
import android.view.WindowManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.camera2.interop.Camera2Interop
import androidx.camera.camera2.interop.ExperimentalCamera2Interop
import androidx.camera.core.CameraInfo
import androidx.camera.core.CameraState
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import android.util.Size
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import me.jxl.kiosk_satellite.plugins.PluginCameraFrames
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.roundToInt

private const val VISION_ACTIVITY_CELLS = 4

internal fun isVisionActivity(changedCells: Int, illumination: Boolean): Boolean =
    changedCells >= VISION_ACTIVITY_CELLS && !illumination

/** A frame darker than this on average, out of 255, is a dark room: someone
 *  standing in it changes too few cells to open the vision gate. A Tab S8's
 *  front camera gave 5 to 13 with the lights off and 68 and more with one
 *  lamp on. */
internal const val DARK_FRAME_MEAN = 40

/** Look for faces in the dark: how far apart the face looks are that go to
 *  Ground Control with nothing moving. */
internal const val DARK_LOOK_INTERVAL_NS = 1_000_000_000L

/**
 * Look for faces in the dark: whether a face look is due with no activity
 * on the grid. The motion gate needs four changed cells, which a person
 * standing in a nearly black frame does not give, so the kiosk never looked
 * at someone waiting in front of it in the dark until they moved a hand
 * past the camera. [frameMean] is the grid's average, negative before the
 * first frame.
 */
internal fun darkLookDue(enabled: Boolean, frameMean: Int, sinceLastLookNs: Long): Boolean =
    enabled && frameMean in 0 until DARK_FRAME_MEAN && sinceLastLookNs >= DARK_LOOK_INTERVAL_NS

/**
 * Camera motion detection that stays cheap enough to leave running.
 *
 * The whole design is about doing almost nothing per frame. Fully Kiosk pulls
 * full-resolution preview frames and diffs them as RGB bitmaps at the camera's
 * native rate; this instead:
 *
 *  - asks CameraX for the smallest analysis resolution the device offers and
 *    reads only the Y (luminance) plane of the YUV frame, so there is no bitmap
 *    allocation and no color conversion at all;
 *  - throttles to a configurable frame rate (default a couple per second) by
 *    dropping every frame that arrives before the next slot is due;
 *  - reduces each processed frame to a small grid of sparsely-sampled cell
 *    averages and diffs that against the previous grid — a few hundred byte
 *    reads, not a per-pixel sweep.
 *
 * Dark rooms get two extra measures, both still cheap. Each cell learns its
 * own frame-to-frame jitter (a sigma-delta noise model) and flags change at a
 * multiple of it, so the few-count deltas a dim scene produces are detectable
 * without lowering the bright-room bar into sensor noise. And AE is asked for
 * the slowest frame-rate range the sensor offers, trading frame rate nobody
 * needs (analysis is throttled far below it) for longer exposures, which means
 * more photons per frame instead of cranked gain.
 *
 * Lighting is rejected on two levels. Each cell is thresholded on its
 * deviation from the frame's MEAN delta, not its raw delta: a light change
 * plus the AE compensation that follows it is, to first order, a uniform
 * shift of the whole grid, and subtracting the mean removes it — a body is a
 * localized departure from whatever the global shift is. (This matters with
 * the camera running across screensaver transitions: the raw transition is
 * monotone, but half a second later AE has partially re-exposed, and
 * screen-lit cells darkening while AE lifts the rest arrives mixed-sign —
 * shaped exactly like a body.) What the mean cannot absorb — light landing
 * unevenly, a lamp reaching only half the room — is caught by the raw-delta
 * sign veto: same-signed raw change is illumination, while a frame-diff of a
 * moving body has both signs at once.
 *
 * Only a "motion" tick ever crosses the channel, rate-limited to one per second.
 * The Dart side decides what motion means (waking the screensaver); the camera
 * is bound only while something is listening, and [onCancel] frees it.
 *
 * The camera is shared with [DeviceCamera]: an ImageCapture use case is
 * pre-bound into this session so a Home Assistant snapshot rides it instead
 * of contending for the sensor (see DeviceCamera for why pre-binding, not
 * on-demand binding, is the part that matters).
 */
class CameraMotion(
    private val context: Context,
    messenger: BinaryMessenger,
    private val deviceCamera: DeviceCamera? = null,
) : EventChannel.StreamHandler {
    companion object {
        const val CHANNEL = "kiosk_satellite/motion"
        const val CONTROL_CHANNEL = "kiosk_satellite/motion/control"
        private const val TAG = "CameraMotion"

        // The analysis grid. Coarse on purpose: presence is a whole-body change
        // across the frame, not a pixel edge. 16x12 keeps the aspect roughly 4:3.
        private const val GRID_W = 16
        private const val GRID_H = 12
        private const val CELLS = GRID_W * GRID_H

        // Samples per cell per axis (so SAMPLES*SAMPLES reads per cell). Sparse:
        // a cell average from 4 points is stable enough at this grid size.
        private const val SAMPLES = 2

        // Per-cell change thresholds (0..255 luminance). A cell counts as
        // "changed" when its average moves by NOISE_K times its own observed
        // frame-to-frame jitter, clamped to this band. The ceiling matches the
        // old fixed delta so bright rooms behave as before; the floor keeps a
        // dark scene's tiny-but-real deltas detectable without dropping into
        // per-sample quantization noise.
        private const val THRESHOLD_FLOOR = 4f
        private const val THRESHOLD_CEILING = 16f
        private const val NOISE_K = 4f

        // EMA rate of the per-cell jitter estimate; only quiet cells feed it.
        // At ~2 processed fps this settles in a handful of seconds.
        private const val NOISE_ALPHA = 0.08f

        // First threshold is the ceiling (old behavior) until jitter is learned.
        private const val INITIAL_NOISE = THRESHOLD_CEILING / NOISE_K

        // Illumination veto: when SAME_SIGN_PERCENT of the changed cells moved
        // in the same direction, the cause is lighting, not a body. Light is
        // monotone within a frame (a lamp toggling, AE hunting, a monitor or
        // the screensaver lighting the room differently brightens or darkens
        // everything it reaches), while a frame-diff of a moving body has both
        // signs at once: its leading edge gains what the space it left loses.
        // Measured on device: reflected monitor flicker in a 1 lux room flags
        // 30..90 percent of the grid at exactly 100 percent sign purity.
        // VETO_MIN_CELLS keeps small counts out of the rule, where purity is
        // likely by chance.
        private const val SAME_SIGN_PERCENT = 85
        private const val VETO_MIN_CELLS = 12

        // CameraMetadata.CONTROL_AE_MODE_ON_LOW_LIGHT_BOOST_BRIGHTNESS_PRIORITY,
        // spelled as a literal so this compiles against pre-35 SDKs.
        private const val AE_MODE_LOW_LIGHT_BOOST = 6

        // The exposure-hunt fallback (issue #164). Some vendor auto-exposure
        // loops never converge once the slow fps range below is requested:
        // the Galaxy Tab S6 Lite's LIMITED front camera oscillates exposure
        // forever, which pins a core in the camera HAL for as long as the
        // camera is bound. The analyzer sees that clearly, as an endless run
        // of frames whose change is global and same-signed (the illumination
        // veto) with no local structure at all, something no real scene
        // sustains for this long: a body is local, a slide change or lamp is
        // over in a frame or two, and even a flickering TV lands only
        // veto-shaped frames interleaved with quiet ones as the flicker
        // beats against the analysis rate. HUNT_FRAMES consecutive hits
        // (about 10 s at the default 2 fps) escalates the aeLevel ladder
        // and restarts the session; hardware level is deliberately not
        // the trigger, because healthy LIMITED cameras (the Tab S8's front
        // one among them) benefit from the long exposures.
        private const val HUNT_FRAMES = 20

        // A hunting frame has essentially no mean-relative change: AE gain
        // moves every cell together and the mean subtraction absorbs it.
        private const val HUNT_MAX_LOCAL_CELLS = 3

        // Auto-exposure settles over the first frames after the camera opens and
        // swings luminance globally; skip them so it does not read as motion.
        private const val WARMUP_FRAMES = 3

        private const val EMIT_INTERVAL_NS = 1_000_000_000L // rate-limit: 1/s

        // The vision inference gate (issue #304, shared by the face and
        // the palm detector). The models are the one expensive thing in
        // this class, and most kiosks are low-powered devices already
        // running a wake word engine, so they must not run per frame in
        // an empty room. The motion grid is the trigger: it costs a few
        // hundred byte reads and already knows whether anything in the
        // frame changed. The detectors run only while (a) the grid saw a
        // real, non-lighting change within the window, (b) one of them
        // found its subject within the window (a viewer sitting still
        // keeps it alive, so Postpone on face works for someone reading
        // the dashboard, and a hand held up keeps being measured), or
        // (c) the camera opened within the window, for whoever is already
        // standing there. Between those, an idle room costs no inference
        // at all. On top, runs are capped at VISION_MIN_INTERVAL_NS apart
        // no matter the configured frame rate, and paced further by the
        // measured cost of a run (both models' when both are wanted) so
        // inference never takes more than about 1/VISION_DUTY of one core
        // while the gate is open: 0.5 s on a Tab S8 (a few ms per run),
        // about 0.9 s on an Echo Show 8 (180 ms per face run on its armv7
        // cores). A fifth of a core is the balance between cost and a
        // wake-up that still feels immediate.
        private const val VISION_ACTIVITY_WINDOW_NS = 3_000_000_000L
        private const val VISION_MIN_INTERVAL_NS = 500_000_000L
        private const val ENROLL_INTERVAL_NS = 250_000_000L
        private const val VISION_DUTY = 5L

        // While a raised hand is being timed, the pace tightens: for the
        // first PALM_SPRINT_NS of a presence (the longest hold plus a
        // margin) runs go back to back (PALM_SPRINT_DUTY, one core, at
        // the analyzer's own frame slot of 0.5 s), then settle at
        // PALM_ACTIVE_DUTY (half a core) while the hand stays up, since
        // the mapping has fired by then and only the presence's end is
        // being watched. A gesture should land a beat after its hold,
        // not two paced runs later (2.3 s each on an Echo Show 8).
        private const val PALM_SPRINT_DUTY = 1L
        private const val PALM_SPRINT_NS = 3_500_000_000L
        private const val PALM_ACTIVE_DUTY = 2L

        // A presence is dated from the start of the entry that brought
        // the hand up (the first large grid change after a quiet spell of
        // PALM_ENTRY_GAP_NS) when the first sighting follows within
        // PALM_BACKDATE_NS of that start: the hand was up from then, the
        // detector just took a frame or two to commit, and the hold
        // should not pay for that.
        // The analyzer's frame slot while hands are wanted (see onListen).
        // The hand tracker accepts at most four frames a second, so sampling
        // the motion grid between those frames only adds camera work.
        private const val PALM_FRAME_SLOT_NS = 250_000_000L

        private const val PALM_ENTRY_GAP_NS = 1_500_000_000L
        private const val PALM_BACKDATE_NS = 3_000_000_000L


        // Adaptive exposure while faces or hands are wanted: a front
        // camera meters the whole room and left the analysis frames at a
        // tenth of full scale in a lit bedroom, while a fixed two stops
        // over-exposed them (and the snapshots) once every light was on.
        // The frame's own mean luminance (the grid's average) steers the
        // camera's exposure compensation a step at a time, between no
        // compensation and what the camera offers, checked this often.
        // Faces need it as much as hands do (issue #1739): a tablet whose
        // auto exposure settles on a frame near black in a lit room gives
        // the face model nothing to find. Motion alone is left at the
        // camera's own exposure, since the grid's noise model already
        // works on dark frames.
        private const val EXPOSURE_CHECK_NS = 2_000_000_000L
        private const val EXPOSURE_DARK = 60
        private const val EXPOSURE_BRIGHT = 150

        // Exposure steps written to App Logs per session. A light that
        // keeps crossing the thresholds must not fill the journal.
        private const val EXPOSURE_RECORD_LIMIT = 8
        private const val EXPOSURE_LIMIT_CHECKS = 3

        // A hand coming up changes 11 to 46 of the grid's 192 cells in
        // one frame (measured on an Echo Show 8, arm's length to a few
        // steps away), against the 1 to 5 of someone shifting in place.
        // A change this size pulls one run forward instead of waiting
        // out the paced interval, so the first sighting lands within a
        // frame of the hand; one such run per paced interval keeps the
        // cost bounded under continuous large motion (at most twice the
        // duty).
        private const val BURST_CELLS = 8
        private const val BURST_MAGNITUDE = 5f

        // The fast pace also holds this long after a large change (see
        // BURST_CELLS): a hand that came up but was missed on its first
        // look (mid-rise, blurred) gets its second within a second.
        private const val PALM_ENTRY_NS = 2_500_000_000L

        // A shown count has its fingers up: the hand's wrist-to-knuckle line
        // within this many degrees of vertical in the frame.
        private const val HAND_UPRIGHT_MAX_DEG = 45f

        // How often frames are offered to the hand tracker (see analyze).
        private const val HAND_FEED_TRACKED_NS = 250_000_000L
        private const val HAND_FEED_IDLE_NS = 500_000_000L


        // A raised-hand count that differs from the one being timed is
        // accepted after this many consecutive runs. One run's flicker
        // (a phantom second hand, a hand half out of the crop) would
        // otherwise restart the hold and fire the action again.
        private const val PALM_COUNT_RUNS = 2

        // How long after the last sighting the detector keeps its
        private const val PALM_TRACK_LINGER_NS = 5_000_000_000L

        // A hand the palm detector misses for a few runs is still there:
        // on a dim, wide-angle frame the model's score for a hand held
        // still swings between 0.2 and 0.98 from one run to the next
        // (measured on an Echo Show 8 under a night light), so the
        // presence being timed keeps counting through a gap of a few
        // missed runs, and only a longer absence ends it. The gap is
        // measured in run slots (PALM_GRACE_RUNS of the paced interval,
        // about a second while a hand is tracked) with this floor for
        // fast devices.
        private const val PALM_GRACE_NS = 1_500_000_000L
        private const val PALM_GRACE_RUNS = 4L

        // Backstop for a CameraX init that never resolves (a wedged camera
        // service; a Galaxy Tab A took 20s+ in issue #271): the Dart side
        // must hear an error and own the retry, not wait forever on a
        // listener that will never run. Mirrors DeviceCamera's backstop.
        private const val PROVIDER_TIMEOUT_MS = 20_000L

        // The frame watchdog (issues #271 and #349). Frames are the ground
        // truth for session health: a live camera delivers them regardless
        // of scene or lighting, so a bound session this long without one
        // is dead whatever the panel is doing. Dark panel: One UI 11
        // (Galaxy Tab A 10.1) closes the capture session seconds after the
        // panel powers off - the camera foreground service type
        // notwithstanding - and surfaces no CameraState error, so the
        // observer in start() never hears; motion can never wake the
        // dark panel. Lit panel: the same generation refused the reopen
        // the Dart side issues at wake (the blind-bind restart) when it
        // raced the app's own return to the foreground, and a policy
        // refusal parks CameraX in PENDING_OPEN with no error and no
        // availability callback to ever follow, so the session sat
        // silently dead for the rest of the day (#349). Either way the
        // Dart side hears a stream error and owns the rebind. The
        // threshold is 5x the slowest analysis interval (0.5 fps = 2s
        // between frames).
        private const val SUSPEND_CHECK_MS = 5_000L
        private const val SUSPEND_AFTER_MS = 10_000L

        // The camera preview (discussion #371): while a preview window is
        // open (showPreview on the control channel), the analyzed frames
        // are also encoded as small JPEGs and emitted for the Dart side
        // to draw. Every camera frame is eligible, not just the analysis
        // slots (2 a second by default would be a slideshow), capped at
        // PREVIEW_MIN_INTERVAL_NS apart and paced by the encoding's own
        // cost so it never takes more than about 1/PREVIEW_DUTY of the
        // analyzer's core: a 640x480 frame encodes in a few ms on a Tab
        // S8 and in a few tens of ms on an Echo Show 8, so the fast
        // device gets ten frames a second and the slow one about eight.
        // The window is seconds long, so the budget is generous.
        private const val PREVIEW_MIN_INTERVAL_NS = 100_000_000L
        private const val PREVIEW_DUTY = 3L
        private const val PREVIEW_JPEG_QUALITY = 70

        // Frontal-gaze gating and not-looking snooze for Compass camera air swipes.
        private const val AIR_LOOKING_HOLD_NS = 3_200_000_000L
        private const val AIR_SNOOZE_RECHECK_NS = 950_000_000L
        private const val AIR_SNOOZE_QUIET_RESET_NS = 2_200_000_000L
        private const val AIR_PENDING_REMOTE_NS = 320_000_000L
        private const val AIR_FRONTAL_TURN_MAX = 0.46f
        private const val AIR_GAZE_MIN_WIDTH = 0.055f
    }

    private val eventChannel = EventChannel(messenger, CHANNEL)

    /** The pause control (see [paused]): a method channel beside the
     *  event stream, so a running session can be idled and woken without
     *  a rebind. */
    private val controlChannel = MethodChannel(messenger, CONTROL_CHANNEL)
    private val mainHandler = Handler(Looper.getMainLooper())

    /** A voice interaction is running (the wake word was heard, until
     *  the page resumes wake detection): the camera stays bound, the
     *  grid keeps its baseline, but nothing is emitted and no model
     *  runs. Someone talking at the satellite is neither the motion the
     *  screensaver wakes for, nor a face to dismiss it, nor a hand
     *  showing fingers, and the turn itself needs the cores. Set from
     *  the main thread (the control channel and onListen), read on
     *  [analysisExecutor]. */
    @Volatile private var paused = false

    /** Lockdown Mode or kiosk mode's Disable Gestures holds the finger
     *  gestures: a session set up for hands keeps its frame rate and
     *  analysis size but looks for no hand, here or on Ground Control.
     *  Lifting it is instant, with no rebind. Set from the main thread,
     *  read on [analysisExecutor]. */
    @Volatile private var handsHeld = false

    private val rtspChannel = MethodChannel(messenger, "kiosk_satellite/camera/rtsp")
    private var rtsp: CameraRtspServer? = null
    private var onvifDiscovery: CameraOnvifDiscovery? = null
    private var onvifMulticastLock: ManagedMulticastLock? = null
    private var onvifDiscoveryError: String? = null
    // Motion events for ONVIF clients (issue #1098): kept here, outside the
    // stream config, so they reach each new listener without restarting it.
    private var onvifService: CameraOnvifService? = null
    private var onvifEvents = false
    private var onvifMotion = false
    private var rtspAudio: RtspAudioEncoder? = null
    private var rtspEncoder: CameraRtspEncoder? = null
    private var rtspConfig: Map<*, *> = emptyMap<Any, Any>()
    private var rtspError: String? = null
    private var rtspGeneration = 0
    @Volatile private var diagnosticSession = CameraDiagnostics.session("camera")
    private var listenerSession = CameraDiagnostics.session("rtsp")
    private val capturePolicy = CameraCapturePolicy()
    private val legacyAnalysis by lazy { CameraLegacyAnalysis.of(context) }
    private var captureCameraId: String? = null
    private var closingCamera: CameraInfo? = null
    private var closingEncoder: CameraRtspEncoder? = null
    private var previewAnalysis: CameraPreviewAnalysis? = null
    private var closingPreviewAnalysis: CameraPreviewAnalysis? = null
    private var boundRtsp = false
    private var boundRtspServer: CameraRtspServer? = null
    private var boundVideoConfig: Map<*, *>? = null

    /** The size, rate and bitrate an intercom call asked for, null when no
     *  call is sending. Dart stops RTSP for the length of such a call, but a
     *  session handing over can briefly have both on one encoder. */
    private var boundIntercom: Map<*, *>? = null
    private val boundVideo: Boolean get() = boundRtsp || boundIntercom != null
    private var cancelPending: Runnable? = null
    private var boundArguments: Map<*, *>? = null
    private var disposed = false
    @Volatile private var listenGeneration = 0
    // The analyzer forwards to the current listener even when a motion policy
    // change replaces Dart's subscription while the video surface stays bound.
    private val sessionSink = object : EventChannel.EventSink {
        override fun success(event: Any?) { activeSink?.success(event) }
        override fun error(code: String, message: String?, details: Any?) {
            CameraDiagnostics.record(diagnosticSession, "failure", message ?: code, failure = true)
            rtsp?.fail(message ?: "Camera unavailable")
            activeSink?.error(code, message, details)
        }
        override fun endOfStream() { activeSink?.endOfStream() }
    }
    private var provider: ProcessCameraProvider? = null
    private var analysis: ImageAnalysis? = null
    private val analysisExecutor = Executors.newSingleThreadExecutor()

    /**
     * Runs [block] on the analyzer thread, or drops it once [dispose] has
     * shut that thread down. MediaPipe delivers a hand result on a thread
     * of its own a little after the frame went in, and the last result
     * can land after the shutdown; an executor rejection there is
     * uncaught and takes the process down.
     */
    private fun onAnalysis(block: () -> Unit) {
        try {
            analysisExecutor.execute(block)
        } catch (e: RejectedExecutionException) {
            Log.d(TAG, "analysis work dropped after dispose")
        }
    }
    private var lifecycle: CameraLifecycle? = null

    /** Guards the async camera-ready callback: bumped by every listen and
     *  cancel (main thread only), so a callback from a session that was
     *  cancelled while the provider future was still resolving does not
     *  bind a camera nothing will ever release. */
    @Volatile private var session = 0

    /** Target for the pre-bound snapshot capture, from the listen args
     *  (the Camera settings' resolution tier). Main thread only. */
    private var snapshotTarget: Size? = null

    // Analyzer state (touched only on analysisExecutor).
    private var prevGrid: IntArray? = null
    private var noiseGrid: FloatArray? = null
    private var frameCount = 0
    private var lastProcessedNs = 0L
    private var lastEmitNs = 0L
    private var frameIntervalNs = 0L
    private var minChangedCells = 1

    /** Extra blindness after the stream starts (discussion #159), on top of
     *  [WARMUP_FRAMES]. Hardware with a pop-up camera sweeps the lens through
     *  the scene as the motor deploys it, which is a genuine both-signed
     *  change no lighting veto can reject; the frames are still tracked as
     *  the baseline, they just do not count as motion and never train the
     *  noise model. Nanosecond deadline, armed by the first frame so it
     *  measures from when the camera really started producing. */
    private var startDelayNs = 0L
    private var analyzeFromNs = 0L

    /** Requested processing rate, kept for AE fps-range selection. Main
     *  thread only. */
    private var requestedFps = 2.0

    /** Whether an AE fps-range request is in force on the bound session,
     *  so the hunt detector only ever arms while there is a request left
     *  to escalate away from. Written on the main thread at bind, read on
     *  [analysisExecutor]. */
    @Volatile private var slowAeApplied = false

    /** The hunt fallback's escalation ladder for the current listen
     *  (issue #164). 0: the slowest range the sensor offers, usually wide
     *  ([7,30]), best in the dark. 1: the lowest FIXED range ([15,15]):
     *  a pinned rate keeps the camera pipeline as cheap as the slow range
     *  did — on the Tab S6 Lite the full-rate pipeline alone is the 100%
     *  CPU, so the first fallback's restart to default exposure was the
     *  cure causing the disease — while taking away the rate freedom the
     *  hunt oscillated in. 2: the same pinned range with the detector
     *  disarmed, the end of the ladder; default exposure never returns.
     *  Main thread only. */
    private var aeLevel = 0

    /** Consecutive hunting-shaped frames (see [HUNT_FRAMES]); analyzer
     *  state like [prevGrid]. */
    private var huntStreak = 0

    /** What the current listen bound, kept so the hunt fallback can rebuild
     *  the same session without the slow AE range. Main thread only. */
    private var activeFacing: CameraSelector? = null
    private var activeSink: EventChannel.EventSink? = null

    /** When the analyzer last received a frame (delivery, not the fps
     *  gate), for the screen-off suspension watchdog. Written on
     *  [analysisExecutor], read on the main thread. */
    @Volatile private var lastFrameAtMs = 0L

    /** A HAL1 camera's analysis stream stops between analyzed frames (see
     *  [LegacyStreamPause]). Whether the bound session's camera is one,
     *  set at bind and read on [analysisExecutor]. The lead, analyzer
     *  state. The session's restart and when its stream first stopped or
     *  last restarted, main thread only. When a restart is still waiting
     *  for its first frame, written on the main thread and read on
     *  [analysisExecutor]. */
    @Volatile private var legacyStream = false
    private var streamPause = LegacyStreamPause()
    private var streamRestart: Runnable? = null
    private var streamRestartedAtMs = 0L
    @Volatile private var streamRestartNs = 0L

    /** Face detection (issue #304) and hand detection (the Raise a hand
     *  gesture): each built on the first analyzed frame that asks for it
     *  and kept for the handler's lifetime (the models are megabytes;
     *  reloading them per screensaver session buys nothing). Touched
     *  only on [analysisExecutor]. */
    private var faceDetector: FaceDetector? = null
    private var handTracker: HandTracker? = null
    private var airSwipeTracker: AirSwipeTracker? = null

    /**
     * Vision Match: the face looks go to Ground Control instead of
     * [faceDetector], the hand looks instead of [handTracker], each by its
     * own switch (see [GroundControlVision]). Set at bind time like the
     * other legs.
     */
    @Volatile private var remoteFaces = false

    /** Look for faces in the dark (see [darkLookDue]): a session option. */
    @Volatile private var darkLooks = false

    /** The grid's average brightness in the last analyzed frame, out of
     *  255, or -1 before the first one. Read by [nudgeVision] for the Dart
     *  side, which asks whether the room is dark. */
    @Volatile private var frameMean = -1

    /** Until when the vision gate is held open from outside (see
     *  [nudgeVision]), in [System.nanoTime]. */
    @Volatile private var nudgeUntilNs = 0L
    @Volatile private var remoteHands = false
    @Volatile private var remoteAirSwipes = false

    /**
     * Face Recognition's guided capture: while it runs, a frame goes to
     * Ground Control every [ENROLL_INTERVAL_NS] whatever moves, one waiting
     * at a time, and nothing else is analyzed.
     */
    @Volatile private var enrollFrames = false
    private var lastEnrollNs = 0L
    private val groundControl = GroundControlVision()

    /** What this listen wants emitted: motion ticks, face sightings,
     *  raised hands, any mix. Set in onListen before the bind, read on
     *  [analysisExecutor]. The frame analysis itself always runs (its
     *  exposure-hunt watchdog guards the CPU either way); only the
     *  emissions are gated. */
    @Volatile private var motionWanted = true
    @Volatile private var facesWanted = false
    @Volatile private var palmsWanted = false

    /** Whether hands are judged by the landmark stage and reported with
     *  their finger count (the Show N fingers gesture). Implies palms. */
    @Volatile private var fingersWanted = false

    /** Streaming directional air-swipe navigation for Compass: runs Online
     *  TSM-MobileNetV2 in short 15 fps bursts only when the motion grid sees
     *  local movement and idles at zero cost otherwise. */
    @Volatile private var airSwipeWanted = false
    @Volatile private var airSwipeHeld = false
    @Volatile private var airSwipeSensitivity = 50
    @Volatile private var airSwipeRequireLooking = true
    private var airSwipeActiveUntilNs = 0L
    private var lastAirSwipeFeedNs = 0L
    private var lastAirWakeCheckNs = 0L
    private var lastAirPrewakeCacheNs = 0L
    private var airWakeReady = false
    private var airWakePrev = IntArray(CELLS)
    private var airWakeCurr = IntArray(CELLS)
    private var airCropU = 0.5f
    private var airCropV = 0.5f
    private var airCropSide = 1.0f
    private var airLookingUntilNs = 0L
    private var airNotLookingSnoozeActive = false
    private var lastAirGazeCheckNs = 0L
    private var lastAirSnoozeProbeNs = 0L
    private var lastAirWakeMotionNs = 0L
    private var airBurstFrames = 0
    private var airBurstPendingStart = false
    private var airRemoteQuietStreak = 0
    private var lastRemoteSwipeSentNs = 0L
    private var pendingAirSwipeDir: String? = null
    private var pendingAirSwipeAtNs = 0L
    private var lastFaceU = 0.5f
    private var lastFaceV = 0.5f
    private var lastFaceWidth = 0f
    private var lastFaceAtNs = 0L

    /** Bumped per presence, so a hold timer from an ended presence
     *  reports nothing. Analyzer state, read on the main thread. */
    @Volatile private var presenceId = 0

    /** Smallest face worth reporting, relative to the frame's longer side
     *  (the Dart side maps the sensitivity slider to it). */
    @Volatile private var faceMinWidth = 0.1f

    /** Face sightings get their own 1/s rate limit, independent of motion's. */
    private var lastFaceEmitNs = 0L

    /** Whether the last face position reported was a face, so a run that
     *  finds none reports it gone once. Analyzer state. */
    private var facePositionShown = false

    /** The camera preview (see [PREVIEW_MIN_INTERVAL_NS]): whether the
     *  session was bound with it in mind (the analysis stream is sized
     *  up for it), until when the window is open (set on the main thread
     *  by the control channel, read on the analyzer), when a frame was
     *  last emitted and the paced interval to the next. Whether the bound
     *  camera faces the person, so the Dart side mirrors the view. */
    @Volatile private var previewWanted = false

    /** The analysis size a plugin holding the camera asked for, or null
     *  when none does. Its frames go to [PluginCameraFrames] as they
     *  arrive, paced by the plugin bridge. Set in onListen like the legs
     *  above. */
    @Volatile private var pluginFrames: Size? = null
    @Volatile private var previewUntilNs = 0L
    private var lastPreviewNs = 0L
    private var previewIntervalNs = PREVIEW_MIN_INTERVAL_NS
    @Volatile private var boundFront = true

    /** The vision inference gate (see [VISION_ACTIVITY_WINDOW_NS]): when
     *  the grid last saw a real change, when the detectors last ran, when
     *  one last found its subject, and when analysis began. Analyzer
     *  state. */
    private var lastActivityNs = 0L
    private var lastVisionRunNs = 0L
    private var lastSightingNs = 0L
    private var firstAnalyzedNs = 0L

    /** The raised-hand presence being timed: how many hands, since when
     *  that count holds, since when any hand has been up, and when hands
     *  were last seen (see [PALM_GRACE_NS]). The Dart side turns the
     *  held times into the gesture's hold. Analyzer state. */
    private var palmCount = 0
    private var palmSinceNs = 0L
    private var presenceSinceNs = 0L
    private var lastPalmSeenNs = 0L

    /** The bound camera, for runtime exposure compensation; the current
     *  index and when it was last considered. */
    @Volatile private var boundCamera: androidx.camera.core.Camera? = null
    private var exposureIndex = 0
    private var lastExposureCheckNs = 0L

    /** Exposure steps recorded for this session (see
     *  [EXPOSURE_RECORD_LIMIT]) and the checks in a row that found a dark
     *  frame at the top of the range. Analyzer state, reset at bind. */
    private var exposureRecords = 0
    private var exposureDarkAtTop = 0

    /** A different count seen on the last run(s), and since when (see
     *  [PALM_COUNT_RUNS]). Analyzer state. */
    private var pendingCount = 0
    private var pendingRuns = 0
    private var pendingSinceNs = 0L

    /** The paced interval between vision runs as last computed, which
     *  sizes the palm grace (see [PALM_GRACE_RUNS]). Analyzer state. */
    private var visionIntervalNs = VISION_MIN_INTERVAL_NS

    /** How many analyzed frames apart the grid's two frames are (1 at
     *  the configured rate; more while hands raise the sampling rate),
     *  and the recent grids to compare against. Analyzer state. */
    private var gridStride = 1
    private val recentGrids = ArrayDeque<IntArray>()

    /** Whether a burst run (see [BURST_CELLS]) may be pulled forward
     *  before the next paced run, when the grid last changed by that
     *  much (see [PALM_ENTRY_NS]), and where: the changed cells' bounding
     *  box in upright-frame coordinates, the palm detector's hint for
     *  where to look. Analyzer state. */
    private var burstCredit = true
    private var lastBigChangeNs = 0L
    private var entryStartNs = 0L
    private var activityU = 0.5f
    private var activityV = 0.5f
    private var activitySize = 1f

    init {
        rtspChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "configure" -> configureRtsp(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>(), result)
                "status" -> result.success(rtspStatus())
                "audioCapture" -> {
                    setRtspAudio(call.arguments == true)
                    result.success(null)
                }
                "onvifEvents" -> {
                    val args = call.arguments as? Map<*, *>
                    onvifEvents = args?.get("enabled") == true
                    onvifMotion = args?.get("motion") == true
                    onvifService?.updateEvents(onvifEvents, onvifMotion)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        eventChannel.setStreamHandler(this)
        controlChannel.setMethodCallHandler(::onControlCall)
    }

    private fun configureRtsp(config: Map<*, *>, result: MethodChannel.Result) {
        if (config == rtspConfig && (config["enabled"] != true || rtsp?.listening == true)) {
            result.success(rtspStatus())
            return
        }
        val existing = rtsp
        if (existing?.listening == true && sameRtspVideoConfiguration(rtspConfig, config)) {
            rtspConfig = config
            if (boundRtsp) boundVideoConfig = config
            rtspEncoder?.updateOverlay(config["dateTime"] == true, config["dateTimeBackground"] == true,
                config["dateTime24h"] == true)
            result.success(rtspStatus())
            return
        }
        if (existing?.listening == true && config["enabled"] == true && sameRtspEndpoint(rtspConfig, config)) {
            setRtspAudio(false)
            if (boundRtsp) releaseCamera()
            capturePolicy.reset()
            rtspConfig = config
            rtspError = null
            existing.reconfigureVideo(
                (config["width"] as? Number)?.toInt() ?: 640,
                (config["height"] as? Number)?.toInt() ?: 480,
                (config["fps"] as? Number)?.toInt()?.coerceIn(5, 30) ?: 10,
                (config["bitrate"] as? Number)?.toInt()?.coerceIn(100_000, 8_000_000) ?: 500_000,
            )
            CameraDiagnostics.record(listenerSession, "video settings", "video=${config["width"]}x${config["height"]}, listener retained")
            result.success(rtspStatus())
            return
        }
        setRtspAudio(false)
        val generation = ++rtspGeneration
        // Dart resends the configuration to every new Activity and at
        // startup. With streaming off and no listener, that changes
        // nothing and is not worth a log line.
        if (config["enabled"] == true || existing != null) {
            listenerSession = CameraDiagnostics.session("rtsp")
            CameraDiagnostics.record(listenerSession, "configure", "enabled=${config["enabled"]}, port=${config["port"]}, " +
                "video=${config["width"]}x${config["height"]}, fps=${config["fps"]}, bitrate=${config["bitrate"]}, " +
                "authentication=${config["auth"]}")
        }
        val listenerId = listenerSession
        stopOnvifDiscovery()
        rtsp?.close()
        rtsp = null
        onvifService = null
        if (config != rtspConfig) capturePolicy.reset()
        rtspConfig = config
        rtspError = null
        if (config["enabled"] != true) {
            result.success(rtspStatus())
            return
        }
        val auth = config["auth"] == true
        val user = config["username"] as? String ?: ""
        val password = config["password"] as? String ?: ""
        if (auth && (user.isBlank() || password.isEmpty())) {
            rtspError = "Set a streaming username and password to enable authentication."
            result.success(rtspStatus())
            return
        }
        fun bind(attempt: Int) {
            if (disposed || rtspGeneration != generation) {
                result.error("detached", "RTSP configuration was superseded.", null)
                return
            }
            try {
                val preferences = context.getSharedPreferences("camera_onvif", android.content.Context.MODE_PRIVATE)
                val deviceId = preferences.getString("device_id", null) ?: java.util.UUID.randomUUID().toString().also {
                    preferences.edit().putString("device_id", it).apply()
                }
                val deviceName = (config["name"] as? String)?.trim()?.takeIf { it.isNotEmpty() } ?: android.os.Build.MODEL
                val onvif = if (config["protocol"] == "onvif") CameraOnvifService(
                    (config["width"] as? Number)?.toInt() ?: 640,
                    (config["height"] as? Number)?.toInt() ?: 480,
                    (config["fps"] as? Number)?.toInt()?.coerceIn(5, 30) ?: 10,
                    (config["bitrate"] as? Number)?.toInt()?.coerceIn(100_000, 8_000_000) ?: 500_000,
                    config["audio"] == true, if (auth) user else null, password,
                    { android.util.Base64.encodeToString(it, android.util.Base64.NO_WRAP) },
                    { android.util.Base64.decode(it, android.util.Base64.DEFAULT) },
                    deviceId, context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: "",
                    deviceName = deviceName,
                    tls = config["tls"] == true,
                    h264Profile = preferences.getString("h264_profile", null) ?: "Baseline",
                    onH264Profile = { preferences.edit().putString("h264_profile", it).apply() },
                ) else null
                onvif?.updateEvents(onvifEvents, onvifMotion)
                onvifService = onvif
                val tls = if (config["tls"] == true) {
                    TlsMaterial.parse(config["certificate"] as? String ?: "", config["privateKey"] as? String ?: "").sslContext()
                } else null
                rtsp = CameraRtspServer(
                    (config["port"] as? Number)?.toInt()?.coerceIn(1024, 65535) ?: 8554,
                    if (auth) user else null, password,
                    { android.util.Base64.encodeToString(it, android.util.Base64.NO_WRAP) },
                    { wanted -> mainHandler.post {
                        if (!disposed) rtspChannel.invokeMethod("demand", wanted)
                    } },
                    { rtspEncoder?.keyFrame() },
                    { event, message, cause -> CameraDiagnostics.record(listenerId, event, message,
                        failure = cause != null, cause = cause) },
                    onvif = onvif,
                    snapshot = if (onvif != null) CameraOnvifSnapshot(if (auth) user else null, password,
                        { done -> onvifSnapshot(generation, done) }) else null,
                    tls = tls,
                    streamName = deviceName,
                    audioEnabled = config["audio"] == true,
                    onAudioDemand = { wanted -> mainHandler.post {
                        if (!disposed && rtspGeneration == generation) {
                            if (!wanted) setRtspAudio(false)
                            rtspChannel.invokeMethod("audioDemand", wanted)
                        }
                    } },
                )
                if (onvif != null) startOnvifDiscovery(deviceId, rtsp!!.localPort, deviceName, tls != null)
                rtspError = null
                CameraDiagnostics.record(listenerId, "listening", "port=${rtsp?.localPort}")
            } catch (e: Exception) {
                // Some Android sockets take a moment to release their port
                // after an authenticated viewer disconnects during a change.
                // Yield the UI thread and retry for at most 3.1 seconds.
                if ((e is java.net.BindException || e.message?.contains("EADDRINUSE") == true) && attempt < 5) {
                    rtspError = "Waiting for the RTSP port to be released."
                    CameraDiagnostics.record(listenerId, "port retry", "attempt=${attempt + 1}, delayMs=${100L shl attempt}: ${e.message}")
                    mainHandler.postDelayed({ bind(attempt + 1) }, 100L shl attempt)
                    return
                }
                rtspError = e.message ?: "Could not start the RTSP listener."
                Log.w(TAG, "RTSP: $rtspError")
                CameraDiagnostics.record(listenerId, "listener failure", rtspError!!, failure = true, cause = e)
            }
            result.success(rtspStatus())
        }
        bind(0)
    }

    /** One JPEG for the ONVIF snapshot URI (issue #1506). While a viewer
     *  streams, it is the next video frame, so the still matches the
     *  stream and the camera does no extra work. Otherwise Dart captures
     *  one, with the checks every snapshot goes through. Any thread. */
    private fun onvifSnapshot(generation: Int, done: (ByteArray?, String?) -> Unit) {
        mainHandler.post {
            val encoder = rtspEncoder
            when {
                disposed || rtspGeneration != generation -> done(null, "The camera stream is closed")
                encoder != null -> encoder.snapshot(done)
                else -> rtspChannel.invokeMethod("snapshot", null, object : MethodChannel.Result {
                    override fun success(result: Any?) {
                        val bytes = result as? ByteArray
                        if (bytes != null && bytes.isNotEmpty()) done(bytes, null) else done(null, "The camera returned no image")
                    }
                    override fun error(code: String, message: String?, details: Any?) = done(null, message ?: code)
                    override fun notImplemented() = done(null, "The app is not ready for snapshots")
                })
            }
        }
    }

    private fun startOnvifDiscovery(deviceId: String, port: Int, deviceName: String, tls: Boolean) {
        try {
            onvifMulticastLock = ManagedMulticastLock(context, "camera-onvif").apply { acquire() }
            onvifDiscovery = CameraOnvifDiscovery(deviceId, port, deviceName, tls).also { it.start() }
            onvifDiscoveryError = onvifDiscovery?.error
            if (onvifDiscoveryError != null) {
                onvifMulticastLock?.release()
                onvifMulticastLock = null
            }
        } catch (e: Exception) {
            stopOnvifDiscovery()
            onvifDiscoveryError = e.message ?: "Discovery unavailable. Connect using the ONVIF URL."
        }
    }

    private fun stopOnvifDiscovery() {
        onvifDiscovery?.close()
        onvifDiscovery = null
        onvifMulticastLock?.release()
        onvifMulticastLock = null
        onvifDiscoveryError = null
    }

    private fun setRtspAudio(enabled: Boolean) {
        if (!enabled) {
            MicRecorder.rtspAudioTap = null
            rtspAudio?.close()
            rtspAudio = null
            return
        }
        val server = rtsp ?: return
        if (rtspConfig["audio"] != true || !server.audioDemand || rtspAudio != null) return
        // The microphone grant may have arrived after the service reasons changed.
        KioskSatelliteService.ensureRunning(context)
        val encoder = RtspAudioEncoder { bytes, time -> server.audioFrame(bytes, time) }
        rtspAudio = encoder
        MicRecorder.rtspAudioTap = encoder::offer
    }

    private fun rtspStatus(): Map<String, Any?> = mapOf(
        "audioEnabled" to (rtspConfig["audio"] == true),
        "audioEncoding" to (rtspAudio?.codecName != null && rtspAudio?.error == null),
        "audioEncoder" to rtspAudio?.codecName,
        "audioError" to rtspAudio?.error,
        "audioFrames" to (rtspAudio?.frames ?: 0),
        "audioDroppedChunks" to (rtspAudio?.dropped ?: 0),
        "audioWorkerCpuMs" to ((rtspAudio?.workerCpuNs ?: 0) / 1_000_000.0),
        "listening" to (rtsp?.listening == true), "clients" to (rtsp?.clientCount ?: 0),
        "clientDetails" to (rtsp?.clientDetails ?: emptyList<Map<String, Any>>()),
        "encoding" to (rtspEncoder != null), "encoder" to rtspEncoder?.codecName,
        "resolution" to rtspEncoder?.actualSize, "softwareEncoder" to rtspEncoder?.software,
        "requestedResolution" to "${rtspConfig["width"] ?: 640}x${rtspConfig["height"] ?: 480}",
        "captureResolution" to rtspEncoder?.captureSize?.toString(),
        "resolutionFallback" to (rtspEncoder?.captureSize?.let {
            it.width != ((rtspConfig["width"] as? Number)?.toInt() ?: 640) ||
                it.height != ((rtspConfig["height"] as? Number)?.toInt() ?: 480)
        } ?: false),
        "cameraInput" to if (rtspEncoder != null) "SurfaceTexture" else null, "error" to (rtspError ?: rtsp?.error),
        "port" to (rtspConfig["port"] ?: 8554),
        "protocol" to (rtspConfig["protocol"] ?: "rtsp"),
        "tls" to (rtspConfig["tls"] == true),
        "onvifDiscoveryError" to (onvifDiscoveryError ?: onvifDiscovery?.error),
        "onvifEvents" to onvifEvents,
        "onvifMotion" to onvifMotion,
        "onvifUrls" to if (rtspConfig["protocol"] == "onvif" && rtsp?.listening == true)
            CameraOnvifDiscovery.localAddresses().map { "${if (rtspConfig["tls"] == true) "https" else "http"}://$it:${rtsp?.localPort}/onvif/device_service" }
            else emptyList<String>(),
        "urls" to try {
            java.util.Collections.list(java.net.NetworkInterface.getNetworkInterfaces())
                .flatMap { java.util.Collections.list(it.inetAddresses) }
                .filter { !it.isLoopbackAddress && it is java.net.Inet4Address }
                .map { "${if (rtspConfig["tls"] == true) "rtsps" else "rtsp"}://${it.hostAddress}:${rtspConfig["port"] ?: 8554}/camera" }
        } catch (_: Exception) { emptyList<String>() },
    )

    private fun onControlCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setPaused" -> {
                setPaused((call.arguments as? Map<*, *>)?.get("paused") == true)
                result.success(null)
            }
            "setHandsHeld" -> {
                setHandsHeld((call.arguments as? Map<*, *>)?.get("held") == true)
                result.success(null)
            }
            "setAirSwipeHeld" -> {
                setAirSwipeHeld((call.arguments as? Map<*, *>)?.get("held") == true)
                result.success(null)
            }
            "setAirSwipeSensitivity" -> {
                val sens = ((call.arguments as? Map<*, *>)?.get("sensitivity") as? Number)?.toInt() ?: 50
                airSwipeSensitivity = sens.coerceIn(1, 100)
                result.success(null)
            }
            "setAirSwipeRequireLooking" -> {
                val req = (call.arguments as? Map<*, *>)?.get("requireLooking") != false
                airSwipeRequireLooking = req
                if (!req) {
                    onAnalysis {
                        airNotLookingSnoozeActive = false
                        pendingAirSwipeDir = null
                    }
                }
                result.success(null)
            }
            // The barcode scanner takes the camera next, and its own
            // CameraX binding must not meet a release still on its way.
            "release" -> {
                cancelPending?.let {
                    mainHandler.removeCallbacks(it)
                    cancelPending = null
                    it.run()
                }
                result.success(null)
            }
            // Vision Match: Ground Control's vision socket is ready, with how
            // many looks a second it keeps up with.
            "visionReady" -> {
                val args = call.arguments as? Map<*, *>
                val faceRate = (args?.get("face") as? Number)?.toDouble()
                val handRate = (args?.get("hands") as? Number)?.toDouble()
                val swipeRate = (args?.get("swipes") as? Number)?.toDouble()
                val swipesSupported = args?.get("swipesSupported") == true
                val fallbackLocal = args?.get("fallbackLocalSwipes") == true
                onAnalysis {
                    groundControl.setMaxLooks(
                        faceRate,
                        handRate,
                        swipeRate,
                        swipesSupported,
                        fallbackLocal,
                    )
                    if (fallbackLocal && airSwipeWanted && airSwipeTracker == null) {
                        try {
                            val tracker = AirSwipeTracker(context).also { airSwipeTracker = it }
                            Log.i(TAG, "air swipe tracker fallback ready: ${tracker.warmUp()}")
                        } catch (e: Throwable) {
                            Log.e(TAG, "air swipe tracker fallback failed to load: $e", e)
                        }
                    }
                }
                Log.i(
                    TAG,
                    "Ground Control vision ready: ${args?.get("face")} face and " +
                        "${args?.get("hands")} hand looks a second" +
                        (if (swipesSupported) ", ${args?.get("swipes")} air-swipe frames a second" else ""),
                )
                result.success(null)
            }
            // Vision Match: a look's answer, or its failure (no faces and
            // no hand in it), from Ground Control.
            "visionResult" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                onAnalysis { onGroundControlLook(args) }
                result.success(null)
            }
            // A touch on a screensaver that waits for a face, or the face
            // light: look for faces for a while with nothing moving. The
            // answer says how bright the frame is.
            "visionNudge" -> {
                val ms = ((call.arguments as? Map<*, *>)?.get("ms") as? Number)
                    ?.toLong()?.coerceIn(0L, 30_000L) ?: 0L
                result.success(nudgeVision(ms))
            }
            "showPreview" -> {
                val ms = ((call.arguments as? Map<*, *>)?.get("ms") as? Number)
                    ?.toLong()?.coerceIn(0L, 60_000L) ?: 0L
                previewUntilNs = System.nanoTime() + ms * 1_000_000L
                Log.i(TAG, "camera preview for ${ms}ms")
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /**
     * Idle or wake the analysis (see [paused]). Pausing also forgets any
     * hand being tracked, on the analyzer thread after the frame in
     * flight: the Dart side reports the hand gone itself, and a hand
     * still up when the turn ends is a new presence, not one that has
     * been "held" through the whole conversation. The activity gate is
     * cleared with it, so the resume does not ride a change seen before
     * the pause into a burst of looks.
     */
    private fun setPaused(on: Boolean) {
        if (paused == on) return
        paused = on
        Log.i(TAG, if (on) "paused (voice interaction)" else "resumed")
        if (on) onAnalysis { clearPresence() }
    }

    /**
     * Hold the vision gate open for [ms] with nothing moving, so the paced
     * face looks go on: for a touch on a screensaver only chosen people
     * dismiss, which says someone is there, and while the face light is on,
     * whose fade is a uniform change the gate rejects as lighting. Answers
     * the frame's average brightness out of 255 ([frameMean]), or null with
     * no frame analyzed yet.
     */
    private fun nudgeVision(ms: Long): Map<String, Any?> {
        nudgeUntilNs = System.nanoTime() + ms * 1_000_000L
        val mean = frameMean
        Log.d(TAG, "vision nudged for ${ms}ms, frame mean $mean")
        return mapOf("mean" to if (mean >= 0) mean else null)
    }

    /** Hold or release the hand looks (see [handsHeld]). Holding forgets the
     *  tracked hand, as a pause does. */
    private fun setHandsHeld(on: Boolean) {
        if (handsHeld == on) return
        handsHeld = on
        Log.i(TAG, if (on) "hands held" else "hands released")
        if (on) onAnalysis { clearPresence() }
    }

    private fun setAirSwipeHeld(on: Boolean) {
        if (airSwipeHeld == on) return
        airSwipeHeld = on
        Log.i(TAG, if (on) "air swipes held" else "air swipes released")
        if (on) onAnalysis {
            clearAirSwipeBurst()
            airSwipeTracker?.resetSession()
        }
    }

    private fun clearAirSwipeBurst() {
        airSwipeActiveUntilNs = 0L
        lastAirSwipeFeedNs = 0L
        airBurstFrames = 0
        airBurstPendingStart = false
        airRemoteQuietStreak = 0
        airSwipeTracker?.endBurst()
    }

    private fun resetAirWakeGrid() {
        airWakeReady = false
        lastAirWakeCheckNs = 0L
        lastAirPrewakeCacheNs = 0L
        airLookingUntilNs = 0L
        airNotLookingSnoozeActive = false
        lastAirGazeCheckNs = 0L
        lastAirWakeMotionNs = 0L
        pendingAirSwipeDir = null
        pendingAirSwipeAtNs = 0L
    }

    /** Forget the tracked hand and the recent-activity gate. Analyzer thread. */
    private fun clearPresence() {
        palmCount = 0
        presenceId++
        palmSinceNs = 0L
        presenceSinceNs = 0L
        lastPalmSeenNs = 0L
        pendingCount = 0
        pendingRuns = 0
        pendingSinceNs = 0L
        lastActivityNs = 0L
        lastSightingNs = 0L
        lastBigChangeNs = 0L
        entryStartNs = 0L
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
        if (sink == null || disposed) return
        val myListen = ++listenGeneration
        cancelPending?.let { mainHandler.removeCallbacks(it) }
        cancelPending = null
        val args = arguments as? Map<*, *>
        val wantsRtsp = args?.get("rtsp") == true && rtsp?.demand == true
        val wantsIntercom = args?.get("intercom") as? Map<*, *>
        val sameRtsp = boundRtsp && wantsRtsp && boundRtspServer === rtsp && boundVideoConfig == rtspConfig
        val sameIntercom = !boundRtsp && !wantsRtsp && boundIntercom != null && boundIntercom == wantsIntercom
        val canReuse = (sameRtsp || sameIntercom) && boundCamera != null &&
            listOf("camera", "rotation", "snapshotWidth", "snapshotHeight", "plugin").all { boundArguments?.get(it) == args?.get(it) }
        if (!canReuse) releaseCamera()
        CameraRotation.apply(args?.get("rotation"))
        boundArguments = args
        boundRtsp = wantsRtsp
        boundIntercom = wantsIntercom
        boundRtspServer = if (wantsRtsp) rtsp else null
        boundVideoConfig = if (wantsRtsp) rtspConfig else null
        activeSink = sink
        val fps = (args?.get("fps") as? Number)?.toDouble()?.coerceIn(0.5, 30.0) ?: 2.0
        val sensitivity = (args?.get("sensitivity") as? Number)?.toInt()?.coerceIn(1, 100) ?: 40
        val facing = if (args?.get("camera") == "back") {
            CameraSelector.DEFAULT_BACK_CAMERA
        } else {
            CameraSelector.DEFAULT_FRONT_CAMERA
        }
        val snapW = (args?.get("snapshotWidth") as? Number)?.toInt()
        val snapH = (args?.get("snapshotHeight") as? Number)?.toInt()
        val startDelayMs =
            (args?.get("startDelayMs") as? Number)?.toLong()?.coerceIn(0L, 15_000L) ?: 0L
        // Controls remain on the UI thread so a later voice pause or preview
        // command cannot be overwritten by queued analyzer configuration.
        paused = args?.get("paused") == true
        handsHeld = args?.get("handsHeld") == true
        airSwipeHeld = args?.get("airSwipeHeld") == true
        airSwipeSensitivity =
            ((args?.get("airSwipeSensitivity") as? Number)?.toInt() ?: 50).coerceIn(1, 100)
        airSwipeRequireLooking = args?.get("airSwipeRequireLooking") != false
        previewUntilNs = 0L
        onAnalysis {
            if (listenGeneration != myListen) return@onAnalysis
            val allowAnalysis = !wantsRtsp || rtspConfig["analysis"] != false
            motionWanted = allowAnalysis && args?.get("motion") != false
            facesWanted = allowAnalysis && args?.get("faces") == true
            fingersWanted = allowAnalysis && args?.get("fingers") == true
            airSwipeWanted = allowAnalysis && args?.get("airSwipes") == true
            palmsWanted = fingersWanted
            remoteFaces = args?.get("remoteFaces") == true
            remoteHands = args?.get("remoteHands") == true
            remoteAirSwipes = args?.get("remoteAirSwipes") == true
            airLookingUntilNs = 0L
            airNotLookingSnoozeActive = false
            lastAirGazeCheckNs = 0L
            lastAirSnoozeProbeNs = 0L
            clearAirSwipeBurst()
            resetAirWakeGrid()
            airSwipeTracker?.resetSession()
            if (airSwipeWanted && !remoteAirSwipes && canReuse && airSwipeTracker == null) {
                try {
                    val tracker = AirSwipeTracker(context).also { airSwipeTracker = it }
                    Log.i(TAG, "air swipe tracker ready: ${tracker.warmUp()}")
                } catch (e: Throwable) {
                    Log.e(TAG, "air swipe tracker failed to load: $e", e)
                }
            }
            darkLooks = args?.get("darkLooks") == true
            frameMean = -1
            nudgeUntilNs = 0L
            enrollFrames = args?.get("enroll") == true
            lastEnrollNs = 0L
            groundControl.reset()
            faceMinWidth =
                ((args?.get("faceMinWidth") as? Number)?.toFloat() ?: 0.1f).coerceIn(0.01f, 1f)
            lastFaceEmitNs = 0L
            facePositionShown = false
            previewWanted = allowAnalysis && args?.get("preview") == true
            pluginFrames = (args?.get("plugin") as? Map<*, *>)?.let { plugin ->
                val width = (plugin["width"] as? Number)?.toInt() ?: 640
                val height = (plugin["height"] as? Number)?.toInt() ?: 480
                Size(width.coerceIn(160, 1920), height.coerceIn(120, 1080))
            }
            lastPreviewNs = 0L
            previewIntervalNs = PREVIEW_MIN_INTERVAL_NS
            resetVisionGate()

            // With hands wanted the analyzer samples at 4 fps so a hand
            // coming up is looked at within a quarter second; the motion
            // grid then compares each frame with the one gridStride back, so
            // its deltas stay those of the configured rate and motion
            // detection is unchanged (see analyze).
            frameIntervalNs = (1_000_000_000.0 / fps).toLong()
            gridStride = 1
            if ((palmsWanted || airSwipeWanted) && frameIntervalNs > PALM_FRAME_SLOT_NS) {
                gridStride = (frameIntervalNs / PALM_FRAME_SLOT_NS).toInt().coerceIn(1, 8)
                frameIntervalNs /= gridStride
            }
            // Sensitivity → how many of the grid's cells must change. High
            // sensitivity needs only a cell or two; low sensitivity needs roughly
            // half the frame. Never zero.
            minChangedCells = max(1, ((100 - sensitivity) * CELLS / 200.0).roundToInt())
            prevGrid = null
            recentGrids.clear()
            noiseGrid = null
            frameCount = 0
            lastProcessedNs = 0L
            lastEmitNs = 0L
            startDelayNs = startDelayMs * 1_000_000L
            analyzeFromNs = 0L
            huntStreak = 0
            slowAeApplied = false

            requestedFps = fps

            // CameraX binding must happen on the main thread.
            mainHandler.post {
                if (disposed || listenGeneration != myListen) return@post
                aeLevel = 0
                activeFacing = facing
                activeSink = sink
                snapshotTarget = if (snapW != null && snapH != null) {
                    Size(snapW, snapH)
                } else {
                    null
                }
                if (!canReuse) start(facing, sessionSink)
            }
        }
    }

    private fun start(facing: CameraSelector, sink: EventChannel.EventSink) {
        val mySession = ++session
        val previousDiagnostic = diagnosticSession
        diagnosticSession = CameraDiagnostics.session("camera")
        val diagnosticId = diagnosticSession
        val startedAt = SystemClock.elapsedRealtime()
        CameraDiagnostics.record(diagnosticId, "start", "camera=${boundArguments?.get("camera")}, " +
            "motion=$motionWanted, faces=$facesWanted, hands=$fingersWanted, paused=$paused, " +
            "RTSP=$boundRtsp, plugin=$pluginFrames, listener=$listenerSession, previous=$previousDiagnostic, analysisFps=$requestedFps, snapshot=$snapshotTarget")
        val deadline = SystemClock.elapsedRealtime() + 5_000L
        lateinit var awaitClose: Runnable
        awaitClose = Runnable {
            if (disposed || session != mySession) return@Runnable
            val cameraClosed = closingCamera == null ||
                closingCamera?.cameraState?.value?.type == CameraState.Type.CLOSED
            val encoderClosed = closingEncoder == null || closingEncoder?.isClosed == true
            val previewClosed = closingPreviewAnalysis == null || closingPreviewAnalysis?.isClosed == true
            if (cameraClosed && encoderClosed && previewClosed) {
                if (closingCamera != null || closingEncoder != null || closingPreviewAnalysis != null) {
                    CameraDiagnostics.record(diagnosticId, "previous session closed", "waitMs=${SystemClock.elapsedRealtime() - startedAt}")
                }
                closingCamera = null
                closingEncoder = null
                closingPreviewAnalysis = null
                bindCamera(facing, sink, mySession)
            } else if (SystemClock.elapsedRealtime() >= deadline) {
                sink.error("camera", "previous camera session has not finished closing: " +
                    "cameraClosed=$cameraClosed, cameraState=${closingCamera?.cameraState?.value?.type}, " +
                    "encoderClosed=$encoderClosed, previewClosed=$previewClosed, waitMs=${SystemClock.elapsedRealtime() - startedAt}", null)
            } else mainHandler.postDelayed(awaitClose, 50L)
        }
        awaitClose.run()
    }

    private fun retryRtsp(facing: CameraSelector, sink: EventChannel.EventSink, reason: String): Boolean {
        val id = captureCameraId ?: return false
        if (!boundVideo || !capturePolicy.advance(id)) return false
        val wasRtsp = boundRtsp
        val intercom = boundIntercom
        val server = boundRtspServer
        Log.w(TAG, "RTSP camera $id retry with capture fallback ${capturePolicy.level(id)}: $reason")
        CameraDiagnostics.record(diagnosticSession, "fallback", "camera=$id, next=${capturePolicy.level(id)}: $reason")
        releaseCamera(keepPendingRtspClients = capturePolicy.level(id) < 3)
        boundRtsp = wasRtsp
        boundRtspServer = server
        boundIntercom = intercom
        activeFacing = facing
        start(facing, sink)
        return true
    }

    private fun retryLegacyPreviewAnalysis(
        facing: CameraSelector,
        sink: EventChannel.EventSink,
        cameraId: String,
        reason: String,
    ): Boolean {
        if (!legacyAnalysis.remember(cameraId)) return false
        val wasRtsp = boundRtsp
        val intercom = boundIntercom
        val server = boundRtspServer
        Log.w(TAG, "camera $cameraId could not start ImageAnalysis; switching to SurfaceTexture preview analysis: $reason")
        CameraDiagnostics.record(
            diagnosticSession,
            "legacy analysis fallback",
            "camera=$cameraId, switching to SurfaceTexture preview: $reason",
        )
        releaseCamera(keepPendingRtspClients = true)
        boundRtsp = wasRtsp
        boundRtspServer = server
        boundIntercom = intercom
        activeFacing = facing
        start(facing, sink)
        return true
    }

    private fun shouldSamplePreviewFrame(now: Long, waitingFirstFrame: Boolean): Boolean {
        if (waitingFirstFrame) return true
        if (deviceCamera?.hasPendingAnalysisSnapshot() == true) return true
        if (!motionWanted && !facesWanted && !fingersWanted && !airSwipeWanted && !previewWanted && pluginFrames == null && !enrollFrames) {
            return false
        }
        if (enrollFrames) {
            return !paused && now - lastEnrollNs >= ENROLL_INTERVAL_NS && !groundControl.busy(now)
        }
        if (pluginFrames != null && !paused) return true
        if (previewUntilNs > now && !paused && now - lastPreviewNs >= previewIntervalNs) return true
        if (airSwipeSampleDue(now)) return true
        if (remoteFaces && facesWanted && !paused && !(remoteHands && fingersWanted && !handsHeld) &&
            groundControl.hurried(now)
        ) {
            val every = max(GroundControlVision.UNNAMED_INTERVAL_NS, groundControl.faceIntervalNs)
            if (now - lastVisionRunNs >= every && !groundControl.busy(now)) return true
        }
        return lastProcessedNs == 0L || now - lastProcessedNs >= frameIntervalNs
    }

    /** A new session for a call's video, at the shape the device turned to. */
    private fun restartIntercomVideo(boundSession: Int) {
        mainHandler.post {
            val intercom = boundIntercom
            val facing = activeFacing
            val sink = activeSink
            if (session != boundSession || intercom == null || facing == null || sink == null) return@post
            CameraDiagnostics.record(diagnosticSession, "video restart", "the display turned during a call")
            releaseCamera()
            boundIntercom = intercom
            activeFacing = facing
            start(facing, sink)
        }
    }

    private fun bindCamera(facing: CameraSelector, sink: EventChannel.EventSink, mySession: Int) {
        val diagnosticId = diagnosticSession
        // No camera hardware: say so without waking CameraX, whose presence
        // tracking would retry the missing camera service every second
        // forever (see DeviceCamera's hasCamera comment, issue #193).
        CameraEnumeration.facings(context) { facings ->
            if (session != mySession) return@facings
            if (facings.isEmpty()) {
                sink.error("camera", NO_CAMERA_MESSAGE, null)
                return@facings
            }
            // Every failed open on a HAL1 camera leaks two threads for good,
            // so the app restarts before they run out.
            LegacyCameraShim.restartIfSpent(context)
            bindProvider(facing, sink, mySession, diagnosticId)
        }
    }

    private fun bindProvider(
        facing: CameraSelector,
        sink: EventChannel.EventSink,
        mySession: Int,
        diagnosticId: String,
    ) {
        val future = ProcessCameraProvider.getInstance(context)
        // Both the timeout and the listener run on the main thread, so the
        // flag needs no synchronization; it keeps a provider that resolves
        // after the deadline from binding a camera nothing will release.
        var timedOut = false
        val initTimeout = Runnable {
            timedOut = true
            if (session != mySession) return@Runnable
            Log.w(TAG, "provider timed out")
            sink.error(
                "camera",
                "camera provider unavailable: initialization timed out",
                null,
            )
        }
        mainHandler.postDelayed(initTimeout, PROVIDER_TIMEOUT_MS)
        future.addListener({
            mainHandler.removeCallbacks(initTimeout)
            if (timedOut || session != mySession) return@addListener
            val cameraProvider = try {
                future.get()
            } catch (e: Exception) {
                CameraDiagnostics.record(diagnosticId, "provider failure", "CameraX initialization", true, e)
                sink.error("camera", "camera provider unavailable: ${e.message}", null)
                return@addListener
            }
            provider = cameraProvider

            // Same resolution rules as snapshots: honor the configured
            // facing, fall back to the only camera present, say plainly
            // when there is none (a closed privacy shutter unplugs it).
            val selector = resolveCameraSelector(cameraProvider, facing)
            if (selector == null) {
                sink.error("camera", rejectedCamerasMessage(context, cameraProvider), null)
                return@addListener
            }

            val cameraInfo = selector.filter(cameraProvider.availableCameraInfos).first()
            @OptIn(ExperimentalCamera2Interop::class)
            val cameraId = Camera2CameraInfo.from(cameraInfo).cameraId
            captureCameraId = cameraId
            // Only the HAL1 compatibility layer reports this level. Android
            // 12 no longer has it.
            @OptIn(ExperimentalCamera2Interop::class)
            val legacyCamera = Build.VERSION.SDK_INT <= Build.VERSION_CODES.R &&
                Camera2CameraInfo.from(cameraInfo).getCameraCharacteristic(
                    CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL,
                ) == CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_LEGACY
            CameraDiagnostics.record(diagnosticId, "camera inventory", cameraInventory(context))
            if (boundVideo && capturePolicy.level(cameraId) >= 3) {
                CameraDiagnostics.record(diagnosticId, "RTSP exhausted", "camera=$cameraId, continuing with detection and snapshots")
                if (boundRtsp) rtsp?.fail("This camera could not start RTSP after trying simpler capture configurations. " +
                    "Motion detection and snapshots remain available.")
                if (boundIntercom != null) IntercomVideoHub.fail("This camera could not start video.")
                boundRtsp = false
                boundIntercom = null
            }
            val captureLevel = if (boundVideo) capturePolicy.level(cameraId) else 0
            val pluginSize = pluginFrames
            val includeAnalysis = !boundRtsp || rtspConfig["analysis"] != false || pluginSize != null

            // The grid reads a fixed handful of pixels per cell. The larger
            // stream is used for hands because a crop around a distant hand
            // retains twice as much detail before MediaPipe scales it to its
            // 192x192 input. Preview and RTSP also need the larger stream
            // because people see those frames directly.
            // A plugin holding the camera gets the size it asked for, or
            // the larger one the other legs need.
            // So does a camera that takes its stills from these frames.
            val jpegHung = deviceCamera?.jpegHung(cameraId) == true
            val legSize =
                if (captureLevel >= 2) Size(320, 240)
                else if (palmsWanted || airSwipeWanted || previewWanted || boundVideo || (remoteFaces && facesWanted) || enrollFrames) Size(640, 480)
                else Size(320, 240)
            val analysisSize = listOfNotNull(
                legSize,
                pluginSize?.takeIf { captureLevel < 2 },
                snapshotTarget?.takeIf { jpegHung && includeAnalysis && captureLevel < 2 },
            ).maxBy { it.width * it.height }
            val resolution = streamAnalysisResolutionSelector(analysisSize)
            val usePreviewAnalysis = legacyCamera && legacyAnalysis.marked(cameraId)
            val videoServer = if (boundRtsp) rtsp else null
            val videoConfig = if (videoServer != null) rtspConfig else boundIntercom

            val firstFrame = java.util.concurrent.atomic.AtomicBoolean(true)
            var imageAnalysis: ImageAnalysis? = null
            val analyzer = ImageAnalysis.Analyzer { image ->
                if (session == mySession && firstFrame.compareAndSet(true, false)) {
                    streamPause = LegacyStreamPause()
                    prevGrid = null
                    recentGrids.clear()
                    noiseGrid = null
                    frameCount = 0
                    lastProcessedNs = 0L
                    analyzeFromNs = 0L
                    resetVisionGate()
                    // The shim's thread exists only once a camera is open, so
                    // the first frame is the earliest a HAL1 device shows.
                    LegacyCameraShim.of(context).markIfShim()
                    val sourceKind = if (usePreviewAnalysis) "SurfaceTexture" else "ImageAnalysis"
                    Log.i(TAG, "camera $cameraId first frame ${image.width}x${image.height} ($sourceKind), " +
                        "capture fallback=$captureLevel, RTSP=$boundRtsp")
                    CameraDiagnostics.record(diagnosticId, if (captureLevel > 0) "analysis recovered" else "first analysis frame", "camera=$cameraId, " +
                        "source=$sourceKind, actual=${image.width}x${image.height}, rotation=${image.imageInfo.rotationDegrees}, extraRotation=${CameraRotation.extraDegrees}, " +
                        "fallback=$captureLevel, RTSP=$boundRtsp")
                    mainHandler.post {
                        if (session == mySession) sink.success(mapOf("ready" to true))
                    }
                }
                analyze(image, sink, mySession)
                val boundAnalysis = imageAnalysis
                if (legacyStream && boundAnalysis != null) stopStreamUntilNextSlot(boundAnalysis, mySession, cameraId)
            }

            if (includeAnalysis && !usePreviewAnalysis) {
                val analysisBuilder = ImageAnalysis.Builder()
                    .setResolutionSelector(resolution)
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                if (boundVideo) applyStreamingExposure(analysisBuilder, cameraProvider, selector)
                else applyLowLightExposure(analysisBuilder, cameraProvider, selector)
                imageAnalysis = analysisBuilder.build().also { built ->
                    // The frames' rotationDegrees is relative to this. Left unset,
                    // CameraX took ROTATION_0 on a tablet held in landscape whose
                    // natural orientation is portrait (Tab S8: front sensor at 270,
                    // display at ROTATION_90), so upright frames came labeled 270
                    // and every reader of the label turned them on their side: the
                    // face and hand models, the camera preview and Ground Control.
                    // It follows the display for the whole session too: a session
                    // bound as the app starts can meet the display still in its
                    // natural orientation, before the Activity turns it.
                    built.targetRotation = currentDisplayRotation()
                    built.setAnalyzer(analysisExecutor, analyzer)
                }
            }
            analysis = imageAnalysis

            val standaloneAnalysisPreview = if (includeAnalysis && usePreviewAnalysis && videoConfig == null) {
                val previewBuilder = androidx.camera.core.Preview.Builder()
                    .setResolutionSelector(resolution)
                applyLowLightExposure(previewBuilder, cameraProvider, selector)
                previewBuilder.build().also { preview ->
                    preview.targetRotation = currentDisplayRotation()
                    val executor = ContextCompat.getMainExecutor(context)
                    preview.setSurfaceProvider(executor) { request ->
                        if (session != mySession) {
                            request.willNotProvideSurface()
                            return@setSurfaceProvider
                        }
                        var finished = false
                        var prepared: CameraPreviewAnalysis? = null
                        var preparing = false
                        var latestRawTransform: RtspVideoTransform? = null
                        var latestRotation = 0
                        val scaled = videoPictureSize(
                            analysisSize.width to analysisSize.height,
                            request.resolution.width to request.resolution.height,
                        ).let { (w, h) -> Size(w, h) }
                        fun finishRequest() {
                            finished = true
                            request.clearTransformationInfoListener()
                        }
                        request.addRequestCancellationListener(executor) { finishRequest() }
                        request.setTransformationInfoListener(executor) { info ->
                            if (finished) return@setTransformationInfoListener
                            if (session != mySession) {
                                request.willNotProvideSurface()
                                finishRequest()
                                return@setTransformationInfoListener
                            }
                            val rawTransform = RtspVideoTransform(
                                info.rotationDegrees,
                                cameraInfo.sensorRotationDegrees,
                                cameraInfo.lensFacing == CameraSelector.LENS_FACING_FRONT,
                                info.hasCameraTransform(),
                            )
                            val existing = prepared
                            if (existing != null) {
                                existing.updateTransform(rawTransform, info.rotationDegrees)
                                return@setTransformationInfoListener
                            }
                            latestRawTransform = rawTransform
                            latestRotation = info.rotationDegrees
                            if (preparing) return@setTransformationInfoListener
                            preparing = true
                            val bridge = CameraPreviewAnalysis(
                                request.resolution,
                                scaled,
                                rawTransform,
                                info.rotationDegrees,
                                shouldSample = { nowNs -> shouldSamplePreviewFrame(nowNs, firstFrame.get()) },
                                analysisExecutor = analysisExecutor,
                                diagnosticSession = diagnosticId,
                                onAlive = {
                                    if (session == mySession) lastFrameAtMs = SystemClock.elapsedRealtime()
                                },
                                onError = { message ->
                                    mainHandler.post {
                                        if (session == mySession) sink.error("camera", message, null)
                                    }
                                },
                                onFrame = { image -> analyzer.analyze(image) },
                            )
                            kotlin.concurrent.thread(name = "camera-preview-setup") {
                                val made = try {
                                    Result.success(bridge.surface())
                                } catch (e: Exception) {
                                    Result.failure(e)
                                }
                                executor.execute {
                                    preparing = false
                                    val surface = made.getOrElse { e ->
                                        request.willNotProvideSurface()
                                        if (!finished) finishRequest()
                                        CameraDiagnostics.record(
                                            diagnosticId, "preview analysis surface failure",
                                            "requested=$analysisSize, actual=${request.resolution}", true, e,
                                        )
                                        if (session == mySession) {
                                            sink.error("camera", "could not start camera preview analysis: ${e.message}", null)
                                        }
                                        return@execute
                                    }
                                    if (finished || session != mySession) {
                                        request.willNotProvideSurface()
                                        if (!finished) finishRequest()
                                        kotlin.concurrent.thread(name = "camera-preview-release") { bridge.close() }
                                        return@execute
                                    }
                                    prepared = bridge
                                    previewAnalysis = bridge
                                    val latest = latestRawTransform
                                    if (latest != null && (latest != rawTransform || latestRotation != info.rotationDegrees)) {
                                        bridge.updateTransform(latest, latestRotation)
                                    }
                                    request.provideSurface(surface, executor) {
                                        finishRequest()
                                        if (previewAnalysis === bridge) previewAnalysis = null
                                        kotlin.concurrent.thread(name = "camera-preview-release") { bridge.close() }
                                    }
                                }
                            }
                        }
                    }
                }
            } else null
            if (videoConfig == null) {
                followDisplayRotation(mySession, imageAnalysis, standaloneAnalysisPreview)
            }

            val videoPreview = videoConfig?.let { config ->
                val height = if (captureLevel >= 2) 480 else (config["height"] as? Number)?.toInt() ?: 480
                val width = if (captureLevel >= 2) 640 else (config["width"] as? Number)?.toInt() ?: 640
                val fps = (config["fps"] as? Number)?.toInt()?.coerceIn(5, 30) ?: 10
                val bitrate = (config["bitrate"] as? Number)?.toInt()?.coerceIn(100_000, 8_000_000) ?: 500_000
                fun displayRotation(): Int = try {
                    @Suppress("DEPRECATION")
                    (context.getSystemService(Context.WINDOW_SERVICE) as WindowManager).defaultDisplay.rotation
                } catch (_: Exception) { Surface.ROTATION_0 }
                val previewBuilder = androidx.camera.core.Preview.Builder()
                    .setTargetRotation(displayRotation())
                    .setResolutionSelector(videoResolutionSelector(Size(width, height), exact = captureLevel < 2))
                if (!includeAnalysis || usePreviewAnalysis) applyStreamingPreviewExposure(previewBuilder, cameraProvider, selector)
                previewBuilder.build().also { preview ->
                        val executor = ContextCompat.getMainExecutor(context)
                        preview.setSurfaceProvider(executor) { request ->
                            if (session != mySession) { request.willNotProvideSurface(); return@setSurfaceProvider }
                            val displays = context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
                            var finished = false
                            var prepared: CameraRtspEncoder? = null
                            var preparing = false
                            var latestTransform: RtspVideoTransform? = null
                            var latestRawTransform: RtspVideoTransform? = null
                            var latestRawRotation = 0
                            // The camera can hand over more than it was asked for.
                            val scaled = videoPictureSize(width to height,
                                request.resolution.width to request.resolution.height)
                                .let { (scaledWidth, scaledHeight) -> Size(scaledWidth, scaledHeight) }
                            val analysisScaled = videoPictureSize(
                                analysisSize.width to analysisSize.height,
                                request.resolution.width to request.resolution.height,
                            ).let { (w, h) -> Size(w, h) }
                            val listener = object : DisplayManager.DisplayListener {
                                override fun onDisplayAdded(id: Int) {}
                                override fun onDisplayRemoved(id: Int) {}
                                override fun onDisplayChanged(id: Int) {
                                    if (!finished && session == mySession) {
                                        val rotation = displayRotation()
                                        imageAnalysis?.targetRotation = rotation
                                        preview.targetRotation = rotation
                                    }
                                }
                            }
                            fun finishRequest() {
                                finished = true
                                displays.unregisterDisplayListener(listener)
                                request.clearTransformationInfoListener()
                            }
                            displays.registerDisplayListener(listener, mainHandler)
                            request.addRequestCancellationListener(executor) { finishRequest() }
                            request.setTransformationInfoListener(executor) { info ->
                                if (finished) return@setTransformationInfoListener
                                if (session != mySession) {
                                    request.willNotProvideSurface()
                                    finishRequest()
                                    return@setTransformationInfoListener
                                }
                                val rawTransform = RtspVideoTransform(
                                    info.rotationDegrees,
                                    cameraInfo.sensorRotationDegrees,
                                    cameraInfo.lensFacing == CameraSelector.LENS_FACING_FRONT,
                                    info.hasCameraTransform(),
                                )
                                val transform = rawTransform.copy(
                                    rotationDegrees = CameraRotation.turned(info.rotationDegrees),
                                )
                                val existing = prepared
                                if (existing != null) {
                                    // An encoder's size is fixed, so a turned
                                    // device would send bars around its picture.
                                    // A call can take the short gap of a new
                                    // session. RTSP viewers keep their stream.
                                    val (turnedWidth, turnedHeight) = transform.outputDimensions(
                                        scaled.width, scaled.height)
                                    val size = existing.pictureSize
                                    if (videoServer == null && size != null &&
                                        (size.width != turnedWidth || size.height != turnedHeight)) {
                                        restartIntercomVideo(mySession)
                                        return@setTransformationInfoListener
                                    }
                                    existing.updateTransform(transform)
                                    existing.updateAnalysisTransform(rawTransform, info.rotationDegrees)
                                    return@setTransformationInfoListener
                                }
                                latestTransform = transform
                                latestRawTransform = rawTransform
                                latestRawRotation = info.rotationDegrees
                                if (preparing) return@setTransformationInfoListener
                                preparing = true
                                val analysisTap = if (includeAnalysis && usePreviewAnalysis) {
                                    GlAnalysisTap(
                                        analysisScaled,
                                        rawTransform,
                                        info.rotationDegrees,
                                        shouldSample = { nowNs -> shouldSamplePreviewFrame(nowNs, firstFrame.get()) },
                                        analysisExecutor = analysisExecutor,
                                        onFrame = { image -> analyzer.analyze(image) },
                                    )
                                } else null
                                val encoder = CameraRtspEncoder(fps, bitrate,
                                    { units -> if (session == mySession) {
                                        videoServer?.config(units)
                                        IntercomVideoHub.config(units)
                                    } },
                                    { units, time -> if (session == mySession) {
                                        if (!includeAnalysis || usePreviewAnalysis) lastFrameAtMs = SystemClock.elapsedRealtime()
                                        videoServer?.frame(units, time)
                                        IntercomVideoHub.frame(units, time)
                                    } },
                                    diagnosticSession = diagnosticId,
                                    overlayContext = context.applicationContext,
                                    dateTime = videoServer != null && rtspConfig["dateTime"] == true,
                                    dateTimeBackground = rtspConfig["dateTimeBackground"] == true,
                                    dateTime24Hour = rtspConfig["dateTime24h"] == true) { message ->
                                    mainHandler.post { if (session == mySession) {
                                        videoServer?.fail(message)
                                        IntercomVideoHub.fail(message)
                                    } }
                                }
                                // Creating the codec is a binder call into the
                                // media codec service, which held the main
                                // thread for a minute on a Lenovo TB328FU until
                                // the main thread watchdog restarted the
                                // process. The bridge runs its own GL thread,
                                // so the whole setup can happen here.
                                kotlin.concurrent.thread(name = "camera-rtsp-setup") {
                                    val made = try {
                                        Result.success(encoder.surface(request.resolution, transform, scaled, analysisTap))
                                    } catch (e: Exception) {
                                        Result.failure(e)
                                    }
                                    executor.execute {
                                        preparing = false
                                        val surface = made.getOrElse { e ->
                                            request.willNotProvideSurface()
                                            if (!finished) finishRequest()
                                            CameraDiagnostics.record(diagnosticId, "video surface failure",
                                                "requested=${width}x$height, actual=${request.resolution}", true, e)
                                            if (session == mySession) {
                                                videoServer?.fail(e.message ?: "H.264 video encoding unavailable.")
                                                IntercomVideoHub.fail(e.message ?: "H.264 video encoding unavailable.")
                                            }
                                            return@execute
                                        }
                                        if (finished || session != mySession) {
                                            request.willNotProvideSurface()
                                            if (!finished) finishRequest()
                                            kotlin.concurrent.thread(name = "camera-rtsp-release") { encoder.close() }
                                            return@execute
                                        }
                                        prepared = encoder
                                        rtspEncoder = encoder
                                        IntercomVideoHub.attach(encoder)
                                        if (!includeAnalysis) deviceCamera?.sharedVideoSnapshot = encoder::snapshot
                                        latestTransform?.takeIf { it != transform }?.let(encoder::updateTransform)
                                        val latestRaw = latestRawTransform
                                        if (latestRaw != null && (latestRaw != rawTransform || latestRawRotation != info.rotationDegrees)) {
                                            encoder.updateAnalysisTransform(latestRaw, latestRawRotation)
                                        }
                                        request.provideSurface(surface, executor) {
                                            finishRequest()
                                            IntercomVideoHub.detach(encoder)
                                            if (rtspEncoder === encoder) {
                                                rtspEncoder = null
                                                if (!includeAnalysis) deviceCamera?.sharedVideoSnapshot = null
                                            }
                                            kotlin.concurrent.thread(name = "camera-rtsp-release") { encoder.close() }
                                        }
                                    }
                                }
                            }
                        }
                    }
            }

            val owner = CameraLifecycle().also { lifecycle = it }
            // Pre-bound so a snapshot never reconfigures this session (an
            // AE resettle would read as motion and wake the screensaver).
            val imageCapture = deviceCamera?.takeIf { captureLevel == 0 && includeAnalysis && !jpegHung }?.let {
                val target = snapshotTarget
                if (target != null) it.buildCapture(target) else it.buildCapture()
            }
            // A video stream keeps the repeating request running whatever
            // the analyzer does, so there is nothing to stop. SurfaceTexture
            // preview analysis already skips readback between slots itself.
            legacyStream = legacyCamera && videoPreview == null && !usePreviewAnalysis
            streamRestartedAtMs = 0L
            streamRestartNs = 0L
            streamRestart = imageAnalysis?.let { boundAnalysis ->
                Runnable {
                    if (session != mySession) return@Runnable
                    streamRestartedAtMs = SystemClock.elapsedRealtime()
                    streamRestartNs = System.nanoTime()
                    boundAnalysis.setAnalyzer(analysisExecutor, analyzer)
                }
            }
            val analysisUseCase: androidx.camera.core.UseCase? = imageAnalysis ?: standaloneAnalysisPreview
            try {
                cameraProvider.unbindAll()
                val camera = if (videoPreview != null) {
                    try {
                        val uses = mutableListOf<androidx.camera.core.UseCase>(videoPreview)
                        if (imageAnalysis != null) uses.add(imageAnalysis)
                        if (imageCapture != null) uses.add(imageCapture)
                        cameraProvider.bindToLifecycle(owner, selector, *uses.toTypedArray())
                            .also { deviceCamera?.sharedCapture = imageCapture }
                    } catch (e: Exception) {
                        CameraDiagnostics.record(diagnosticId, "bind failure", "camera=$cameraId, fallback=$captureLevel", true, e)
                        if (legacyCamera && includeAnalysis && !usePreviewAnalysis &&
                            retryLegacyPreviewAnalysis(facing, sink, cameraId, e.message ?: "capture binding failed")
                        ) return@addListener
                        if (retryRtsp(facing, sink, e.message ?: "capture binding failed")) return@addListener
                        throw e
                    }
                } else if (imageCapture != null) {
                    val primary = checkNotNull(analysisUseCase)
                    try {
                        cameraProvider.bindToLifecycle(
                            owner, selector, primary, imageCapture)
                            .also { deviceCamera.sharedCapture = imageCapture }
                    } catch (e: Exception) {
                        // Reuse an analysis frame for snapshots if this camera
                        // cannot provide a separate JPEG output.
                        Log.w(TAG, "no capture alongside analysis: ${e.message}")
                        CameraDiagnostics.record(diagnosticId, "snapshot output rejected", "camera=$cameraId, using analysis snapshots", true, e)
                        cameraProvider.bindToLifecycle(owner, selector, primary)
                    }
                } else {
                    cameraProvider.bindToLifecycle(owner, selector, checkNotNull(analysisUseCase))
                }
                boundCamera = camera
                Flashlight.attach(camera, owner)
                deviceCamera?.sharedCaptureCamera = camera.cameraInfo
                deviceCamera?.sharedAnalysis = includeAnalysis && deviceCamera?.sharedCapture == null
                deviceCamera?.sharedDiagnosticSession = diagnosticId
                val actualAnalysisResolution = imageAnalysis?.resolutionInfo?.resolution
                    ?: standaloneAnalysisPreview?.resolutionInfo?.resolution
                CameraDiagnostics.record(diagnosticId, "bound", "camera=$cameraId, fallback=$captureLevel, " +
                    "analysisSource=${if (!includeAnalysis) "none" else if (usePreviewAnalysis) "SurfaceTexture" else "ImageAnalysis"}, " +
                    "analysisRequested=$analysisSize, analysisActual=$actualAnalysisResolution, " +
                    "snapshotRequested=$snapshotTarget, snapshotActual=${imageCapture?.resolutionInfo?.resolution}, " +
                    "snapshotMode=${if (!includeAnalysis) "video" else if (deviceCamera?.sharedAnalysis == true) "analysis" else "JPEG"}, " +
                    "videoActual=${videoPreview?.resolutionInfo?.resolution}")
                Log.i(TAG, "camera $cameraId capture fallback=$captureLevel, analysis=$analysisSize" +
                    (if (usePreviewAnalysis) " (SurfaceTexture)" else "") + ", " +
                    "snapshot=${if (deviceCamera?.sharedAnalysis == true) "analysis" else "JPEG"}, RTSP=$boundRtsp")
                boundFront = try {
                    camera.cameraInfo.lensFacing != CameraSelector.LENS_FACING_BACK
                } catch (_: Exception) {
                    facing == CameraSelector.DEFAULT_FRONT_CAMERA
                }
                if (fingersWanted && !remoteHands) {
                    analysisExecutor.execute {
                        try {
                            val tracker = handTracker ?: HandTracker(context) { hands, read, atNs ->
                                onAnalysis { onHandResult(hands, read, atNs) }
                            }.also { handTracker = it }
                            Log.i(TAG, "hand tracker ready: ${tracker.warmUp()}")
                        } catch (e: Throwable) {
                            Log.e(TAG, "hand tracker failed to load: $e", e)
                            handTrackerFailed = true
                        }
                    }
                }
                if (airSwipeWanted && !remoteAirSwipes) {
                    analysisExecutor.execute {
                        try {
                            val tracker = airSwipeTracker ?: AirSwipeTracker(context).also { airSwipeTracker = it }
                            Log.i(TAG, "air swipe tracker ready: ${tracker.warmUp()}")
                        } catch (e: Throwable) {
                            Log.e(TAG, "air swipe tracker failed to load: $e", e)
                        }
                    }
                }
                exposureIndex = 0
                lastExposureCheckNs = 0L
                exposureRecords = 0
                exposureDarkAtTop = 0
                deviceCamera?.motionSessionActive = true
                owner.resume()
                // The OS revokes a running camera the moment the app stops
                // being visible (5s after the panel powers off, measured on
                // Android 16: "Access has been restricted, isUidVisible
                // false") and when another app takes the sensor. Without
                // this observer the analyzer just stops receiving frames
                // and nothing upstream ever hears about it — the motion
                // sensor stays dead until an app restart (issue from
                // discussion #134 testing). Observed through [owner], so
                // the cancel path's destroy() removes it before teardown's
                // own CLOSING/CLOSED states could echo back as errors.
                camera.cameraInfo.cameraState.observe(owner) { state ->
                    val err = state.error ?: return@observe
                    if (session != mySession) return@observe
                    val reason = "${cameraStateErrorName(err.code)} (${err.code}): ${err.cause?.message ?: state.type}"
                    Log.w(TAG, "camera lost: $reason", err.cause)
                    CameraDiagnostics.record(diagnosticId, "camera state failure", "camera=$cameraId, " +
                        "state=${state.type}, fallback=$captureLevel: $reason", true, err.cause)
                    if (legacyCamera && includeAnalysis && !usePreviewAnalysis && firstFrame.get() &&
                        (err.code == CameraState.ERROR_OTHER_RECOVERABLE_ERROR ||
                            err.code == CameraState.ERROR_STREAM_CONFIG ||
                            err.code == CameraState.ERROR_CAMERA_FATAL_ERROR) &&
                        retryLegacyPreviewAnalysis(facing, sink, cameraId, reason)
                    ) return@observe
                    if ((err.code == CameraState.ERROR_STREAM_CONFIG || err.code == CameraState.ERROR_CAMERA_FATAL_ERROR ||
                            err.code == CameraState.ERROR_OTHER_RECOVERABLE_ERROR) &&
                        retryRtsp(facing, sink, reason)) return@observe
                    val transient = err.code == CameraState.ERROR_CAMERA_IN_USE ||
                        err.code == CameraState.ERROR_MAX_CAMERAS_IN_USE ||
                        err.code == CameraState.ERROR_CAMERA_DISABLED ||
                        err.code == CameraState.ERROR_DO_NOT_DISTURB_MODE_ENABLED
                    sink.error(
                        "camera",
                        "camera revoked by the OS: " +
                            "${cameraStateErrorName(err.code)} (error ${err.code})",
                        if (transient) mapOf("transient" to true) else null,
                    )
                }
                Log.i(
                    TAG,
                    "camera bound (fps slot=${frameIntervalNs / 1_000_000}ms, " +
                        "minCells=$minChangedCells, motion=$motionWanted, " +
                        "faces=$facesWanted" +
                        (if (facesWanted) " minWidth=${"%.2f".format(faceMinWidth)}" else "") +
                        ", palms=$palmsWanted, fingers=$fingersWanted" +
                        (if (previewWanted) ", preview" else "") +
                        (if (usePreviewAnalysis) ", surfaceTexture" else "") + ")",
                )
                armSuspendWatchdog(mySession, sink) {
                    legacyCamera && includeAnalysis && !usePreviewAnalysis && firstFrame.get() &&
                        retryLegacyPreviewAnalysis(facing, sink, cameraId, "no analysis frames")
                }
            } catch (e: Exception) {
                // Nothing bound: drop the owner so the eventual cancel has
                // nothing to tear down (its registry never left INITIALIZED).
                lifecycle = null
                deviceCamera?.sharedCapture = null
                deviceCamera?.sharedVideoSnapshot = null
                deviceCamera?.clearSharedAnalysis()
                deviceCamera?.motionSessionActive = false
                CameraDiagnostics.record(diagnosticId, "open failure", "camera=$cameraId, fallback=$captureLevel", true, e)
                if (legacyCamera && includeAnalysis && !usePreviewAnalysis &&
                    retryLegacyPreviewAnalysis(facing, sink, cameraId, e.message ?: "open failed")
                ) return@addListener
                sink.error("camera", "could not open camera: ${e.message}", null)
            }
        }, ContextCompat.getMainExecutor(context))
    }

    /**
     * The frame watchdog (see [SUSPEND_AFTER_MS]): while a session is
     * bound, check every [SUSPEND_CHECK_MS] whether frames are still
     * arriving. No frames for the threshold means the session is dead,
     * and the panel state names the cause: dark, the OS suspended the
     * camera without an error; lit, a bind that never produced (a policy
     * refusal parks CameraX in PENDING_OPEN, silently) or a session that
     * stopped without a CameraState error. Both are reported as a stream
     * error so the Dart side logs the plain-language warning and rebinds
     * the way it does after a loud revocation: on the next screen-on for
     * a dark panel, on a short backoff for a lit one. A session bind
     * under an already-dark panel is covered too: the seed stamp below
     * starts the clock, so a bind that parks in PENDING_OPEN and never
     * produces trips the same report instead of staying silent. The
     * check dies with its session: every rebind and cancel bumps
     * [session], and a stale runnable returns without rescheduling.
     */
    private fun armSuspendWatchdog(
        mySession: Int,
        sink: EventChannel.EventSink,
        legacyFallback: () -> Boolean = { false },
    ) {
        lastFrameAtMs = SystemClock.elapsedRealtime()
        val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        lateinit var check: Runnable
        check = Runnable {
            if (session != mySession) return@Runnable
            val quiet = SystemClock.elapsedRealtime() - lastFrameAtMs
            if (quiet >= SUSPEND_AFTER_MS) {
                if (power.isInteractive) {
                    Log.w(TAG, "no frames for ${quiet / 1000}s with the screen on; reopening")
                    CameraDiagnostics.record(diagnosticSession, "frame timeout", "screenOn=true, noFramesMs=$quiet", true)
                    val reopen = reopen@{
                        if (session != mySession) return@reopen
                        if (legacyFallback()) return@reopen
                        val facing = activeFacing
                        if (facing != null && retryRtsp(facing, sink, "no camera frames")) return@reopen
                        sink.error(
                            "camera",
                            "the camera opened but delivered no frames for " +
                                "${quiet / 1000}s",
                            null,
                        )
                    }
                    // A JPEG request sent while the stream was stopped went
                    // out after the last frame without being late for it.
                    val framesUntilMs = max(lastFrameAtMs, streamRestartedAtMs)
                    if (deviceCamera?.abortStalledJpeg(framesUntilMs, reopen) != true) reopen()
                } else {
                    Log.w(
                        TAG,
                        "no frames for ${quiet / 1000}s with the screen off; " +
                            "the OS has suspended the camera",
                    )
                    sink.error(
                        "camera",
                        "the OS suspends this device's camera while the screen " +
                            "is off; motion cannot wake it",
                        null,
                    )
                }
                return@Runnable
            }
            mainHandler.postDelayed(check, SUSPEND_CHECK_MS)
        }
        mainHandler.postDelayed(check, SUSPEND_CHECK_MS)
    }

    /**
     * Stops a HAL1 camera's analysis stream until shortly before the next
     * frame slot (see [LegacyStreamPause]). Only while nothing reads frames
     * between the slots: faces, hands, the camera preview, enrollment and
     * a plugin holding the camera all do. A snapshot is a request of its
     * own and needs no stream. One taken from an analysis frame gets the
     * next slot's frame. Runs on [analysisExecutor] after every frame.
     */
    private fun stopStreamUntilNextSlot(imageAnalysis: ImageAnalysis, boundSession: Int, cameraId: String) {
        val now = System.nanoTime()
        val restarted = streamRestartNs
        if (restarted != 0L) {
            streamRestartNs = 0L
            streamPause.noteRestart((now - restarted) / 1_000_000L)
            if (Log.isLoggable(TAG, Log.DEBUG)) {
                Log.d(TAG, "stream restart took ${(now - restarted) / 1_000_000L}ms, lead ${streamPause.leadMs}ms")
            }
        }
        if (facesWanted || fingersWanted || airSwipeWanted || previewWanted || enrollFrames || pluginFrames != null || previewUntilNs > now) return
        val pauseMs = streamPause.pauseMs(lastProcessedNs, frameIntervalNs, now)
        if (pauseMs == 0L) return
        val restartAt = SystemClock.uptimeMillis() + pauseMs
        mainHandler.post {
            val restart = streamRestart
            if (session != boundSession || restart == null) return@post
            if (streamRestartedAtMs == 0L) {
                Log.i(TAG, "camera $cameraId runs through the HAL1 compatibility layer; stopping its stream between analyzed frames")
                CameraDiagnostics.record(diagnosticSession, "stream pause", "camera=$cameraId, slotMs=${frameIntervalNs / 1_000_000}")
                streamRestartedAtMs = SystemClock.elapsedRealtime()
            }
            imageAnalysis.clearAnalyzer()
            // A frame already on its way asks again: one restart only.
            mainHandler.removeCallbacks(restart)
            mainHandler.postAtTime(restart, restartAt)
        }
    }

    /** Ends the bound session's stream stops. Main thread. */
    private fun forgetStreamRestart() {
        streamRestart?.let { mainHandler.removeCallbacks(it) }
        streamRestart = null
        streamRestartedAtMs = 0L
    }

    private fun analyze(
        image: ImageProxy,
        sink: EventChannel.EventSink,
        boundSession: Int,
    ) {
        try {
            if (session != boundSession) return
            lastFrameAtMs = SystemClock.elapsedRealtime()
            deviceCamera?.captureAnalysisFrame(image)
            if (!motionWanted && !facesWanted && !fingersWanted && !airSwipeWanted && !previewWanted && pluginFrames == null && !enrollFrames) return
            val now = System.nanoTime()
            if (enrollFrames) {
                if (!paused && now - lastEnrollNs >= ENROLL_INTERVAL_NS && !groundControl.busy(now)) {
                    lastEnrollNs = now
                    groundControl.prepare(image, true, false, now)?.let { look ->
                        mainHandler.post { sink.success(look + mapOf("enroll" to true, "mirror" to boundFront)) }
                    }
                }
                return
            }
            // A plugin holding the camera is offered every frame, never
            // during a voice turn. The bridge paces and copies them.
            if (pluginFrames != null && !paused) PluginCameraFrames.offer(image, boundFront)
            // The camera preview reads every frame the camera delivers
            // while its window is open, ahead of the analysis slots (see
            // PREVIEW_MIN_INTERVAL_NS), and never during a voice turn.
            if (previewUntilNs > now && !paused && now - lastPreviewNs >= previewIntervalNs) {
                lastPreviewNs = now
                emitPreview(image, sink)
            }
            // Drop frames that arrive before the next slot is due, except
            // for the face looks of someone waiting for a name.
            if (lastProcessedNs != 0L && now - lastProcessedNs < frameIntervalNs) {
                hurriedFaceLook(image, now, sink)
                hurriedAirSwipeLook(image, now, sink)
                return
            }
            lastProcessedNs = now

            val grid = sampleGrid(image)
            // The frame gridStride analyzed frames back, so the deltas
            // are those of the configured rate whatever the sampling.
            recentGrids.addLast(grid)
            while (recentGrids.size > gridStride + 1) recentGrids.removeFirst()
            val prev = if (recentGrids.size > gridStride) recentGrids.first() else null
            prevGrid = grid
            frameCount++
            // The startup delay runs from the first frame, not from onListen:
            // binding CameraX and opening the device already takes a moment
            // (longer still on a camera that has to deploy), and the point is
            // to skip what the lens sees once it is actually producing.
            if (analyzeFromNs == 0L) analyzeFromNs = now + startDelayNs
            if (prev == null || frameCount <= WARMUP_FRAMES) return
            // Baseline keeps advancing above; only analysis waits, so the
            // sweep never trains the noise model it would otherwise desensitize.
            if (now < analyzeFromNs) return

            val noise = noiseGrid ?: FloatArray(CELLS) { INITIAL_NOISE }.also { noiseGrid = it }
            if (airSwipeWanted && !airWakeReady) {
                System.arraycopy(grid, 0, airWakePrev, 0, CELLS)
                airWakeReady = true
                lastAirWakeCheckNs = now
            }

            // The frame's global luminance shift: a light change and the AE
            // gain that answers it move every cell together, and detection
            // works on each cell's departure from this mean, not its raw
            // delta. Computed over all cells; a body large enough to drag
            // the mean drags it by only its own magnitude times the fraction
            // of frame it covers, which the subtraction cannot cancel.
            var sumDelta = 0
            for (i in 0 until CELLS) sumDelta += grid[i] - prev[i]
            val meanDelta = sumDelta / CELLS.toFloat()
            if (palmsWanted || airSwipeWanted || facesWanted) steerExposure(grid, now)
            var sumGrid = 0L
            for (i in 0 until CELLS) sumGrid += grid[i]
            frameMean = (sumGrid / CELLS).toInt()

            var changed = 0
            var rawChanged = 0
            var brighter = 0
            var changedMagnitude = 0f
            var cx0 = GRID_W
            var cy0 = GRID_H
            var cx1 = -1
            var cy1 = -1
            for (i in 0 until CELLS) {
                val delta = grid[i] - prev[i]
                val threshold = (NOISE_K * noise[i])
                    .coerceIn(THRESHOLD_FLOOR, THRESHOLD_CEILING)
                // Raw deltas feed the sign veto only.
                if (abs(delta) >= threshold) {
                    rawChanged++
                    if (delta > 0) brighter++
                }
                val magnitude = abs(delta - meanDelta)
                if (magnitude >= threshold) {
                    changed++
                    changedMagnitude += magnitude
                    val gx = i % GRID_W
                    val gy = i / GRID_W
                    if (gx < cx0) cx0 = gx
                    if (gx > cx1) cx1 = gx
                    if (gy < cy0) cy0 = gy
                    if (gy > cy1) cy1 = gy
                } else {
                    // Quiet cells teach the jitter model what "still" looks
                    // like at the current gain; changed cells stay out so
                    // motion does not desensitize the detector. Learning on
                    // the mean-relative magnitude keeps global flicker (a
                    // TV lighting the room) from inflating the model.
                    noise[i] += NOISE_ALPHA * (magnitude - noise[i])
                }
            }

            // A same-signed raw change is illumination landing unevenly (a
            // lamp reaching half the room shifts the mean by less than its
            // own cells moved), not a body; see the veto constants. The
            // known cost: something arriving entirely between two frames
            // (or looming right over the camera) reads one-signed and is
            // vetoed for that frame, but its next movement mixes signs and
            // emits, so a real person costs at most a frame of latency.
            val sameSign = max(brighter, rawChanged - brighter)
            val illumination = rawChanged >= VETO_MIN_CELLS &&
                sameSign * 100 >= rawChanged * SAME_SIGN_PERCENT

            if ((changed > 0 || rawChanged > 0) && Log.isLoggable(TAG, Log.DEBUG)) {
                Log.d(TAG, "frame: changed=$changed raw=$rawChanged " +
                    "brighter=$brighter mean=${"%.1f".format(meanDelta)} " +
                    "meanMag=${if (changed > 0) (changedMagnitude / changed).roundToInt() else 0} " +
                    "veto=$illumination")
            }

            // The vision legs, gated on the grid (see
            // VISION_ACTIVITY_WINDOW_NS). Both detectors run in the same
            // slot on the same frame, and the slot is paced by their
            // combined cost.
            // ... and not at all while a voice interaction runs (see
            // [paused]): the turn needs the cores, and nothing the
            // detectors could find matters until it ends.
            if ((facesWanted || (palmsWanted && !handsHeld)) && !paused) {
                // The hand looks, unless held (see [handsHeld]).
                val hands = fingersWanted && !handsHeld
                val face = if (facesWanted && !remoteFaces) {
                    faceDetector ?: FaceDetector(context).also { faceDetector = it }
                } else null
                if (firstAnalyzedNs == 0L) firstAnalyzedNs = now
                // One or two noisy cells are common in a still frame and
                // must not keep MediaPipe running forever. Even a slowly
                // raised hand changes at least four cells in measured frames.
                if (isVisionActivity(changed, illumination)) lastActivityNs = now
                val window = VISION_ACTIVITY_WINDOW_NS
                // CPU time, not wall time: a look on several threads costs
                // the cores that many times its duration, and the duty is a
                // budget of one core.
                val costMs = face?.costMs ?: 0f
                // A hand coming up changed 11 to 18 cells at a magnitude of
                // 20 or more in every measured raise; at a pinned frame rate
                // the noise model settles so low that pixel jitter of 1 or 2
                // trips 8 to 10 cells, so the magnitude has to be real too.
                val bigChange = hands && !illumination && changed >= BURST_CELLS &&
                    changedMagnitude / changed >= BURST_MAGNITUDE
                if (bigChange) {
                    if (lastBigChangeNs == 0L || now - lastBigChangeNs > PALM_ENTRY_GAP_NS) {
                        entryStartNs = now
                    }
                    lastBigChangeNs = now
                    noteActivity(cx0, cy0, cx1, cy1, CameraRotation.of(image))
                }
                val entering = lastBigChangeNs != 0L && now - lastBigChangeNs <= PALM_ENTRY_NS
                val sprinting = palmCount > 0 && now - presenceSinceNs <= PALM_SPRINT_NS
                // The finger gestures look every frame slot whenever
                // something moves or a hand is tracked: they are judged
                // by their latency, and the landmark stage keeps the
                // looks from costing anything but time.
                val duty = when {
                    sprinting || (hands && (entering || palmCount > 0)) -> PALM_SPRINT_DUTY
                    palmCount > 0 || entering -> PALM_ACTIVE_DUTY
                    else -> VISION_DUTY
                }
                val paced = (costMs * 1_000_000L * duty).toLong()
                // Someone in view whom Face Recognition has not named yet
                // is looked at faster (see GroundControlVision.hurried).
                val floor = if (remoteFaces && groundControl.hurried(now)) {
                    GroundControlVision.UNNAMED_INTERVAL_NS
                } else VISION_MIN_INTERVAL_NS
                visionIntervalNs = max(floor, max(paced, if (remoteFaces) groundControl.faceIntervalNs else 0L))
                val due = now - lastVisionRunNs >= visionIntervalNs
                val burst = !due && burstCredit && bigChange &&
                    now - lastVisionRunNs >= VISION_MIN_INTERVAL_NS
                // The finger gestures look only after a real change (a hand
                // coming up moves 4 cells or more) or while a hand is
                // tracked: a room's flicker of a cell or two must not keep
                // two models running (it cost 46% of a core at idle).
                // ... but a hand that comes up slowly, or is held still
                // past that window before a look confirmed it, still gets
                // its paced looks while anything at all changed recently:
                // gating on the large change alone missed half the shows.
                val worthIt = if (hands) {
                    entering || palmCount > 0 || now - lastActivityNs <= window
                } else {
                    now - lastActivityNs <= window ||
                        now - lastSightingNs <= window ||
                        now - firstAnalyzedNs <= window
                }
                // With Vision Match the due looks go to Ground Control as one
                // frame, after the same gate, at most one waiting at a time.
                var remoteFace = false
                var remoteHand = false
                if (hands && worthIt) {
                    // The tracker's graph runs on several cores per frame
                    // (145% of one core when offered every frame), so
                    // frames are offered at a pace: four a second while a
                    // hand is tracked, two a second on mere activity.
                    // Four frames a second while a hand enters or stays up: the
                    // first result after a hand comes up is what the
                    // gesture's latency is made of, and the user chose that
                    // over the cores it costs while someone is in view.
                    val feedEvery = if (palmCount > 0 || entering) HAND_FEED_TRACKED_NS else HAND_FEED_IDLE_NS
                    if (remoteHands) {
                        if (now - lastHandFeedNs >= max(feedEvery, groundControl.handIntervalNs) &&
                            !groundControl.busy(now)
                        ) {
                            lastHandFeedNs = now
                            remoteHand = true
                        }
                    } else if (now - lastHandFeedNs >= feedEvery) {
                        lastHandFeedNs = now
                        if (feedHands(image, now)) lastSightingNs = now
                    }
                }
                // Someone touched a screensaver that waits for a face, or
                // the face light is on: the looks go on with nothing moving
                // (see [nudgeVision]).
                val nudged = now < nudgeUntilNs
                if (face != null && (due || burst) && (worthIt || nudged)) {
                    burstCredit = !burst
                    lastVisionRunNs = now
                    if (detectFace(face, image, now, sink)) lastSightingNs = now
                }
                // Look for faces in the dark: a paced look with the gate
                // shut (see [darkLookDue]).
                val dark = remoteFaces && facesWanted &&
                    darkLookDue(darkLooks, frameMean, now - lastVisionRunNs)
                if (remoteFaces && facesWanted && (((due || burst) && (worthIt || nudged)) || dark) &&
                    !groundControl.busy(now)
                ) {
                    burstCredit = !burst
                    lastVisionRunNs = now
                    remoteFace = true
                }
                if (remoteFace || remoteHand) {
                    groundControl.prepare(image, remoteFace, remoteHand, now)?.let { look ->
                        mainHandler.post { sink.success(look) }
                    }
                }
            }

            // The exposure-hunt fallback (see HUNT_FRAMES): a vetoed frame
            // with next to no mean-relative structure is AE moving the whole
            // grid; enough of them in an unbroken run is a 3A loop that will
            // never settle. Fires once per streak, at the threshold exactly;
            // the main thread validates the session and latches.
            if (slowAeApplied && illumination && changed <= HUNT_MAX_LOCAL_CELLS) {
                huntStreak++
                if (huntStreak == HUNT_FRAMES) {
                    mainHandler.post { onExposureHunt(boundSession) }
                }
            } else {
                huntStreak = 0
            }

            if (airSwipeWanted && !airSwipeHeld && !paused) {
                if (remoteAirSwipesActive()) {
                    hurriedAirSwipeLook(image, now, sink)
                } else {
                    System.arraycopy(grid, 0, airWakePrev, 0, CELLS)
                    lastAirWakeCheckNs = now
                    updateAirSwipeFromGrid(image, changed, changedMagnitude, illumination, now, sink)
                }
            } else if (airSwipeActiveUntilNs != 0L) {
                clearAirSwipeBurst()
            }

            if (motionWanted && !paused && !illumination && changed >= minChangedCells &&
                now - lastEmitNs >= EMIT_INTERVAL_NS
            ) {
                lastEmitNs = now
                mainHandler.post { sink.success(mapOf("cells" to changed)) }
            }
        } finally {
            image.close()
        }
    }

    /**
     * The camera preview (discussion #371): encode this frame as a small
     * JPEG and emit it as its own event kind ({"preview": bytes,
     * "rotation": degrees, "mirror": front}). Sensor orientation as it
     * comes, with the rotation that turns it upright for this display,
     * so the analyzer pays for the encode alone and the Dart side turns
     * the picture, which costs it nothing. Paced by its own cost (see
     * [PREVIEW_DUTY]). Nothing in here may take the kiosk down: it runs
     * on the analyzer's thread, so a failing frame is a skipped frame.
     */
    /** Updates the session's analysis rotation as the display turns. Main thread. */
    private var rotationListener: DisplayManager.DisplayListener? = null

    private fun followDisplayRotation(
        mySession: Int,
        imageAnalysis: ImageAnalysis?,
        analysisPreview: androidx.camera.core.Preview? = null,
    ) {
        stopFollowingDisplayRotation()
        if (imageAnalysis == null && analysisPreview == null) return
        val listener = object : DisplayManager.DisplayListener {
            override fun onDisplayAdded(id: Int) {}
            override fun onDisplayRemoved(id: Int) {}
            override fun onDisplayChanged(id: Int) {
                if (session != mySession) return
                val rotation = currentDisplayRotation()
                var updated = false
                if (imageAnalysis != null && imageAnalysis.targetRotation != rotation) {
                    imageAnalysis.targetRotation = rotation
                    updated = true
                }
                if (analysisPreview != null && analysisPreview.targetRotation != rotation) {
                    analysisPreview.targetRotation = rotation
                    updated = true
                }
                if (updated) Log.i(TAG, "analysis rotation follows the display: $rotation")
            }
        }
        try {
            (context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager)
                .registerDisplayListener(listener, mainHandler)
            rotationListener = listener
        } catch (e: Exception) {
            Log.w(TAG, "display rotation not followed: $e")
        }
    }

    private fun stopFollowingDisplayRotation() {
        val listener = rotationListener ?: return
        rotationListener = null
        try {
            (context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager).unregisterDisplayListener(listener)
        } catch (_: Exception) {}
    }

    /** The default display's rotation now, ROTATION_0 when it can't be read. */
    private fun currentDisplayRotation(): Int = try {
        @Suppress("DEPRECATION")
        (context.getSystemService(Context.WINDOW_SERVICE) as WindowManager).defaultDisplay.rotation
    } catch (_: Exception) { Surface.ROTATION_0 }

    private fun emitPreview(image: ImageProxy, sink: EventChannel.EventSink) {
        try {
            val startNs = SystemClock.elapsedRealtimeNanos()
            val bitmap = image.toBitmap()
            val out = ByteArrayOutputStream(48 * 1024)
            bitmap.compress(Bitmap.CompressFormat.JPEG, PREVIEW_JPEG_QUALITY, out)
            bitmap.recycle()
            val bytes = out.toByteArray()
            val costNs = SystemClock.elapsedRealtimeNanos() - startNs
            previewIntervalNs = max(PREVIEW_MIN_INTERVAL_NS, costNs * PREVIEW_DUTY)
            val rotation = CameraRotation.of(image)
            val mirror = boundFront
            mainHandler.post {
                sink.success(mapOf("preview" to bytes, "rotation" to rotation, "mirror" to mirror))
            }
        } catch (e: Exception) {
            Log.w(TAG, "preview frame failed: $e")
        }
    }

    /**
     * The face leg (issue #304): run the detector on this analyzed frame
     * and report the largest camera-facing face when it is at least the
     * requested size. A sighting is its own event kind ({"face": width})
     * so the Dart side can tell it from a motion tick, and it has its own
     * 1/s rate limit so a face and a movement in the same second both get
     * through. Runs on [analysisExecutor] on the same throttled frame; the
     * detector rotates the frame upright itself. Returns whether any face
     * was found, size aside, which is what keeps the inference gate open.
     */
    private fun detectFace(
        detector: FaceDetector,
        image: ImageProxy,
        now: Long,
        sink: EventChannel.EventSink,
    ): Boolean {
        val sighting = detector.detect(image, CameraRotation.of(image))
        updateAirGazeFromLocalSighting(sighting, now)
        val nearest = sighting?.nearest
        reportFacePosition(
            nearest?.let {
                facePosition(it.x, it.y, it.boxWidth, it.boxHeight, it.frontal, it.score)
            },
            sink,
        )
        val face = sighting?.frontal ?: return false
        Log.d(
            TAG,
            "face: width=${"%.2f".format(face.width)} score=${"%.2f".format(face.score)} " +
                "turn=${"%.2f".format(face.turn)}",
        )
        if (face.width < faceMinWidth) return true
        if (now - lastFaceEmitNs < EMIT_INTERVAL_NS) return true
        lastFaceEmitNs = now
        mainHandler.post { sink.success(mapOf("face" to face.width.toDouble())) }
        return true
    }

    /**
     * Where the largest face in view is, for pages that follow the person
     * (the JavaScript API's face-position event), on every run that looks
     * for faces: {"facePosition": {x, y, width, height, frontal, score}},
     * or {"facePosition": null} once when the face is gone. Not gated by
     * the Face sensitivity or the sighting rate limit: the runs are paced
     * already. The box is mirrored for a camera facing the person, so x
     * runs the way the person moves in front of the screen.
     */
    private fun reportFacePosition(position: Map<String, Any>?, sink: EventChannel.EventSink) {
        if (position == null && !facePositionShown) return
        facePositionShown = position != null
        mainHandler.post { sink.success(mapOf("facePosition" to position)) }
    }

    private fun facePosition(
        x: Float,
        y: Float,
        width: Float,
        height: Float,
        frontal: Boolean,
        score: Float,
    ): Map<String, Any> {
        lastFaceU = x
        lastFaceV = y
        lastFaceWidth = width
        lastFaceAtNs = System.nanoTime()
        return mapOf(
            "x" to (if (boundFront) 1f - x else x).toDouble(),
            "y" to y.toDouble(),
            "width" to width.toDouble(),
            "height" to height.toDouble(),
            "frontal" to frontal,
            "score" to score.toDouble(),
        )
    }

    private fun remoteAirSwipesActive(): Boolean =
        remoteAirSwipes && !groundControl.fallbackLocalSwipes

    private fun airSwipeStepNs(): Long {
        if (remoteAirSwipesActive()) {
            return max(54_000_000L, groundControl.swipeIntervalNs)
        }
        val cost = airSwipeTracker?.costMs ?: 0f
        // Hold a 54 ms gate whenever single-frame inference fits inside a 15 fps
        // slot (<=66 ms): that skips middle frames on 30 fps cameras while never
        // beat-halving a [15, 15] camera (66.7 ms) down to 7.5 fps under load.
        return if (cost <= 66f) 54_000_000L else (cost * 1.10f * 1_000_000f).toLong()
    }

    private fun airSwipeSampleDue(now: Long): Boolean {
        if (!airSwipeWanted || airSwipeHeld || paused) return false
        val step = airSwipeStepNs()
        if (now < airSwipeActiveUntilNs) return now - lastAirSwipeFeedNs >= step
        return airWakeReady && now - lastAirWakeCheckNs >= max(step, 100_000_000L)
    }

    private fun updateAirCrop(now: Long) {
        if (now - lastFaceAtNs <= 10_000_000_000L && lastFaceWidth >= 0.04f) {
            airCropSide = (lastFaceWidth * 5.6f).coerceIn(0.68f, 1.0f)
            airCropU = (0.5f + 0.35f * (lastFaceU - 0.5f)).coerceIn(0.26f, 0.74f)
            airCropV = (lastFaceV + lastFaceWidth * 1.15f).coerceIn(0.22f, 0.88f)
        } else {
            airCropU = 0.5f
            airCropV = 0.5f
            airCropSide = 1.0f
        }
    }

    private fun maybeCacheAirPrewake(image: ImageProxy, now: Long) {
        if (now < airSwipeActiveUntilNs) return
        if (now - lastAirPrewakeCacheNs < 320_000_000L) return
        lastAirPrewakeCacheNs = now
        if (remoteAirSwipesActive()) {
            groundControl.cachePrewakeRaw(image, CameraRotation.of(image))
            return
        }
        updateAirCrop(now)
        try {
            val tracker = airSwipeTracker ?: AirSwipeTracker(context).also { airSwipeTracker = it }
            tracker.cachePrewake(
                image = image,
                rotation = CameraRotation.of(image),
                frontCamera = boundFront,
                cropU = airCropU,
                cropV = airCropV,
                cropSide = airCropSide,
            )
        } catch (_: Throwable) {}
    }

    private fun startAirSwipeBurst(now: Long) {
        if (now >= airSwipeActiveUntilNs) {
            airBurstFrames = 0
            airBurstPendingStart = true
            airRemoteQuietStreak = 0
            if (!remoteAirSwipesActive()) {
                // Lock the spatial framing at burst onset and prime TSM from the
                // cached pre-motion frame so fast 2-3 frame snaps are never missed.
                updateAirCrop(now)
                airSwipeTracker?.primeBurst()
            }
        }
        airSwipeActiveUntilNs = now + 1_450_000_000L
    }

    private fun useRemoteAirGaze(): Boolean =
        remoteFaces && groundControl.faceIntervalNs > 0L

    private fun updateAirGazeFromLocalSighting(
        sighting: FaceDetector.Sighting?,
        now: Long,
    ): Boolean {
        lastAirGazeCheckNs = now
        val frontal = sighting?.frontal
        val nearest = sighting?.nearest
        if (nearest != null) {
            lastFaceU = nearest.x
            lastFaceV = nearest.y
            lastFaceWidth = nearest.boxWidth
            lastFaceAtNs = now
        }
        val looking = frontal != null &&
            abs(frontal.turn) <= AIR_FRONTAL_TURN_MAX &&
            frontal.width >= AIR_GAZE_MIN_WIDTH
        if (looking) {
            airLookingUntilNs = now + AIR_LOOKING_HOLD_NS
            airNotLookingSnoozeActive = false
            return true
        }
        if (nearest != null) {
            airLookingUntilNs = 0L
        } else if (airLookingUntilNs > now + 450_000_000L) {
            // Clamp to a brief 450 ms hand-in-front-of-face occlusion grace
            // so leaning out of frame clears gaze within half a second.
            airLookingUntilNs = now + 450_000_000L
        }
        return false
    }

    private fun checkLocalAirGaze(image: ImageProxy, now: Long): Boolean {
        val detector = faceDetector ?: FaceDetector(context).also { faceDetector = it }
        val sighting = detector.detect(image, CameraRotation.of(image))
        if (detector.isUnavailable) {
            // Fail open on legacy Android 7 devices where LiteRT cannot load.
            airLookingUntilNs = now + AIR_LOOKING_HOLD_NS
            return true
        }
        return updateAirGazeFromLocalSighting(sighting, now)
    }

    private fun updateAirGazeFromRemote(
        faces: List<*>,
        frontalWidth: Float?,
        now: Long,
        sink: EventChannel.EventSink,
    ) {
        lastAirGazeCheckNs = now
        GroundControlVision.nearest(faces)?.let {
            lastFaceU = it.x
            lastFaceV = it.y
            lastFaceWidth = it.width
            lastFaceAtNs = now
        }
        val looking = frontalWidth != null && frontalWidth >= AIR_GAZE_MIN_WIDTH
        if (looking) {
            airLookingUntilNs = now + AIR_LOOKING_HOLD_NS
            airNotLookingSnoozeActive = false
            val pending = pendingAirSwipeDir
            pendingAirSwipeDir = null
            if (pending != null && now - pendingAirSwipeAtNs <= AIR_PENDING_REMOTE_NS) {
                lastSightingNs = now
                mainHandler.post { sink.success(mapOf("airSwipe" to pending)) }
            }
        } else {
            pendingAirSwipeDir = null
            if (faces.isNotEmpty() || now >= airLookingUntilNs) {
                airLookingUntilNs = 0L
                airNotLookingSnoozeActive = true
                clearAirSwipeBurst()
            } else if (airLookingUntilNs > now + 450_000_000L) {
                airLookingUntilNs = now + 450_000_000L
            }
        }
    }

    private fun maybeRequestRemoteAirGaze(
        image: ImageProxy,
        now: Long,
        minIntervalNs: Long,
        sink: EventChannel.EventSink,
    ) {
        if (groundControl.busy(now)) return
        val interval = max(minIntervalNs, groundControl.faceIntervalNs)
        if (now - lastAirGazeCheckNs < interval) return
        lastAirGazeCheckNs = now
        groundControl.prepare(image, true, false, now)?.let { look ->
            mainHandler.post { sink.success(look) }
        }
    }

    private fun handleAirWakeSample(
        image: ImageProxy,
        woke: Boolean,
        now: Long,
        sink: EventChannel.EventSink,
    ) {
        if (!remoteAirSwipesActive()) {
            airSwipeTracker?.onMotionActivity(woke, now)
        }
        if (woke) {
            airRemoteQuietStreak = 0
            lastAirWakeMotionNs = now
            val needsGaze = airSwipeRequireLooking && now >= airLookingUntilNs
            if (needsGaze && airNotLookingSnoozeActive) {
                // Continuous side-desk motion while nobody faces the tablet:
                // keep TSM asleep (0 inferences) and probe gaze at ~1 Hz.
                if (remoteAirSwipesActive()) {
                    if (groundControl.swipesReady &&
                        !groundControl.swipeBusy(now) &&
                        now - lastAirSnoozeProbeNs >= AIR_SNOOZE_RECHECK_NS
                    ) {
                        lastAirSnoozeProbeNs = now
                        groundControl.prepareSwipe(
                            image = image,
                            burstStart = true,
                            mirror = boundFront,
                            sensitivity = airSwipeSensitivity,
                            requireLooking = true,
                            now = now,
                        )?.let { look ->
                            mainHandler.post { sink.success(look) }
                        }
                    }
                } else if (useRemoteAirGaze()) {
                    maybeRequestRemoteAirGaze(image, now, AIR_SNOOZE_RECHECK_NS, sink)
                } else if (now - lastAirGazeCheckNs >= AIR_SNOOZE_RECHECK_NS) {
                    if (checkLocalAirGaze(image, now)) {
                        startAirSwipeBurst(now)
                    } else {
                        maybeCacheAirPrewake(image, now)
                    }
                }
            } else {
                startAirSwipeBurst(now)
                if (!remoteAirSwipesActive() &&
                    airSwipeRequireLooking &&
                    useRemoteAirGaze() &&
                    now >= airLookingUntilNs - 800_000_000L
                ) {
                    maybeRequestRemoteAirGaze(image, now, 500_000_000L, sink)
                }
            }
        } else {
            airRemoteQuietStreak++
            if (airNotLookingSnoozeActive &&
                lastAirWakeMotionNs != 0L &&
                now - lastAirWakeMotionNs >= AIR_SNOOZE_QUIET_RESET_NS
            ) {
                airNotLookingSnoozeActive = false
            }
            if (now >= airSwipeActiveUntilNs && airSwipeActiveUntilNs != 0L) {
                clearAirSwipeBurst()
            }
            maybeCacheAirPrewake(image, now)
        }
        if (now < airSwipeActiveUntilNs && now - lastAirSwipeFeedNs >= airSwipeStepNs()) {
            feedAirSwipe(image, now, sink)
        }
    }

    private fun isAirWakeMovement(curr: IntArray, prev: IntArray): Boolean {
        val noise = noiseGrid
        var sumDelta = 0
        for (i in 0 until CELLS) sumDelta += curr[i] - prev[i]
        val meanDelta = sumDelta / CELLS.toFloat()
        var changed = 0
        var rawChanged = 0
        var brighter = 0
        var changedMagnitude = 0f
        for (i in 0 until CELLS) {
            val delta = curr[i] - prev[i]
            val threshold = if (noise != null) {
                (NOISE_K * noise[i]).coerceIn(THRESHOLD_FLOOR, THRESHOLD_CEILING)
            } else {
                THRESHOLD_FLOOR
            }
            if (abs(delta) >= threshold) {
                rawChanged++
                if (delta > 0) brighter++
            }
            val magnitude = abs(delta - meanDelta)
            if (magnitude >= threshold) {
                changed++
                changedMagnitude += magnitude
            }
        }
        val sameSign = max(brighter, rawChanged - brighter)
        val illumination = rawChanged >= VETO_MIN_CELLS &&
            sameSign * 100 >= rawChanged * SAME_SIGN_PERCENT
        return !illumination && changed >= 4 && changedMagnitude / changed >= 10.5f
    }

    private fun hurriedAirSwipeLook(image: ImageProxy, now: Long, sink: EventChannel.EventSink) {
        if (!airSwipeWanted || airSwipeHeld || paused) return
        val step = airSwipeStepNs()
        if (airWakeReady && now - lastAirWakeCheckNs >= step) {
            lastAirWakeCheckNs = now
            sampleGridInto(image, airWakeCurr)
            val woke = isAirWakeMovement(airWakeCurr, airWakePrev)
            val tmp = airWakePrev
            airWakePrev = airWakeCurr
            airWakeCurr = tmp
            handleAirWakeSample(image, woke, now, sink)
            return
        }
        if (now < airSwipeActiveUntilNs && now - lastAirSwipeFeedNs >= step) {
            feedAirSwipe(image, now, sink)
        }
    }

    private fun updateAirSwipeFromGrid(
        image: ImageProxy,
        changed: Int,
        changedMagnitude: Float,
        illumination: Boolean,
        now: Long,
        sink: EventChannel.EventSink,
    ) {
        val activeMovement = !illumination && changed >= 4 &&
            changedMagnitude / changed >= 10.5f
        handleAirWakeSample(image, activeMovement, now, sink)
    }

    private fun feedAirSwipe(image: ImageProxy, now: Long, sink: EventChannel.EventSink) {
        if (remoteAirSwipesActive() && (!groundControl.swipesReady || groundControl.swipeBusy(now))) return
        lastAirSwipeFeedNs = now
        airBurstFrames++
        if (remoteAirSwipesActive()) {
            if (airBurstPendingStart) {
                airBurstPendingStart = false
                val longIdle = lastRemoteSwipeSentNs == 0L || now - lastRemoteSwipeSentNs > 1_800_000_000L
                val pre = if (longIdle) {
                    groundControl.prepareSwipePrewake(
                        mirror = boundFront,
                        sensitivity = airSwipeSensitivity,
                        requireLooking = airSwipeRequireLooking,
                        now = now,
                    )
                } else {
                    groundControl.discardPrewake()
                    null
                }
                if (pre != null) {
                    mainHandler.post { sink.success(pre) }
                }
                if (!groundControl.swipeBusy(now)) {
                    groundControl.prepareSwipe(
                        image = image,
                        burstStart = pre == null && longIdle,
                        mirror = boundFront,
                        sensitivity = airSwipeSensitivity,
                        requireLooking = airSwipeRequireLooking,
                        now = now,
                    )?.let { look ->
                        lastRemoteSwipeSentNs = now
                        mainHandler.post { sink.success(look) }
                    }
                }
            } else {
                groundControl.prepareSwipe(
                    image = image,
                    burstStart = false,
                    mirror = boundFront,
                    sensitivity = airSwipeSensitivity,
                    requireLooking = airSwipeRequireLooking,
                    now = now,
                )?.let { look ->
                    lastRemoteSwipeSentNs = now
                    mainHandler.post { sink.success(look) }
                }
            }
            if (airRemoteQuietStreak >= 14) {
                clearAirSwipeBurst()
            }
            return
        }
        try {
            val tracker = airSwipeTracker ?: AirSwipeTracker(context).also { airSwipeTracker = it }
            val dir = tracker.feed(
                image = image,
                rotation = CameraRotation.of(image),
                frontCamera = boundFront,
                cropU = airCropU,
                cropV = airCropV,
                cropSide = airCropSide,
                sensitivity = airSwipeSensitivity,
                nowNs = now,
            )
            val slowLocalFace = !android.os.Process.is64Bit() || (faceDetector?.costMs ?: 0f) > 35f
            if (dir != null) {
                if (airSwipeRequireLooking) {
                    if (useRemoteAirGaze()) {
                        if (now >= airLookingUntilNs) {
                            pendingAirSwipeDir = dir
                            pendingAirSwipeAtNs = now
                            maybeRequestRemoteAirGaze(image, now, 0L, sink)
                            return
                        }
                    } else {
                        val staleWindowNs = if (slowLocalFace) 2_200_000_000L else 750_000_000L
                        if (now >= airLookingUntilNs || now - lastAirGazeCheckNs >= staleWindowNs) {
                            if (!checkLocalAirGaze(image, now)) {
                                Log.i(TAG, "air swipe ($dir) ignored: user not looking at screen")
                                tracker.cancelLastCommit()
                                airNotLookingSnoozeActive = true
                                clearAirSwipeBurst()
                                return
                            }
                        }
                    }
                }
                lastSightingNs = now
                mainHandler.post { sink.success(mapOf("airSwipe" to dir)) }
                return
            }

            // Defer unconfirmed local BlazeFace probes on slow 32-bit ARM CPUs
            // (~180 ms/run) until the stroke settles or passes ~0.9 s so active
            // waves never drop camera frames mid-gesture.
            val probeAfterFrames = if (slowLocalFace) 14 else 5
            if (airSwipeRequireLooking &&
                now >= airLookingUntilNs &&
                (airBurstFrames >= probeAfterFrames || (slowLocalFace && tracker.settledQuiet)) &&
                !useRemoteAirGaze()
            ) {
                if (!checkLocalAirGaze(image, now)) {
                    airNotLookingSnoozeActive = true
                    clearAirSwipeBurst()
                    return
                }
            }

            if (tracker.settledQuiet && pendingAirSwipeDir == null) {
                clearAirSwipeBurst()
            }
        } catch (t: Throwable) {
            Log.w(TAG, "air swipe feed failed: $t")
        }
    }

    /**
     * Vision Match with Face Recognition: a face look from a frame between
     * two analysis slots, while someone in view waits for a name (see
     * [GroundControlVision.hurried]). The slots are as far apart as the
     * Motion frame rate asks, half a second by default, which is the pace
     * the faster looks are there to beat. Nothing else reads this frame:
     * the motion grid keeps its own rate. With the hand looks on Ground
     * Control the slots are a quarter second apart already and a face look
     * rides with a hand look there, so none is sent from here: one waiting
     * for its answer would hold up the hand look of the next slot.
     */
    private fun hurriedFaceLook(image: ImageProxy, now: Long, sink: EventChannel.EventSink) {
        if (!remoteFaces || !facesWanted || paused) return
        if (remoteHands && fingersWanted && !handsHeld) return
        if (!groundControl.hurried(now)) return
        val every = max(GroundControlVision.UNNAMED_INTERVAL_NS, groundControl.faceIntervalNs)
        if (now - lastVisionRunNs < every || groundControl.busy(now)) return
        lastVisionRunNs = now
        groundControl.prepare(image, true, false, now)?.let { look ->
            mainHandler.post { sink.success(look) }
        }
    }

    /**
     * Vision Match: Ground Control's answer to a look, on the analyzer
     * thread. Faces go through the same size check and rate limit as the
     * on-device detector's, the hand through [onHandResult]. A failed look
     * ("failed": true) only frees the slot for the next one.
     */
    private fun onGroundControlLook(args: Map<*, *>) {
        val id = (args["id"] as? Number)?.toInt() ?: return
        val look = groundControl.answered(id) ?: return
        if (paused || args["failed"] == true) {
            pendingAirSwipeDir = null
            return
        }
        val now = System.nanoTime()
        val sink = activeSink ?: return
        if (look.face) {
            val faces = args["faces"] as? List<*> ?: emptyList<Any>()
            val width = GroundControlVision.frontalWidth(faces, look.uprightWidth, look.uprightHeight)
            val swipeWidth = GroundControlVision.swipeFacingWidth(faces, look.uprightWidth, look.uprightHeight)
            updateAirGazeFromRemote(faces, swipeWidth, now, sink)
            if (facesWanted) {
                if (width != null) lastSightingNs = now
                reportFacePosition(GroundControlVision.nearest(faces)?.let {
                    facePosition(it.x, it.y, it.width, it.height, it.frontal, it.score)
                }, sink)
                groundControl.faceLook(faces.isNotEmpty(), GroundControlVision.nobodyNamed(args), now)
                if (width != null) {
                    Log.d(TAG, "face (Ground Control): width=${"%.2f".format(width)}")
                    if (width >= faceMinWidth && now - lastFaceEmitNs >= EMIT_INTERVAL_NS) {
                        lastFaceEmitNs = now
                        mainHandler.post { sink.success(mapOf("face" to width.toDouble())) }
                    }
                }
            }
        }
        if (look.hands) {
            val (hands, read) = GroundControlVision.handReport(args["hand"] as? Map<*, *>)
            onHandResult(hands, read, look.sentAtNs)
            if (palmCount > 0) lastSightingNs = now
        }
        if (look.swipes) {
            val faces = args["faces"] as? List<*>
            if (faces != null) {
                val swipeWidth = GroundControlVision.swipeFacingWidth(faces, look.uprightWidth, look.uprightHeight)
                updateAirGazeFromRemote(faces, swipeWidth, now, sink)
            }
            if (args["snooze"] == true) {
                airLookingUntilNs = 0L
                airNotLookingSnoozeActive = true
                clearAirSwipeBurst()
            }
            val dir = args["air_swipe"] as? String
            if (!dir.isNullOrEmpty()) {
                if (airSwipeRequireLooking) {
                    airLookingUntilNs = now + AIR_LOOKING_HOLD_NS
                }
                airNotLookingSnoozeActive = false
                lastSightingNs = now
                mainHandler.post { sink.success(mapOf("airSwipe" to dir)) }
            }
        }
    }

    /**
     * The hand leg (the Show fingers gesture): offer this analyzed frame
     * to the hand tracker (MediaPipe's hand landmarker, live-stream
     * mode); its results come back on [onHandResult]. Returns whether a
     * hand is being tracked, which is what keeps the inference gate open.
     */
    private fun feedHands(image: ImageProxy, now: Long): Boolean {
        try {
            val tracker = handTracker ?: HandTracker(context) { hands, read, atNs ->
                onAnalysis { onHandResult(hands, read, atNs) }
            }.also {
                handTracker = it
                Log.i(TAG, "hand tracker created")
            }
            // The look: a square around where the picture last changed
            // (the hand coming up), held still while a hand is tracked so
            // the tracker's own frame-to-frame tracking is not disturbed;
            // the whole frame when nothing changed recently.
            if (palmCount == 0) {
                if (lastBigChangeNs != 0L && now - lastBigChangeNs <= PALM_ENTRY_NS) {
                    handCropU = activityU
                    handCropV = activityV
                    handCropSide = (activitySize * 1.5f).coerceIn(0.5f, 1f)
                } else {
                    handCropSide = 0f
                }
            }
            tracker.feed(image, CameraRotation.of(image), now, handCropU, handCropV, handCropSide)
        } catch (e: Throwable) {
            // Nothing in here may take the analyzer down (a missing native
            // library on some ABI would surface here as an Error).
            if (handTracker != null || !handTrackerFailed) {
                Log.w(TAG, "hand tracker failed: $e")
            }
            handTrackerFailed = true
        }
        return palmCount > 0
    }

    private var handTrackerFailed = false
    private var lastHandFeedNs = 0L
    private var handCropU = 0.5f
    private var handCropV = 0.5f
    private var handCropSide = 0f

    /**
     * One result off the hand tracker, on the analyzer thread: [hands]
     * seen (0 when none) and the largest one's [read]: its finger count,
     * which digits are up and its tilt off fingers-up. A count is read
     * only from a hand held with the fingers up; a hand at the mouth (a
     * vape, a cup) or on a desk lies sideways or flat and shows nothing.
     * Reports {"palms": n, "fingers": f, "up": [thumb, index, middle,
     * ring, pinky]} per result and {"palms": 0} once when the hand has
     * gone, so the Dart side re-arms.
     */
    private fun onHandResult(hands: Int, read: HandRead?, atNs: Long) {
        val sink = activeSink ?: return
        // A result the tracker still had in flight at the pause would
        // resurrect the presence clearPresence just forgot.
        if (paused || handsHeld) return
        val now = System.nanoTime()
        var fingers = -1
        if (hands > 0 && read != null) {
            fingers = read.fingers
            Log.d(TAG, "hand: fingers=$fingers tilt=${"%.0f".format(read.tilt)} ${read.detail}")
        }
        val raised = hands
        if (raised > 0) {
            if (palmCount == 0) {
                palmCount = raised
                palmSinceNs = now
                presenceSinceNs = now
                pendingCount = 0
                presenceId++
            } else if (raised != palmCount) {
                if (raised == pendingCount) {
                    pendingRuns++
                    if (pendingRuns >= PALM_COUNT_RUNS) {
                        palmCount = raised
                        palmSinceNs = pendingSinceNs
                        pendingCount = 0
                    }
                } else {
                    pendingCount = raised
                    pendingRuns = 1
                    pendingSinceNs = now
                }
            } else {
                pendingCount = 0
            }
            lastPalmSeenNs = now
            val count = palmCount
            val fingerCount = fingers
            val up = read?.up
            mainHandler.post {
                sink.success(mapOf("palms" to count, "fingers" to fingerCount, "up" to up))
            }
        } else if (palmCount > 0 && now - lastPalmSeenNs > PALM_GRACE_NS) {
            palmCount = 0
            pendingCount = 0
            presenceId++
            mainHandler.post {
                sink.success(mapOf("palms" to 0, "fingers" to -1))
            }
        }
    }

    /**
     * Where the grid just changed, for the palm detector's look: the
     * changed cells' bounding box (grid coordinates, sensor orientation)
     * turned upright by [rotation], as a center in fractions of the
     * upright frame's width and height and a size in fractions of its
     * height (the larger side).
     */
    private fun noteActivity(gx0: Int, gy0: Int, gx1: Int, gy1: Int, rotation: Int) {
        if (gx1 < gx0 || gy1 < gy0) return
        // Sensor-frame normalized box.
        val sx0 = gx0.toFloat() / GRID_W
        val sx1 = (gx1 + 1).toFloat() / GRID_W
        val sy0 = gy0.toFloat() / GRID_H
        val sy1 = (gy1 + 1).toFloat() / GRID_H
        // Upright: the inverse of the sampling in VisionInput.fill.
        val u0: Float
        val u1: Float
        val v0: Float
        val v1: Float
        when (rotation) {
            90 -> { u0 = 1f - sy1; u1 = 1f - sy0; v0 = sx0; v1 = sx1 }
            180 -> { u0 = 1f - sx1; u1 = 1f - sx0; v0 = 1f - sy1; v1 = 1f - sy0 }
            270 -> { u0 = sy0; u1 = sy1; v0 = 1f - sx1; v1 = 1f - sx0 }
            else -> { u0 = sx0; u1 = sx1; v0 = sy0; v1 = sy1 }
        }
        val turned = rotation == 90 || rotation == 270
        // Width over height of the upright frame, to put the horizontal
        // extent in units of the height.
        val widthOverHeight = if (turned) GRID_H.toFloat() / GRID_W else GRID_W.toFloat() / GRID_H
        activityU = (u0 + u1) / 2f
        activityV = (v0 + v1) / 2f
        activitySize = max((u1 - u0) * widthOverHeight, v1 - v0)
    }

    /**
     * Adaptive exposure (see [EXPOSURE_CHECK_NS]): a step up when the
     * frame is dark, a step down when it is bright, applied through
     * CameraX's exposure compensation without rebinding.
     */
    private fun steerExposure(grid: IntArray, now: Long) {
        if (lastExposureCheckNs != 0L && now - lastExposureCheckNs < EXPOSURE_CHECK_NS) return
        lastExposureCheckNs = now
        val camera = boundCamera ?: return
        val state = camera.cameraInfo.exposureState
        if (!state.isExposureCompensationSupported) return
        var sum = 0L
        for (v in grid) sum += v
        val mean = (sum / CELLS).toInt()
        val range = state.exposureCompensationRange
        val step = state.exposureCompensationStep
        // One EV per adjustment, in the camera's own steps.
        val perEv = if (step.numerator > 0) max(1, (step.denominator / step.numerator)) else 1
        var wanted = exposureIndex
        if (mean < EXPOSURE_DARK && exposureIndex < range.upper) wanted = minOf(range.upper, exposureIndex + perEv)
        if (mean > EXPOSURE_BRIGHT && exposureIndex > 0) wanted = maxOf(0, exposureIndex - perEv)
        if (wanted == exposureIndex) {
            // Still dark with nothing left to add: the one line that says
            // compensation was not enough on this camera. Written on the
            // third check, once auto exposure has had time to settle on
            // the last step.
            if (mean < EXPOSURE_DARK && exposureIndex > 0) {
                if (++exposureDarkAtTop == EXPOSURE_LIMIT_CHECKS) {
                    CameraDiagnostics.record(diagnosticSession, "exposure limit",
                        "frame mean $mean of 255 at the highest compensation, index $exposureIndex " +
                            "(step $step EV)")
                }
            } else {
                exposureDarkAtTop = 0
            }
            return
        }
        exposureDarkAtTop = 0
        exposureIndex = wanted
        Log.i(TAG, "exposure: frame mean $mean, compensation index $wanted of ${range.lower}..${range.upper}")
        if (exposureRecords < EXPOSURE_RECORD_LIMIT) {
            exposureRecords++
            CameraDiagnostics.record(diagnosticSession, "exposure",
                "frame mean $mean of 255, compensation index $wanted of ${range.lower}..${range.upper} " +
                    "(step $step EV)")
        }
        mainHandler.post {
            try {
                camera.cameraControl.setExposureCompensationIndex(wanted)
            } catch (e: Exception) {
                Log.w(TAG, "exposure compensation failed: $e")
            }
        }
    }

    /** Fresh gate and presence state for a (re)bound session. */
    private fun resetVisionGate() {
        groundControl.reset()
        lastActivityNs = 0L
        lastVisionRunNs = 0L
        lastSightingNs = 0L
        firstAnalyzedNs = 0L
        palmCount = 0
        presenceId++
        palmSinceNs = 0L
        presenceSinceNs = 0L
        lastPalmSeenNs = 0L
        pendingCount = 0
        pendingRuns = 0
        pendingSinceNs = 0L
        visionIntervalNs = VISION_MIN_INTERVAL_NS
        burstCredit = true
        lastBigChangeNs = 0L
        entryStartNs = 0L
    }

    /**
     * The analyzer counted [HUNT_FRAMES] straight frames of global
     * same-signed change under an AE request: this camera's exposure loop
     * is not settling with what it was asked for (issue #164). Escalate
     * one rung of the [aeLevel] ladder and rebuild the session; the
     * restarted stream re-warms exactly like a fresh bind, so the
     * transition cannot read as motion. The ladder exists because the
     * first fallback tried default exposure and that was worse: on the
     * Tab S6 Lite the camera pipeline at its full delivery rate IS the
     * 100% CPU (the hunt itself ran at 9%), so the middle rung keeps the
     * rate pinned low and only surrenders the oscillation freedom.
     */
    private fun onExposureHunt(boundSession: Int) {
        if (session != boundSession || aeLevel >= 2 || boundVideo) return
        val facing = activeFacing ?: return
        val sink = activeSink ?: return
        aeLevel++
        Log.w(
            TAG,
            "auto exposure kept hunting; restarting the camera " +
                (if (aeLevel == 1) "at a fixed low frame rate"
                else "with the hunt detector disarmed") +
                " (issue #164, level $aeLevel)",
        )
        // The teardown half of onCancel; start() bumps the session, so
        // callbacks of the torn-down bind die on their session checks.
        boundCamera?.let { closingCamera = it.cameraInfo }
        previewAnalysis?.let { closingPreviewAnalysis = it }
        previewAnalysis = null
        boundCamera = null
        deviceCamera?.sharedCapture = null
        deviceCamera?.sharedVideoSnapshot = null
        deviceCamera?.clearSharedAnalysis()
        deviceCamera?.sharedDiagnosticSession = null
        deviceCamera?.motionSessionActive = false
        forgetStreamRestart()
        analysis?.clearAnalyzer()
        lifecycle?.destroy()
        lifecycle = null
        provider?.unbindAll()
        analysis = null
        prevGrid = null
        recentGrids.clear()
        noiseGrid = null
        frameCount = 0
        lastProcessedNs = 0L
        lastEmitNs = 0L
        analyzeFromNs = 0L
        huntStreak = 0
        slowAeApplied = false
        resetVisionGate()
        start(facing, sink)
    }

    /**
     * Ask AE for the slowest frame-rate range the sensor offers so dark
     * scenes get long exposures (more photons per frame) instead of cranked
     * gain (more noise). Analysis is throttled far below the sensor rate, so
     * the slower delivery costs nothing; in bright light AE still picks short
     * exposures and the range is irrelevant. Where the device supports it
     * (Android 15+), low-light boost AE mode is enabled on top.
     *
     * Best effort: any failure here just leaves the default AE behavior.
     * After a hunt trip ([onExposureHunt], level 1) the ask changes to the
     * lowest FIXED range instead: a pinned rate keeps the pipeline as
     * cheap as the slow range did while removing the rate freedom the
     * hunt oscillated in. A second trip (level 2) leaves AE alone.
     */
    @OptIn(ExperimentalCamera2Interop::class)
    private fun applyLowLightExposure(
        builder: androidx.camera.core.ExtendableBuilder<*>,
        cameraProvider: ProcessCameraProvider,
        selector: CameraSelector,
    ) {
        slowAeApplied = false
        try {
            val info = selector.filter(cameraProvider.availableCameraInfos).firstOrNull() ?: return
            val camera2Info = Camera2CameraInfo.from(info)
            // Sanity-clamp guards against the legacy quirk of ranges
            // misreported in millifps (7000..30000).
            val ranges = camera2Info.getCameraCharacteristic(
                CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES,
            )?.filter { it.lower >= 1 && it.upper <= 120 }
            if (ranges.isNullOrEmpty()) return
            val want = ceil(requestedFps).toInt()
            val minLowerAll = ranges.minOf { it.lower }
            val slowCandidates = ranges.filter { it.lower == minLowerAll }
            val slowWide = slowCandidates
                .filter { it.upper >= want }.minByOrNull { it.upper }
                ?: slowCandidates.maxByOrNull { it.upper }
                ?: return
            // With hands wanted the analyzer looks 4 times a second and
            // nothing needs frames faster: the lowest fixed rate that
            // covers it. On a legacy camera HAL (an Echo Show 8) every
            // delivered frame is copied through GL, and at the default
            // 30 fps delivery that copy plus the analyzer's receipt of it
            // cost half a core at idle; at 10 fps a sixth of that.
            val handRate = if (palmsWanted || airSwipeWanted) {
                val handFps = if (palmsWanted) ceil(1_000_000_000.0 / PALM_FRAME_SLOT_NS).toInt() else 0
                val airFps = if (airSwipeWanted) 15 else 0
                val neededFps = max(handFps, airFps)
                val fixed = ranges.filter { it.lower == it.upper && it.upper >= neededFps }
                    .minByOrNull { it.upper }
                // A fixed rate only helps when it is below the variable
                // range's ceiling. Some cameras advertise [15,30] and
                // [30,30] only. Forcing the latter guarantees the most
                // expensive pipeline even when exposure could use 15 fps.
                fixed?.takeIf { it.upper < slowWide.upper }
            } else null
            val range = if (handRate != null) {
                handRate
            } else if (aeLevel >= 1) {
                // The hunt fallback: the lowest pinned rate that still
                // covers the analysis cadence, else the lowest pinned rate
                // at all. Cheap comes before stiff: many sensors offer only
                // [30,30] as their fixed range, and restarting into that is
                // restarting into the full-rate pipeline — the very cost
                // this device cannot pay (the Tab S6 Lite's third round of
                // issue #164). A pinned range only wins when its ceiling is
                // no higher than the slow range's; otherwise the slow range
                // stays and this rung only re-warms, with the rung after it
                // disarming the detector. Default exposure never returns.
                val fixed = ranges.filter { it.lower == it.upper }
                val pinned = fixed.filter { it.upper >= want }
                    .minByOrNull { it.upper }
                    ?: fixed.maxByOrNull { it.upper }
                if (pinned != null && pinned.upper <= slowWide.upper) {
                    pinned
                } else {
                    slowWide
                }
            } else {
                // Prefer the tightest range that can still deliver the
                // requested processing rate; fall back to the widest one.
                slowWide
            }
            val extender = Camera2Interop.Extender(builder)
            extender.setCaptureRequestOption(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, range)
            // Level 2 keeps the range but disarms the detector: a residual
            // hunt at a pinned low rate costs almost nothing and the veto
            // already keeps it from waking the screensaver.
            slowAeApplied = handRate == null && aeLevel < 2
            var boost = false
            // Low-light boost only on the first rung: it is itself an AE
            // mode with opinions, and the fallback rung is about taking
            // freedom away from a loop that cannot handle it.
            if (aeLevel == 0 && Build.VERSION.SDK_INT >= 35) {
                val modes = camera2Info.getCameraCharacteristic(
                    CameraCharacteristics.CONTROL_AE_AVAILABLE_MODES,
                )
                if (modes?.contains(AE_MODE_LOW_LIGHT_BOOST) == true) {
                    extender.setCaptureRequestOption(
                        CaptureRequest.CONTROL_AE_MODE, AE_MODE_LOW_LIGHT_BOOST)
                    boost = true
                }
            }
            CameraDiagnostics.record(diagnosticSession, "sensor FPS", "requested=$requestedFps, supported=${ranges.joinToString()}, " +
                "selected=$range, lowLightBoost=$boost, exposureFallback=$aeLevel")
            Log.i(
                TAG,
                "AE fps range $range of ${ranges.joinToString()}, " +
                    "low-light boost=$boost, level=$aeLevel",
            )
        } catch (e: Exception) {
            Log.w(TAG, "low-light exposure setup skipped: ${e.message}")
            CameraDiagnostics.record(diagnosticSession, "exposure setup failure", "using camera defaults", true, e)
        }
    }

    @OptIn(ExperimentalCamera2Interop::class)
    private fun applyStreamingPreviewExposure(builder: androidx.camera.core.Preview.Builder,
                                              provider: ProcessCameraProvider, selector: CameraSelector) {
        try {
            val info = selector.filter(provider.availableCameraInfos).first()
            val ranges = Camera2CameraInfo.from(info).getCameraCharacteristic(
                CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES) ?: return
            val target = streamingFps()
            val selected = streamingFpsRange(ranges.map { it.lower..it.upper }, target) ?: return
            Camera2Interop.Extender(builder).setCaptureRequestOption(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE,
                android.util.Range(selected.first, selected.last))
        } catch (e: Exception) {
            CameraDiagnostics.record(diagnosticSession, "RTSP exposure setup failure", "using camera defaults", true, e)
        }
    }

    @OptIn(ExperimentalCamera2Interop::class)
    /** The rate of whatever the encoder serves: a call rides RTSP's when both run. */
    private fun streamingFps(): Int {
        val config = if (boundRtsp) rtspConfig else boundIntercom ?: rtspConfig
        return (config["fps"] as? Number)?.toInt()?.coerceIn(5, 30) ?: 10
    }

    private fun applyStreamingExposure(builder: ImageAnalysis.Builder, cameraProvider: ProcessCameraProvider, selector: CameraSelector) {
        try {
            val info = selector.filter(cameraProvider.availableCameraInfos).first()
            val ranges = Camera2CameraInfo.from(info).getCameraCharacteristic(
                CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES) ?: return
            val target = streamingFps()
            val selected = streamingFpsRange(ranges.map { it.lower..it.upper }, target) ?: return
            val range = android.util.Range(selected.first, selected.last)
            Camera2Interop.Extender(builder).setCaptureRequestOption(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, range)
            Log.i(TAG, "RTSP sensor FPS $range, requested $target")
            CameraDiagnostics.record(diagnosticSession, "sensor FPS", "requested=$target, supported=${ranges.joinToString()}, selected=$range")
        } catch (e: Exception) {
            Log.w(TAG, "RTSP exposure setup skipped: ${e.message}")
            CameraDiagnostics.record(diagnosticSession, "RTSP exposure setup failure", "using camera defaults", true, e)
        }
    }

    /** Reduce the Y plane to a [CELLS]-long grid of sparse cell averages. */
    private fun sampleGrid(image: ImageProxy): IntArray =
        IntArray(CELLS).also { sampleGridInto(image, it) }

    private fun sampleGridInto(image: ImageProxy, grid: IntArray) {
        val plane = image.planes[0]
        val buffer = plane.buffer
        val rowStride = plane.rowStride
        val pixelStride = plane.pixelStride
        val w = image.width
        val h = image.height
        val limit = buffer.limit()

        for (gy in 0 until GRID_H) {
            val y0 = gy * h / GRID_H
            val y1 = (gy + 1) * h / GRID_H
            for (gx in 0 until GRID_W) {
                val x0 = gx * w / GRID_W
                val x1 = (gx + 1) * w / GRID_W
                var sum = 0
                var n = 0
                for (sy in 0 until SAMPLES) {
                    val py = y0 + (y1 - y0) * (sy * 2 + 1) / (SAMPLES * 2)
                    val rowBase = py * rowStride
                    for (sx in 0 until SAMPLES) {
                        val px = x0 + (x1 - x0) * (sx * 2 + 1) / (SAMPLES * 2)
                        val idx = rowBase + px * pixelStride
                        if (idx >= 0 && idx < limit) {
                            sum += buffer.get(idx).toInt() and 0xFF
                            n++
                        }
                    }
                }
                grid[gy * GRID_W + gx] = if (n > 0) sum / n else 0
            }
        }
    }

    override fun onCancel(arguments: Any?) {
        listenGeneration++
        activeSink = null
        // Dart re-listens when motion policy changes. Allow that round trip
        // to reuse the live video surface and encoder without a recording gap.
        cancelPending?.let { mainHandler.removeCallbacks(it) }
        cancelPending = Runnable { releaseCamera() }.also { mainHandler.postDelayed(it, if (boundVideo) 250L else 0L) }
    }

    private fun releaseCamera(keepPendingRtspClients: Boolean = false) {
        if (boundCamera != null || rtspEncoder != null) {
            CameraDiagnostics.record(diagnosticSession, "release", "camera=$captureCameraId, " +
                "state=${boundCamera?.cameraInfo?.cameraState?.value?.type}, encoder=${rtspEncoder?.codecName}, " +
                "RTSP=$boundRtsp, retry=$keepPendingRtspClients")
        }
        session++
        boundCamera?.let { closingCamera = it.cameraInfo }
        rtspEncoder?.let { closingEncoder = it }
        previewAnalysis?.let { closingPreviewAnalysis = it }
        if (boundRtsp && boundRtspServer?.demand == true) {
            boundRtspServer?.resetVideo(keepPendingRtspClients)
        }
        activeFacing = null
        deviceCamera?.sharedCapture = null
        deviceCamera?.sharedVideoSnapshot = null
        deviceCamera?.clearSharedAnalysis()
        deviceCamera?.sharedDiagnosticSession = null
        deviceCamera?.motionSessionActive = false
        boundCamera = null
        stopFollowingDisplayRotation()
        forgetStreamRestart()
        analysis?.clearAnalyzer()
        lifecycle?.destroy()
        lifecycle = null
        provider?.unbindAll()
        analysis = null
        previewAnalysis = null
        rtspEncoder = null
        boundRtsp = false
        boundRtspServer = null
        boundVideoConfig = null
        boundIntercom = null
    }

    fun dispose() {
        // The Activity is going, and this session with it, while the Dart
        // side keeps running on the cached engine with its subscription
        // intact: say so, or it never learns the camera is gone (measured
        // on a Tab S9: a restart's clear-task relaunch and the HOME intent
        // on a launcher kiosk both evict the running Activity, and motion
        // and face detection stayed dead until a setting toggle). Dart
        // rebinds on the next Activity's attach.
        activeSink?.error("detached", "camera session torn down with its Activity", null)
        disposed = true
        listenGeneration++
        setRtspAudio(false)
        rtspChannel.setMethodCallHandler(null)
        stopOnvifDiscovery()
        rtsp?.close()
        rtsp = null
        onvifService = null
        cancelPending?.let { mainHandler.removeCallbacks(it) }
        releaseCamera()
        eventChannel.setStreamHandler(null)
        controlChannel.setMethodCallHandler(null)
        activeSink = null
        // On the analyzer's own thread, after any frame still in flight.
        analysisExecutor.execute {
            faceDetector?.close()
            faceDetector = null
            handTracker?.close()
            handTracker = null
            airSwipeTracker?.close()
            airSwipeTracker = null
        }
        analysisExecutor.shutdown()
    }

}
