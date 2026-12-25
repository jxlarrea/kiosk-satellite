package me.jxl.kiosk_satellite.sendspin

import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRouting
import android.media.AudioTimestamp
import android.media.AudioTrack
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.locks.ReentrantLock
import me.jxl.kiosk_satellite.Equalizer
import me.jxl.kiosk_satellite.TrackTap

/**
 * AudioTrack output for the native SendSpin engine.
 *
 * sendspin-cpp owns all scheduling; this class only writes the PCM it is
 * handed and reports Android's estimated presentation position. Advancing
 * AudioTrack timestamps provide that reference. Drivers with unusable timestamps
 * use a smoothed playback head with latency compensation instead. Feedback
 * stays non-negative across either source and is timed at the position sample.
 */
class NativeAudioOutput {

    companion object {
        private const val TAG = "NativeAudioOutput"

        // Target writable depth. Large enough to ride out UI jank, small
        // enough that volume/duck changes stay responsive.
        private const val BUFFER_FLOOR_MS = 250

        // When the HAL's own minimum buffer is already deep, inflating it
        // further (the usual 4x safety multiplier) can push the track onto
        // Android's deep-buffer output path, which adds hundreds of ms of
        // poorly reported hardware latency. Keep the multiplier low there.
        private const val DEEP_BUFFER_THRESHOLD_MS = 40

        // Short gain ramp on every (re)start so a flush never pops.
        private const val SOFT_START_MS = 35L

        /** How much the equalizer works on at a time, 32 ms at 48 kHz. */
        private const val EQUALIZER_SLICE_FRAMES = 1536

        private val getLatencyMethod = runCatching {
            AudioTrack::class.java.getMethod("getLatency")
        }.getOrNull()
    }

    private val lock = ReentrantLock()

    @Volatile private var publishedFrames = 0L
    @Volatile private var publishedAtNs = 0L
    @Volatile private var publishedAdvancing = false

    private inline fun <T> withLock(block: () -> T): T {
        lock.lock()
        try {
            return block()
        } finally {
            lock.unlock()
        }
    }

    @Volatile private var track: AudioTrack? = null

    /** What the track plays, for the software echo canceller. */
    @Volatile private var tap: TrackTap? = null

    /**
     * The speaker equalizer, run on what [write] sends ahead of the tap,
     * and where its output waits for the track. Only the writer uses them.
     */
    @Volatile private var equalizer: Equalizer.Stream? = null
    private var equalized: ByteBuffer = ByteBuffer.allocate(0)
    @Volatile private var started = false

    @Volatile private var sampleRate = 48000
    @Volatile private var channels = 2
    @Volatile private var bitDepth = 16

    private val bytesPerFrame: Int
        get() = channels * (bitDepth / 8)

    private val framesWritten = AtomicLong(0)
    private var lastReportedFrames = 0L
    private var lastFeedbackNs = 0L

    /** The written frame where the stream's music begins, -1 when not waiting for it. */
    private var audioStartFrame = -1L
    private val audioStarted = AtomicBoolean(false)

    @Volatile private var halBufferUs = 0L
    @Volatile private var sinkLatencyUs = 0L

    private val headClock = PlaybackClock()
    private val presentationClock = PresentationClock()
    private val audioTimestamp = AudioTimestamp()

    /** The device the track plays to, 0 until Android reports one. */
    private var routedDeviceId = 0
    private val routingListener = AudioRouting.OnRoutingChangedListener { router ->
        withLock {
            val t = track
            if (t != null && router === t) updateRouteLocked(t)
        }
    }

    @Volatile private var mediaGain = 1f
    @Volatile private var duckGain = 1f
    @Volatile private var softStartBeganMs = 0L

    val isStarted: Boolean get() = started
    val isClockSettled: Boolean
        get() = started &&
            (presentationClock.source == "timestamp" || !presentationClock.canPollTimestamp)

    fun matchesFormat(sampleRate: Int, channels: Int, bitDepth: Int): Boolean =
        started &&
            this.sampleRate == sampleRate &&
            this.channels == channels &&
            this.bitDepth == bitDepth

