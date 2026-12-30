package me.jxl.kiosk_satellite

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Matrix
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.util.Size
import android.view.Surface
import android.view.WindowManager
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.camera2.interop.Camera2Interop
import androidx.camera.camera2.interop.ExperimentalCamera2Interop
import androidx.camera.core.CameraInfo
import androidx.camera.core.CameraSelector
import androidx.camera.core.CameraState
import androidx.camera.core.ExperimentalLensFacing
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.ImageProxy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicReference

/**
 * Single-shot stills from the device's own camera (the Camera settings
 * section), sharing the sensor with [CameraMotion] instead of fighting it
 * for it.
 *
 * Android gives a camera to one open session at a time, so the two features
 * coordinate through this class:
 *
 *  - While motion detection has the camera bound, it also pre-binds an
 *    [ImageCapture] use case and parks it here ([sharedCapture]). A snapshot
 *    then rides the existing session: no second open, no session
 *    reconfigure, and no auto-exposure resettle. That last one is the
 *    important one: binding a use case on demand instead would make AE
 *    resettle, and a global luminance swing is exactly what the motion
 *    analyzer reads as motion, so every snapshot would wake the screensaver.
 *    ImageCapture encodes a JPEG only when takePicture is called, but its
 *    output still counts toward the camera's simultaneous stream limit.
 *    On cameras that reject that combination, [sharedAnalysis] serves a
 *    requested still from the next analysis frame at its capture resolution.
 *
 *  - With no motion session up, a snapshot opens the camera, takes one
 *    frame, and releases everything. Nothing stays open between snapshots,
 *    so interval snapshots cost only the captures themselves.
 *
 *  - A camera whose HAL once left a JPEG capture unanswered ([jpegHung]) is
 *    never sent another one. Both paths above take its stills from analysis
 *    frames.
 */
