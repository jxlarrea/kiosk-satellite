package me.jxl.kiosk_satellite

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The alarm stream's level across a ring and notification sounds that
 *  overlap (issue #1929). The stream has seven steps here, as on most
 *  devices, and starts at 4. */
class AlarmStreamHoldsTest {
    private val max = 7

    @Test
    fun aSoundTakesTheTopOfTheStreamAndPutsItBack() {
        val holds = AlarmStreamHolds()
        assertEquals(7, holds.sound("chime1", 4, max))
        assertTrue(holds.held)
        assertEquals(4, holds.soundEnded("chime1", 7, max))
        assertFalse(holds.held)
    }

    @Test
    fun aRingSetsItsShareAndPutsItBack() {
        val holds = AlarmStreamHolds()
        assertEquals(5, holds.ring(0.7, 4, max))
        assertEquals(4, holds.ringEnded(5, max))
    }

    @Test
    fun theQuietestRingStillTakesOneStep() {
        val holds = AlarmStreamHolds()
        assertEquals(1, holds.ring(0.05, 4, max))
        assertEquals(4, holds.ringEnded(1, max))
        assertEquals(0, holds.ring(0.0, 4, max))
    }

    @Test
    fun aRingThatStartsUnderASoundKeepsTheLevelFromBeforeBoth() {
        val holds = AlarmStreamHolds()
        assertEquals(7, holds.sound("chime1", 4, max))
        // The ring finds the stream at the sound's level, not the user's.
        assertEquals(5, holds.ring(0.7, 7, max))
        // The sound ends first: the ring keeps its level.
        assertEquals(5, holds.soundEnded("chime1", 5, max))
        assertEquals(4, holds.ringEnded(5, max))
        assertFalse(holds.held)
    }

    @Test
    fun aSoundDuringARingLeavesTheRingsLevel() {
        val holds = AlarmStreamHolds()
        assertEquals(3, holds.ring(0.4, 4, max))
        assertEquals(3, holds.sound("chime1", 3, max))
        // The ring stops while the sound still plays: the sound gets the top.
        assertEquals(7, holds.ringEnded(3, max))
        assertEquals(4, holds.soundEnded("chime1", 7, max))
    }

    @Test
    fun twoSoundsPutTheLevelBackAfterTheLastOne() {
        val holds = AlarmStreamHolds()
        assertEquals(7, holds.sound("chime1", 2, max))
        assertEquals(7, holds.sound("chime2", 7, max))
        assertEquals(7, holds.soundEnded("chime1", 7, max))
        assertEquals(2, holds.soundEnded("chime2", 7, max))
    }

    @Test
    fun endingWhatNeverStartedLeavesTheStreamAlone() {
        val holds = AlarmStreamHolds()
        assertNull(holds.ringEnded(4, max))
        assertNull(holds.soundEnded("chime1", 4, max))
        assertFalse(holds.held)
    }
}
