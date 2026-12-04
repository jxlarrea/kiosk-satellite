package me.jxl.kiosk_satellite

import org.junit.Assert.assertEquals
import org.junit.Test

class LegacyStreamPauseTest {
    private val ms = 1_000_000L
    private val first = LegacyStreamPause.FIRST_LEAD_MS

    @Test
    fun `nothing stops before the analyzer has taken a frame`() {
        assertEquals(0L, LegacyStreamPause().pauseMs(0L, 500 * ms, 10 * ms))
        assertEquals(0L, LegacyStreamPause().pauseMs(10 * ms, 0L, 20 * ms))
    }

    @Test
    fun `the stream stops until the lead before the next slot`() {
        val pause = LegacyStreamPause()
        // Analyzed at 1,000 ms with a 500 ms slot, asked 5 ms later.
        assertEquals(495 - first, pause.pauseMs(1_000 * ms, 500 * ms, 1_005 * ms))
        assertEquals(995 - first, pause.pauseMs(1_000 * ms, 1_000 * ms, 1_005 * ms))
    }

    @Test
    fun `the lead is the shortest of the recent restarts`() {
        val pause = LegacyStreamPause()
        listOf(240L, 110L, 180L).forEach(pause::noteRestart)
        assertEquals(110L, pause.leadMs)
        assertEquals(495L - 110L, pause.pauseMs(1_000 * ms, 500 * ms, 1_005 * ms))
        // The short one ages out of the window.
        repeat(LegacyStreamPause.WINDOW) { pause.noteRestart(200L) }
        assertEquals(200L, pause.leadMs)
    }

    @Test
    fun `a negative restart time is ignored`() {
        val pause = LegacyStreamPause()
        pause.noteRestart(-5L)
        assertEquals(first, pause.leadMs)
    }

    @Test
    fun `a slot too close is not worth a stop`() {
        val pause = LegacyStreamPause()
        pause.noteRestart(100L)
        // 5 frames a second: 200 ms slots, 60 ms left after the lead.
        assertEquals(60L, pause.pauseMs(1_000 * ms, 200 * ms, 1_040 * ms))
        assertEquals(0L, pause.pauseMs(1_000 * ms, 200 * ms, 1_061 * ms))
        // A frame that came after its slot was due.
        assertEquals(0L, pause.pauseMs(1_000 * ms, 200 * ms, 1_300 * ms))
    }

    @Test
    fun `a stop never outlasts the slowest frame rate`() {
        val pause = LegacyStreamPause()
        assertEquals(LegacyStreamPause.MAX_PAUSE_MS, pause.pauseMs(1_000 * ms, 60_000 * ms, 1_005 * ms))
    }

    @Test
    fun `a lead that outgrew the slot starts over after a while`() {
        val pause = LegacyStreamPause()
        repeat(LegacyStreamPause.WINDOW) { pause.noteRestart(400L) }
        repeat(LegacyStreamPause.RETRY_AFTER - 1) {
            assertEquals(0L, pause.pauseMs(1_000 * ms, 300 * ms, 1_005 * ms))
        }
        assertEquals(400L, pause.leadMs)
        assertEquals(0L, pause.pauseMs(1_000 * ms, 300 * ms, 1_005 * ms))
        assertEquals(first, pause.leadMs)
        assertEquals(295L - first, pause.pauseMs(1_000 * ms, 300 * ms, 1_005 * ms))
    }

    @Test
    fun `a stop in between keeps the measured restarts`() {
        val pause = LegacyStreamPause()
        pause.noteRestart(100L)
        repeat(LegacyStreamPause.RETRY_AFTER - 1) { pause.pauseMs(1_000 * ms, 200 * ms, 1_100 * ms) }
        assertEquals(395L, pause.pauseMs(1_000 * ms, 500 * ms, 1_005 * ms))
        repeat(LegacyStreamPause.RETRY_AFTER - 1) { pause.pauseMs(1_000 * ms, 200 * ms, 1_100 * ms) }
        assertEquals(100L, pause.leadMs)
    }
}
