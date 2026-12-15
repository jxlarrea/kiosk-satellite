package me.jxl.kiosk_satellite

import java.io.File

/**
 * The eMMC's own wear estimate, from the kernel's `life_time` and
 * `pre_eol_info` nodes (issue #1947).
 *
 * Only on the Kiosk Satellite Edition images for the Echo devices
 * ([SystemUpdater]). The nodes carry the generic `sysfs` label, which an
 * app may read there because the images run SELinux in permissive mode.
 * Stock Android denies the read.
 *
 * The kernel reads these registers once, when the card starts, and answers
 * from memory after that. A read sends nothing to the eMMC, and the value
 * only moves at the next restart of the device, so [current] reads it once.
 *
 * The registers exist from eMMC 5.0 on. An older chip reads 0 for all
 * three, which means not defined and is no reading at all. That goes by the
 * chip and not by the model: units of the same Echo carry different ones,
 * so every Echo is read and some Echo Dots of either generation have none.
 */
internal object StorageHealth {
    /**
     * [wear] is the share of the estimated lifetime used, in percent. The
     * eMMC reports it in steps of 10 and this is the top of the step, so
     * 0 to 10% used reads 10. [health] is `Normal`, `Warning` or `Urgent`,
     * or null when the eMMC does not say.
     */
    data class Reading(val wear: Int, val health: String?)

    private val BLOCK_NAME = Regex("mmcblk\\d+")

    val current: Reading? by lazy {
        if (SystemUpdater.current == null) null else read(File("/sys/block"))
    }

    /** The first eMMC under [block] with a reading. An SD card has none. */
    fun read(block: File): Reading? = try {
        block.listFiles { f -> BLOCK_NAME.matches(f.name) }
            ?.sortedBy { it.name }
            ?.firstNotNullOfOrNull { disk ->
                val device = File(disk, "device")
                if (text(File(device, "type")) != "MMC") return@firstNotNullOfOrNull null
                parse(text(File(device, "life_time")), text(File(device, "pre_eol_info")))
            }
    } catch (e: Exception) {
        null
    }

    /**
     * [lifeTime] is the kernel's `0x02 0x03`: the estimates for the SLC and
     * the MLC areas, each 1 to 10 for a tenth of the lifetime and 11 once
     * past it. The worse of the two counts. [preEol] is `01` while the
     * spare blocks last, `02` with 80% of them used and `03` with 90%.
     */
    fun parse(lifeTime: String?, preEol: String?): Reading? {
        val worst = lifeTime.orEmpty().trim().split(Regex("\\s+"))
            .mapNotNull { it.removePrefix("0x").toIntOrNull(16) }
            .filter { it in 1..11 }
            .maxOrNull() ?: return null
        val health = when (preEol.orEmpty().trim().removePrefix("0x").toIntOrNull(16)) {
            1 -> "Normal"
            2 -> "Warning"
            3 -> "Urgent"
            else -> null
        }
        return Reading(minOf(worst, 10) * 10, health)
    }

    private fun text(file: File): String? = try {
        file.readText().trim()
    } catch (e: Exception) {
        null
    }
}
