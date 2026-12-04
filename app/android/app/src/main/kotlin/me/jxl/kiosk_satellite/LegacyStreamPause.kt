package me.jxl.kiosk_satellite

/**
 * How long the analysis stream of a HAL1 camera can stay stopped between two
 * analyzed frames (issue #1701).
 *
 * Android runs such a camera through its compatibility layer
 * (CameraDeviceUserShim, Android 5 to 11). For every frame of the repeating
 * request that layer draws the picture into a pixel buffer, reads it back
 * from the GPU and converts it to YUV, on "CameraDeviceGLThread" in the
 * app's own process. The analyzer drops the frames between two slots, but
 * by then the read back is paid for, so Motion frame rate did not lower the
 * cost: the reporter measured about 74 ms of CPU a frame on an MT6580
 * tablet whose camera delivers 7 frames a second, most of a core at any
 * setting.
 *
 * CameraX takes a use case without an analyzer out of the repeating request
 * and stops the request when nothing else is in it. The layer leaves the
 * driver's preview and its exposure control running and drops each frame
 * before the read back. So the stream stops after an analyzed frame and
 * restarts ahead of the next slot.
 *
 * How far ahead is measured as it goes: the shortest of the recent restarts.
 * A restart that lands early costs one wasted frame. One that lands late
 * waits for the camera's next frame, as a stream that never stopped does.
 *
 * Not for a HAL3 camera: there a stopped request stops the sensor and its
 * exposure control, so every restart would open on an unsettled frame.
 *
 * Analyzer thread only.
 */
internal class LegacyStreamPause {
    private val restartsMs = ArrayDeque<Long>()
    private var declined = 0

    /** A restart took [ms] to deliver its first frame. */
    fun noteRestart(ms: Long) {
        if (ms < 0L) return
        restartsMs.addLast(ms)
        while (restartsMs.size > WINDOW) restartsMs.removeFirst()
    }

    /** How far ahead of a slot the stream restarts. */
    val leadMs: Long get() = restartsMs.minOrNull() ?: FIRST_LEAD_MS

    /**
     * Milliseconds the stream can stop for at [nowNs], or 0 when the next
     * slot is too close for a stop to save a frame. [lastProcessedNs] is 0
     * until the analyzer has taken its first frame.
     */
    fun pauseMs(lastProcessedNs: Long, frameIntervalNs: Long, nowNs: Long): Long {
        if (lastProcessedNs == 0L || frameIntervalNs <= 0L) return 0L
        val ms = (lastProcessedNs + frameIntervalNs - nowNs) / 1_000_000L - leadMs
        if (ms < MIN_PAUSE_MS) {
            // A lead that has outgrown the slot ends the stops, and with
            // them the restarts that could measure a shorter one.
            if (restartsMs.isNotEmpty() && ++declined >= RETRY_AFTER) {
                restartsMs.clear()
                declined = 0
            }
            return 0L
        }
        declined = 0
        return ms.coerceAtMost(MAX_PAUSE_MS)
    }

    companion object {
        /** The lead before any restart has been measured. */
        const val FIRST_LEAD_MS = 150L

        /** Restarts the lead is taken from. */
        const val WINDOW = 8

        /** A shorter stop is not worth making: cameras deliver a frame
         *  every 33 ms at their fastest. */
        const val MIN_PAUSE_MS = 40L

        /** The slowest Motion frame rate has 2 seconds between its slots.
         *  Far below the frame watchdog's 10 seconds without a frame. */
        const val MAX_PAUSE_MS = 2_000L

        /** Frames in a row without a stop before the measured restarts are
         *  dropped and the lead starts over. */
        const val RETRY_AFTER = 64
    }
}
