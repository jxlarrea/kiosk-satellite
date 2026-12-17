package me.jxl.kiosk_satellite

import android.app.Application
import android.graphics.Color
import android.graphics.ImageFormat
import me.jxl.kiosk_satellite.plugins.PluginCameraFrames
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, application = Application::class, sdk = [28])
class CameraPreviewAnalysisTest {
    private var stored: String? = null
    private fun legacy(build: String) = CameraLegacyAnalysis(build, { stored }, { stored = it })

    @Test fun legacyAnalysisFallbackRemembersCamerasPerBuild() {
        assertFalse(legacy("build-a").marked("1"))
        assertTrue(legacy("build-a").remember("1"))
        assertFalse(legacy("build-a").remember("1"))
        assertTrue(legacy("build-a").marked("1"))
        assertFalse(legacy("build-a").marked("0"))
        assertTrue(legacy("build-a").remember("0"))
        assertEquals("build-a\n1\n0", stored)

        assertFalse(legacy("build-b").marked("1"))
        assertTrue(legacy("build-b").remember("0"))
        assertEquals("build-b\n0", stored)
    }

    @Test fun glRgbaFrameFlipsVerticallyAndRoundTripsThroughYuvConsumers() {
        val frame = RgbaYuvFrame(4, 4)
        assertTrue(frame.tryAcquire())
        assertFalse(frame.tryAcquire())

        // Bottom-up GL rows: GL row 0..1 (bottom half of image, y=2..3) = blue,
        // GL row 2..3 (top half of image, y=0..1) = red.
        val buf = frame.rgbaBuffer
        buf.clear()
        for (glRow in 0 until 4) {
            val topHalf = glRow >= 2
            for (x in 0 until 4) {
                buf.put((if (topHalf) 255 else 0).toByte())
                buf.put(0.toByte())
                buf.put((if (topHalf) 0 else 255).toByte())
                buf.put(0.toByte())
            }
        }

        val proxy = frame.toImageProxy(timestampNs = 1234L, rotationDegrees = 90)
        assertEquals(ImageFormat.YUV_420_888, proxy.format)
        assertEquals(4, proxy.width)
        assertEquals(4, proxy.height)
        assertEquals(90, proxy.imageInfo.rotationDegrees)
        assertEquals(1234L, proxy.imageInfo.timestamp)

        // Top row (y=0) in Y plane should be red's studio-swing luma (82),
        // bottom row (y=3) should be blue's studio-swing luma (41).
        val yPlane = proxy.planes[0].buffer
        assertEquals(82, yPlane.get(0).toInt() and 0xFF)
        assertEquals(41, yPlane.get(3 * 4).toInt() and 0xFF)

        // VisionInput reads YUV_420_888 planes and recovers red on the right
        // and blue on the left after a 90-degree clockwise turn.
        val vision = VisionInput(4, 0f, 255f)
        vision.fill(proxy, 0)
        val floats = FloatArray(4 * 4 * 3)
        vision.buffer.asFloatBuffer().get(floats)
        // Top-left pixel (y=0, x=0) -> pure red
        assertEquals(255f, floats[0], 2f)
        assertEquals(0f, floats[1], 2f)
        assertEquals(0f, floats[2], 2f)
        // Bottom-left pixel (y=3, x=0) -> pure blue
        val bottomIdx = (3 * 4) * 3
        assertEquals(0f, floats[bottomIdx], 2f)
        assertEquals(0f, floats[bottomIdx + 1], 2f)
        assertEquals(255f, floats[bottomIdx + 2], 2f)

        // PluginCameraFrames.copy packs both luminance and NV21 cleanly.
        val nv21 = PluginCameraFrames.copy(proxy, nv21 = true)
        assertEquals(4 * 4 + 2 * 2 * 2, nv21.size)

        // toBitmap flips vertically and forces opaque alpha.
        val bitmap = proxy.toBitmap()
        assertEquals(Color.rgb(255, 0, 0), bitmap.getPixel(0, 0))
        assertEquals(Color.rgb(0, 0, 255), bitmap.getPixel(0, 3))

        proxy.close()
        assertTrue(frame.tryAcquire())
        frame.release()
    }
}