    /**
     * Unreported written frames still accounted to the active track before a
     * mid-stream format switch flushes and recreates it.
     */
    fun takeUnreportedFrames(): Long = withLock {
        if (!started) return@withLock 0L
        val remaining = (framesWritten.get() - lastReportedFrames).coerceAtLeast(0L)
        lastReportedFrames += remaining
        remaining
    }

    fun start(sampleRate: Int, channels: Int, bitDepth: Int): Boolean {
        withLock {
            val existing = track
            if (existing != null &&
                this.sampleRate == sampleRate &&
                this.channels == channels &&
                this.bitDepth == bitDepth &&
                existing.state == AudioTrack.STATE_INITIALIZED
            ) {
                try {
                    started = false
                    publishedAdvancing = false
                    existing.pause()
                    existing.flush()
                    sinkLatencyUs = measureSinkLatencyUs(
                        existing, existing.bufferSizeInFrames * bytesPerFrame, bytesPerFrame,
                    )
                    resetProgressLocked()
                    beginSoftStartLocked(existing)
                    existing.play()
                    updateRouteLocked(existing)
                    tap?.flushed()
                    started = true
                    Log.i(TAG, "AudioTrack reused for new stream")
                    return true
                } catch (e: Exception) {
                    Log.w(TAG, "AudioTrack reuse failed, recreating", e)
                }
            }
            releaseLocked()

            val encoding = when (bitDepth) {
                16 -> AudioFormat.ENCODING_PCM_16BIT
                32 -> AudioFormat.ENCODING_PCM_32BIT
                else -> {
                    Log.e(TAG, "Unsupported bit depth $bitDepth")
                    return false
                }
            }
            val channelMask = when (channels) {
                1 -> AudioFormat.CHANNEL_OUT_MONO
                2 -> AudioFormat.CHANNEL_OUT_STEREO
                else -> {
                    Log.e(TAG, "Unsupported channel count $channels")
                    return false
                }
            }
            val frameBytes = channels * (bitDepth / 8)
            val minBuf = AudioTrack.getMinBufferSize(sampleRate, channelMask, encoding)
            if (minBuf <= 0) {
                Log.e(TAG, "Unsupported format sr=$sampleRate ch=$channels bd=$bitDepth")
                return false
            }
            val minBufMs = minBuf * 1000L / (sampleRate.toLong() * frameBytes)
            val multiplier = if (minBufMs > DEEP_BUFFER_THRESHOLD_MS) 2 else 4
            val floorBytes = sampleRate * BUFFER_FLOOR_MS / 1000 * frameBytes
            val bufferBytes = maxOf(minBuf * multiplier, floorBytes)
            halBufferUs = minBufMs * 1000

            val newTrack = try {
                AudioTrack(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build(),
                    AudioFormat.Builder()
                        .setSampleRate(sampleRate)
                        .setChannelMask(channelMask)
                        .setEncoding(encoding)
                        .build(),
                    bufferBytes,
                    AudioTrack.MODE_STREAM,
                    AudioManager.AUDIO_SESSION_ID_GENERATE,
                )
            } catch (e: Exception) {
                Log.e(TAG, "AudioTrack create failed", e)
                return false
            }
            if (newTrack.state != AudioTrack.STATE_INITIALIZED) {
                Log.e(TAG, "AudioTrack init failed (state=${newTrack.state})")
                runCatching { newTrack.release() }
                return false
            }

            this.sampleRate = sampleRate
            this.channels = channels
            this.bitDepth = bitDepth
            routedDeviceId = 0
            presentationClock.bluetooth = false
            sinkLatencyUs = measureSinkLatencyUs(
                newTrack, newTrack.bufferSizeInFrames * frameBytes, frameBytes,
            )
            resetProgressLocked()
            beginSoftStartLocked(newTrack)
            newTrack.play()
            track = newTrack
            // Headphones can connect or drop while music plays.
            newTrack.addOnRoutingChangedListener(routingListener, Handler(Looper.getMainLooper()))
            updateRouteLocked(newTrack)
            // The canceller's reference follows this output's own clock,
            // the one rooms are synced by.
            tap = TrackTap(newTrack, sampleRate, channels, bitDepth / 8, clock = ::presentedFrames).also {
                it.gain = mediaGain * duckGain
            }
            equalizer = Equalizer.Stream(sampleRate, channels)
            started = true
            Log.i(
                TAG,
                "AudioTrack started sr=$sampleRate ch=$channels bd=$bitDepth " +
                    "minBuf=$minBuf (${minBufMs}ms) buffer=$bufferBytes " +
                    "sinkLatency=${sinkLatencyUs / 1000}ms",
            )
            return true
        }
    }

