package me.jxl.kiosk_satellite

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.display.DisplayManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.util.Size
import android.view.Display
import android.view.Surface
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.SurfaceRequest
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.Observer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.nio.ByteBuffer
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

internal object BarcodeDecoder {
    private const val TAG = "BarcodeDecoder"

    val loaded: Boolean = try {
        System.loadLibrary("kiosk_barcode")
        true
    } catch (e: Throwable) {
        Log.w(TAG, "native barcode library unavailable: ${e.message}")
        false
    }

    fun decodeImage(image: ImageProxy, formatMask: Int): Array<String>? {
        if (!loaded || image.planes.isEmpty()) return null
        val y = image.planes[0]
        val buf = y.buffer
        if (buf.isDirect) {
            return nativeDecodeYPlane(
                buf,
                image.width,
                image.height,
                y.rowStride,
                y.pixelStride,
                formatMask,
            )
        }
        val width = image.width
        val height = image.height
        val rowStride = y.rowStride
        val pixelStride = y.pixelStride
        val packed = ByteArray(width * height)
        val copy = buf.duplicate()
        copy.rewind()
        if (pixelStride == 1 && rowStride == width) {
            copy.get(packed, 0, packed.size)
        } else {
            val row = ByteArray(rowStride)
            for (r in 0 until height) {
                copy.position(r * rowStride)
                val len = minOf(rowStride, copy.remaining())
                copy.get(row, 0, len)
                if (pixelStride == 1) {
                    System.arraycopy(row, 0, packed, r * width, width)
                } else {
                    var src = 0
                    val dstBase = r * width
                    for (c in 0 until width) {
                        packed[dstBase + c] = row[src]
                        src += pixelStride
                    }
                }
            }
        }
        return nativeDecodeLuminance(packed, width, height, formatMask)
    }

    @JvmStatic
    external fun nativeDecodeYPlane(
        yBuffer: ByteBuffer,
        width: Int,
        height: Int,
        rowStride: Int,
        pixelStride: Int,
        formatMask: Int,
    ): Array<String>?

    @JvmStatic
    external fun nativeDecodeLuminance(
        luma: ByteArray,
        width: Int,
        height: Int,
        formatMask: Int,
    ): Array<String>?
}

/**
 * Activity-scoped QR and barcode scanner over CameraX and zxing-cpp.
 *
 * Uses [releaseAlways] on its [TextureRegistry.SurfaceProducer] so releasing a
 * preview whose camera bind failed on an older HAL never crashes Activity
 * teardown on Android 9 and below.
 */