class DeviceCamera(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "kiosk_satellite/camera"
        private const val TAG = "DeviceCamera"

        // The default target (the 480p tier): fine for a Home Assistant
        // still, and a lightweight payload. The Dart side passes the
        // configured tier's size with every call, so this only backstops
        // missing arguments.
        private val DEFAULT_TARGET = Size(640, 480)
        private const val JPEG_QUALITY = 80

        /** How long a capture (or the provider behind it) may take before
         *  the caller gets an error instead of silence. Generous: a cold
         *  camera open plus capture is a few seconds at worst. */
        private const val PROVIDER_TIMEOUT_MS = 20_000L
        private const val TIMEOUT_MESSAGE = "the camera did not answer in time"

        /** How long an abort may take before the camera closes anyway. A
         *  HAL has to answer a flush within a second. */
        private const val ABORT_WAIT_MS = 2_000L

        /** How long before a JPEG request the frames may have stopped and
         *  still count as stopped by it. Frames can be 200 ms apart. */
        private const val JPEG_STALL_SLACK_MS = 1_000L

        /** Auto exposure needs a moment after a cold open. A capture request
         *  waits for it, an analysis frame does not. */
        private const val ANALYSIS_SETTLE_MS = 1_500L
    }

    private val channel = MethodChannel(messenger, CHANNEL)
    private val mainHandler = Handler(Looper.getMainLooper())

    /** The motion session's pre-bound capture use case. Main thread only;
     *  set by [CameraMotion] while its session is up. */
    var sharedCapture: ImageCapture? = null

    /** The camera behind [sharedCapture]. Main thread only. */
    var sharedCaptureCamera: CameraInfo? = null
    var sharedVideoSnapshot: (((ByteArray?, String?) -> Unit) -> Unit)? = null
    var sharedDiagnosticSession: String? = null
    private var snapshotDiagnostic = "snapshot"

    /** A fallback snapshot uses the next analysis frame without another output. */
    var sharedAnalysis = false
    private val pendingAnalysis = AtomicReference<((ByteArray?, String?) -> Unit)?>(null)

    fun clearSharedAnalysis() {
        sharedAnalysis = false
        pendingAnalysis.getAndSet(null)?.invoke(null, "camera session ended during snapshot")
    }

    fun hasPendingAnalysisSnapshot(): Boolean = pendingAnalysis.get() != null

    /** Called before analyzer throttling. Conversion runs only for a requested still. */
    fun captureAnalysisFrame(image: ImageProxy) {
        val done = pendingAnalysis.getAndSet(null) ?: return
        val diagnosticId = snapshotDiagnostic
        var bitmap: Bitmap? = null
        var rotated: Bitmap? = null
        try {
            bitmap = image.toBitmap()
            val rotation = CameraRotation.of(image)
            rotated = if (rotation == 0) bitmap else Bitmap.createBitmap(
                bitmap, 0, 0, bitmap.width, bitmap.height,
                Matrix().apply { postRotate(rotation.toFloat()) }, true,
            )
            val out = ByteArrayOutputStream()
            check(rotated.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, out))
            val bytes = out.toByteArray()
            CameraDiagnostics.record(diagnosticId, "analysis snapshot", "actual=${image.width}x${image.height}, rotation=$rotation")
            mainHandler.post { done(bytes, null) }
        } catch (e: Exception) {
            CameraDiagnostics.record(diagnosticId, "analysis snapshot failure", "frame conversion", true, e)
            mainHandler.post { done(null, "analysis snapshot failed: ${e.message}") }
        } finally {
            if (rotated !== bitmap) rotated?.recycle()
            bitmap?.recycle()
        }
    }

    /** Whether [CameraMotion] currently owns the camera. Main thread only.
     *  Without a shared capture or analysis frame, snapshots report busy
     *  rather than evict the motion stream. */
    var motionSessionActive = false

    /** One capture at a time; the Dart side serializes too, this is the
     *  native-side backstop. Main thread only. */
    private var busy = false

    private val jpegHangs by lazy { CameraJpegHangs.of(context) }
    private val legacyAnalysis by lazy { CameraLegacyAnalysis.of(context) }

    /** The camera a JPEG request went to, until that request ends. Main
     *  thread only. */
    private var jpegCamera: CameraInfo? = null
    private var jpegIssuedAt = 0L

    /** The running session, the only handle that can abort a capture. */
    @Volatile private var captureSession: CameraCaptureSession? = null
    private val sessionWatcher = object : CameraCaptureSession.StateCallback() {
        override fun onConfigured(session: CameraCaptureSession) {
            captureSession = session
        }

        override fun onConfigureFailed(session: CameraCaptureSession) = Unit

        override fun onClosed(session: CameraCaptureSession) {
            if (captureSession === session) captureSession = null
        }
    }

    /** Whether this camera must take its stills from analysis frames. */
    fun jpegHung(cameraId: String): Boolean = jpegHangs.hung(cameraId)

    /** The motion session stopped receiving frames. A JPEG request that went
     *  out around the last frame and is still unanswered is the cause, and
     *  this runs ahead of the snapshot's own timeout: reopening the camera
     *  would fail the request as closed and hide the hang. Returns whether
     *  it took over, and [reopen] then runs after the abort. */
    fun abortStalledJpeg(lastFrameAtMs: Long, reopen: () -> Unit): Boolean {
        val camera = jpegCamera ?: return false
        val afterFrames = jpegIssuedAt > lastFrameAtMs + JPEG_STALL_SLACK_MS
        if (afterFrames || camera.cameraState.value?.type != CameraState.Type.OPEN) return false
        abortHungJpeg(camera, snapshotDiagnostic, reopen)
        return true
    }

    private val usbCameras = UsbCameraWatch(
        context,
        list = { answer -> CameraEnumeration.read(context, answer) },
        usbCameras = { usbCameraCount(context) },
        report = ::camerasListed,
    )

    init {
        channel.setMethodCallHandler(this)
        usbCameras.start()
    }

    fun dispose() {
        usbCameras.stop()
        channel.setMethodCallHandler(null)
    }

    /** The cameras were listed again. The Dart side compares the list with
     *  the one it knows and binds the camera again where that is needed. */
    private fun camerasListed(listing: UsbCameraWatch.Listing) {
        noteStaleCameraX(context, listing)
        freshenCameraX()
        channel.invokeMethod(
            "camerasListed",
            mapOf(
                "facings" to listing.facings,
                "labels" to listing.labels,
                "unplugged" to listing.unplugged,
                "replugged" to listing.replugged,
                "unsupported" to listing.unsupported,
            ),
        )
    }

    /** Restart a CameraX that lost a USB camera, unless a session runs on
     *  it. The session's next bind does it then. */
    private fun freshenCameraX() {
        if (!motionSessionActive && !busy) restartStaleCameraX(context)
    }

    /** The capture use case both the ephemeral path and [CameraMotion]'s
     *  pre-bind use, so the output is identical either way. CameraX maps
     *  [target] to the nearest size the camera actually offers. The display
     *  rotation is baked in at build time: assigning targetRotation on a
     *  bound use case resets its pipeline, which fragile legacy HALs have
     *  answered by silently dropping the in-flight capture. */
    private val streamCapabilities by lazy { CameraStreamCapabilities(context, snapshot = ::buildCapture) }

    @OptIn(ExperimentalCamera2Interop::class)
    fun buildCapture(target: Size = DEFAULT_TARGET): ImageCapture {
        val builder = ImageCapture.Builder()
            .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
            .setResolutionSelector(stillResolution(target))
            .setJpegQuality(JPEG_QUALITY)
            .setTargetRotation(displayRotation())
        Camera2Interop.Extender(builder).setSessionStateCallback(sessionWatcher)
        return builder.build()
    }

    private fun stillResolution(target: Size): ResolutionSelector =
        ResolutionSelector.Builder()
            .setResolutionStrategy(
                ResolutionStrategy(
                    target,
                    ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER,
                ),
            )
            .build()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "snapshot" -> {
                val facing = cameraSelectorFor(call.argument<String>("camera"))
                val target = Size(
                    call.argument<Int>("width") ?: DEFAULT_TARGET.width,
                    call.argument<Int>("height") ?: DEFAULT_TARGET.height,
                )
                CameraRotation.apply(call.argument<Any>("rotation"))
                mainHandler.post { snapshot(facing, target, result) }
            }
            // Whether the device has a usable camera at all: hardware
            // with no camera service (e-ink tablets) and a privacy shutter
            // that unplugs the camera both get warnings in the settings
            // instead of switches that can only fail. Camera2's plain
            // enumeration is the whole answer. CameraX is never touched
            // here: on cameraless hardware its camera presence tracking
            // (CameraX 1.5+) registers availability callbacks that make
            // the platform retry the missing camera service every second,
            // forever - a log line and a binder attempt per second that
            // pegged a weak SoC at 100% CPU (issue #193). And where a
            // camera exists, asking CameraX to confirm gave an answer that
            // depended on timing: a fast initialization failure said no
            // while a slow one fell back to Camera2 and said yes, so a
            // tablet with a phantom camera in its HAL showed its camera
            // entities on some boots and not others. A camera Camera2
            // lists but CameraX cannot open reports that plainly when it
            // is used.
            "hasCamera" -> CameraEnumeration.facings(context) { result.success(it.isNotEmpty()) }
            // The lens facings that exist, for pickers that should not
            // offer a camera the device does not have.
            "facings" -> CameraEnumeration.facings(context) { result.success(it) }
            "cameras" -> CameraEnumeration.read(context) { cameras ->
                result.success(
                    cameras?.options?.map {
                        mapOf("key" to it.key, "label" to it.label)
                    } ?: emptyList<Map<String, String>>(),
                )
            }
            "streamResolutions" -> try {
                result.success(cameraStreamResolutions(context, call.argument<String>("camera") ?: "front"))
            } catch (e: Exception) {
                result.error("camera", "Could not read camera resolutions: ${e.message}", null)
            } catch (e: AssertionError) {
                result.error("camera", "Could not read camera resolutions: ${e.message}", null)
            }
            "streamCapabilities" -> {
                freshenCameraX()
                streamCapabilities.read(
                    call.argument<String>("camera") ?: "front",
                    (call.argument<Number>("fps")?.toInt() ?: 10).coerceIn(5, 30),
                    (call.argument<Number>("bitrate")?.toInt() ?: 500_000).coerceIn(100_000, 8_000_000),
                    Size(call.argument<Number>("snapshotWidth")?.toInt() ?: 640,
                        call.argument<Number>("snapshotHeight")?.toInt() ?: 480),
                ) { value, error ->
                    if (error != null) result.error("camera", "Could not check streaming sizes: ${error.message}", null)
                    else result.success(value)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun snapshot(
        facing: CameraSelector,
        target: Size,
        result: MethodChannel.Result,
    ) {
        if (busy) {
            result.error("busy", "a snapshot is already in progress", null)
            return
        }
        busy = true
        snapshotDiagnostic = CameraDiagnostics.session("snapshot")
        val diagnosticId = snapshotDiagnostic
        val startedAt = android.os.SystemClock.elapsedRealtime()
        CameraDiagnostics.record(diagnosticId, "request", "parent=$sharedDiagnosticSession, " +
            "camera=${facingName(facing)}, requested=$target, " +
            "mode=${if (sharedCapture != null) "shared JPEG" else if (sharedVideoSnapshot != null) "video" else if (sharedAnalysis) "analysis" else "standalone"}")
        var completed = false
        // The idle path parks its teardown here so that EVERY exit — a
        // frame, a capture error, or the watchdog below — releases the
        // camera. A timed-out attempt that stayed bound poisoned all later
        // ones: the next bind detached the leaked use case mid-capture,
        // a session reset fragile HALs answer by silently dropping the
        // in-flight request.
        var cleanup: (() -> Unit)? = null
        val done = done@{ bytes: ByteArray?, error: String? ->
            if (completed) return@done
            completed = true
            busy = false
            jpegCamera = null
            cleanup?.invoke()
            val elapsed = android.os.SystemClock.elapsedRealtime() - startedAt
            if (bytes != null) {
                CameraDiagnostics.record(diagnosticId, "complete", "bytes=${bytes.size}, elapsedMs=$elapsed")
                result.success(bytes)
            } else {
                CameraDiagnostics.record(diagnosticId, "snapshot failure", "elapsedMs=$elapsed: ${error ?: "capture failed"}", true)
                result.error("camera", error ?: "capture failed", null)
            }
        }
        // Self-heal: a capture that never completes (a CameraX init that
        // never resolves its provider, a HAL that never delivers) must not
        // wedge `busy` until app restart and leave the caller waiting on
        // silence. `done` is idempotent, so a late real completion is a
        // no-op after this fires. An open camera sitting on a JPEG request
        // is the HAL failing to answer, not a slow start.
        mainHandler.postDelayed(
            {
                val camera = jpegCamera
                if (!completed && camera?.cameraState?.value?.type == CameraState.Type.OPEN) {
                    abortHungJpeg(camera, diagnosticId) { done(null, TIMEOUT_MESSAGE) }
                } else {
                    done(null, TIMEOUT_MESSAGE)
                }
            },
            PROVIDER_TIMEOUT_MS,
        )

        // Motion session up: ride it. The selector and target are ignored
        // on purpose; motion and snapshots share one camera choice and one
        // resolution setting (Camera settings), so the pre-bound capture
        // already matches the request.
        sharedCapture?.let {
            take(it, sharedCaptureCamera, done)
            return
        }
        sharedVideoSnapshot?.let {
            it(done)
            return
        }
        if (sharedAnalysis) {
            pendingAnalysis.set(done)
            cleanup = { pendingAnalysis.compareAndSet(done, null) }
            return
        }
        if (motionSessionActive) {
            done(null, "camera busy with motion detection")
            return
        }

        // No camera hardware: answer plainly without waking CameraX, whose
        // presence tracking would retry the missing camera service forever
        // (see the hasCamera comment, issue #193).
        CameraEnumeration.facings(context) { facings ->
            if (completed) return@facings
            if (facings.isEmpty()) {
                done(null, NO_CAMERA_MESSAGE)
                return@facings
            }
            // See LegacyCameraShim: failed opens on a HAL1 camera leak threads.
            LegacyCameraShim.restartIfSpent(context)
            snapshotIdle(facing, target, diagnosticId, done) { cleanup = it }
        }
    }

    /** Idle: open, take one frame, release. */
    private fun snapshotIdle(
        facing: CameraSelector,
        target: Size,
        diagnosticId: String,
        done: (ByteArray?, String?) -> Unit,
        parkCleanup: (() -> Unit) -> Unit,
    ) {
        restartStaleCameraX(context)
        val future = ProcessCameraProvider.getInstance(context)
        future.addListener({
            val provider = try {
                future.get()
            } catch (e: Exception) {
                CameraDiagnostics.record(diagnosticId, "snapshot provider failure", "CameraX initialization", true, e)
                done(null, "camera provider unavailable: ${e.message}")
                return@addListener
            }
            // The motion session may have started while the provider future
            // resolved; opening now would evict it mid-bind.
            if (motionSessionActive) {
                val shared = sharedCapture
                if (shared != null) take(shared, sharedCaptureCamera, done)
                else done(null, "camera busy with motion detection")
                return@addListener
            }
            val selector = resolveCameraSelector(provider, facing)
            if (selector == null) {
                done(null, rejectedCamerasMessage(context, provider))
                return@addListener
            }
            val cameraInfo = selector.filter(provider.availableCameraInfos).first()
            @OptIn(ExperimentalCamera2Interop::class)
            val cameraId = Camera2CameraInfo.from(cameraInfo).cameraId
            if (jpegHung(cameraId)) {
                if (legacyAnalysis.marked(cameraId)) {
                    snapshotFromPreview(provider, selector, cameraInfo, target, diagnosticId, done, parkCleanup)
                } else {
                    snapshotFromAnalysis(provider, selector, target, diagnosticId, done, parkCleanup)
                }
                return@addListener
            }
            val capture = buildCapture(target)
            val owner = CameraLifecycle()
            // Parked before the bind: whichever way this attempt ends,
            // done() destroys the owner and releases its use cases. Calling
            // provider.unbind afterward scans CameraX 1.5's stale owner keys
            // and logs an invalid-camera warning for each one.
            parkCleanup { owner.destroy() }
            val camera = try {
                provider.bindToLifecycle(owner, selector, capture).also {
                    Flashlight.attach(it, owner)
                    owner.resume()
                }
            } catch (e: Exception) {
                CameraDiagnostics.record(diagnosticId, "snapshot bind failure", "requested=$target", true, e)
                done(null, "could not open camera: ${e.message}")
                return@addListener
            }
            take(capture, camera.cameraInfo, done)
        }, ContextCompat.getMainExecutor(context))
    }

    /** Idle on a camera that left a JPEG unanswered: open, let exposure
     *  settle, keep one analysis frame, release. */
    private fun snapshotFromAnalysis(
        provider: ProcessCameraProvider,
        selector: CameraSelector,
        target: Size,
        diagnosticId: String,
        done: (ByteArray?, String?) -> Unit,
        parkCleanup: (() -> Unit) -> Unit,
    ) {
        val analysis = ImageAnalysis.Builder()
            .setResolutionSelector(stillResolution(target))
            .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
            .setTargetRotation(displayRotation())
            .build()
        val frames = Executors.newSingleThreadExecutor()
        var firstFrameAt = 0L
        analysis.setAnalyzer(frames) { image ->
            try {
                val now = android.os.SystemClock.elapsedRealtime()
                if (firstFrameAt == 0L) firstFrameAt = now
                if (now - firstFrameAt >= ANALYSIS_SETTLE_MS) captureAnalysisFrame(image)
            } finally {
                image.close()
            }
        }
        val owner = CameraLifecycle()
        parkCleanup {
            pendingAnalysis.compareAndSet(done, null)
            analysis.clearAnalyzer()
            owner.destroy()
            frames.shutdown()
        }
        pendingAnalysis.set(done)
        try {
            Flashlight.attach(provider.bindToLifecycle(owner, selector, analysis), owner)
            owner.resume()
        } catch (e: Exception) {
            CameraDiagnostics.record(diagnosticId, "snapshot bind failure", "requested=$target, analysis", true, e)
            done(null, "could not open camera: ${e.message}")
        }
    }

    /** Idle on a camera that needs both non-JPEG stills and SurfaceTexture preview frames. */
    private fun snapshotFromPreview(
        provider: ProcessCameraProvider,
        selector: CameraSelector,
        cameraInfo: CameraInfo,
        target: Size,
        diagnosticId: String,
        done: (ByteArray?, String?) -> Unit,
        parkCleanup: (() -> Unit) -> Unit,
    ) {
        val preview = androidx.camera.core.Preview.Builder()
            .setResolutionSelector(stillResolution(target))
            .setTargetRotation(displayRotation())
            .build()
        val frames = Executors.newSingleThreadExecutor()
        val executor = ContextCompat.getMainExecutor(context)
        val owner = CameraLifecycle()
        var activeBridge: CameraPreviewAnalysis? = null
        var closed = false
        var firstFrameAt = 0L
        preview.setSurfaceProvider(executor) { request ->
            if (closed) {
                request.willNotProvideSurface()
                return@setSurfaceProvider
            }
            var preparing = false
            var prepared: CameraPreviewAnalysis? = null
            val scaled = videoPictureSize(
                target.width to target.height,
                request.resolution.width to request.resolution.height,
            ).let { (w, h) -> Size(w, h) }
            request.setTransformationInfoListener(executor) { info ->
                if (closed) {
                    request.willNotProvideSurface()
                    return@setTransformationInfoListener
                }
                val transform = RtspVideoTransform(
                    info.rotationDegrees,
                    cameraInfo.sensorRotationDegrees,
                    cameraInfo.lensFacing == CameraSelector.LENS_FACING_FRONT,
                    info.hasCameraTransform(),
                )
                val existing = prepared
                if (existing != null) {
                    existing.updateTransform(transform, info.rotationDegrees)
                    return@setTransformationInfoListener
                }
                if (preparing) return@setTransformationInfoListener
                preparing = true
                val bridge = CameraPreviewAnalysis(
                    request.resolution,
                    scaled,
                    transform,
                    info.rotationDegrees,
                    shouldSample = { nowNs ->
                        val settled = firstFrameAt != 0L &&
                            android.os.SystemClock.elapsedRealtime() - firstFrameAt >= ANALYSIS_SETTLE_MS
                        firstFrameAt == 0L || settled
                    },
                    analysisExecutor = frames,
                    diagnosticSession = diagnosticId,
                    onAlive = {
                        if (firstFrameAt == 0L) firstFrameAt = android.os.SystemClock.elapsedRealtime()
                    },
                    onError = { message -> mainHandler.post { done(null, message) } },
                ) { image ->
                    if (firstFrameAt == 0L) firstFrameAt = android.os.SystemClock.elapsedRealtime()
                    if (android.os.SystemClock.elapsedRealtime() - firstFrameAt >= ANALYSIS_SETTLE_MS) {
                        captureAnalysisFrame(image)
                    }
                }
                kotlin.concurrent.thread(name = "camera-snapshot-preview") {
                    val made = try {
                        Result.success(bridge.surface())
                    } catch (e: Exception) {
                        Result.failure(e)
                    }
                    executor.execute {
                        preparing = false
                        val surface = made.getOrElse { e ->
                            request.willNotProvideSurface()
                            done(null, "could not open camera: ${e.message}")
                            return@execute
                        }
                        if (closed) {
                            request.willNotProvideSurface()
                            kotlin.concurrent.thread(name = "camera-snapshot-release") { bridge.close() }
                            return@execute
                        }
                        prepared = bridge
                        activeBridge = bridge
                        request.provideSurface(surface, executor) {
                            request.clearTransformationInfoListener()
                            kotlin.concurrent.thread(name = "camera-snapshot-release") { bridge.close() }
                        }
                    }
                }
            }
        }
        parkCleanup {
            closed = true
            pendingAnalysis.compareAndSet(done, null)
            owner.destroy()
            val bridge = activeBridge
            activeBridge = null
            if (bridge != null) {
                kotlin.concurrent.thread(name = "camera-snapshot-release") {
                    bridge.close()
                    frames.shutdown()
                }
            } else {
                frames.shutdown()
            }
        }
        pendingAnalysis.set(done)
        try {
            Flashlight.attach(provider.bindToLifecycle(owner, selector, preview), owner)
            owner.resume()
        } catch (e: Exception) {
            CameraDiagnostics.record(diagnosticId, "snapshot bind failure", "requested=$target, preview", true, e)
            done(null, "could not open camera: ${e.message}")
        }
    }

    /** The HAL never answered a JPEG request. Closing the camera now can
     *  hang in the HAL until a reboot, so the rule against JPEG is saved
     *  first. CameraX closes without flushing the request, so this aborts it
     *  and closes only once it fails or the wait runs out. The abort is a
     *  binder call into that same HAL, so it stays off the main thread. */
    @OptIn(ExperimentalCamera2Interop::class)
    private fun abortHungJpeg(camera: CameraInfo, diagnosticId: String, finish: () -> Unit) {
        jpegCamera = null
        val cameraId = Camera2CameraInfo.from(camera).cameraId
        jpegHangs.remember(cameraId)
        Log.w(TAG, "camera $cameraId left a JPEG capture unanswered, snapshots now use analysis frames")
        CameraDiagnostics.record(diagnosticId, "JPEG hang", "camera=$cameraId, using analysis snapshots", true)
        if (sharedCapture != null) {
            sharedCapture = null
            sharedAnalysis = true
        }
        val session = captureSession
        if (session == null) {
            finish()
            return
        }
        kotlin.concurrent.thread(name = "camera-abort", isDaemon = true) {
            try {
                session.abortCaptures()
                CameraDiagnostics.record(diagnosticId, "JPEG abort", "camera=$cameraId, returned")
            } catch (e: Exception) {
                CameraDiagnostics.record(diagnosticId, "JPEG abort failure", "camera=$cameraId", true, e)
            }
        }
        mainHandler.postDelayed(finish, ABORT_WAIT_MS)
    }

    private fun take(
        capture: ImageCapture,
        camera: CameraInfo?,
        done: (ByteArray?, String?) -> Unit,
        diagnosticId: String = snapshotDiagnostic,
    ) {
        // Only assign on an actual change (a rotated kiosk since the use
        // case was built): the assignment itself resets a bound pipeline,
        // which fragile legacy HALs answer by dropping the capture.
        val rotation = displayRotation()
        if (capture.targetRotation != rotation) {
            capture.targetRotation = rotation
        }
        jpegCamera = camera
        jpegIssuedAt = android.os.SystemClock.elapsedRealtime()
        capture.takePicture(
            ContextCompat.getMainExecutor(context),
            object : ImageCapture.OnImageCapturedCallback() {
                override fun onCaptureSuccess(image: ImageProxy) {
                    CameraDiagnostics.record(diagnosticId, "JPEG snapshot", "actual=${image.width}x${image.height}, rotation=${image.imageInfo.rotationDegrees}, extraRotation=${CameraRotation.extraDegrees}")
                    val rotation = image.imageInfo.rotationDegrees
                    val bytes = try {
                        jpegBytes(image)
                    } finally {
                        image.close()
                    }
                    if (bytes == null) {
                        done(null, "unexpected capture format")
                        return
                    }
                    if (CameraRotation.extraDegrees == 0) {
                        Log.i(TAG, "snapshot: ${bytes.size} bytes")
                        done(bytes, null)
                        return
                    }
                    // Camera rotation is set: the still is decoded and
                    // turned, which is too slow for the main thread.
                    kotlin.concurrent.thread(name = "camera-rotate", isDaemon = true) {
                        val turned = try {
                            CameraRotation.jpeg(bytes, rotation, JPEG_QUALITY)
                        } catch (e: Exception) {
                            CameraDiagnostics.record(diagnosticId, "JPEG rotation failure", "rotation=$rotation", true, e)
                            bytes
                        } catch (e: OutOfMemoryError) {
                            CameraDiagnostics.record(diagnosticId, "JPEG rotation failure", "rotation=$rotation, out of memory", true)
                            bytes
                        }
                        mainHandler.post {
                            Log.i(TAG, "snapshot: ${turned.size} bytes")
                            done(turned, null)
                        }
                    }
                }

                override fun onError(e: ImageCaptureException) {
                    CameraDiagnostics.record(diagnosticId, "JPEG capture failure", "code=${e.imageCaptureError}", true, e)
                    done(null, "capture failed: ${e.message}")
                }
            },
        )
    }

    /** takePicture's in-memory callback delivers a JPEG in plane 0, with
     *  the orientation recorded in its EXIF header. */
    private fun jpegBytes(image: ImageProxy): ByteArray? {
        if (image.format != android.graphics.ImageFormat.JPEG) return null
        val buffer = image.planes[0].buffer
        // Some camera drivers expose the entire allocated JPEG buffer,
        // including megabytes of padding after the encoded image.
        return JpegData.read(buffer)
    }

    private fun displayRotation(): Int = try {
        @Suppress("DEPRECATION")
        (context.getSystemService(Context.WINDOW_SERVICE) as WindowManager)
            .defaultDisplay.rotation
    } catch (_: Exception) {
        Surface.ROTATION_0
    }
}

/** The lens facings Camera2 reports, as "front"/"back"/"external"
 *  strings. External covers a USB or monitor webcam, the only camera on
 *  a Raspberry Pi. Camera2 only, no CameraX: safe to call before — or
 *  instead of — CameraX init, which is exactly what [KioskApplication]'s
 *  limiter and the settings pickers need. */
internal fun cameraFacings(context: Context): List<String> =
    readCameras(context)?.facings ?: emptyList()

internal enum class CameraLensKind(val english: String) {
    ULTRAWIDE("Ultrawide"),
    WIDE("Wide"),
    TELEPHOTO("Telephoto"),
}

internal data class CameraOption(
    val key: String,
    val cameraId: String,
    val facing: String,
    val label: String,
)

internal data class RawCameraEntry(
    val cameraId: String,
    val facing: String,
    val eq35mm: Double? = null,
)

internal data class RequestedCamera(
    val key: String,
    val facing: String,
    val cameraId: String?,
)

internal fun parseRequestedCamera(raw: String?): RequestedCamera {
    val text = raw?.trim().orEmpty()
    val colon = text.indexOf(':')
    val base = if (colon >= 0) text.substring(0, colon) else text
    val facing = when (base) {
        "back", "external", "front" -> base
        else -> return RequestedCamera("front", "front", null)
    }
    val id = if (colon >= 0) text.substring(colon + 1).takeIf { it.isNotEmpty() } else null
    val key = if (id != null) "$facing:$id" else facing
    return RequestedCamera(key, facing, id)
}

internal fun isCameraXBackwardCompatible(id: String, capabilities: IntArray?): Boolean =
    id == "0" ||
        id == "1" ||
        capabilities == null ||
        CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_BACKWARD_COMPATIBLE in capabilities

internal fun focalLength35mm(
    focalLengthMm: Float?,
    physicalWidthMm: Float?,
    physicalHeightMm: Float?,
    activeWidthPx: Int? = null,
    activeHeightPx: Int? = null,
    pixelWidthPx: Int? = null,
    pixelHeightPx: Int? = null,
): Double? {
    if (focalLengthMm == null || focalLengthMm <= 0f) return null
    if (physicalWidthMm == null || physicalWidthMm <= 0f) return null
    if (physicalHeightMm == null || physicalHeightMm <= 0f) return null
    val widthMm =
        if (activeWidthPx != null && pixelWidthPx != null && activeWidthPx in 1 until pixelWidthPx) {
            physicalWidthMm * activeWidthPx.toDouble() / pixelWidthPx.toDouble()
        } else {
            physicalWidthMm.toDouble()
        }
    val heightMm =
        if (activeHeightPx != null && pixelHeightPx != null && activeHeightPx in 1 until pixelHeightPx) {
            physicalHeightMm * activeHeightPx.toDouble() / pixelHeightPx.toDouble()
        } else {
            physicalHeightMm.toDouble()
        }
    val diagonal = kotlin.math.hypot(widthMm, heightMm)
    if (diagonal <= 0.0) return null
    val eq35 = focalLengthMm.toDouble() * 43.266615305567875 / diagonal
    return eq35.takeIf { it.isFinite() && it in 4.0..1000.0 }
}

private fun lensKindFor35mm(eq35mm: Double?): CameraLensKind? = when {
    eq35mm == null -> null
    eq35mm < 20.0 -> CameraLensKind.ULTRAWIDE
    eq35mm < 45.0 -> CameraLensKind.WIDE
    else -> CameraLensKind.TELEPHOTO
}

private fun facingEnglish(facing: String): String = when (facing) {
    "back" -> "Back"
    "external" -> "External"
    else -> "Front"
}

internal fun buildCameraOptions(entries: List<RawCameraEntry>): List<CameraOption> {
    if (entries.isEmpty()) return emptyList()
    val byFacing = entries.groupBy { it.facing }
    val optionsById = mutableMapOf<String, CameraOption>()
    for ((facing, group) in byFacing) {
        val baseTitle = facingEnglish(facing)
        if (group.size == 1) {
            val single = group.first()
            optionsById[single.cameraId] = CameraOption(
                key = facing,
                cameraId = single.cameraId,
                facing = facing,
                label = baseTitle,
            )
            continue
        }
        val kinds = group.map { lensKindFor35mm(it.eq35mm) }.toMutableList()
        if (group.size == 2 && kinds[0] == CameraLensKind.WIDE && kinds[1] == CameraLensKind.WIDE) {
            val f0 = group[0].eq35mm
            val f1 = group[1].eq35mm
            if (f0 != null && f1 != null) {
                val wider = minOf(f0, f1)
                val narrower = maxOf(f0, f1)
                if (wider < 24.0 && narrower / wider >= 1.25) {
                    kinds[if (f0 <= f1) 0 else 1] = CameraLensKind.ULTRAWIDE
                }
            }
        }
        val distinctNonNull = kinds.filterNotNull().distinct()
        val sameForAll = kinds.all { it == kinds.first() }
        val kindCounts = kinds.filterNotNull().groupingBy { it }.eachCount()
        val seenPerKind = mutableMapOf<CameraLensKind, Int>()
        for ((index, entry) in group.withIndex()) {
            val key = if (index == 0) facing else "$facing:${entry.cameraId}"
            val kind = kinds[index]
            val label = when {
                sameForAll || distinctNonNull.isEmpty() || kind == null ->
                    "$baseTitle ${index + 1}"
                (kindCounts[kind] ?: 0) == 1 ->
                    "$baseTitle (${kind.english})"
                else -> {
                    val number = (seenPerKind[kind] ?: 0) + 1
                    seenPerKind[kind] = number
                    "$baseTitle (${kind.english} $number)"
                }
            }
            optionsById[entry.cameraId] = CameraOption(
                key = key,
                cameraId = entry.cameraId,
                facing = facing,
                label = label,
            )
        }
    }
    return entries.mapNotNull { optionsById[it.cameraId] }
}

/**
 * The cameras Android lists.
 *
 * @property ids every id, with a facing or without.
 * @property external whether one is a USB camera on Android's external
 *   camera support. Its level says so even where the vendor calls it front.
 * @property legacy whether one has the level of an old camera HAL, which can
 *   list a USB camera as if it were built in.
 */
internal data class CameraList(
    val facings: List<String>,
    val ids: List<String> = facings,
    val external: Boolean = facings.any { parseRequestedCamera(it).facing == "external" },
    val legacy: Boolean = false,
    val labels: Map<String, String> = emptyMap(),
    val options: List<CameraOption> = emptyList(),
) {
    val externalCount: Int
        get() = facings.count { parseRequestedCamera(it).facing == "external" }
}

/**
 * Reads one camera's [CameraCharacteristics], or null when the camera service
 * or legacy HAL1 metadata mapper rejects it. Android's LegacyMetadataMapper
 * throws [AssertionError] (an [Error], not an [Exception]) when HAL1 camera
 * parameters omit required fields such as supported preview FPS ranges.
 */
internal fun cameraCharacteristicsOrNull(
    manager: CameraManager,
    id: String,
    onUnreadable: ((Throwable) -> Unit)? = null,
): CameraCharacteristics? = try {
    manager.getCameraCharacteristics(id)
} catch (e: Exception) {
    onUnreadable?.invoke(e)
    null
} catch (e: AssertionError) {
    onUnreadable?.invoke(e)
    null
}

/** The [CameraList], or null when the camera service did not answer. */
internal fun readCameras(context: Context): CameraList? = try {
    val manager =
        context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
    val ids = manager.cameraIdList.toList()
    val levels = mutableSetOf<Int?>()
    val entries = ids.mapNotNull { id ->
        // One entry whose characteristics cannot be read (a HAL padding
        // its list with an id it cannot describe) drops that entry, not
        // the cameras that answer.
        val characteristics = cameraCharacteristicsOrNull(manager, id) { e ->
            Log.w("DeviceCamera", "camera $id: characteristics unreadable: $e")
        } ?: return@mapNotNull null
        levels += characteristics.get(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL)
        val capabilities = characteristics.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES)
        if (!isCameraXBackwardCompatible(id, capabilities)) return@mapNotNull null
        val facing = when (characteristics.get(CameraCharacteristics.LENS_FACING)) {
            CameraCharacteristics.LENS_FACING_FRONT -> "front"
            CameraCharacteristics.LENS_FACING_BACK -> "back"
            CameraCharacteristics.LENS_FACING_EXTERNAL -> "external"
            else -> null
        } ?: return@mapNotNull null
        val focal = characteristics.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)
            ?.filter { it > 0f }
            ?.minOrNull()
        val physical = characteristics.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
        val active = characteristics.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
        val pixel = characteristics.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE)
        RawCameraEntry(
            cameraId = id,
            facing = facing,
            eq35mm = focalLength35mm(
                focalLengthMm = focal,
                physicalWidthMm = physical?.width,
                physicalHeightMm = physical?.height,
                activeWidthPx = active?.width(),
                activeHeightPx = active?.height(),
                pixelWidthPx = pixel?.width,
                pixelHeightPx = pixel?.height,
            ),
        )
    }
    val options = buildCameraOptions(entries)
    val facings = options.map { it.key }
    val labels = options.associate { it.key to it.label }
    CameraList(
        facings,
        ids,
        external = facings.any { parseRequestedCamera(it).facing == "external" } ||
            CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_EXTERNAL in levels,
        legacy = CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_LEGACY in levels,
        labels = labels,
        options = options,
    )
} catch (e: Exception) {
    Log.w("DeviceCamera", "camera enumeration failed: $e")
    null
} catch (e: AssertionError) {
    Log.w("DeviceCamera", "camera enumeration failed: $e")
    null
}

