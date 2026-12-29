package me.jxl.kiosk_satellite.sendspin

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TrackBufferDrainTest {

    /**
     * Reproduces issue #2228: a 44.1 kHz stream stops receiving writes so a
     * 48 kHz stream can take over. Once AudioFlinger empties the AudioTrack
     * buffer, underrun recovery switches PresentationClock to playback_head
     * with 79 ms sink latency, pinning outputQueueMs at 79 ms. TrackBufferDrain
     * measures unmixed AudioTrack frames and reaches 0 ms cleanly.
     */
    @Test fun drainsToZeroWhenUnderrunForcesPlaybackHeadWith79MsSinkLatency() {
        val sr = 44_100
        val halBufferUs = 96_000L
        val sinkUs = 79_000L
        val sinkFrames = sinkUs * sr / 1_000_000L
        val headClock = PlaybackClock()
        val pClock = PresentationClock().also { it.reset(1_000_000_000L, 75_000L) }
        val drain = TrackBufferDrain()

        var nowNs = 1_000_000_000L
        var written = 0L
        var lastWriteNs = nowNs

        // Steady 44.1 kHz playback with validated AudioTimestamp and 250 ms buffer depth.
        for (step in 1..15) {
            val ms = step * 40L
            nowNs = 1_000_000_000L + ms * 1_000_000L
            val dacFrames = ms * sr / 1_000L
            val rawHead = dacFrames + sinkFrames
            written = rawHead + 11_025L
            lastWriteNs = nowNs
            val head = headClock.position(rawHead, nowNs, written, sr, 4_233L)
            val headForClock = if (pClock.source != "playback_head") maxOf(head, rawHead) else head
            pClock.position(nowNs, headForClock, written, sr, dacFrames, nowNs)
        }
        assertEquals("timestamp", pClock.source)

        // Format switch arrives: no more 44.1 kHz writes while AudioFlinger drains the 250 ms buffer.
        val drainStartHead = written - 11_025L
        assertEquals(
            250L,
            drain.remainingMs(written, drainStartHead, sr, halBufferUs, lastWriteNs, nowNs),
        )

        var rawHead = drainStartHead
        for (tick in 1..13) {
            nowNs += 20_000_000L
            rawHead = minOf(written, drainStartHead + tick * 882L)
            val remaining = drain.remainingMs(written, rawHead, sr, halBufferUs, lastWriteNs, nowNs)
            if (rawHead < written) {
                assertTrue(remaining > 0L)
            }
        }
        assertEquals(written, rawHead)

        // AudioTrack buffer hits empty and underruns: PresentationClock switches to playback_head
        // and stays 79 ms behind written, while TrackBufferDrain reports 0 ms remaining.
        pClock.rerouted(nowNs, sinkUs)
        val headAtEmpty = headClock.position(written, nowNs, written, sr, 4_233L)
        val presentedAtEmpty = pClock.position(nowNs, headAtEmpty, written, sr, null, null)
        val unpresentedMs = (written - presentedAtEmpty) * 1_000L / sr
        assertTrue("unpresented depth stays near 79 ms, got $unpresentedMs", unpresentedMs >= 75L)
        assertEquals(0L, drain.remainingMs(written, written, sr, halBufferUs, lastWriteNs, nowNs))
    }

    @Test fun handles32BitPlaybackHeadWrapAndSlightDriverOvershoot() {
        val sr = 48_000
        val drain = TrackBufferDrain()
        val nowNs = 5_000_000_000L
        val written = 0x1_0000_0400L // past 2^32 frames (~24.8 hours at 48 kHz)

        // Head at 0xFFFF_FC00 -> 2,048 frames unmixed (42 ms at 48 kHz).
        assertEquals(
            42L,
            drain.remainingMs(written, 0xFFFF_FC00L, sr, 80_000L, nowNs, nowNs),
        )
        // Head wraps across 2^32 to 0x0000_0200 -> 512 frames unmixed (10 ms at 48 kHz).
        assertEquals(
            10L,
            drain.remainingMs(written, 0x0000_0200L, sr, 80_000L, nowNs, nowNs + 30_000_000L),
        )
        // Head reaches written mod 2^32 -> 0 ms.
        assertEquals(
            0L,
            drain.remainingMs(written, 0x0000_0400L, sr, 80_000L, nowNs, nowNs + 40_000_000L),
        )
        // Buggy driver reports 4 frames past written -> clamped to 0 ms instead of wrapping to 24.8 hours.
        assertEquals(
            0L,
            drain.remainingMs(written, 0x0000_0404L, sr, 80_000L, nowNs, nowNs + 50_000_000L),
        )
    }

    @Test fun subPeriodResamplerRemainderOrStalledHalReleasesAfterBoundedIdle() {
        val sr = 44_100
        val halBufferUs = 100_000L // stall limit = max(100 + 40, 120) = 140 ms
        val drain = TrackBufferDrain()
        val lastWriteNs = 2_000_000_000L
        val written = 100_000L
        // AudioFlinger 44.1->48 kHz resampler stops pulling with 794 frames (18 ms) left.
        val stoppedHead = written - 794L

        val stallStartNs = lastWriteNs + 200_000_000L
        assertEquals(18L, drain.remainingMs(written, stoppedHead, sr, halBufferUs, lastWriteNs, stallStartNs))
        // Still waiting while within the 140 ms idle bound.
        assertEquals(
            18L,
            drain.remainingMs(written, stoppedHead, sr, halBufferUs, lastWriteNs, stallStartNs + 139_000_000L),
        )
        // Once playbackHeadPosition has not moved for 140 ms with no new writes, treat as drained.
        assertEquals(
            0L,
            drain.remainingMs(written, stoppedHead, sr, halBufferUs, lastWriteNs, stallStartNs + 140_000_000L),
        )
    }

    @Test fun activeWritesPreventPrematureStallReleaseBeforeFirstHeadMove() {
        val sr = 48_000
        val halBufferUs = 80_000L // stall limit = 120 ms
        val drain = TrackBufferDrain()
        val t0 = 3_000_000_000L

        assertEquals(100L, drain.remainingMs(4_800L, 0L, sr, halBufferUs, t0, t0))
        // Another write arrives at +90 ms while head is still priming at 0.
        val tWrite2 = t0 + 90_000_000L
        assertEquals(200L, drain.remainingMs(9_600L, 0L, sr, halBufferUs, tWrite2, t0 + 150_000_000L))
        // 120 ms after the latest write with head still frozen at 0 -> releases cleanly.
        assertEquals(0L, drain.remainingMs(9_600L, 0L, sr, halBufferUs, tWrite2, tWrite2 + 120_000_000L))
    }
}
