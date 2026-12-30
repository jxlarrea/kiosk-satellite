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
import me.jxl.kiosk_satellite.visualizer.PlaybackAudio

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

    /** The same sound for the visualizer and plugins. */
    @Volatile private var playback: PlaybackAudio.Tap? = null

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
    @Volatile private var lastWriteNs = 0L
    private val trackDrain = TrackBufferDrain()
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
            // Always create a fresh AudioTrack for a new stream: Android resets
            // playbackHeadPosition to 0 on AudioTrack.flush() while keeping
            // AudioTimestamp.framePosition cumulative (or ahead of the flushed head on
            // Samsung HALs), which desynchronized PresentationClock and EchoReference.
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
            val measuredSinkUs = measureSinkLatencyUs(
                newTrack, newTrack.bufferSizeInFrames * frameBytes, frameBytes,
            )
            sinkLatencyUs = me.jxl.kiosk_satellite.TrackClock.measuredByRate[sampleRate]
                ?: me.jxl.kiosk_satellite.TrackClock.measuredByRate.values.firstOrNull()
                ?: measuredSinkUs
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
            playback = PlaybackAudio.open(sampleRate, channels, bitDepth / 8, ::presentedFrames)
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
            val firstFrame = framesWritten.getAndAdd((n / frameBytes).toLong())
            lastWriteNs = System.nanoTime()
            // The caller's buffer moves with what the track took.
            if (pending != null) buffer.position(buffer.position() + n)
            tap?.let { tap ->
                val written = (pending ?: buffer).duplicate()
                written.position((pending ?: buffer).position() - n)
                tap.wrote(written, n)
            }
            playback?.let { playback ->
                val written = (pending ?: buffer).duplicate()
                written.position((pending ?: buffer).position() - n)
                playback.wrote(written, n, firstFrame)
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

    /** Unmixed audio in the AudioTrack buffer in ms, excluding downstream HAL sink latency. */
    fun trackQueueMs(nowNs: Long = System.nanoTime()): Long {
        withLock {
            if (!started || sampleRate <= 0) return 0L
            val t = track ?: return 0L
            if (t.state != AudioTrack.STATE_INITIALIZED) return 0L
            return trackDrain.remainingMs(
                written = framesWritten.get(),
                rawHead32 = t.playbackHeadPosition.toLong(),
                sampleRate = sampleRate,
                halBufferUs = halBufferUs,
                lastWriteNs = lastWriteNs,
                nowNs = nowNs,
            )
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

    /** Stop and release the track so the next stream starts with clean 0-based AudioTimestamps. */
    fun pause() {
        withLock {
            releaseLocked()
            resetProgressLocked()
        }
    }

    fun release() {
        withLock {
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
        if (!started && !lock.isHeldByCurrentThread) return 0L
        if (lock.tryLock()) {
            try {
                return echoPresentedFramesLocked()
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

    private fun warmingUpEchoFramesLocked(t: AudioTrack, written: Long): Long {
        if (written <= 0L ||
            presentationClock.source != "warming_up" ||
            presentationClock.bluetooth ||
            sampleRate <= 0
        ) {
            return 0L
        }
        val knownSinkUs = me.jxl.kiosk_satellite.TrackClock.measuredByRate[sampleRate]
            ?: me.jxl.kiosk_satellite.TrackClock.measuredByRate.values.firstOrNull()
            ?: return 0L
        val raw = t.playbackHeadPosition.toLong() and 0xFFFF_FFFFL
        val diff = ((written and 0xFFFF_FFFFL) - raw) and 0xFFFF_FFFFL
        val unmixed = if (diff > 0x8000_0000L) 0L else diff.coerceAtMost(written)
        val mixed = written - unmixed
        val sinkFrames = knownSinkUs * sampleRate / 1_000_000L
        return (mixed - sinkFrames).coerceIn(0L, written)
    }

    private fun echoPresentedFramesLocked(nowNs: Long = System.nanoTime()): Long {
        val presented = presentedFramesLocked(nowNs)
        if (presented > 0L) return presented
        val t = track ?: return 0L
        if (t.state != AudioTrack.STATE_INITIALIZED) return 0L
        return warmingUpEchoFramesLocked(t, framesWritten.get())
    }

    private var lastTimestampPollNs = 0L
    private var lastUnderruns = 0
    private var recoveringUnderrun = false
    private var underrunReleasedPastHead = false
    private var underrunHeadFrames = 0L

    private fun calibratedSinkLatencyUs(): Long {
        if (!presentationClock.bluetooth) {
            me.jxl.kiosk_satellite.TrackClock.measuredByRate[sampleRate]?.let { return it }
            me.jxl.kiosk_satellite.TrackClock.measuredByRate.values.firstOrNull()?.let { return it }
        }
        return presentationClock.latencyUs.takeIf { it >= 25_000L } ?: sinkLatencyUs
    }

    private fun presentedFramesLocked(nowNs: Long = System.nanoTime()): Long {
        val t = track ?: return 0
        if (t.state != AudioTrack.STATE_INITIALIZED) return 0
        val written = framesWritten.get()
        val currentUnderruns = underrunCount()
        val underrunChanged = currentUnderruns != lastUnderruns
        // Once AudioTimestamp has locked, extrapolate along its presentation
        // line between 40 ms (25 Hz) Binder samples instead of polling
        // audioserver twice on every feedback tick.
        val fastPath = !underrunChanged &&
            !recoveringUnderrun &&
            presentationClock.source == "timestamp" &&
            lastTimestampPollNs != 0L &&
            nowNs - lastTimestampPollNs < 40_000_000L
        if (fastPath) {
            val fast = presentationClock.position(nowNs, 0L, written, sampleRate, null, null)
            publishedFrames = fast
            publishedAtNs = nowNs
            publishedAdvancing = started
            return fast
        }
        val rawHead = t.playbackHeadPosition.toLong() and 0xFFFF_FFFFL
        val head = headClock.position(
            rawHead, nowNs, written, sampleRate,
            halBufferUs * sampleRate / 1_000_000,
        )
        val previousSource = presentationClock.source
        val previousMoves = presentationClock.moves
        if (underrunChanged) {
            lastUnderruns = currentUnderruns
            recoveringUnderrun = true
            underrunReleasedPastHead = false
            underrunHeadFrames = rawHead
            presentationClock.rerouted(nowNs, calibratedSinkLatencyUs())
        } else if (recoveringUnderrun) {
            if (presentationClock.source == "timestamp") {
                recoveringUnderrun = false
            } else if (rawHead > underrunHeadFrames && !underrunReleasedPastHead) {
                underrunReleasedPastHead = true
                presentationClock.rerouted(nowNs, calibratedSinkLatencyUs())
            }
        }
        val rawTsValid = presentationClock.canPollTimestamp &&
            (!recoveringUnderrun || underrunReleasedPastHead) &&
            runCatching { t.getTimestamp(audioTimestamp) }.getOrDefault(false)
        val valid = if (!rawTsValid) {
            false
        } else if (presentationClock.bluetooth || sampleRate <= 0) {
            true
        } else {
            val projected = audioTimestamp.framePosition +
                (nowNs - audioTimestamp.nanoTime) * sampleRate / 1_000_000_000L
            val rawSinkUs = if (projected in 0L..rawHead) {
                (rawHead - projected) * 1_000_000L / sampleRate
            } else {
                -1L
            }
            val knownUs = me.jxl.kiosk_satellite.TrackClock.measuredByRate[sampleRate]
                ?: me.jxl.kiosk_satellite.TrackClock.measuredByRate.values.firstOrNull()
            val minSinkUs = if (knownUs != null && knownUs > 0L) {
                (knownUs - 40_000L).coerceAtLeast(15_000L)
            } else {
                20_000L
            }
            val maxSinkUs = if (knownUs != null && knownUs > 0L) {
                knownUs + 45_000L
            } else {
                250_000L
            }
            rawSinkUs in minSinkUs..maxSinkUs
        }
        lastTimestampPollNs = nowNs
        val useRawCalibrationHead = presentationClock.source != "playback_head" ||
            (presentationClock.canPollTimestamp &&
                (presentationClock.fallbackReason == "timestamp_unavailable" ||
                    presentationClock.fallbackReason == "route_changed") &&
                rawHead < 2L * sampleRate)
        val headForClock = if (useRawCalibrationHead) {
            maxOf(head, rawHead)
        } else {
            head
        }
        val presented = presentationClock.position(
            nowNs, headForClock, written, sampleRate,
            if (valid) audioTimestamp.framePosition else null,
            if (valid) audioTimestamp.nanoTime else null,
        )
        if (presentationClock.source == "timestamp" &&
            !presentationClock.bluetooth &&
            sampleRate > 0 &&
            presented in (sampleRate / 10L)..0x7FFF_0000L &&
            rawHead >= presented
        ) {
            val rawSinkUs = (rawHead - presented) * 1_000_000L / sampleRate
            me.jxl.kiosk_satellite.TrackClock.recordHardwareLatency(sampleRate, rawSinkUs)
        }
        if (presentationClock.source == "timestamp") {
            recoveringUnderrun = false
        }
        if (presentationClock.moves != previousMoves) {
            Log.i(
                TAG,
                "Playback clock moved ${presentationClock.lastMoveUs / 1000}ms " +
                    "after ${presentationClock.outliers} outliers, underruns=$currentUnderruns",
            )
        }
        if (presentationClock.source != previousSource) {
            Log.i(
                TAG,
                "Playback clock=${presentationClock.source} " +
                    "sinkLatency=${presentationClock.latencyUs / 1000}ms " +
                    "reason=${presentationClock.fallbackReason ?: "validated"} " +
                    "outliers=${presentationClock.outliers} underruns=$currentUnderruns",
            )
        }
        val echoWarming = if (presented == 0L) warmingUpEchoFramesLocked(t, written) else 0L
        publishedFrames = if (presented > 0L) presented else echoWarming
        publishedAtNs = nowNs
        publishedAdvancing = started && (
            presentationClock.source == "timestamp" ||
                presentationClock.source == "playback_head" ||
                echoWarming > 0L
            )
        return presented
    }

    private fun resetProgressLocked() {
        framesWritten.set(0)
        lastWriteNs = 0L
        trackDrain.reset()
        headClock.reset()
        presentationClock.reset(System.nanoTime(), sinkLatencyUs)
        lastReportedFrames = 0
        lastFeedbackNs = 0
        lastTimestampPollNs = 0
        lastUnderruns = 0
        recoveringUnderrun = false
        underrunReleasedPastHead = false
        underrunHeadFrames = 0L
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
        if (!known) {
            if (presentationClock.bluetooth) {
                sinkLatencyUs = measureSinkLatencyUs(t, t.bufferSizeInFrames * bytesPerFrame, bytesPerFrame)
                presentationClock.reset(System.nanoTime(), sinkLatencyUs)
            }
            return
        }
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
                releaseLocked()
            }
        }
    }

    private fun releaseLocked() {
        // Close the echo tap before clearing track or started so keepPlaying()
        // captures the exact in-flight HAL sink tail between speaker and mixer.
        val activeTap = tap
        tap = null
        activeTap?.close()
        playback?.close()
        playback = null
        started = false
        publishedFrames = 0
        publishedAtNs = 0
        publishedAdvancing = false
        val t = track ?: return
        track = null
        runCatching { t.removeOnRoutingChangedListener(routingListener) }
        runCatching { t.pause() }
        runCatching { t.flush() }
        runCatching { t.stop() }
        runCatching { t.release() }
    }
}

/**
 * Tracks unmixed frames still sitting in an AudioTrack ring buffer ahead of
 * AudioFlinger's mixer, independent of downstream HAL sink latency.
 */
internal class TrackBufferDrain {
    private var observedHead32 = -1L
    private var headMovedNs = 0L

    fun reset() {
        observedHead32 = -1L
        headMovedNs = 0L
    }

    fun remainingMs(
        written: Long,
        rawHead32: Long,
        sampleRate: Int,
        halBufferUs: Long,
        lastWriteNs: Long,
        nowNs: Long,
    ): Long {
        if (written <= 0L || sampleRate <= 0) return 0L
        val head32 = rawHead32 and 0xFFFF_FFFFL
        val diff = ((written and 0xFFFF_FFFFL) - head32) and 0xFFFF_FFFFL
        val unmixedFrames = if (diff > 0x8000_0000L) 0L else diff.coerceAtMost(written)
        val remainingMs = unmixedFrames * 1000L / sampleRate
        if (remainingMs <= 0L) return 0L
        if (head32 != observedHead32) {
            observedHead32 = head32
            headMovedNs = nowNs
        }
        val activeSinceNs = maxOf(headMovedNs, lastWriteNs)
        val stallLimitNs = maxOf(halBufferUs * 1_000L + 40_000_000L, 120_000_000L)
        if (activeSinceNs != 0L && nowNs - activeSinceNs >= stallLimitNs) {
            return 0L
        }
        return remainingMs
    }
}