private val customSelectorNames: MutableMap<CameraSelector, String> =
    java.util.Collections.synchronizedMap(java.util.WeakHashMap())

@OptIn(ExperimentalLensFacing::class)
private fun lensFacingConstant(facing: String): Int = when (facing) {
    "back" -> CameraSelector.LENS_FACING_BACK
    "external" -> CameraSelector.LENS_FACING_EXTERNAL
    else -> CameraSelector.LENS_FACING_FRONT
}

/** The selector for a Camera setting value. */
@OptIn(ExperimentalCamera2Interop::class, ExperimentalLensFacing::class)
internal fun cameraSelectorFor(facing: String?): CameraSelector {
    val requested = parseRequestedCamera(facing)
    val cameraId = requested.cameraId
    if (cameraId == null) {
        return when (requested.facing) {
            "back" -> CameraSelector.DEFAULT_BACK_CAMERA
            "external" -> EXTERNAL_CAMERA
            else -> CameraSelector.DEFAULT_FRONT_CAMERA
        }
    }
    return CameraSelector.Builder()
        .requireLensFacing(lensFacingConstant(requested.facing))
        .addCameraFilter { infos ->
            infos.filter { info ->
                try {
                    Camera2CameraInfo.from(info).cameraId == cameraId
                } catch (_: Exception) {
                    false
                }
            }
        }
        .build()
        .also { customSelectorNames[it] = requested.key }
}

