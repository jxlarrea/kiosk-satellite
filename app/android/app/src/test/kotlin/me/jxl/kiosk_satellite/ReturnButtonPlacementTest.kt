package me.jxl.kiosk_satellite

import org.junit.Assert.assertEquals
import org.junit.Test

/** Where the App Launcher's return button lands on a display (issue #2076). */
class ReturnButtonPlacementTest {
    @Test
    fun aSpotSurvivesBeingStored() {
        for (offset in listOf(16, 200, 731, 1100)) {
            val stored = returnButtonFraction(offset, 16, 1264, 104)
            assertEquals(offset, returnButtonOffset(stored, 16, 1264, 104))
        }
    }

    @Test
    fun anEdgeStaysAnEdgeAfterARotation() {
        // Dragged to the right edge of a 1280 px wide screen, then rotated
        // to an 800 px wide one.
        val stored = returnButtonFraction(1264 - 104, 16, 1264, 104)
        assertEquals(784 - 104, returnButtonOffset(stored, 16, 784, 104))
        assertEquals(16, returnButtonOffset(0f, 16, 784, 104))
    }

    @Test
    fun aStoredValueOutOfRangeStaysOnScreen() {
        assertEquals(1160, returnButtonOffset(7f, 16, 1264, 104))
        assertEquals(16, returnButtonOffset(-1f, 16, 1264, 104))
    }

    @Test
    fun aDisplayWithNoRoomPutsItAtTheStart() {
        assertEquals(16, returnButtonOffset(0.7f, 16, 100, 104))
        assertEquals(0f, returnButtonFraction(40, 16, 100, 104), 0f)
    }
}
