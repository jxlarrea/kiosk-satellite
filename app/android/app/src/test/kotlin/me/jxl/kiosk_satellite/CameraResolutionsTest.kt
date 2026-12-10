package me.jxl.kiosk_satellite

import org.junit.Assert.assertEquals
import org.junit.Test

class CameraResolutionsTest {
    @Test fun portalWidescreenModeOutranksTheDefaultFourByThreeOrder() {
        val candidates = listOf(640 to 480, 320 to 240, 1280 to 720)
        assertEquals(1280 to 720, orderedVideoSizes(candidates, 1280 to 720).first())
        assertEquals(640 to 480, orderedVideoSizes(candidates, 640 to 480).first())
    }

    @Test fun unsupportedFullHdFallsBackToTheClosestCameraSize() {
        assertEquals(1280 to 720,
            orderedVideoSizes(listOf(640 to 480, 1280 to 720), 1920 to 1080).first())
    }

    @Test fun aSurfaceOfTheSizeAskedForIsEncodedAsItIs() {
        assertEquals(640 to 480, videoPictureSize(640 to 480, 640 to 480))
        assertEquals(1280 to 720, videoPictureSize(1280 to 720, 1280 to 720))
    }

    @Test fun aSmallerSurfaceIsNotScaledUp() {
        assertEquals(320 to 240, videoPictureSize(640 to 480, 320 to 240))
        assertEquals(640 to 360, videoPictureSize(640 to 480, 640 to 360))
    }

    // CameraX's ExtraCroppingQuirk on a Galaxy Tab A 10.1 (2016).
    @Test fun aFullHdSurfaceFitsInsideTheSizeAskedFor() {
        assertEquals(640 to 360, videoPictureSize(640 to 480, 1920 to 1080))
        assertEquals(1280 to 720, videoPictureSize(1280 to 720, 1920 to 1080))
    }

    @Test fun aLargerSurfaceKeepsItsShape() {
        assertEquals(640 to 480, videoPictureSize(640 to 480, 1600 to 1200))
        assertEquals(480 to 480, videoPictureSize(640 to 480, 1088 to 1088))
        assertEquals(270 to 480, videoPictureSize(640 to 480, 1080 to 1920))
    }

    @Test fun aScaledPictureHasEvenSides() {
        assertEquals(640 to 426, videoPictureSize(640 to 480, 720 to 480))
        assertEquals(586 to 480, videoPictureSize(640 to 480, 704 to 576))
    }

    @Test fun aSizeThatIsNotASizeIsLeftAlone() {
        assertEquals(0 to 0, videoPictureSize(640 to 480, 0 to 0))
        assertEquals(1920 to 1080, videoPictureSize(0 to 0, 1920 to 1080))
    }

    @Test fun exactPortraitAndSquareModesKeepTheirDimensions() {
        val candidates = listOf(1280 to 720, 720 to 1280, 1080 to 1080)
        assertEquals(720 to 1280, orderedVideoSizes(candidates, 720 to 1280).first())
        assertEquals(1080 to 1080, orderedVideoSizes(candidates, 1080 to 1080).first())
    }
}