    /**
     * Write up to [length] bytes from [buffer], blocking at most [timeoutMs].
     * Returns bytes consumed, always a whole number of frames; the buffer
     * position is advanced by the same amount so the native side resends
     * the remainder.
     */
    fun write(buffer: ByteBuffer, length: Int, timeoutMs: Int): Int {
        if (!started || length <= 0) return 0
        val t = track ?: return 0
        val frameBytes = bytesPerFrame
        val startPos = buffer.position()
        val end = startPos + length.coerceAtMost(buffer.remaining())
        buffer.limit(end)

        val deadline = SystemClock.elapsedRealtime() + timeoutMs.coerceIn(1, 2000)
        var zeroWrites = 0
        // The equalizer works a slice at a time into a buffer of its own:
        // the caller sends again whatever the track did not take, so its
        // samples stay as they came. [pending] is the slice being written,
        // the caller's bytes from [sliceStart].
        val eq = equalizer?.takeUnless { it.idle() }
        var pending: ByteBuffer? = null
        var sliceStart = 0
        while (buffer.position() < end && started) {
            updateSoftStart(t)
            if (eq != null && pending?.hasRemaining() != true) {
                val sliceBytes = minOf(end - buffer.position(), EQUALIZER_SLICE_FRAMES * frameBytes)
                    .let { it - it % frameBytes }
                if (sliceBytes <= 0) break
                if (equalized.capacity() < sliceBytes) {
                    equalized = ByteBuffer.allocateDirect(EQUALIZER_SLICE_FRAMES * frameBytes)
                        .order(ByteOrder.LITTLE_ENDIAN)
                }
                equalized.clear()
                sliceStart = buffer.position()
                eq.mark()
                eq.process(
                    buffer.duplicate().order(ByteOrder.LITTLE_ENDIAN), sliceStart,
                    equalized, 0, sliceBytes, bitDepth / 8,
                )
                equalized.position(0).limit(sliceBytes)
                pending = equalized
            }
            val n = try {
                if (pending != null) {
                    t.write(pending, pending.remaining(), AudioTrack.WRITE_NON_BLOCKING)
                } else {
                    t.write(buffer, end - buffer.position(), AudioTrack.WRITE_NON_BLOCKING)
                }
            } catch (e: Exception) {
                Log.e(TAG, "AudioTrack write failed", e)
                markDead(t)
                break
            }
            if (n < 0) {
                Log.w(TAG, "AudioTrack write error $n")
                markDead(t)
                break
            }
            if (n == 0) {
                val now = SystemClock.elapsedRealtime()
                if (now >= deadline) break
                // Once the gain ramp is done, any bytes already accepted in this
                // call brought the 250 ms AudioTrack buffer to capacity. Return
                // immediately so the native sync task advances without 2 ms spin
                // sleeps or redundant staging copies.
                if (softStartBeganMs == 0L && buffer.position() > startPos) break
                zeroWrites++
                val paceMs = (halBufferUs / 3000L).coerceIn(4L, 16L)
                val waitMs = minOf(deadline - now, if (zeroWrites == 1) 4L else paceMs)
                if (waitMs <= 0L) break
                try {
                    Thread.sleep(waitMs)
                } catch (_: InterruptedException) {
                    break
                }
                continue
            }
            zeroWrites = 0
            framesWritten.addAndGet((n / frameBytes).toLong())
            // The caller's buffer moves with what the track took.
            if (pending != null) buffer.position(buffer.position() + n)
            tap?.let { tap ->
                val written = (pending ?: buffer).duplicate()
                written.position((pending ?: buffer).position() - n)
                tap.wrote(written, n)
            }
        }
        // Part of a slice is still waiting and the caller will send it
        // again: the equalizer goes back to the slice's start and runs
        // over just the frames the track took.
        if (eq != null && pending?.hasRemaining() == true) {
            val taken = buffer.position() - sliceStart
            eq.rewind()
            if (taken > 0) {
                eq.process(
                    buffer.duplicate().order(ByteOrder.LITTLE_ENDIAN), sliceStart,
                    equalized.clear() as ByteBuffer, 0, taken, bitDepth / 8,
                )
            }
        }

        // Frame-align the report: the native sync task counts played frames
        // from this value, so a mid-frame count would drift its clock.
        var consumed = buffer.position() - startPos
        val remainder = consumed % frameBytes
        if (remainder != 0) {
            consumed -= remainder
            framesWritten.addAndGet(-(remainder / frameBytes).toLong())
            buffer.position(startPos + consumed)
        }
        return consumed
    }

