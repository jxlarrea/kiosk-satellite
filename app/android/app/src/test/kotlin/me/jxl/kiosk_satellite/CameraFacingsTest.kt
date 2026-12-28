package me.jxl.kiosk_satellite

import android.app.Application
import android.content.Context
import android.graphics.Rect
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.util.Size
import android.util.SizeF
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowCameraCharacteristics
import org.robolectric.shadows.StreamConfigurationMapBuilder

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, application = Application::class, sdk = [28])
class CameraFacingsTest {
    private val context: Context = RuntimeEnvironment.getApplication()

    private fun addCamera(
        id: String,
        facing: Int,
        focalMm: Float? = null,
        physicalMm: SizeF? = null,
        activePx: Size? = null,
        pixelPx: Size? = activePx,
        capabilities: IntArray? = null,
        streamSizes: List<Size> = emptyList(),
    ) {
        val characteristics = ShadowCameraCharacteristics.newCameraCharacteristics()
        val shadow = shadowOf(characteristics)
        shadow.set(CameraCharacteristics.LENS_FACING, facing)
        if (focalMm != null) {
            shadow.set(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS, floatArrayOf(focalMm))
        }
        if (physicalMm != null) {
            shadow.set(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE, physicalMm)
        }
        if (activePx != null) {
            shadow.set(
                CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE,
                Rect(0, 0, activePx.width, activePx.height),
            )
        }
        if (pixelPx != null) {
            shadow.set(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE, pixelPx)
        }
        if (capabilities != null) {
            shadow.set(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES, capabilities)
        }
        if (streamSizes.isNotEmpty()) {
            val builder = StreamConfigurationMapBuilder.newBuilder()
            streamSizes.forEach { builder.addOutputSize(it) }
            shadow.set(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP, builder.build())
        }
        val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        shadowOf(manager).addCamera(id, characteristics)
    }

    @Test
    fun countsAnExternalOnlyCamera() {
        // A Raspberry Pi whose only camera is a monitor's USB webcam.
        addCamera("100", CameraCharacteristics.LENS_FACING_EXTERNAL)
        val cameras = readCameras(context)!!
        assertEquals(listOf("external"), cameras.facings)
        assertEquals(mapOf("external" to "External"), cameras.labels)
    }

    @Test
    fun keepsSingleCameraFacingsUnchangedAndNumbersExtraExternalCameras() {
        addCamera("0", CameraCharacteristics.LENS_FACING_BACK)
        addCamera("1", CameraCharacteristics.LENS_FACING_FRONT)
        addCamera("2", CameraCharacteristics.LENS_FACING_EXTERNAL)
        addCamera("3", CameraCharacteristics.LENS_FACING_EXTERNAL)
        val cameras = readCameras(context)!!
        assertEquals(listOf("back", "front", "external", "external:3"), cameras.facings)
        assertEquals(
            mapOf(
                "back" to "Back",
                "front" to "Front",
                "external" to "External 1",
                "external:3" to "External 2",
            ),
            cameras.labels,
        )
    }

    @Test
    fun labelsDualFrontAndDualBackLensesByWideAndUltrawide() {
        // Galaxy Tab S8 / S8 Ultra Camera2 characteristics:
        // id 0 back wide (3.08 mm on 4.128x3.096 mm), id 2 back ultrawide (1.13 mm on 2.896x2.176 mm),
        // id 1 front cropped standard (1.73 mm on 2.032x1.524 mm), id 3 front full ultrawide (1.73 mm on 4.080x3.060 mm),
        // id 4 non-backward-compatible secure-only front sensor that CameraX filters out.
        val compat = intArrayOf(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_BACKWARD_COMPATIBLE)
        addCamera(
            "0",
            CameraCharacteristics.LENS_FACING_BACK,
            focalMm = 3.08f,
            physicalMm = SizeF(4.128f, 3.096f),
            capabilities = compat,
            streamSizes = listOf(Size(1920, 1080), Size(3840, 2160)),
        )
        addCamera(
            "1",
            CameraCharacteristics.LENS_FACING_FRONT,
            focalMm = 1.73f,
            physicalMm = SizeF(2.032f, 1.524f),
            capabilities = compat,
            streamSizes = listOf(Size(1280, 720)),
        )
        addCamera(
            "2",
            CameraCharacteristics.LENS_FACING_BACK,
            focalMm = 1.13f,
            physicalMm = SizeF(2.896f, 2.176f),
            capabilities = compat,
            streamSizes = listOf(Size(1280, 720), Size(1920, 1080)),
        )
        addCamera(
            "3",
            CameraCharacteristics.LENS_FACING_FRONT,
            focalMm = 1.73f,
            physicalMm = SizeF(4.080f, 3.060f),
            capabilities = compat,
            streamSizes = listOf(Size(1280, 720), Size(2560, 1440)),
        )
        addCamera(
            "4",
            CameraCharacteristics.LENS_FACING_FRONT,
            focalMm = 1.73f,
            physicalMm = SizeF(2.032f, 1.524f),
            capabilities = intArrayOf(11), // SECURE_IMAGE_DATA only
        )

        val cameras = readCameras(context)!!
        assertEquals(listOf("back", "front", "back:2", "front:3"), cameras.facings)
        assertEquals(
            mapOf(
                "back" to "Back (Wide)",
                "back:2" to "Back (Ultrawide)",
                "front" to "Front (Wide)",
                "front:3" to "Front (Ultrawide)",
            ),
            cameras.labels,
        )
        assertEquals(
            listOf("1920x1080", "3840x2160"),
            cameraStreamResolutions(context, "back"),
        )
        assertEquals(
            listOf("1280x720", "1920x1080"),
            cameraStreamResolutions(context, "back:2"),
        )
        assertEquals(
            listOf("1280x720"),
            cameraStreamResolutions(context, "front"),
        )
        assertEquals(
            listOf("1280x720", "2560x1440"),
            cameraStreamResolutions(context, "front:3"),
        )
    }

    @Test
    fun skipsAnUnknownFacing() {
        addCamera("0", CameraCharacteristics.LENS_FACING_FRONT)
        addCamera("1", 255)
        assertEquals(listOf("front"), cameraFacings(context))
    }

    @Test
    fun eachCameraKeyHasItsOwnSelector() {
        for (facing in listOf("front", "back", "external", "front:3", "back:2", "external:101")) {
            assertEquals(facing, facingName(cameraSelectorFor(facing)))
        }
        assertEquals("front", facingName(cameraSelectorFor(null)))
        @androidx.annotation.OptIn(androidx.camera.core.ExperimentalLensFacing::class)
        val external = androidx.camera.core.CameraSelector.LENS_FACING_EXTERNAL
        assertEquals(external, cameraSelectorFor("external").lensFacing)
        assertEquals(external, cameraSelectorFor("external:101").lensFacing)
        assertEquals(androidx.camera.core.CameraSelector.LENS_FACING_BACK, cameraSelectorFor("back:2").lensFacing)
        assertEquals(androidx.camera.core.CameraSelector.LENS_FACING_FRONT, cameraSelectorFor("front:3").lensFacing)
    }
}
