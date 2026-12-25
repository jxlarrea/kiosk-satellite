package me.jxl.kiosk_satellite

import org.junit.Assert.*
import org.junit.Test

class CameraCapturePolicyTest {
    @Test fun videoSettingsCanReuseTheListenerButEndpointChangesCannot() {
        val config = mapOf("enabled" to true, "port" to 8554, "protocol" to "rtsp", "width" to 640, "height" to 480)
        assertTrue(sameRtspEndpoint(config, config + mapOf("width" to 1280, "height" to 720, "camera" to "back")))
        assertFalse(sameRtspEndpoint(config, config + ("port" to 8555)))
        assertFalse(sameRtspEndpoint(config, config + ("protocol" to "onvif")))
        assertFalse(sameRtspEndpoint(config, config + ("password" to "changed")))
        assertFalse(sameRtspEndpoint(config, config + ("enabled" to false)))
    }

    @Test fun overlaysKeepTheEncoderButVideoAndEndpointChangesDoNot() {
        val config = mapOf("enabled" to true, "port" to 8554, "width" to 640, "audio" to true)
        val overlay = config + mapOf("dateTime" to true, "dateTimeBackground" to true, "dateTime24h" to true)
        assertTrue(sameRtspVideoConfiguration(config, overlay))
        assertTrue(sameRtspEndpoint(config, overlay))
        for ((key, value) in mapOf("width" to 1280, "port" to 8080, "enabled" to false, "audio" to false)) {
            assertFalse(sameRtspVideoConfiguration(config, overlay + (key to value)))
        }
    }

    @Test fun variableSensorRangeIsNotTurnedIntoUnsupportedFixedRate() {
        val ranges = listOf(5..30, 15..30, 30..30)
        assertEquals(5..30, streamingFpsRange(ranges, 10))
        assertEquals(30..30, streamingFpsRange(ranges, 30))
        assertEquals(15..30, streamingFpsRange(ranges, 20))
    }

    @Test fun unavailableTargetStillSelectsAnAdvertisedRange() {
        assertEquals(15..15, streamingFpsRange(listOf(15..30, 15..15), 5))
        assertNull(streamingFpsRange(emptyList(), 10))
    }

    @Test fun fallbackIsBoundedAndDoesNotDegradeTheOtherCamera() {
        val policy = CameraCapturePolicy()
        assertTrue(policy.advance("front"))
        assertEquals(1, policy.level("front"))
        assertEquals(0, policy.level("back"))
        assertTrue(policy.advance("front"))
        assertTrue(policy.advance("front"))
        assertFalse(policy.advance("front"))
        assertEquals(3, policy.level("front"))
        policy.reset()
        assertEquals(0, policy.level("front"))
    }

    @Test fun dropsAfterHealthyStreamKeepCurrentLevelInsteadOfExhausting() {
        val policy = CameraCapturePolicy(workingStreamMs = 15_000L)
        repeat(10) {
            assertTrue(policy.advance("front", streamedMs = 15_000L))
            assertEquals(0, policy.level("front"))
            assertFalse(policy.exhausted("front"))
        }
        // An immediate startup failure on the next bind still advances and stays bounded.
        assertTrue(policy.advance("front", streamedMs = 500L))
        assertEquals(1, policy.level("front"))
        repeat(5) {
            assertTrue(policy.advance("front", streamedMs = 60_000L))
            assertEquals(1, policy.level("front"))
        }
    }

    @Test fun exhaustionExpiresToZeroWhenNothingWorkedYet() {
        var clockMs = 1_000L
        val policy = CameraCapturePolicy(
            nowMs = { clockMs },
            workingStreamMs = 15_000L,
            exhaustedCooldownMs = 120_000L,
        )
        repeat(3) { assertTrue(policy.advance("front", streamedMs = 0L)) }
        assertTrue(policy.exhausted("front"))
        assertEquals(120_000L, policy.exhaustedRemainingMs("front"))

        clockMs += 119_999L
        assertTrue(policy.exhausted("front"))
        assertEquals(1L, policy.exhaustedRemainingMs("front"))

        clockMs += 1L
        assertFalse(policy.exhausted("front"))
        assertEquals(0, policy.level("front"))
        assertEquals(0L, policy.exhaustedRemainingMs("front"))
    }

    @Test fun exhaustionExpiresToLowestProvenWorkingFallbackLevel() {
        var clockMs = 10_000L
        val policy = CameraCapturePolicy(
            nowMs = { clockMs },
            workingStreamMs = 15_000L,
            exhaustedCooldownMs = 120_000L,
        )
        // Level 0 fails at bind time and level 1 streams cleanly for an hour.
        assertTrue(policy.advance("front", streamedMs = 0L))
        assertEquals(1, policy.level("front"))
        policy.noteWorking("front", usedLevel = 1)

        // Later, back-to-back startup failures push the camera to exhaustion.
        assertTrue(policy.advance("front", streamedMs = 0L))
        assertTrue(policy.advance("front", streamedMs = 0L))
        assertTrue(policy.exhausted("front"))

        clockMs += 120_000L
        assertFalse(policy.exhausted("front"))
        assertEquals(1, policy.level("front"))
    }
}