/** The Camera setting value of a [cameraSelectorFor] selector. */
internal fun facingName(selector: CameraSelector): String =
    customSelectorNames[selector] ?: when (selector) {
        CameraSelector.DEFAULT_BACK_CAMERA -> "back"
        EXTERNAL_CAMERA -> "external"
        else -> "front"
    }

@OptIn(ExperimentalLensFacing::class)
private val EXTERNAL_CAMERA: CameraSelector = CameraSelector.Builder()
    .requireLensFacing(CameraSelector.LENS_FACING_EXTERNAL)
    .build()

/** [cameraFacings] for main thread callers. The list is a binder call into
 *  the camera service, and a camera service that never answers (seen on a
 *  Fire tablet running Android 9) held the main thread until the main thread
 *  watchdog restarted the process, every two minutes. Here the call runs on
 *  its own thread and the answer comes back on the main thread. A list that
 *  takes longer than [TIMEOUT_MS] answers as no camera. Callers that arrive
 *  while a list is in progress wait for that one, so a stuck camera service
 *  holds one thread, not one per call. */
internal object CameraEnumeration {
    private const val TIMEOUT_MS = 10_000L

    private val main = Handler(Looper.getMainLooper())
    private val worker = java.util.concurrent.Executors.newSingleThreadExecutor {
        Thread(it, "ks-camera-list").apply { isDaemon = true }
    }

