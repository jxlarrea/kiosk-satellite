package me.jxl.kiosk_satellite

import androidx.camera.core.ImageProxy
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.max

/**
 * The float RGB input tensor of the on-device vision models
 * ([FaceDetector]): a camera frame (YUV_420_888, in
 * sensor orientation) turned upright, resized into a [size] square and
 * mapped into the model's value range ([lo]..[hi]). Nearest-neighbor
 * sampling from the YUV planes straight into the float tensor: at the
 * analyzer's 320x240 that is at most 37k pixels, no bitmap and no
 * intermediate buffer. Each detector owns one, since the models want
 * different ranges and framings.
 *
 * The whole frame is letterboxed on its longer side, with bars of
 * [bar] (the frame region overwrites everything else, so the bars are
 * written only when the geometry changes).
 */
class VisionInput(
    private val size: Int,
    private val lo: Float,
    private val hi: Float,
    private val bar: Float = 0f,
) {
    val buffer: ByteBuffer =
        ByteBuffer.allocateDirect(size * size * 3 * 4).order(ByteOrder.nativeOrder())

    private val floats = FloatArray(size * size * 3)
    private var yBytes = ByteArray(0)
    private var uBytes = ByteArray(0)
    private var vBytes = ByteArray(0)
    private val sxLookup = IntArray(size)

    /** The letterbox geometry the bars were last written for (packed
     *  ow/oh/ox/oy). */
    private var barsFor = -1

    private val gain = (hi - lo) / 255f

    /**
     * Fill the tensor from [image]. [rotation] is the frame's
     * rotationDegrees: the models are not rotation invariant, and an
     * analysis frame arrives in sensor orientation, so it is turned
     * upright first. Leaves [buffer] rewound.
     */
    fun fill(image: ImageProxy, rotation: Int) {
        val yPlane = image.planes[0]
        val uPlane = image.planes[1]
        val vPlane = image.planes[2]
        val yBuf = yPlane.buffer.duplicate()
        val uBuf = uPlane.buffer.duplicate()
        val vBuf = vPlane.buffer.duplicate()
        val w = image.width
        val h = image.height
        val turned = rotation == 90 || rotation == 270
        val rw = if (turned) h else w
        val rh = if (turned) w else h

        val scale = max(rw, rh).toFloat() / size
        val ow = (rw / scale).toInt().coerceIn(1, size)
        val oh = (rh / scale).toInt().coerceIn(1, size)
        val ox = (size - ow) / 2
        val oy = (size - oh) / 2

        val geometry = (ow shl 24) or (oh shl 16) or (ox shl 8) or oy
        if (geometry != barsFor) {
            floats.fill(bar)
            barsFor = geometry
        }

        val yLimit = yBuf.remaining()
        val uLimit = uBuf.remaining()
        val vLimit = vBuf.remaining()
        if (yBytes.size < yLimit) yBytes = ByteArray(yLimit)
        if (uBytes.size < uLimit) uBytes = ByteArray(uLimit)
        if (vBytes.size < vLimit) vBytes = ByteArray(vLimit)
        yBuf.get(yBytes, 0, yLimit)
        uBuf.get(uBytes, 0, uLimit)
        vBuf.get(vBytes, 0, vLimit)

        for (ix in 0 until ow) {
            sxLookup[ix] = ((ix + 0.5f) * scale).toInt().coerceIn(0, rw - 1)
        }

        val yRowStride = yPlane.rowStride
        val yPixStride = yPlane.pixelStride
        val uRowStride = uPlane.rowStride
        val uPixStride = uPlane.pixelStride
        val vRowStride = vPlane.rowStride
        val vPixStride = vPlane.pixelStride
        val gScale = gain
        val offset = lo

        for (iy in 0 until oh) {
            val sy = ((iy + 0.5f) * scale).toInt().coerceIn(0, rh - 1)
            var o = ((oy + iy) * size + ox) * 3
            for (ix in 0 until ow) {
                val sx = sxLookup[ix]
                val px: Int
                val py: Int
                when (rotation) {
                    90 -> { px = sy; py = h - 1 - sx }
                    180 -> { px = w - 1 - sx; py = h - 1 - sy }
                    270 -> { px = w - 1 - sy; py = sx }
                    else -> { px = sx; py = sy }
                }
                val yIdx = py * yRowStride + px * yPixStride
                val cx = px shr 1
                val cy = py shr 1
                val uIdx = cy * uRowStride + cx * uPixStride
                val vIdx = cy * vRowStride + cx * vPixStride
                if (yIdx < yLimit && uIdx < uLimit && vIdx < vLimit) {
                    val yv = (yBytes[yIdx].toInt() and 0xFF) - 16
                    val uv = (uBytes[uIdx].toInt() and 0xFF) - 128
                    val vv = (vBytes[vIdx].toInt() and 0xFF) - 128
                    val yl = 298 * yv + 128
                    val r = ((yl + 409 * vv) shr 8).coerceIn(0, 255)
                    val g = ((yl - 208 * vv - 100 * uv) shr 8).coerceIn(0, 255)
                    val b = ((yl + 516 * uv) shr 8).coerceIn(0, 255)
                    floats[o] = r * gScale + offset
                    floats[o + 1] = g * gScale + offset
                    floats[o + 2] = b * gScale + offset
                }
                o += 3
            }
        }
        buffer.rewind()
        buffer.asFloatBuffer().put(floats)
        buffer.rewind()
    }
}
