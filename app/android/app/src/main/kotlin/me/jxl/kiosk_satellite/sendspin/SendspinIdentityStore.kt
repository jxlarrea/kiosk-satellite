package me.jxl.kiosk_satellite.sendspin

import java.io.File

/**
 * Snapshots and restores the Sendspin persistence directory (`keypair`,
 * `pairing_psk`, `rec_*`, `rec_order`, `last_played`) as compact JSON so
 * Kiosk Satellite configuration backups carry the player's X25519 identity,
 * pairing token and paired server records across reinstalls and hardware
 * replacements when `adoptIdentity` is enabled.
 */
object SendspinIdentityStore {
    private const val KEYPAIR_FILE = "keypair"
    private const val KEYPAIR_BYTES = 32
    private const val OUTPUT_DELAY_FILE = "output_delay"
    private const val MAX_BLOB_BYTES = 256
    private val SAFE_KEY = Regex("^[A-Za-z0-9_-]{1,32}$")
    private val BLOBS_BLOCK = Regex("\"blobs\"\\s*:\\s*\\{([^}]*)\\}")
    private val ENTRY_PAIR = Regex("\"([A-Za-z0-9_-]{1,32})\"\\s*:\\s*\"([0-9a-fA-F]*)\"")

    data class Snapshot(
        val json: String,
        val hasPairingRecord: Boolean,
    )

    fun snapshot(dir: File, pairingToken: String): Snapshot {
        val keypairFile = File(dir, KEYPAIR_FILE)
        if (!keypairFile.isFile || keypairFile.length() != KEYPAIR_BYTES.toLong()) {
            return Snapshot("", false)
        }
        val files = dir.listFiles()
            ?.filter { file ->
                file.isFile &&
                    !file.name.endsWith(".tmp") &&
                    file.name != OUTPUT_DELAY_FILE &&
                    SAFE_KEY.matches(file.name) &&
                    file.length() in 1..MAX_BLOB_BYTES.toLong()
            }
            ?.sortedBy { it.name }
            ?: emptyList()

        var hasRecord = false
        val entries = ArrayList<String>(files.size)
        for (file in files) {
            val bytes = runCatching { file.readBytes() }.getOrNull() ?: continue
            if (bytes.isEmpty() || bytes.size > MAX_BLOB_BYTES) continue
            if (file.name.startsWith("rec_") && file.name != "rec_order") {
                if (bytes.any { it.toInt() != 0 }) {
                    hasRecord = true
                }
            }
            entries.add("\"${file.name}\":\"${toHex(bytes)}\"")
        }
        if (entries.none { it.startsWith("\"$KEYPAIR_FILE\":") }) {
            return Snapshot("", false)
        }
        val safeToken = pairingToken.filter {
            it in 'A'..'Z' || it in 'a'..'z' || it in '0'..'9' || it == ':' || it == '_' || it == '-'
        }
        val json = buildString {
            append("{\"blobs\":{")
            append(entries.joinToString(","))
            append("},\"hasPairingRecord\":")
            append(hasRecord)
            append(",\"pairingToken\":\"")
            append(safeToken)
            append("\"}")
        }
        return Snapshot(json, hasRecord)
    }

    fun keypairMatches(dir: File, stateJson: String): Boolean {
        val blobs = parseBlobs(stateJson) ?: return false
        val expected = blobs[KEYPAIR_FILE] ?: return false
        if (expected.size != KEYPAIR_BYTES) return false
        val file = File(dir, KEYPAIR_FILE)
        if (!file.isFile || file.length() != KEYPAIR_BYTES.toLong()) return false
        val actual = runCatching { file.readBytes() }.getOrNull() ?: return false
        return actual.contentEquals(expected)
    }

    fun restore(dir: File, stateJson: String): Boolean {
        val blobs = parseBlobs(stateJson) ?: return false
        val keypair = blobs[KEYPAIR_FILE] ?: return false
        if (keypair.size != KEYPAIR_BYTES) return false

        if (!dir.exists() && !dir.mkdirs()) return false
        dir.listFiles()?.forEach { existing ->
            if (existing.isFile && existing.name != OUTPUT_DELAY_FILE) {
                existing.delete()
            }
        }
        for ((name, bytes) in blobs) {
            if (!SAFE_KEY.matches(name) || name == OUTPUT_DELAY_FILE) continue
            if (bytes.isEmpty() || bytes.size > MAX_BLOB_BYTES) continue
            val target = File(dir, name)
            runCatching { target.writeBytes(bytes) }.onFailure { return false }
        }
        return true
    }

    internal fun parseBlobs(stateJson: String): Map<String, ByteArray>? {
        if (stateJson.isBlank()) return null
        val block = BLOBS_BLOCK.find(stateJson)?.groupValues?.get(1) ?: return null
        val out = LinkedHashMap<String, ByteArray>()
        for (match in ENTRY_PAIR.findAll(block)) {
            val key = match.groupValues[1]
            val hex = match.groupValues[2]
            if (!SAFE_KEY.matches(key)) return null
            val bytes = fromHex(hex) ?: return null
            if (bytes.size > MAX_BLOB_BYTES) return null
            out[key] = bytes
        }
        return if (out.containsKey(KEYPAIR_FILE)) out else null
    }

    private val HEX_CHARS = "0123456789abcdef".toCharArray()

    private fun toHex(bytes: ByteArray): String {
        val out = CharArray(bytes.size * 2)
        for (i in bytes.indices) {
            val v = bytes[i].toInt() and 0xFF
            out[i * 2] = HEX_CHARS[v ushr 4]
            out[i * 2 + 1] = HEX_CHARS[v and 0x0F]
        }
        return String(out)
    }

    private fun fromHex(hex: String): ByteArray? {
        if (hex.length % 2 != 0) return null
        val out = ByteArray(hex.length / 2)
        for (i in out.indices) {
            val hi = Character.digit(hex[i * 2], 16)
            val lo = Character.digit(hex[i * 2 + 1], 16)
            if (hi < 0 || lo < 0) return null
            out[i] = ((hi shl 4) or lo).toByte()
        }
        return out
    }
}