    // Main thread only.
    private val waiting = mutableListOf<(CameraList?) -> Unit>()
    private var listing = false

    /** Main thread only. [answer] runs once, on the main thread. */
    fun facings(context: Context, answer: (List<String>) -> Unit) =
        read(context) { answer(it?.facings ?: emptyList()) }

    /** The whole list, null when it failed or timed out. */
    fun read(context: Context, answer: (CameraList?) -> Unit) {
        var answered = false
        lateinit var timeout: Runnable
        val once = { cameras: CameraList? ->
            if (!answered) {
                answered = true
                main.removeCallbacks(timeout)
                answer(cameras)
            }
        }
        timeout = Runnable {
            Log.w("DeviceCamera", "camera enumeration did not answer in ${TIMEOUT_MS / 1000}s")
            waiting.remove(once)
            once(null)
        }
        main.postDelayed(timeout, TIMEOUT_MS)
        waiting.add(once)
        if (listing) return
        listing = true
        val app = context.applicationContext
        worker.execute {
            val cameras = readCameras(app)
            main.post {
                listing = false
                val callers = waiting.toList()
                waiting.clear()
                callers.forEach { it(cameras) }
            }
        }
    }
}

/** Every camera Camera2 lists, one clause each, with the facts CameraX's
 *  own filters read (lens facing, the backward compatible capability) and
 *  the hardware level. Camera2 only, for the report that a camera Android
 *  lists is one CameraX refuses: the clause is the reason, on hardware
 *  nobody here can hold. */
