package me.jxl.kiosk_satellite

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class EchoReferenceTest {
    private object Player : EchoReference.Source {
        override fun take(): ShortArray? = null
    }

    private class FakeQueue(rate: Int = 16000) : PresentedQueue(rate) {
        var speakerFrames = 0L

        override fun presented(): Long = speakerFrames

        fun pushMono16(samples: ShortArray) {
            val buf = ByteBuffer.allocate(samples.size * 2).order(ByteOrder.LITTLE_ENDIAN)
            for (s in samples) buf.putShort(s)
            buf.flip()
            queue(buf, samples.size, channels = 1, bytesPerSample = 2)
        }

        fun pushBuffer(buf: ByteBuffer, frames: Int, channels: Int = 1, bytesPerSample: Int = 2) {
            queue(buf, frames, channels = channels, bytesPerSample = bytesPerSample)
        }

        fun holdTail(presented: Long, mixed: Long, nowNs: Long) {
            keepPlaying(presented, mixed, nowNs)
        }

        fun resetRate(newRate: Int) {
            restart(newRate)
        }
    }

    /**
     * Kotlin's toSet reads a one item list by size and then get(0), so a live
     * list that lost its item in between threw on the mic thread and took
     * the app down.
     */
    @Test
    fun aSourceLeavingWhileTheCancellerReadsDoesNotThrow() {
        val running = AtomicBoolean(true)
        val churn = Thread {
            while (running.get()) {
                EchoReference.add(Player)
                EchoReference.remove(Player)
            }
        }.apply { start() }
        var thrown: Throwable? = null
        val until = System.nanoTime() + 5_000_000_000L
        try {
            while (thrown == null && System.nanoTime() < until) {
                try {
                    EchoReference.sources().toSet()
                } catch (e: IndexOutOfBoundsException) {
                    thrown = e
                }
            }
        } finally {
            running.set(false)
            churn.join()
            EchoReference.remove(Player)
        }
        assertNull(thrown)
    }

    private fun roundTrip(samples: ShortArray): ShortArray =
        ShortArray(samples.size) { i ->
            ((samples[i] / 32768f).coerceIn(-1f, 1f) * 32767f).toInt().toShort()
        }

    @Test
    fun presentedQueueRingWrapsGrowsAndHandsOutTailInOrder() {
        SoftwareEcho.setEnabledForTest(true)
        try {
            val q = FakeQueue(16000)
            // Fill 12,000 samples, consume 10,000, then push 12,000 more so the
            // ring wraps past its 16,000 initial capacity without growing, then
            // push another 20,000 so it grows across a wrapped head.
            val batch1 = ShortArray(12000) { (it % 4000 + 1).toShort() }
            q.pushMono16(batch1)
            q.speakerFrames = 10000
            val out1 = q.take(1_000_000L)!!
            assertArrayEquals(roundTrip(batch1.copyOfRange(0, 10000)), out1)
            assertFalse(q.drained)

            val batch2 = ShortArray(12000) { ((it + 500) % 4000 + 1).toShort() }
            q.pushMono16(batch2)
            // Wrapped state: 2,000 remaining from batch1 + 12,000 from batch2 = 14,000.
            // Push 20,000 more to force capacity expansion while wrapped.
            val batch3 = ShortArray(20000) { ((it + 900) % 4000 + 1).toShort() }
            q.pushMono16(batch3)

            // Consume up to 24,000 total (remaining 2,000 of batch1 + all 12,000 of batch2).
            q.speakerFrames = 24000
            val out2 = q.take(2_000_000L)!!
            val expected2 = roundTrip(batch1.copyOfRange(10000, 12000) + batch2)
            assertArrayEquals(expected2, out2)

            // Stop with 26,000 presented and 28,000 mixed: 2,000 ready + 2,000 tail.
            q.speakerFrames = 26000
            q.holdTail(presented = 26000, mixed = 28000, nowNs = 1_000_000_000L)
            q.resetRate(16000)
            q.speakerFrames = 0

            // Immediately at 1.0s: the 2,000 already-played samples come out.
            val tailNow = q.take(1_000_000_000L)!!
            assertArrayEquals(roundTrip(batch3.copyOfRange(0, 2000)), tailNow)
            assertFalse(q.drained)

            // 200 ms later: the remaining 2,000 mixed tail samples have played.
            val tailLater = q.take(1_200_000_000L)!!
            assertArrayEquals(roundTrip(batch3.copyOfRange(2000, 4000)), tailLater)
            assertTrue(q.drained)
            assertEquals(null, q.take(1_300_000_000L))
        } finally {
            SoftwareEcho.setEnabledForTest(false)
        }
    }

    @Test
    fun readOnlyDirectAndHeapBuffersQueueSamplesWithoutMovingCallerPosition() {
        SoftwareEcho.setEnabledForTest(true)
        try {
            val samples = ShortArray(640) { ((it * 37) % 12000 - 6000).toShort() }
            val direct = ByteBuffer.allocateDirect(samples.size * 2 + 16).order(ByteOrder.LITTLE_ENDIAN)
            direct.position(8)
            for (s in samples) direct.putShort(s)
            direct.position(8).limit(8 + samples.size * 2)
            val roDirect = direct.asReadOnlyBuffer().order(ByteOrder.LITTLE_ENDIAN)

            val qDirect = FakeQueue(16000)
            qDirect.pushBuffer(roDirect, samples.size)
            assertEquals(8, roDirect.position())
            qDirect.speakerFrames = samples.size.toLong()
            assertArrayEquals(roundTrip(samples), qDirect.take(1_000_000L)!!)

            val heap = ByteBuffer.allocate(samples.size * 2 + 12).order(ByteOrder.LITTLE_ENDIAN)
            heap.position(4)
            for (s in samples) heap.putShort(s)
            heap.position(4).limit(4 + samples.size * 2)
            val roHeap = heap.asReadOnlyBuffer().order(ByteOrder.LITTLE_ENDIAN)

            val qHeap = FakeQueue(16000)
            qHeap.pushBuffer(roHeap, samples.size)
            assertEquals(4, roHeap.position())
            qHeap.speakerFrames = samples.size.toLong()
            assertArrayEquals(roundTrip(samples), qHeap.take(1_000_000L)!!)
        } finally {
            SoftwareEcho.setEnabledForTest(false)
        }
    }

    /**
     * Replays the Galaxy Tab S8 (One UI) AudioTrack.getTimestamp_l stall-correction
     * trace on both an empty newly started track (Turn 1) and an underrun-drained
     * track between voice turns (Turn 2). Synthetic timestamps reporting
     * framePosition == head before the DAC advances must never flip [TrackClock.settled]
     * early or corrupt [TrackClock.measuredByRate] with 0 us latency.
     */
    @Test
    fun samsungStallTimestampsOnEmptyAndUnderrunTracksNeverFalseSettleOrZeroLatency() {
        val rate = 24000
        TrackClock.measuredByRate.remove(rate)
        var now = 1_000_000_000L
        var hwHead = 0L
        var tsOk = true
        var tsPos = 0L
        var tsNs = now

        val clock = TrackClock(
            rate = rate,
            bufferFrames = 4800L,
            readHead = { hwHead },
            readTimestamp = { out ->
                if (tsOk) {
                    out[0] = tsPos
                    out[1] = tsNs
                }
                tsOk
            },
            readEstimatedLatencyUs = { 109_000L },
            nowNs = { now },
        )

        // 1. Empty track sits idle for 1.5 s before Turn 1 audio arrives while capture polls presented(0).
        repeat(20) {
            now += 75_000_000L
            tsPos = 0L
            tsNs = now
            assertEquals(0L, clock.presented(0L))
            assertFalse("empty stall timestamp must not settle clock", clock.settled)
            assertNull(TrackClock.measuredByRate[rate])
        }

        // 2. Lead-in writes 10 ms (240-frame) silent steps. Mixer pulls 85 ms (2040 frames) before DAC advances.
        var written = 0L
        for (step in 1..8) {
            now += 10_000_000L
            written += 240L
            hwHead = written
            tsPos = 0L
            tsNs = now
            clock.presented(written)
            assertFalse("pre-DAC stall timestamp at step $step must not settle clock", clock.settled)
        }

        // 3. At 90..110 ms, DAC clocks out 3 rate-consistent advancing timestamps (true hardware lag = 85 ms).
        var pres1 = 0L
        for (tick in 1..3) {
            now += 10_000_000L
            written += 240L
            hwHead = written
            tsPos = written - 2_040L
            tsNs = now
            pres1 = clock.presented(written)
            if (tick < 3) {
                assertFalse("must wait for 3 rate-consistent timestamps before settling", clock.settled)
            }
        }
        assertTrue("3 advancing rate-consistent DAC timestamps must settle clock", clock.settled)
        assertEquals(written - 2_040L, pres1)
        assertEquals(85_000L, TrackClock.measuredByRate[rate])

        // 4. Turn 1 finishes at 240,000 frames (10 s) and drains completely.
        now += 10_000_000_000L
        written = 240_000L
        hwHead = 240_000L
        tsPos = 240_000L
        tsNs = now
        clock.markIdle()
        assertFalse(clock.settled)

        // 5. Before Turn 2 writes speech, Samsung stall-correction reports framePosition == 240,000 == head.
        now += 1_500_000_000L
        tsPos = 240_000L
        tsNs = now
        clock.presented(written)
        assertFalse("post-underrun stall timestamp at old head must not settle Turn 2", clock.settled)
        assertEquals("saved 85 ms hardware latency must not degrade toward 0", 85_000L, TrackClock.measuredByRate[rate])

        // 6. Turn 2 lead-in writes silence, clock stays unsettled while tsPos == 240,000 and settles after 3 valid ticks > 240,000.
        for (step in 1..8) {
            now += 10_000_000L
            written += 240L
            hwHead = written
            tsPos = 240_000L
            tsNs = now
            clock.presented(written)
            assertFalse(clock.settled)
        }
        for (tick in 1..3) {
            now += 10_000_000L
            written += 240L
            hwHead = written
            tsPos = written - 2_040L
            tsNs = now
            clock.presented(written)
        }
        assertTrue("Turn 2 settles once 3 rate-consistent DAC timestamps advance past pre-idle head", clock.settled)
        assertEquals(85_000L, TrackClock.measuredByRate[rate])
    }

    /**
     * Replays a cold AudioTrack startup where playbackHeadPosition initially surges
     * 130 ms ahead of the speaker before settling to 75 ms once hardware timestamps
     * lock. Verifies that [LeadInProcessor] holds back the spoken answer during the
     * unsettled ramp so [ReferenceCursor] makes zero re-placement jumps during speech.
     */
    @Test
    fun coldTrackLatencyRampWithLeadInKeepsReferenceCursorStableOnceSpeechStarts() {
        val rate = 16000
        TrackClock.measuredByRate.remove(rate)
        var now = 5_000_000_000L
        var hwHead = 0L
        var tsOk = false
        var tsPos = 0L
        var tsNs = now

        val clock = TrackClock(
            rate = rate,
            bufferFrames = 3200L,
            readHead = { hwHead },
            readTimestamp = { out ->
                if (tsOk) {
                    out[0] = tsPos
                    out[1] = tsNs
                }
                tsOk
            },
            readEstimatedLatencyUs = { 120_000L },
            nowNs = { now },
        )

        val leadIn = LeadInProcessor { clock.settled }
        val fmt = androidx.media3.common.audio.AudioProcessor.AudioFormat(
            rate,
            1,
            androidx.media3.common.C.ENCODING_PCM_16BIT,
        )
        leadIn.configure(fmt)
        leadIn.flush()

        val speechSamples = ShortArray(rate) { ((it % 200) * 100 + 1000).toShort() }
        val speechBuf = ByteBuffer.allocateDirect(speechSamples.size * 2).order(ByteOrder.LITTLE_ENDIAN)
        for (s in speechSamples) speechBuf.putShort(s)
        speechBuf.flip()

        var written = 0L
        var silentLeadFrames = 0
        // Simulate 110 ms of cold startup where mixer pulls faster than real time, with 3 valid timestamps at 90..110 ms
        for (step in 1..11) {
            leadIn.queueInput(speechBuf)
            val out = leadIn.output
            val frames = out.remaining() / 2
            assertEquals("speech buffer must remain unconsumed while unsettled", 0, speechBuf.position())
            for (i in 0 until frames) {
                assertEquals(0, out.getShort().toInt())
            }
            silentLeadFrames += frames
            written += frames
            now += 10_000_000L
            // Cold track mixer surges ahead into ring buffer before speaker clocks frame 1
            hwHead = written
            if (step >= 9) {
                // At 90..110 ms, speaker clocks out 3 advancing timestamps at settled 75 ms lag (1200 frames)
                tsOk = true
                tsPos = written - 1200L
                tsNs = now
            }
            clock.presented(written)
        }
        assertTrue(clock.settled)
        assertEquals(11 * 160, silentLeadFrames)

        // Next queueInput must release the actual spoken answer intact with zero further silent insertion
        leadIn.queueInput(speechBuf)
        val released = leadIn.output
        assertEquals(speechSamples.size * 2, released.remaining())
        assertEquals(speechSamples[0].toInt(), released.getShort(0).toInt())

        // Stream 10 consecutive 80 ms (1280-frame) speech capture chunks through ReferenceCursor:
        // once settled at 75 ms lag, cursor places once on the first chunk and makes zero mid-speech jumps.
        val cursor = ReferenceCursor()
        val chunkFrames = 1280
        for (chunkIdx in 0 until 10) {
            now += 80_000_000L
            written += chunkFrames
            hwHead = written
            tsPos = written - 1200L
            tsNs = now
            val streamEnd = clock.presented(written)
            val jumped = cursor.place(streamEnd - chunkFrames)
            if (chunkIdx == 0) {
                assertTrue("initial speech chunk places ReferenceCursor", jumped)
            } else {
                assertFalse("ReferenceCursor must not jump mid-speech once LeadInProcessor settled", jumped)
            }
            cursor.advance(chunkFrames)
        }
    }

    /**
     * Even if a slow HAL takes longer than [LeadInProcessor.MAX_MS] to produce
     * its first timestamp, silent lead-in runs only ahead of the first chunk
     * and never splits chunk 1 and chunk 2 with a mid-word silent gap.
     */
    @Test
    fun unsettledSlowHalNeverInsertsMidUtteranceSilenceBetweenChunks() {
        val rate = 24000
        val leadIn = LeadInProcessor { false }
        val fmt = androidx.media3.common.audio.AudioProcessor.AudioFormat(
            rate,
            1,
            androidx.media3.common.C.ENCODING_PCM_16BIT,
        )
        leadIn.configure(fmt)
        leadIn.flush()

        val chunk1 = ByteBuffer.allocateDirect(480).order(ByteOrder.LITTLE_ENDIAN)
        repeat(240) { chunk1.putShort(2000) }
        chunk1.flip()

        var silentSteps = 0
        while (chunk1.hasRemaining()) {
            leadIn.queueInput(chunk1)
            val out = leadIn.output
            if (chunk1.hasRemaining()) {
                silentSteps++
                while (out.hasRemaining()) assertEquals(0, out.getShort().toInt())
            } else {
                assertEquals(2000, out.getShort(0).toInt())
            }
        }
        assertEquals(LeadInProcessor.MAX_MS / 10, silentSteps)

        // Chunk 2 ("-ure" right after "Sh-") must pass through immediately on the first call with zero silence.
        val chunk2 = ByteBuffer.allocateDirect(480).order(ByteOrder.LITTLE_ENDIAN)
        repeat(240) { chunk2.putShort(3000) }
        chunk2.flip()
        leadIn.queueInput(chunk2)
        val out2 = leadIn.output
        assertEquals(0, chunk2.remaining())
        assertEquals(480, out2.remaining())
        assertEquals(3000, out2.getShort(0).toInt())
    }

    /**
     * When a 44.1 kHz music or chime stream has already measured the speaker's
     * true 85 ms latency on a Galaxy Tab S8 and a concurrent 24 kHz Realtime
     * stream starts whose timestamps go wild (a known Tab S8 second-stream
     * HAL bug), the 24 kHz TrackClock must fall back to the 85 ms peer
     * hardware measurement rather than Samsung's 109 ms getLatency() estimate.
     */
    @Test
    fun secondStreamAtDifferentRateInheritsMeasuredHardwareLatencyWhenTimestampsFail() {
        TrackClock.measuredByRate.clear()
        var now = 3_000_000_000L

        // Stream 1: 44.1 kHz Sendspin music starts at head 0 and settles across 3 advancing 20 ms ticks at 85 ms
        var musicHead = 0L
        val musicClock = TrackClock(
            rate = 44100,
            bufferFrames = 8820L,
            readHead = { musicHead },
            readTimestamp = { out ->
                out[0] = musicHead - 3748L
                out[1] = now
                true
            },
            readEstimatedLatencyUs = { 109_000L },
            nowNs = { now },
        )
        var musicPresented = 0L
        for (tick in 1..3) {
            now += 20_000_000L
            musicHead = 4410L + tick * 882L
            musicPresented = musicClock.presented(musicHead)
        }
        assertTrue(musicClock.settled)
        assertEquals(musicHead - 3748L, musicPresented)

        // Stream 2: 24 kHz RealtimeAudio starts concurrently at head 0 and Samsung returns a stale/bogus
        // second-stream timestamp while getLatency() claims 109 ms
        var voiceHead = 0L
        val voiceClock = TrackClock(
            rate = 24000,
            bufferFrames = 4800L,
            readHead = { voiceHead },
            readTimestamp = { out ->
                out[0] = 100L
                out[1] = now - TrackClock.FRESH_NS - 10_000_000L
                true
            },
            readEstimatedLatencyUs = { 109_000L },
            nowNs = { now },
        )
        now += 200_000_000L
        voiceHead = 4800L
        val voicePresented = voiceClock.presented(4800L)
        assertFalse(voiceClock.settled)
        // 85 ms at 24 kHz is ~2040 frames (4800 - 2040 = 2760), NOT 109 ms (4800 - 2616 = 2184)
        val expectedFromPeer = 4800L - (TrackClock.measuredByRate[44100]!! * 24000L / 1_000_000L)
        assertEquals(expectedFromPeer, voicePresented)
    }

    /**
     * Reproduces GC session 06639f88de36042bbc on Galaxy Tab S8:
     * 1. Turn 1 plays 60,000 frames at 24 kHz with 85 ms (2,040-frame) DAC latency.
     * 2. Track is paused and flushed before Turn 2: playbackHeadPosition stays at 60,000
     *    while paused during reset(), then drops to 0..2,400 once play()/write() resumes,
     *    while Android AudioTimestamp.framePosition remains cumulative (60,000 + turn2).
     * Verifies negative head - headBase never wraps to 4.29B (dumping written = 4,800)
     * and Turn 2 settles immediately on 3 cumulative hardware DAC timestamps.
     */
    @Test
    fun flushWithDeferredPausedHeadZeroAndCumulativeAospTimestampsNeverWrapsOrLosesSettle() {
        val rate = 24000
        TrackClock.measuredByRate.remove(rate)
        var now = 4_000_000_000L
        var hwHead = 0L
        var tsPos = 0L
        var tsNs = now

        val clock = TrackClock(
            rate = rate,
            bufferFrames = 4800L,
            readHead = { hwHead },
            readTimestamp = { out ->
                out[0] = tsPos
                out[1] = tsNs
                true
            },
            readEstimatedLatencyUs = { 109_000L },
            nowNs = { now },
        )

        // Turn 1 plays 60,000 frames (2.5 s) with 2,040-frame (85 ms) DAC lag across 3 advancing samples
        for (tick in 1..3) {
            now += 20_000_000L
            hwHead = 59_040L + tick * 480L
            tsPos = hwHead - 2_040L
            tsNs = now
            assertEquals(
                if (tick == 3) tsPos else hwHead - 109_000L * rate / 1_000_000L,
                clock.presented(hwHead),
            )
        }
        assertTrue(clock.settled)

        // Paused flush: reset() runs while AudioTrack is still in STATE_PAUSED_FLUSHED (hwHead still 60,480)
        clock.reset()
        assertFalse(clock.settled)

        // Turn 2 starts: play() executes pending flush so hwHead drops to 480 while 4,800 frames are buffered
        // and AOSP AudioTimestamp reports stale pre-flush 58,440 before DAC reaches Turn 2
        now += 15_000_000L
        hwHead = 480L
        tsPos = 58_440L
        tsNs = now
        val presPreDac = clock.presented(4800L)
        assertFalse("stale pre-flush timestamp must not settle Turn 2", clock.settled)
        assertEquals("must never wrap negative head-headBase to written=4800", 0L, presPreDac)

        // 60..100 ms later: cumulative AOSP AudioTimestamp advances across 3 rate-consistent ticks past 60,480
        var presTurn2 = 0L
        for (tick in 1..3) {
            now += 20_000_000L
            hwHead = 1_920L + tick * 480L
            tsPos = 60_480L + hwHead - 2_040L
            tsNs = now
            presTurn2 = clock.presented(4800L)
        }
        assertTrue("Turn 2 must settle on cumulative AOSP timestamps after flush", clock.settled)
        assertEquals(hwHead - 2_040L, presTurn2)
    }

    /**
     * Verifies that if a custom vendor HAL resets AudioTimestamp.framePosition to 0
     * on AudioTrack.flush() (instead of AOSP cumulative mCumulativeFrames), TrackClock
     * clears flushedFrames without false-settling on 0 and locks once DAC advances.
     */
    @Test
    fun flushWithVendorZeroedTimestampResetsCumulativeOffsetAndSettlesCleanly() {
        val rate = 24000
        TrackClock.measuredByRate.remove(rate)
        var now = 6_000_000_000L
        var hwHead = 0L
        var tsPos = 0L
        var tsNs = now

        val clock = TrackClock(
            rate = rate,
            bufferFrames = 4800L,
            readHead = { hwHead },
            readTimestamp = { out ->
                out[0] = tsPos
                out[1] = tsNs
                true
            },
            readEstimatedLatencyUs = { 109_000L },
            nowNs = { now },
        )

        for (tick in 1..3) {
            now += 20_000_000L
            hwHead = 47_040L + tick * 480L
            tsPos = hwHead - 2_040L
            tsNs = now
            clock.presented(hwHead)
        }
        assertTrue(clock.settled)

        // Synchronous flush + play resets hwHead to 0
        hwHead = 0L
        clock.reset()
        assertFalse(clock.settled)

        // Vendor HAL reports zeroed stall timestamp 0 while mixer pulls 1,200 frames
        now += 20_000_000L
        hwHead = 1_200L
        tsPos = 0L
        tsNs = now
        clock.presented(4800L)
        assertFalse("zeroed post-flush stall timestamp must not false-settle", clock.settled)

        // Vendor HAL DAC advances across 3 rate-consistent 20 ms ticks behind hwHead
        var pres = 0L
        for (tick in 1..3) {
            now += 20_000_000L
            hwHead = 1_920L + tick * 480L
            tsPos = hwHead - 2_040L
            tsNs = now
            pres = clock.presented(4800L)
        }
        assertEquals(hwHead - 2_040L, pres)
        assertTrue(clock.settled)
    }

    /**
     * Reproduces GC session 06639fb46f78cf4457 on Galaxy Tab S8:
     * 1. Sendspin 44.1 kHz PresentationClock validates 77 ms hardware sink latency.
     * 2. MODE_STATIC wake chime snd1 (recordSharedLatency = false) plays concurrently
     *    with erratic second-stream timestamps and must never overwrite measuredByRate.
     * 3. RealtimeAudio 24 kHz starts concurrently while Samsung getTimestamp_l emits
     *    stall-corrected (deltaFrames = 0, deltaNs = 20 ms) and 210 ms lagged second-stream
     *    timestamps. Verifies TrackClock rejects every corrupt timestamp and holds 77 ms.
     */
    @Test
    fun tabS8SecondStreamStallAndRetrogradeTimestampsNeverPoisonSendspinCalibratedLatency() {
        TrackClock.measuredByRate.clear()
        TrackClock.recordHardwareLatency(44100, 77_000L)
        var now = 8_000_000_000L

        // MODE_STATIC wake chime snd1 (44.1 kHz, recordSharedLatency = false): even if timestamps
        // advance at a shifted 120 ms lag, shared measuredByRate[44100] must stay 77,000 us.
        var chimeHead = 0L
        val chimeClock = TrackClock(
            rate = 44100,
            bufferFrames = 12672L,
            readHead = { chimeHead },
            readTimestamp = { out ->
                out[0] = (chimeHead - 5292L).coerceAtLeast(1L)
                out[1] = now
                true
            },
            readEstimatedLatencyUs = { 0L },
            nowNs = { now },
            recordSharedLatency = false,
        )
        for (tick in 1..3) {
            now += 20_000_000L
            chimeHead = 6000L + tick * 882L
            chimeClock.presented(12672L)
        }
        assertEquals(77_000L, TrackClock.measuredByRate[44100])

        // Concurrent 24 kHz RealtimeAudio gets Samsung stall-corrected + 210 ms late timestamps
        var voiceHead = 0L
        var voiceTsPos = 0L
        var voiceTsNs = now
        val voiceClock = TrackClock(
            rate = 24000,
            bufferFrames = 5760L,
            readHead = { voiceHead },
            readTimestamp = { out ->
                out[0] = voiceTsPos
                out[1] = voiceTsNs
                true
            },
            readEstimatedLatencyUs = { 109_000L },
            nowNs = { now },
        )

        // 1. Corrupt 165 ms lag (inside legacy 180 ms bound, 88 ms behind true 77 ms Sendspin sink)
        for (tick in 1..4) {
            now += 20_000_000L
            voiceHead = 5280L + tick * 480L
            voiceTsPos = voiceHead - 3960L // 165 ms lag!
            voiceTsNs = now
            val pres = voiceClock.presented(voiceHead)
            assertFalse("165 ms second-stream timestamp must be rejected against 77 ms peer", voiceClock.settled)
            assertEquals(voiceHead - 77_000L * 24000L / 1_000_000L, pres)
        }

        // 2. Corrupt 8 ms early lag (Samsung currentTime stall stamp near mixer head) across 4 advancing ticks
        for (tick in 1..4) {
            now += 20_000_000L
            voiceHead += 480L
            voiceTsPos = voiceHead - 192L // 8 ms lag!
            voiceTsNs = now
            val pres = voiceClock.presented(voiceHead)
            assertFalse("8 ms mixer-head stall timestamp must be rejected against 77 ms peer", voiceClock.settled)
            assertEquals(voiceHead - 77_000L * 24000L / 1_000_000L, pres)
        }

        // 3. Samsung getTimestamp_l stall correction (framePosition frozen while nanoTime advances)
        now += 20_000_000L
        voiceHead += 480L
        voiceTsPos = voiceHead - 1848L // 77 ms lag, tick 1
        voiceTsNs = now
        voiceClock.presented(voiceHead)

        now += 20_000_000L
        voiceHead += 480L
        // voiceTsPos stays frozen! (deltaFrames == 0, deltaNs == 20 ms)
        voiceTsNs = now
        val presStall = voiceClock.presented(voiceHead)
        assertFalse("stall-corrected frozen framePosition must never settle clock", voiceClock.settled)
        assertNull("corrupt second-stream timestamps must never write measuredByRate[24000]", TrackClock.measuredByRate[24000])
        assertEquals(voiceHead - 77_000L * 24000L / 1_000_000L, presStall)
    }

    /**
     * Verifies two additional cold-start and pre-settle flush edge cases:
     * 1. Cold track (empty measuredByRate, getLatency sink estimate 109 ms) rejects
     *    8 ms currentTime-stall timestamps instead of false-settling near relHead.
     * 2. Barge-in flush() before the first 3 timestamps settle (lastAcceptedRawTs == 0)
     *    still detects a 0-reset vendor HAL when flushedFrames exceeds maxSinkFrames.
     */
    @Test
    fun coldCurrentTimeStallAndPreSettleFlushZeroResetNeverMisplaceReference() {
        TrackClock.measuredByRate.clear()
        val rate = 24000
        var now = 9_000_000_000L
        var hwHead = 0L
        var tsPos = 0L
        var tsNs = now

        val clock = TrackClock(
            rate = rate,
            bufferFrames = 5760L,
            readHead = { hwHead },
            readTimestamp = { out ->
                out[0] = tsPos
                out[1] = tsNs
                true
            },
            readEstimatedLatencyUs = { 109_000L },
            nowNs = { now },
        )

        // 250 ms (6,000 frames) of cold startup where Samsung reports 8 ms mixer-head stall timestamps
        for (tick in 1..5) {
            now += 50_000_000L
            hwHead = tick * 1200L
            tsPos = hwHead - 192L // 8 ms lag (< 20 ms cold floor when estUs = 109 ms)
            tsNs = now
            clock.presented(hwHead)
            assertFalse("cold 8 ms stall timestamp must not settle clock", clock.settled)
        }

        // Flush occurs at hwHead = 6,000 before clock ever settled (lastAcceptedRawTs == 0)
        hwHead = 0L
        clock.reset()

        // Next utterance starts on a 0-reset vendor HAL with true 78 ms (1,872-frame) speaker lag
        var pres = 0L
        for (tick in 1..3) {
            now += 20_000_000L
            hwHead = 1920L + tick * 480L
            tsPos = hwHead - 1872L
            tsNs = now
            pres = clock.presented(5760L)
        }
        assertTrue("must clear pre-settle flushedFrames and settle cleanly on 78 ms DAC timestamps", clock.settled)
        assertEquals(hwHead - 1872L, pres)
    }

    /**
     * Verifies KS-AEC EchoReference continuity across a mid-stream 44.1 kHz -> 48 kHz
     * Sendspin format switch:
     * 1. Closing the drained 44.1 kHz tap before tearing down its track captures the
     *    78 ms in-flight HAL sink tail (between speaker presented and mixer head) and
     *    paces it out smoothly over 78 ms.
     * 2. Starting the 48 kHz tap with calibrated hardware sink latency feeds KS-AEC
     *    without a 220 ms warming_up blackout even when music begins immediately.
     */
    @Test
    fun midStream44kTo48kFormatSwitchPreservesInFlightSinkTailAndWarmingNewTrackReference() {
        SoftwareEcho.setEnabledForTest(true)
        try {
            val sr44 = 44_100
            val sr48 = 48_000
            val sinkUs = 78_000L
            val sink44Frames = sinkUs * sr44 / 1_000_000L // 3,439 frames
            val sink48Frames = sinkUs * sr48 / 1_000_000L // 3,744 frames

            val oldTap = FakeQueue(sr44)
            // Write 500 ms (22,050 frames) of non-zero 44.1 kHz audio.
            val pcm44 = ShortArray(22_050) { 4_000 }
            oldTap.pushMono16(pcm44)

            // AudioFlinger finishes draining the 44.1 kHz AudioTrack ring buffer (mixed == 22,050),
            // while the speaker is 78 ms behind (presented == 22,050 - 3,439 == 18,611).
            var nowNs = 4_000_000_000L
            val presentedBeforeSwitch = 22_050L - sink44Frames
            oldTap.speakerFrames = presentedBeforeSwitch - 882L // 20 ms uncollected before switch
            val preSwitch = oldTap.take(nowNs - 20_000_000L)!!
            assertTrue(preSwitch.isNotEmpty())

            // Format switch closes oldTap BEFORE clearing track: presented == 18,611, mixed == 22,050.
            oldTap.speakerFrames = presentedBeforeSwitch
            oldTap.holdTail(presented = presentedBeforeSwitch, mixed = 22_050L, nowNs = nowNs)

            // At the exact switch instant, the 20 ms already played since the last mic poll is ready,
            // and the 78 ms in-flight HAL sink tail paces out over the next four 20 ms mic hops.
            val immediate = oldTap.take(nowNs)!!
            assertEquals(320, immediate.size) // 20 ms at 16 kHz
            assertFalse(oldTap.drained)

            var tailTotal = 0
            for (hop in 1..4) {
                nowNs += 20_000_000L
                val chunk = oldTap.take(nowNs)
                if (chunk != null) tailTotal += chunk.size
            }
            // 78 ms at 16 kHz = 1,248 samples (+/- 2 samples integer division).
            assertTrue("expected ~1248 tail samples for KS-AEC, got $tailTotal", tailTotal in 1_246..1_250)
            assertTrue(oldTap.drained)

            // Meanwhile the new 48 kHz AudioTrack starts in warming_up with calibrated 78 ms sink latency
            // and writes audible music right from frame 0.
            val newTap = FakeQueue(sr48)
            val pcm48 = ShortArray(12_000) { 6_000 } // 250 ms at 48 kHz
            newTap.pushMono16(pcm48)

            // During the first 78 ms while AudioFlinger fills the HAL sink pipe (mixed == 3,744),
            // speaker frames stay 0 (nothing has exited the speaker yet).
            newTap.speakerFrames = (sink48Frames - sink48Frames).coerceAtLeast(0L)
            assertNull(newTap.take(nowNs))

            // 40 ms later (118 ms into the new track, still inside PresentationClock's 220..300 ms
            // warming_up window), mixer has pulled 78 + 40 = 118 ms -> speaker is at 40 ms (1,920 frames).
            nowNs += 40_000_000L
            val mixedAt118Ms = sink48Frames + 1_920L
            newTap.speakerFrames = (mixedAt118Ms - sink48Frames).coerceIn(0L, 12_000L)
            val warmingRef = newTap.take(nowNs)
            assertTrue("KS-AEC must receive 48 kHz reference during warming_up", warmingRef != null && warmingRef.size == 640)
        } finally {
            SoftwareEcho.setEnabledForTest(false)
        }
    }
}
