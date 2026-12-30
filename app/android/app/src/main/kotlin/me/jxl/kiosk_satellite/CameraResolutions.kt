package me.jxl.kiosk_satellite

import android.content.Context
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.util.Size
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import kotlin.math.abs

/** Read the selected camera's output sizes, matching [cameraSelectorFor] and [resolveCameraSelector]. */
internal fun cameraStreamResolutions(context: Context, facing: String): List<String> {
    val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
    val requested = parseRequestedCamera(facing)
    val ids = try {
        manager.cameraIdList
    } catch (_: Exception) {
        return emptyList()
    } catch (_: AssertionError) {
        return emptyList()
    }
    val cameras = ids.mapNotNull { id ->
        val characteristics = cameraCharacteristicsOrNull(manager, id) ?: return@mapNotNull null
        try {
            val capabilities = characteristics.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES)
            if (!isCameraXBackwardCompatible(id, capabilities)) return@mapNotNull null
            if (characteristics.get(CameraCharacteristics.LENS_FACING) !in listOf(
                    CameraCharacteristics.LENS_FACING_FRONT,
                    CameraCharacteristics.LENS_FACING_BACK,
                    CameraCharacteristics.LENS_FACING_EXTERNAL,
                )
            ) return@mapNotNull null
            id to characteristics
        } catch (_: Exception) {
            null
        } catch (_: AssertionError) {
            null
        }
    }
    val lens = when (requested.facing) {
        "back" -> CameraCharacteristics.LENS_FACING_BACK
        "external" -> CameraCharacteristics.LENS_FACING_EXTERNAL
        else -> CameraCharacteristics.LENS_FACING_FRONT
    }
    val camera = (requested.cameraId?.let { id ->
        cameras.firstOrNull { it.first == id && it.second.get(CameraCharacteristics.LENS_FACING) == lens }
    } ?: cameras.firstOrNull { it.second.get(CameraCharacteristics.LENS_FACING) == lens }
        ?: cameras.firstOrNull())?.second ?: return emptyList()
    return camera.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
        ?.getOutputSizes(SurfaceTexture::class.java).orEmpty()
        .filter { it.width > 0 && it.height > 0 }
        .distinct()
        .sortedWith(compareBy<Size>({ it.width.toLong() * it.height }, { it.width }, { it.height }))
        .map { "${it.width}x${it.height}" }
}

/** An exact size outranks CameraX's default aspect ratio preference. */
internal fun orderedVideoSizes(
    sizes: List<Pair<Int, Int>>,
    target: Pair<Int, Int>,
): List<Pair<Int, Int>> {
    val area = target.first.toLong() * target.second
    return sizes.sortedWith(compareBy(
        { if (it == target) 0 else 1 },
        { abs(it.first.toLong() * it.second - area) },
        { it.first.toLong() * it.second },
        { it.first },
        { it.second },
    ))
}

/**
 * The picture to encode from a camera surface of [actual] when [requested]
 * was asked for. A camera can hand over more than it was asked for: on a
 * Galaxy Tab A 10.1 (2016) and the other devices of CameraX's
 * ExtraCroppingQuirk every preview comes at 1920x1080, whatever the selector
 * says, because smaller sizes come cropped there. The bitrate is set for the
 * size asked for, and the encoder of that tablet takes no 1080x1920 picture
 * at all, so a larger surface is scaled down to fit inside [requested] with
 * its own shape. A surface that already fits is encoded as it is.
 */
internal fun videoPictureSize(requested: Pair<Int, Int>, actual: Pair<Int, Int>): Pair<Int, Int> {
    val (width, height) = actual
    val (maxWidth, maxHeight) = requested
    if (width <= 0 || height <= 0 || maxWidth <= 0 || maxHeight <= 0) return actual
    if (width <= maxWidth && height <= maxHeight) return actual
    val wide = width.toLong() * maxHeight >= height.toLong() * maxWidth
    val scaledWidth = if (wide) maxWidth else (width.toLong() * maxHeight / height).toInt()
    val scaledHeight = if (wide) (height.toLong() * maxWidth / width).toInt() else maxHeight
    // H.264 pictures have even sides.
    fun even(value: Int) = (value / 2 * 2).coerceAtLeast(2)
    return even(scaledWidth) to even(scaledHeight)
}

internal fun videoResolutionSelector(target: Size, exact: Boolean = false): ResolutionSelector =
    ResolutionSelector.Builder()
        .setResolutionStrategy(ResolutionStrategy(
            target, if (exact) ResolutionStrategy.FALLBACK_RULE_NONE
                else ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER,
        ))
        .setResolutionFilter { sizes, _ ->
            if (exact) sizes.filter { it == target }
            else orderedVideoSizes(sizes.map { it.width to it.height }, target.width to target.height)
                .map { (width, height) -> Size(width, height) }
        }
        .build()