internal fun cameraInventory(context: Context): String = try {
    val manager =
        context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
    val ids = manager.cameraIdList
    if (ids.isEmpty()) {
        "Android lists no camera"
    } else {
        ids.joinToString("; ") { id ->
            try {
                val c = manager.getCameraCharacteristics(id)
                describeCamera(
                    id,
                    c.get(CameraCharacteristics.LENS_FACING),
                    c.get(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL),
                    c.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES),
                )
            } catch (e: Exception) {
                "id $id: unreadable (${e.javaClass.simpleName}: ${e.message})"
            } catch (e: AssertionError) {
                "id $id: unreadable (${e.javaClass.simpleName}: ${e.message})"
            }
        }
    }
} catch (e: Exception) {
    "camera enumeration failed (${e.javaClass.simpleName}: ${e.message})"
} catch (e: AssertionError) {
    "camera enumeration failed (${e.javaClass.simpleName}: ${e.message})"
}

/** One camera's clause for [cameraInventory]. The raw Camera2 values are
 *  spelled out here (LENS_FACING 0 front, 1 back, 2 external;
 *  INFO_SUPPORTED_HARDWARE_LEVEL 0 limited, 1 full, 2 legacy, 3 level 3,
 *  4 external; capability 0 is BACKWARD_COMPATIBLE) so the helper stays
 *  free of Android classes for the unit tests. CameraX drops a camera
 *  whose facing is none of the three, and one whose capabilities lack
 *  backward compatibility unless its id is 0 or 1. */
