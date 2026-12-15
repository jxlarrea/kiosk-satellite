package me.jxl.kiosk_satellite

import java.io.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class StorageHealthTest {
    // The Echo Show 8 (1st gen): 30 to 40% of its lifetime used.
    @Test
    fun readsTheTopOfTheStep() {
        assertEquals(
            StorageHealth.Reading(40, "Normal"),
            StorageHealth.parse("0x04 0x04", "01"),
        )
    }

    // The Echo Show 8 (2nd gen) reports its two areas apart.
    @Test
    fun takesTheWorseArea() {
        assertEquals(30, StorageHealth.parse("0x02 0x03", "01")?.wear)
        assertEquals(30, StorageHealth.parse("0x03 0x00", "01")?.wear)
    }

    @Test
    fun stopsAtTheWholeLifetime() {
        assertEquals(100, StorageHealth.parse("0x0a 0x01", "01")?.wear)
        assertEquals(100, StorageHealth.parse("0x0b 0x0b", "03")?.wear)
    }

    // The Echo Dot (3rd gen): an eMMC 4.5 chip, which has no such registers.
    @Test
    fun notDefinedIsNoReading() {
        assertNull(StorageHealth.parse("0x00 0x00", "00"))
        assertNull(StorageHealth.parse(null, null))
        assertNull(StorageHealth.parse("", "01"))
        assertNull(StorageHealth.parse("0x0c 0xff", "01"))
    }

    @Test
    fun namesTheSpareBlocks() {
        assertEquals("Normal", StorageHealth.parse("0x01 0x01", "01")?.health)
        assertEquals("Warning", StorageHealth.parse("0x01 0x01", "02")?.health)
        assertEquals("Urgent", StorageHealth.parse("0x01 0x01", "0x03")?.health)
        assertNull(StorageHealth.parse("0x01 0x01", "00")?.health)
        assertNull(StorageHealth.parse("0x01 0x01", null)?.health)
    }

    // The Show 8 (2nd gen) has its eMMC on mmcblk1, and every eMMC lists
    // its boot and RPMB partitions beside it.
    @Test
    fun findsTheEmmcAmongTheBlockDevices() {
        val block = Files.createTempDirectory("block").toFile()
        try {
            fun disk(name: String, vararg nodes: Pair<String, String>) {
                val device = File(block, "$name/device").apply { mkdirs() }
                for ((node, value) in nodes) File(device, node).writeText("$value\n")
            }
            disk("zram0")
            disk("mmcblk0", "type" to "SD")
            disk("mmcblk1", "type" to "MMC", "life_time" to "0x02 0x03", "pre_eol_info" to "01")
            disk("mmcblk1boot0", "type" to "MMC", "life_time" to "0x09 0x09", "pre_eol_info" to "03")
            assertEquals(StorageHealth.Reading(30, "Normal"), StorageHealth.read(block))
        } finally {
            block.deleteRecursively()
        }
    }

    @Test
    fun noEmmcIsNoReading() {
        val block = Files.createTempDirectory("block").toFile()
        try {
            File(block, "mmcblk0/device").mkdirs()
            File(block, "mmcblk0/device/type").writeText("SD\n")
            assertNull(StorageHealth.read(block))
            assertNull(StorageHealth.read(File(block, "missing")))
        } finally {
            block.deleteRecursively()
        }
    }
}
