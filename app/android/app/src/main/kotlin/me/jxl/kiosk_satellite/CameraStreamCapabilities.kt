package me.jxl.kiosk_satellite

import android.content.Context
import android.hardware.camera2.CameraCharacteristics
import android.os.Handler
import android.os.Looper
import android.util.Size
import android.view.WindowManager
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.camera2.interop.ExperimentalCamera2Interop
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageCapture
import androidx.camera.core.Preview
import androidx.camera.core.UseCase
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry

/** Checks CameraX's actual size negotiation without starting another camera session. */
internal class CameraStreamCapabilities(
    private val context: Context,
    private val encodes: (Size, Int, Int) -> Boolean = { size, fps, bitrate ->
        h264SurfaceEncoders(size, fps, bitrate).isNotEmpty()
    },
    private val snapshot: (Size) -> ImageCapture,
) {
    private val main = Handler(Looper.getMainLooper())
    private val cache = mutableMapOf<List<Any>, Map<String, List<String>>>()
    private val pending = mutableMapOf<List<Any>, MutableList<(Map<String, List<String>>?, Exception?) -> Unit>>()

    /** Which sizes each camera accepted, with analysis and without, per
     *  camera, snapshot size and rotation. Every size tried makes CameraX set
     *  up the running camera again, up to six times. A webcam that answers in
     *  200 ms was busy with that for 20 seconds and a snapshot taken then
     *  looked like a hung camera, so a size is only ever tried once. */
    private val accepted = mutableMapOf<List<Any>, MutableMap<Size, Pair<Boolean, Boolean>>>()

    @OptIn(ExperimentalCamera2Interop::class)
    fun read(facing: String, fps: Int, bitrate: Int, snapshotSize: Size,
             done: (Map<String, List<String>>?, Exception?) -> Unit) {
        @Suppress("DEPRECATION")
        val rotation = (context.getSystemService(Context.WINDOW_SERVICE) as WindowManager).defaultDisplay.rotation
        val key = listOf(facing, fps, bitrate, snapshotSize, rotation)
        pending[key]?.let { it.add(done); return }
        pending[key] = mutableListOf(done)
        fun finish(value: Map<String, List<String>>?, error: Exception?) {
            val callbacks = pending.remove(key) ?: return
            callbacks.forEach { it(value, error) }
        }
        val timeout = Runnable { finish(null, IllegalStateException("Camera capabilities timed out")) }
        main.postDelayed(timeout, 15_000)
        val future = ProcessCameraProvider.getInstance(context)
        future.addListener({
            if (!pending.containsKey(key)) return@addListener
            try {
                val provider = future.get()
                val selector = resolveCameraSelector(provider, cameraSelectorFor(facing))
                    ?: throw IllegalStateException("No usable camera is available")
                val info = selector.filter(provider.availableCameraInfos).first()
                val camera2 = Camera2CameraInfo.from(info)
                val previewAnalysis = android.os.Build.VERSION.SDK_INT <= android.os.Build.VERSION_CODES.R &&
                    camera2.getCameraCharacteristic(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL) ==
                        CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_LEGACY &&
                    CameraLegacyAnalysis.of(context).marked(camera2.cameraId)
                val sizes = camera2.getCameraCharacteristic(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
                    ?.getOutputSizes(android.graphics.SurfaceTexture::class.java).orEmpty()
                    .filter { it.width > 0 && it.height > 0 }.distinct()
                    .sortedWith(compareBy({ it.width.toLong() * it.height }, { it.width }, { it.height }))
                // The camera itself, not the facing asked for: that stands for
                // another one once a USB camera is plugged in or unplugged.
                val camera = listOf(camera2.cameraId, sizes, snapshotSize, rotation, previewAnalysis)
                val cached = camera + listOf(fps, bitrate)
                cache[cached]?.let {
                    main.removeCallbacks(timeout)
                    finish(it, null)
                    return@addListener
                }
                if (accepted.size >= 8 && camera !in accepted) accepted.remove(accepted.keys.first())
                val known = accepted.getOrPut(camera) { mutableMapOf() }
                val rotate = info.getSensorRotationDegrees(rotation) % 180 != 0
                val rejected = mutableListOf<String>()
                val candidates = sizes.filter { size ->
                    val output = if (rotate) Size(size.height, size.width) else size
                    encodes(output, fps, bitrate).also {
                        if (!it) rejected.add(size.toString())
                    }
                }
                val withAnalysis = mutableListOf<String>()
                val withoutAnalysis = mutableListOf<String>()
                var index = 0
                fun step() {
                    if (!pending.containsKey(key)) return
                    try {
                        if (index == candidates.size) {
                            main.removeCallbacks(timeout)
                            val value = mapOf("withAnalysis" to withAnalysis, "withoutAnalysis" to withoutAnalysis,
                                "encoderRejected" to rejected,
                                "captureRejected" to candidates.map { it.toString() }.filter {
                                    it !in withAnalysis && it !in withoutAnalysis
                                })
                            if (cache.size >= 8) cache.remove(cache.keys.first())
                            cache[cached] = value
                            finish(value, null)
                            return
                        }
                        val size = candidates[index++]
                        val (with, without) = known.getOrPut(size) {
                            Pair(
                                accepts(provider, selector, size, snapshotSize, rotation, true, previewAnalysis),
                                accepts(provider, selector, size, snapshotSize, rotation, false, previewAnalysis),
                            )
                        }
                        if (with) withAnalysis.add(size.toString())
                        if (without) withoutAnalysis.add(size.toString())
                        // Yield between sizes so a live stream and the UI keep running.
                        main.post { step() }
                    } catch (e: Exception) {
                        main.removeCallbacks(timeout)
                        finish(null, e)
                    }
                }
                step()
            } catch (e: Exception) {
                main.removeCallbacks(timeout)
                finish(null, e)
            }
        }, ContextCompat.getMainExecutor(context))
    }

    private fun accepts(provider: ProcessCameraProvider, selector: CameraSelector, size: Size,
                        snapshotSize: Size, rotation: Int, analysis: Boolean): Boolean =
        accepts(provider, selector, size, snapshotSize, rotation, analysis, previewAnalysis = false)

    private fun accepts(provider: ProcessCameraProvider, selector: CameraSelector, size: Size,
                        snapshotSize: Size, rotation: Int, analysis: Boolean, previewAnalysis: Boolean): Boolean {
        val owner = object : LifecycleOwner {
            val registry = LifecycleRegistry(this).apply { currentState = Lifecycle.State.CREATED }
            override val lifecycle: Lifecycle get() = registry
        }
        val preview = Preview.Builder().setTargetRotation(rotation)
            .setResolutionSelector(videoResolutionSelector(size, exact = true)).build()
        val uses = mutableListOf<UseCase>(preview)
        if (analysis) {
            uses.add(snapshot(snapshotSize))
            if (!previewAnalysis) {
                uses.add(ImageAnalysis.Builder()
                    .setResolutionSelector(streamAnalysisResolutionSelector(Size(640, 480)))
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build())
            }
        }
        return try {
            // CREATED never opens the sensor or suspends the active streaming owner.
            provider.bindToLifecycle(owner, selector, *uses.toTypedArray())
            preview.resolutionInfo?.resolution == size
        } catch (_: IllegalArgumentException) {
            false
        } finally {
            // Destruction releases this owner's use cases, including a failed bind.
            // CameraX 1.5 retains destroyed owners' keys in the provider, so an
            // explicit unbind scans stale entries and logs a warning for each one.
            owner.registry.currentState = Lifecycle.State.DESTROYED
        }
    }
}

internal fun streamAnalysisResolutionSelector(size: Size): ResolutionSelector =
    ResolutionSelector.Builder().setResolutionStrategy(ResolutionStrategy(
        size, ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER,
    )).build()
