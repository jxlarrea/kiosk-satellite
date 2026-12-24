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
}
