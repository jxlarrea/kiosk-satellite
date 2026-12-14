package me.jxl.kiosk_satellite.sendspin

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class SendspinIdentityStoreTest {
    @get:Rule
    val tmp = TemporaryFolder()

    @Test
    fun `snapshot captures keypair, pairing psk and active pairing record while skipping output_delay`() {
        val dir = tmp.newFolder("sendspin")
        val keypair = ByteArray(32) { (it + 1).toByte() }
        val psk = ByteArray(32) { (0xA0 + it).toByte() }
        val rec0 = ByteArray(64) { if (it == 63) 1 else 0 }
        File(dir, "keypair").writeBytes(keypair)
        File(dir, "pairing_psk").writeBytes(psk)
        File(dir, "rec_0").writeBytes(rec0)
        File(dir, "output_delay").writeBytes(byteArrayOf(12, 0))
        File(dir, "keypair.tmp").writeBytes(keypair)

        val token = "SP:" + "A".repeat(104)
        val snap = SendspinIdentityStore.snapshot(dir, token)
        assertTrue(snap.json.isNotEmpty())
        assertTrue(snap.hasPairingRecord)
        assertFalse(snap.json.contains("output_delay"))
        assertTrue(SendspinIdentityStore.keypairMatches(dir, snap.json))

        val restoredDir = tmp.newFolder("restored")
        File(restoredDir, "output_delay").writeBytes(byteArrayOf(34, 0))
        File(restoredDir, "rec_1").writeBytes(ByteArray(64) { 7 })
        assertFalse(SendspinIdentityStore.keypairMatches(restoredDir, snap.json))

        assertTrue(SendspinIdentityStore.restore(restoredDir, snap.json))
        assertTrue(SendspinIdentityStore.keypairMatches(restoredDir, snap.json))
        assertArrayEquals(keypair, File(restoredDir, "keypair").readBytes())
        assertArrayEquals(psk, File(restoredDir, "pairing_psk").readBytes())
        assertArrayEquals(rec0, File(restoredDir, "rec_0").readBytes())
        assertFalse(File(restoredDir, "rec_1").exists())
        assertArrayEquals(byteArrayOf(34, 0), File(restoredDir, "output_delay").readBytes())
    }

    @Test
    fun `zeroed record slot reports hasPairingRecord false`() {
        val dir = tmp.newFolder("sendspin_revoked")
        File(dir, "keypair").writeBytes(ByteArray(32) { 9 })
        File(dir, "rec_0").writeBytes(ByteArray(64) { 0 })

        val snap = SendspinIdentityStore.snapshot(dir, "SP:TEST")
        assertFalse(snap.hasPairingRecord)
        assertEquals(false, snap.json.contains("\"hasPairingRecord\":true"))
    }

    @Test
    fun `restore rejects missing or wrong-length keypair`() {
        val dir = tmp.newFolder("sendspin_invalid")
        assertFalse(SendspinIdentityStore.restore(dir, ""))
        assertFalse(SendspinIdentityStore.restore(dir, "{\"blobs\":{\"keypair\":\"0102\"}}"))
    }
}
