package me.jxl.kiosk_satellite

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
}
