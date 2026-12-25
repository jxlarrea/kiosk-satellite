package me.jxl.kiosk_satellite

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SoftwareEchoDualTapTest {
    @Test
    fun usesAsrTapWhenNoDuplexCallIsActive() {
        assertTrue(SoftwareEcho.usesAsrTap(intercomOnly = false, realtime = false))
    }

    @Test
    fun usesHumanTapDuringIntercomAndRealtimeCalls() {
        assertFalse(SoftwareEcho.usesAsrTap(intercomOnly = true, realtime = false))
        assertFalse(SoftwareEcho.usesAsrTap(intercomOnly = false, realtime = true))
        assertFalse(SoftwareEcho.usesAsrTap(intercomOnly = true, realtime = true))
    }

    @Test
    fun residualEchoGateDrivesDualTapSelectionAcrossCallLifecycle() {
        val gate = ResidualEchoGate()
        val intercomOwner = Any()
        val realtimeOwner = Any()

        assertTrue(SoftwareEcho.usesAsrTap(gate.intercomOnly, gate.realtime))

        gate.set(intercomOwner, ResidualEchoGate.Mode.INTERCOM)
        assertFalse(SoftwareEcho.usesAsrTap(gate.intercomOnly, gate.realtime))

        gate.set(realtimeOwner, ResidualEchoGate.Mode.REALTIME)
        assertFalse(SoftwareEcho.usesAsrTap(gate.intercomOnly, gate.realtime))

        gate.set(realtimeOwner, null)
        assertFalse(SoftwareEcho.usesAsrTap(gate.intercomOnly, gate.realtime))

        gate.set(intercomOwner, null)
        assertTrue(SoftwareEcho.usesAsrTap(gate.intercomOnly, gate.realtime))
    }

    @Test
    fun effectiveLagPrefersPhysicalEchoLagWhenPreFilterShiftClampsToZero() {
        // Direct tinyalsa Echo HALs measure ~6 ms (96 samples) DMA-to-DMA lag,
        // which clamps the 16 ms-headroom pre-filter shift to 0 samples.
        assertEquals(96, SoftwareEcho.effectiveLagSamples(lagSamples = 96, shiftSamples = 0))
        assertEquals(128, SoftwareEcho.effectiveLagSamples(lagSamples = -1, shiftSamples = 128))
        assertEquals(-1, SoftwareEcho.effectiveLagSamples(lagSamples = -1, shiftSamples = -1))
    }

    @Test
    fun resolvedDelayMsUsesMeasuredOrRememberedPhysicalLag() {
        assertEquals(6.0, SoftwareEcho.resolvedDelayMs(6.0, rememberedLag = -1, rememberedShift = -1), 1e-6)
        assertEquals(6.0, SoftwareEcho.resolvedDelayMs(Double.NaN, rememberedLag = 96, rememberedShift = 0), 1e-6)
        assertEquals(80.0, SoftwareEcho.resolvedDelayMs(Double.NaN, rememberedLag = -1, rememberedShift = 1280), 1e-6)
        assertTrue(SoftwareEcho.resolvedDelayMs(Double.NaN, rememberedLag = -1, rememberedShift = -1).isNaN())
    }
}