class BarcodeScanner(
    private val activity: FlutterActivity,
    messenger: BinaryMessenger,
    private val textures: TextureRegistry,
) : MethodChannel.MethodCallHandler {
    companion object {
        private const val TAG = "BarcodeScanner"
    }

    private val channel = MethodChannel(messenger, "kiosk_satellite/barcode_scanner")
    private val main = Handler(Looper.getMainLooper())
    private var analysisExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private var provider: ProcessCameraProvider? = null
    private var camera: Camera? = null
    private var preview: Preview? = null
    private var analysis: ImageAnalysis? = null
    private var surfaceProducer: TextureRegistry.SurfaceProducer? = null
    private var torchObserver: Observer<Int>? = null
    private var sessionGeneration = 0
    private var disposed = false

    private val displayManager =
        activity.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
    private val displayListener = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) = Unit
        override fun onDisplayRemoved(displayId: Int) = Unit
        override fun onDisplayChanged(displayId: Int) {
            if (disposed || displayId != currentDisplayRotation()?.first) return
            val rotation = currentDisplayRotation()?.second ?: return
            preview?.targetRotation = rotation
            analysis?.targetRotation = rotation
        }
    }

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                val args = call.arguments as? Map<*, *>
                val camera = (args?.get("camera") as? String)
                    ?: (args?.get("facing") as? String)
                    ?: "front"
                val formatMask = (args?.get("formatMask") as? Number)?.toInt() ?: 0
                start(camera, formatMask, result)
            }
            "toggleTorch" -> {
                val cam = camera
                if (cam != null && cam.cameraInfo.hasFlashUnit()) {
                    val isOn = cam.cameraInfo.torchState.value == androidx.camera.core.TorchState.ON
                    cam.cameraControl.enableTorch(!isOn)
                }
                result.success(null)
            }
            "stop" -> {
                stopInternal()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    @Suppress("DEPRECATION")
    private fun currentDisplayRotation(): Pair<Int, Int>? {
        val display: Display = if (android.os.Build.VERSION.SDK_INT >= 30) {
            activity.display ?: activity.windowManager.defaultDisplay
        } else {
            activity.windowManager.defaultDisplay
        } ?: return null
        return display.displayId to display.rotation
    }

    private fun start(
        facingName: String,
        formatMask: Int,
        result: MethodChannel.Result,
    ) {
        if (disposed) {
            result.error("unavailable", "Scanner is disposed", null)
            return
        }
        val granted = ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.CAMERA,
        ) == PackageManager.PERMISSION_GRANTED
        if (!granted) {
            result.error("permission", "Camera permission denied", null)
            return
        }
        if (!BarcodeDecoder.loaded) {
            result.error("unavailable", "Barcode decoder unavailable", null)
            return
        }

        val gen = ++sessionGeneration
        val mainExecutor = ContextCompat.getMainExecutor(activity)
        restartStaleCameraX(activity)
        val future = ProcessCameraProvider.getInstance(activity)
        future.addListener({
            if (disposed || gen != sessionGeneration) {
                result.error("canceled", "Scan superseded before camera opened", null)
                return@addListener
            }
            val camProvider = try {
                future.get()
            } catch (e: Exception) {
                Log.w(TAG, "CameraX provider failed: $e")
                result.error("camera_failed", e.message ?: "Camera provider failed", null)
                return@addListener
            }
            provider = camProvider

            val listed = cameraFacings(activity)
            val ordered = listOf("front", "back", "external").flatMap { base ->
                val matching = listed.filter { parseRequestedCamera(it).facing == base }
                matching.ifEmpty { listOf(base) }
            }
            val available = ordered.filter {
                runCatching { camProvider.hasCamera(cameraSelectorFor(it)) }.getOrDefault(false)
            }
            val requested = parseRequestedCamera(facingName)
            val chosen = when {
                requested.key in available -> requested.key
                requested.cameraId != null && requested.facing in available -> requested.facing
                else -> null
            }
            if (chosen == null) {
                result.error("unsupported", "Requested camera is unavailable", null)
                return@addListener
            }
            val selector = cameraSelectorFor(chosen)

            releaseBoundCamera()

            val producer = surfaceProducer ?: textures.createSurfaceProducer().also {
                surfaceProducer = it
            }
            val targetRotation = currentDisplayRotation()?.second ?: Surface.ROTATION_0
            val previewUseCase = Preview.Builder()
                .setTargetRotation(targetRotation)
                .build()

            previewUseCase.setSurfaceProvider(mainExecutor) { request: SurfaceRequest ->
                if (disposed || gen != sessionGeneration) {
                    request.willNotProvideSurface()
                    return@setSurfaceProvider
                }
                producer.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
                    override fun onSurfaceAvailable() = Unit
                    override fun onSurfaceCleanup() {
                        request.invalidate()
                    }
                })
                producer.setSize(request.resolution.width, request.resolution.height)
                val surface = producer.surface
                request.provideSurface(surface, mainExecutor) {
                    surface.release()
                }
                request.setTransformationInfoListener(mainExecutor) { info ->
                    if (disposed || gen != sessionGeneration) return@setTransformationInfoListener
                    channel.invokeMethod(
                        "transform",
                        mapOf(
                            "bufferWidth" to request.resolution.width.toDouble(),
                            "bufferHeight" to request.resolution.height.toDouble(),
                            "rotationDegrees" to info.rotationDegrees,
                            "mirror" to info.isMirroring,
                            "handlesCropAndRotation" to producer.handlesCropAndRotation(),
                        ),
                    )
                }
            }

            val resolutionSelector = ResolutionSelector.Builder()
                .setResolutionStrategy(
                    ResolutionStrategy(
                        Size(1280, 720),
                        ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER,
                    )
                )
                .build()
            val analysisUseCase = ImageAnalysis.Builder()
                .setTargetRotation(targetRotation)
                .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_YUV_420_888)
                .setResolutionSelector(resolutionSelector)
                .build()

            analysisUseCase.setAnalyzer(analysisExecutor) { image ->
                image.use { frame ->
                    if (disposed || gen != sessionGeneration) return@use
                    val decoded = BarcodeDecoder.decodeImage(frame, formatMask) ?: return@use
                    if (decoded.size < 2) return@use
                    val hits = ArrayList<Map<String, String>>(decoded.size / 2)
                    var i = 0
                    while (i + 1 < decoded.size) {
                        hits.add(mapOf("format" to decoded[i], "value" to decoded[i + 1]))
                        i += 2
                    }
                    main.post {
                        if (!disposed && gen == sessionGeneration) {
                            channel.invokeMethod("barcodes", hits)
                        }
                    }
                }
            }

            val bound = try {
                camProvider.bindToLifecycle(activity, selector, previewUseCase, analysisUseCase)
            } catch (e: Exception) {
                Log.w(TAG, "Camera bind failed: $e")
                releaseSurface()
                result.error("camera_failed", e.message ?: "Camera bind failed", null)
                return@addListener
            }

            camera = bound
            preview = previewUseCase
            analysis = analysisUseCase
            displayManager.registerDisplayListener(displayListener, main)

            var initialTorch = "unavailable"
            if (bound.cameraInfo.hasFlashUnit()) {
                initialTorch = if (bound.cameraInfo.torchState.value == androidx.camera.core.TorchState.ON) {
                    "on"
                } else {
                    "off"
                }
                val obs = Observer<Int> { state ->
                    if (!disposed && gen == sessionGeneration) {
                        val name = if (state == androidx.camera.core.TorchState.ON) "on" else "off"
                        channel.invokeMethod("torch", name)
                    }
                }
                torchObserver = obs
                bound.cameraInfo.torchState.observe(activity, obs)
            }

            val res = previewUseCase.resolutionInfo?.resolution
                ?: analysisUseCase.resolutionInfo?.resolution
                ?: Size(1280, 720)
            val rot = previewUseCase.resolutionInfo?.rotationDegrees
                ?: bound.cameraInfo.sensorRotationDegrees
            val chosenFacing = parseRequestedCamera(chosen).facing
            result.success(
                mapOf(
                    "textureId" to producer.id(),
                    "facing" to chosenFacing,
                    "camera" to chosen,
                    "cameras" to available.size,
                    "availableCameras" to available,
                    "torch" to initialTorch,
                    "bufferWidth" to res.width.toDouble(),
                    "bufferHeight" to res.height.toDouble(),
                    "rotationDegrees" to rot,
                    "mirror" to (bound.cameraInfo.lensFacing == CameraSelector.LENS_FACING_FRONT),
                    "handlesCropAndRotation" to producer.handlesCropAndRotation(),
                )
            )
        }, mainExecutor)
    }

    private fun releaseBoundCamera() {
        displayManager.unregisterDisplayListener(displayListener)
        torchObserver?.let { obs ->
            camera?.cameraInfo?.torchState?.removeObserver(obs)
        }
        torchObserver = null
        analysis?.clearAnalyzer()
        val p = preview
        val a = analysis
        preview = null
        analysis = null
        camera = null
        try {
            val useCases = listOfNotNull(p, a)
            if (useCases.isNotEmpty()) {
                provider?.unbind(*useCases.toTypedArray())
            }
        } catch (_: Exception) {}
    }

    private fun releaseSurface() {
        val prod = surfaceProducer ?: return
        surfaceProducer = null
        prod.setCallback(null)
        prod.releaseAlways()
    }

    private fun stopInternal() {
        sessionGeneration++
        releaseBoundCamera()
        releaseSurface()
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        stopInternal()
        analysisExecutor.shutdown()
    }
}
