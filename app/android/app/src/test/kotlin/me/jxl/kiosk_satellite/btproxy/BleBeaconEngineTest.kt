package me.jxl.kiosk_satellite.btproxy

import me.jxl.kiosk_satellite.plugins.ShizukuPermissionPlan
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.UUID

class BleBeaconEngineTest {
    @Test
    fun buildsAppleIBeaconManufacturerPayload() {
        val uuid = UUID.fromString("e2c56db5-dffb-48d2-b060-d0f5a71096e0")
        val payload = BleBeaconEngine.buildIBeaconPayload(
            uuid = uuid,
            major = 0x1234,
            minor = 0xABCD,
            measuredPower = -59,
        )
        assertEquals(23, payload.size)
        val expected = byteArrayOf(
            0x02, 0x15,
            0xe2.toByte(), 0xc5.toByte(), 0x6d, 0xb5.toByte(),
            0xdf.toByte(), 0xfb.toByte(),
            0x48, 0xd2.toByte(),
            0xb0.toByte(), 0x60,
            0xd0.toByte(), 0xf5.toByte(), 0xa7.toByte(), 0x10, 0x96.toByte(), 0xe0.toByte(),
            0x12, 0x34,
            0xab.toByte(), 0xcd.toByte(),
            (-59).toByte(),
        )
        assertArrayEquals(expected, payload)
    }

    @Test
    fun shizukuBluetoothGrantIncludesBluetoothAdvertiseOnAndroid12Plus() {
        val cmds = ShizukuPermissionPlan.commands("bluetooth", 31, "me.jxl.kiosk_satellite")
        val flat = cmds.map { it.joinToString(" ") }
        assertTrue(flat.contains("/system/bin/pm grant me.jxl.kiosk_satellite android.permission.BLUETOOTH_SCAN"))
        assertTrue(flat.contains("/system/bin/pm grant me.jxl.kiosk_satellite android.permission.BLUETOOTH_CONNECT"))
        assertTrue(flat.contains("/system/bin/pm grant me.jxl.kiosk_satellite android.permission.BLUETOOTH_ADVERTISE"))
        assertEquals(emptyList<Array<String>>(), ShizukuPermissionPlan.commands("bluetooth", 30, "me.jxl.kiosk_satellite"))
    }

    @Test
    fun checksScanResponseNameByteLimit() {
        assertFalse(BleBeaconEngine.canFitScanResponseName(null))
        assertFalse(BleBeaconEngine.canFitScanResponseName("   "))
        assertTrue(BleBeaconEngine.canFitScanResponseName("Galaxy Tab S8"))
        assertTrue(BleBeaconEngine.canFitScanResponseName("A".repeat(29)))
        assertFalse(BleBeaconEngine.canFitScanResponseName("A".repeat(30)))
        // Multi-byte UTF-8 characters count by encoded bytes, not char length.
        assertFalse(BleBeaconEngine.canFitScanResponseName("é".repeat(15)))
    }
}