    class Progress(
        /** Frames presented since the previous poll, clamped non-negative. */
        @JvmField val frames: Long,
        /** Monotonic time of the position sample, before any thread handoff. */
        @JvmField val sampledAtUs: Long,
    )

    /**
     * Frames presented since the previous call, clamped non-negative.
     * Returns null when the position source reports nothing new (including
     * a frozen or retrograde HAL timestamp).
     */
    fun takePresentedFramesDelta(): Progress? {
        val out = LongArray(2)
        return if (takePresentedFramesDelta(out)) Progress(out[0], out[1]) else null
    }

    fun takePresentedFramesDelta(out: LongArray): Boolean {
        withLock {
            if (!started) return false
            val sampledAtNs = System.nanoTime()
            val sampledAtUs = NativeSendspin.nativeMonotonicTimeUs()
            val presented = presentedFramesLocked(sampledAtNs)
            if (audioStartFrame >= 0 && presented >= audioStartFrame) {
                audioStartFrame = -1
                audioStarted.set(true)
            }
            val delta = (presented - lastReportedFrames).coerceAtLeast(0)
            if (delta <= 0) return false
            lastReportedFrames = presented
            lastFeedbackNs = sampledAtNs
            out[0] = delta
            out[1] = sampledAtUs
            return true
        }
    }

    /**
     * The next write is the stream's first music, after the silence the
     * engine fills in until the first chunk's server timestamp.
     */
    fun markAudioStart() {
        withLock { audioStartFrame = framesWritten.get() }
    }

    /** True once, when playback reaches the music [markAudioStart] marked. */
    fun takeAudioStarted(): Boolean = audioStarted.getAndSet(false)

    /** Written-but-unpresented depth in ms, for diagnostics. */
    fun outputQueueMs(): Long {
        withLock {
            if (!started || sampleRate <= 0) return 0
            val queued = (framesWritten.get() - presentedFramesLocked()).coerceAtLeast(0)
            return queued * 1000 / sampleRate
        }
    }

    /** Total frames handed to the AudioTrack this stream, for diagnostics. */
    fun totalFramesWritten(): Long = framesWritten.get()

    /** The platform's underrun counter for the live track, for diagnostics. */
    fun underrunCount(): Int = try {
        track?.underrunCount ?: 0
    } catch (_: Exception) {
        0
    }

    /** Estimated delay from the smoothed head to Android's presentation reference. */
    fun sinkLatencyMs(): Long = withLock { presentationClock.latencyUs / 1000 }

    /** Raw driver reports alongside the selected clock, for sync investigations. */
    fun timingDiagnostics(): Map<String, Any?> = withLock {
        val t = track ?: return@withLock emptyMap()
        val timestamp = AudioTimestamp()
        val valid = runCatching { t.getTimestamp(timestamp) }.getOrDefault(false)
        val nowNs = System.nanoTime()
        val latencyMs = getLatencyMethod?.let { method ->
            runCatching { method.invoke(t) as Int }.getOrNull()
        }
        mapOf(
            "clockSource" to presentationClock.source,
            "fallbackReason" to presentationClock.fallbackReason,
            "clockOutliers" to presentationClock.outliers,
            "clockMoves" to presentationClock.moves,
            "sampleTimeNs" to nowNs,
            "playbackHeadFrames" to (t.playbackHeadPosition.toLong() and 0xFFFF_FFFFL),
            "reportedFrames" to lastReportedFrames,
            "feedbackSampleTimeNs" to lastFeedbackNs,
            "minimumBufferMs" to halBufferUs / 1000,
            "trackBufferFrames" to t.bufferSizeInFrames,
            "platformLatencyMs" to latencyMs,
            "timestampFrames" to if (valid) timestamp.framePosition else null,
            "timestampNs" to if (valid) timestamp.nanoTime else null,
        )
    }

