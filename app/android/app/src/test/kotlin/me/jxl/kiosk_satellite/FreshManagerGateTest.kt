package me.jxl.kiosk_satellite

import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class FreshManagerGateTest {
    @Test
    fun allowsAFewInAProcessStartedNearBoot() {
        val gate = FreshManagerGate(nearBootMs = 300_000, max = 3)
        repeat(3) { assertTrue(gate.allow(processStartElapsedMs = 20_000)) }
        assertFalse(gate.allow(processStartElapsedMs = 20_000))
    }

    @Test
    fun neverAllowsOneInAProcessStartedLater() {
        val gate = FreshManagerGate(nearBootMs = 300_000, max = 3)
        assertFalse(gate.allow(processStartElapsedMs = 300_001))
        // A refusal does not use up the budget.
        assertTrue(gate.allow(processStartElapsedMs = 300_000))
    }
}