internal fun describeCamera(
    id: String,
    facing: Int?,
    level: Int?,
    capabilities: IntArray?,
): String {
    val facingName = when (facing) {
        0 -> "front"
        1 -> "back"
        2 -> "external"
        null -> "facing unknown"
        else -> "facing $facing"
    }
    val levelName = when (level) {
        0 -> "limited"
        1 -> "full"
        2 -> "legacy"
        3 -> "level 3"
        4 -> "external level"
        null -> "level unknown"
        else -> "level $level"
    }
    val compat = when {
        capabilities == null -> "no capability list"
        capabilities.contains(0) -> "backward compatible"
        else -> "not backward compatible"
    }
    return "id $id: $facingName, $levelName, $compat"
}

/** The report when CameraX has no camera it can use although Camera2
 *  listed one (else [cameraFacings] answered first, with
 *  [NO_CAMERA_MESSAGE]): the inventory is the reason, and it travels in
 *  the message so it reaches the app log and the remote admin on a
 *  device whose logcat cannot be read. Restarts CameraX when it lost a
 *  camera it had (see [cameraXHadCamera]). */
internal fun rejectedCamerasMessage(context: Context, provider: ProcessCameraProvider): String {
    var message =
        "the camera library accepts none of the cameras Android lists " +
            "(${cameraInventory(context)})"
    if (cameraXHadCamera) {
        cameraXHadCamera = false
        provider.shutdownAsync()
        message += "; it had a camera earlier, so it is restarting"
    }
    Log.w("DeviceCamera", message)
    return message
}

/**
 * Whether CameraX accepted a camera since it last started. CameraX 1.5
 * cannot take a camera back once it dropped one: when the camera HAL
 * restarts and CameraX re-reads the camera list while the HAL is down, it
 * removes the camera, and when the camera returns, re-adding it throws
 * ("Cannot invoke removeObserver on a background thread", the cached
 * camera info relinking off the main thread). CameraX rolls the update
 * back and never retries, because the camera id list it compares against
 * did not change since. 1.5.3 has the same code. A Fire HD 10 lost its
 * camera this way until the app restarted. Shutting CameraX down drops
 * the stale state, and the next getInstance builds it fresh from
 * [KioskApplication]'s config. Only after a camera was accepted, so
 * hardware whose cameras CameraX never takes (issue #471) is not
 * restarted on every retry. Main thread only.
 */