    fun setMediaGain(gain: Float) {
        mediaGain = gain.coerceIn(0f, 1f)
        applyGain()
    }

    fun setDuckGain(gain: Float) {
        duckGain = gain.coerceIn(0f, 1f)
        applyGain()
    }

    /** Pause and flush but keep the track for reuse across streams. */
    fun pause() {
        withLock {
            started = false
            publishedAdvancing = false
            val t = track ?: return
            try {
                tap?.stopping()
                t.pause()
                t.flush()
                tap?.flushed()
                resetProgressLocked()
            } catch (e: Exception) {
                Log.w(TAG, "AudioTrack pause failed, releasing", e)
                releaseLocked()
            }
        }
    }

    fun release() {
        withLock {
            started = false
            publishedAdvancing = false
            releaseLocked()
        }
    }

    // ------------------------------------------------------------------

    /**
     * Frames presented since the stream (re)started, for the echo canceller.
     * Never blocks the microphone capture thread when [start], [pause] or
     * [release] is waiting inside AudioFlinger Binder calls.
     */
    private fun presentedFrames(): Long {
        if (!started) return 0L
        if (lock.tryLock()) {
            try {
                return presentedFramesLocked()
            } finally {
                lock.unlock()
            }
        }
        if (!started || !publishedAdvancing) return 0L
        val baseNs = publishedAtNs
        val baseFrames = publishedFrames
        val rate = sampleRate
        if (baseNs == 0L || rate <= 0) return baseFrames.coerceAtLeast(0L)
        val elapsedNs = (System.nanoTime() - baseNs).coerceIn(0L, 500_000_000L)
        return (baseFrames + elapsedNs * rate / 1_000_000_000L)
            .coerceIn(0L, framesWritten.get())
    }

    private var lastTimestampPollNs = 0L

    private fun presentedFramesLocked(nowNs: Long = System.nanoTime()): Long {
        val t = track ?: return 0
        if (t.state != AudioTrack.STATE_INITIALIZED) return 0
        val written = framesWritten.get()
        // Once AudioTimestamp has locked, extrapolate along its presentation
        // line between 40 ms (25 Hz) Binder samples instead of polling
        // audioserver twice on every feedback tick.
        val fastPath = presentationClock.source == "timestamp" &&
            lastTimestampPollNs != 0L &&
            nowNs - lastTimestampPollNs < 40_000_000L
        if (fastPath) {
            val fast = presentationClock.position(nowNs, 0L, written, sampleRate, null, null)
            publishedFrames = fast
            publishedAtNs = nowNs
            publishedAdvancing = started
            return fast
        }
        val head = headClock.position(
            t.playbackHeadPosition.toLong(), nowNs, written, sampleRate,
            halBufferUs * sampleRate / 1_000_000,
        )
        val valid = presentationClock.canPollTimestamp &&
            runCatching { t.getTimestamp(audioTimestamp) }.getOrDefault(false)
        lastTimestampPollNs = nowNs
        val previousSource = presentationClock.source
        val previousMoves = presentationClock.moves
        val presented = presentationClock.position(
            nowNs, head, written, sampleRate,
            if (valid) audioTimestamp.framePosition else null,
            if (valid) audioTimestamp.nanoTime else null,
        )
        if (presentationClock.moves != previousMoves) {
            Log.i(
                TAG,
                "Playback clock moved ${presentationClock.lastMoveUs / 1000}ms " +
                    "after ${presentationClock.outliers} outliers, underruns=${underrunCount()}",
            )
        }
        if (presentationClock.source != previousSource) {
            Log.i(
                TAG,
                "Playback clock=${presentationClock.source} " +
                    "sinkLatency=${presentationClock.latencyUs / 1000}ms " +
                    "reason=${presentationClock.fallbackReason ?: "validated"} " +
                    "outliers=${presentationClock.outliers} underruns=${underrunCount()}",
            )
        }
        publishedFrames = presented
        publishedAtNs = nowNs
        publishedAdvancing = started &&
            (presentationClock.source == "timestamp" || presentationClock.source == "playback_head")
        return presented
    }

