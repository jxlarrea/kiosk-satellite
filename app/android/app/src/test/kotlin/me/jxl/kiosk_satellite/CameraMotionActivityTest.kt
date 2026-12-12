package me.jxl.kiosk_satellite

import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class CameraMotionActivityTest {
    @Test
    fun sensorNoiseDoesNotOpenTheVisionGate() {
        for (changedCells in 0..3) {
            assertFalse(isVisionActivity(changedCells, illumination = false))
        }
    }

    @Test
    fun aHandSizedChangeOpensTheVisionGate() {
        assertTrue(isVisionActivity(changedCells = 4, illumination = false))
        assertTrue(isVisionActivity(changedCells = 12, illumination = false))
    }

    @Test
    fun lightingChangesDoNotOpenTheVisionGate() {
        assertFalse(isVisionActivity(changedCells = 12, illumination = true))
    }

    @Test
    fun aDarkFrameGetsAPacedLookWithNothingMoving() {
        assertTrue(darkLookDue(enabled = true, frameMean = 5, sinceLastLookNs = DARK_LOOK_INTERVAL_NS))
        assertTrue(darkLookDue(enabled = true, frameMean = DARK_FRAME_MEAN - 1, sinceLastLookNs = 5 * DARK_LOOK_INTERVAL_NS))
        // Not sooner than its pace.
        assertFalse(darkLookDue(enabled = true, frameMean = 5, sinceLastLookNs = DARK_LOOK_INTERVAL_NS - 1))
    }

    @Test
    fun aLitFrameAndASwitchedOffSettingGetNoDarkLook() {
        assertFalse(darkLookDue(enabled = true, frameMean = DARK_FRAME_MEAN, sinceLastLookNs = 5 * DARK_LOOK_INTERVAL_NS))
        assertFalse(darkLookDue(enabled = true, frameMean = 120, sinceLastLookNs = 5 * DARK_LOOK_INTERVAL_NS))
        assertFalse(darkLookDue(enabled = false, frameMean = 5, sinceLastLookNs = 5 * DARK_LOOK_INTERVAL_NS))
        // No frame analyzed yet.
        assertFalse(darkLookDue(enabled = true, frameMean = -1, sinceLastLookNs = 5 * DARK_LOOK_INTERVAL_NS))
    }
}