private var cameraXHadCamera = false

/** Whether CameraX is missing a USB camera Android lists, because it was
 *  unplugged and plugged back in (see [cameraXHadCamera]). Main thread only. */
private var cameraXStale = false

/** Compare CameraX's cameras with a new [listing]. Main thread only. */
internal fun noteStaleCameraX(context: Context, listing: UsbCameraWatch.Listing) {
    // A CameraX that never had a camera reads the list when it starts.
    if (!cameraXHadCamera) return
    val listed = if (listing.usb) listing.facings
        else listing.facings.filter { parseRequestedCamera(it).facing == UsbCameraWatch.EXTERNAL }
    if (listed.isEmpty()) return
    val future = ProcessCameraProvider.getInstance(context)
    if (!future.isDone) return
    val known = try {
        future.get().availableCameraInfos
    } catch (_: Exception) {
        return
    }
    cameraXStale = listed.any { cameraSelectorFor(it).filter(known).isEmpty() }
}

/** Shut a CameraX that [noteStaleCameraX] found stale down. The next
 *  getInstance starts it with every camera. Ends any session still bound,
 *  so callers release theirs first. Main thread only. */
internal fun restartStaleCameraX(context: Context) {
    if (!cameraXStale) return
    cameraXStale = false
    val future = ProcessCameraProvider.getInstance(context)
    if (!future.isDone) return
    try {
        Log.i("DeviceCamera", "restarting CameraX, it is missing a USB camera")
        future.get().shutdownAsync()
        cameraXHadCamera = false
    } catch (e: Exception) {
        Log.w("DeviceCamera", "CameraX restart failed: $e")
    }
}

/** The cameras whose lens facing CameraX can read, as the selector for
 *  [KioskApplication]'s availableCamerasLimiter. Some HALs pad the camera
 *  list with a phantom device carrying garbage static metadata (a Unisoc
 *  wall tablet: one real front camera plus an id 1 whose LENS_FACING is
 *  255), and CameraX's own lens-facing filter throws on the first facing
 *  it cannot read instead of skipping it, which failed initialization
 *  outright and took the real camera down with the phantom. Filtering per
 *  camera drops only the ones that cannot be read. */
internal fun readableCamerasSelector(): CameraSelector =
    CameraSelector.Builder()
        .addCameraFilter { infos ->
            val readable = withReadableFacing(infos) { it.lensFacing }
            if (readable.size != infos.size) {
                Log.w(
                    "DeviceCamera",
                    "skipping ${infos.size - readable.size} camera(s) whose lens facing cannot be read",
                )
            }
            readable
        }
        .build()

/** The [items] whose [facing] reads without throwing, in order. */
internal fun <T> withReadableFacing(items: List<T>, facing: (T) -> Int): List<T> =
    items.filter { item ->
        try {
            facing(item)
            true
        } catch (_: Exception) {
            false
        } catch (_: AssertionError) {
            false
        }
    }

/** What a missing camera means in practice, said plainly: on devices with
 *  a hardware privacy shutter (Echo Show), the switch disconnects the
 *  camera so completely that Android enumerates zero cameras. */
internal const val NO_CAMERA_MESSAGE =
    "no camera is available on this device (a camera privacy shutter, " +
        "if there is one, disconnects it completely)"

/** The requested selector when the device can satisfy it, the only camera
 *  present otherwise (single-camera hardware where the configured facing
 *  does not exist), or null when no camera is usable at all. */
internal fun resolveCameraSelector(
    provider: ProcessCameraProvider,
    requested: CameraSelector,
): CameraSelector? {
    fun has(selector: CameraSelector): Boolean = try {
        provider.hasCamera(selector)
    } catch (_: Exception) {
        false
    } catch (_: AssertionError) {
        false
    }
    if (has(requested)) {
        cameraXHadCamera = true
        return requested
    }
    val parsed = parseRequestedCamera(facingName(requested))
    if (parsed.cameraId != null) {
        val sameFacing = cameraSelectorFor(parsed.facing)
        if (has(sameFacing)) {
            cameraXHadCamera = true
            Log.w("DeviceCamera", "configured camera ${parsed.key} missing; using ${parsed.facing}")
            return sameFacing
        }
    }
    val fallback = provider.availableCameraInfos.firstOrNull()?.cameraSelector
    if (fallback != null) {
        cameraXHadCamera = true
        Log.w("DeviceCamera", "configured camera missing; using the camera present")
    }
    return fallback
}

/**
 * A self-driven lifecycle so a camera binding's lifetime is exactly its
 * owner's chosen span, independent of the Activity. Mutated only on the
 * main thread. Shared by [DeviceCamera]'s ephemeral snapshots and
 * [CameraMotion]'s listen span.
 */
internal class CameraLifecycle : LifecycleOwner {
    private val registry = LifecycleRegistry(this)
    override val lifecycle: Lifecycle get() = registry

    fun resume() {
        registry.currentState = Lifecycle.State.RESUMED
    }

    fun destroy() {
        // A registry that never left INITIALIZED (bindToLifecycle threw, so
        // resume() was skipped) cannot move down: AndroidX throws "no event
        // down from INITIALIZED", a fatal main-thread crash. Step up to
        // CREATED first; from there DESTROYED is legal.
        if (registry.currentState == Lifecycle.State.INITIALIZED) {
            registry.currentState = Lifecycle.State.CREATED
        }
        registry.currentState = Lifecycle.State.DESTROYED
    }
}

/** The plain words for a CameraX [CameraState] error code, so the app log
 *  and Stream Status say why a running camera was lost instead of only
 *  printing the number: an Honor tablet reported "error 2" during an
 *  Activity re-creation, which is CameraX for another client holding the
 *  camera, here its own session still closing. */
internal fun cameraStateErrorName(code: Int): String = when (code) {
    CameraState.ERROR_MAX_CAMERAS_IN_USE -> "too many cameras are open"
    CameraState.ERROR_CAMERA_IN_USE -> "another app or a closing session still holds the camera"
    CameraState.ERROR_OTHER_RECOVERABLE_ERROR -> "a recoverable camera error"
    CameraState.ERROR_STREAM_CONFIG -> "the camera rejected the stream configuration"
    CameraState.ERROR_CAMERA_DISABLED -> "a device policy disables the camera"
    CameraState.ERROR_CAMERA_FATAL_ERROR -> "the camera service failed"
    CameraState.ERROR_DO_NOT_DISTURB_MODE_ENABLED -> "Do Not Disturb blocks the camera"
    CameraState.ERROR_CAMERA_REMOVED -> "the camera was removed"
    else -> "an unknown camera error"
}