    private fun resetProgressLocked() {
        framesWritten.set(0)
        headClock.reset()
        presentationClock.reset(System.nanoTime(), sinkLatencyUs)
        lastReportedFrames = 0
        lastFeedbackNs = 0
        lastTimestampPollNs = 0
        publishedFrames = 0
        publishedAtNs = 0
        publishedAdvancing = false
        audioStartFrame = -1
        audioStarted.set(false)
    }

    /**
     * Initial estimate for devices without usable presentation timestamps.
     * getLatency includes the track buffer, so subtract its actual capacity.
     * The minimum buffer is only a last-resort estimate, never a lower bound
     * on a successful measurement. Valid timestamps calibrate this further.
     */
    private fun measureSinkLatencyUs(t: AudioTrack, bufferBytes: Int, frameBytes: Int): Long {
        val bufferUs = bufferBytes.toLong() * 1_000_000 / (sampleRate.toLong() * frameBytes)
        val fallback = halBufferUs
        val method = getLatencyMethod ?: return fallback
        return try {
            val totalUs = (method.invoke(t) as Int).toLong() * 1000
            (totalUs - bufferUs).takeIf { it in 0..1_000_000L } ?: fallback
        } catch (e: Exception) {
            Log.i(TAG, "getLatency unavailable, using HAL buffer (${e.javaClass.simpleName})")
            fallback
        }
    }

    /**
     * Follows the track's output device. Bluetooth timestamps get a codec
     * frame of tolerance, and a new device mid-stream revalidates the clock.
     */
    private fun updateRouteLocked(t: AudioTrack) {
        val device = runCatching { t.routedDevice }.getOrNull() ?: return
        if (device.id == routedDeviceId) return
        val known = routedDeviceId != 0
        routedDeviceId = device.id
        presentationClock.bluetooth = device.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
            device.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
            device.type == AudioDeviceInfo.TYPE_BLE_SPEAKER
        // The first report for a track only names where it started.
        if (!known) return
        sinkLatencyUs = measureSinkLatencyUs(t, t.bufferSizeInFrames * bytesPerFrame, bytesPerFrame)
        presentationClock.rerouted(System.nanoTime(), sinkLatencyUs)
        Log.i(
            TAG,
            "Output moved to device type ${device.type}, revalidating playback clock " +
                "sinkLatency=${sinkLatencyUs / 1000}ms",
        )
    }

    private fun beginSoftStartLocked(t: AudioTrack) {
        softStartBeganMs = SystemClock.elapsedRealtime()
        runCatching { t.setVolume(0f) }
    }

    private fun updateSoftStart(t: AudioTrack) {
        val began = softStartBeganMs
        if (began == 0L) return
        val elapsed = SystemClock.elapsedRealtime() - began
        if (elapsed >= SOFT_START_MS) {
            softStartBeganMs = 0L
            applyGain()
        } else {
            val ramp = elapsed.toFloat() / SOFT_START_MS
            runCatching { t.setVolume(mediaGain * duckGain * ramp) }
        }
    }

    private fun applyGain() {
        tap?.gain = mediaGain * duckGain
        if (softStartBeganMs != 0L) return
        val t = track ?: return
        runCatching { t.setVolume(mediaGain * duckGain) }
    }

    private fun markDead(t: AudioTrack) {
        withLock {
            if (track === t) {
                started = false
                publishedAdvancing = false
                releaseLocked()
            }
        }
    }

    private fun releaseLocked() {
        publishedFrames = 0
        publishedAtNs = 0
        publishedAdvancing = false
        val t = track ?: return
        track = null
        runCatching { t.removeOnRoutingChangedListener(routingListener) }
        tap?.close()
        tap = null
        runCatching { t.pause() }
        runCatching { t.flush() }
        runCatching { t.stop() }
        runCatching { t.release() }
    }
}
