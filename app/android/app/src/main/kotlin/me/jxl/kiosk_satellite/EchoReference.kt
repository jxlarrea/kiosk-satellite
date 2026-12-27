package me.jxl.kiosk_satellite

import android.media.AudioTimestamp
import android.media.AudioTrack
import android.os.SystemClock
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * What the kiosk is playing, for [SoftwareEcho]: every player that writes
 * its own PCM taps it here, and the canceller takes the mix of what each
 * one's speaker has presented since it last asked. Everything is kept as
 * 16 kHz mono, the rate the microphone runs at. A player equalizes its
 * samples ([Equalizer]) before it taps them, so the speaker and the
 * reference carry the same sound.
 *
 * Players Android decodes on its own (the dashboard's web pages, the DLNA
 * video player) cannot be tapped, so their sound is not cancelled.
 */
object EchoReference {
    const val RATE = 16000

    /** A player's contribution: its presented voice since the last call. */
    interface Source {
        /** 16 kHz mono samples presented since the last call, volume applied. */
        fun take(): ShortArray?

        /**
         * True when the last [take] drained all queued audio and tail, so the
         * final sample may have ended before [take] was called rather than at
         * the exact instant of [take].
         */
        val drained: Boolean get() = false
    }

    private val sourcesLock = Any()
    private val sourcesList = ArrayList<Source>()

    /** Immutable snapshot published on add or remove for zero-allocation mic reads. */
    @Volatile private var snapshotArray: Array<Source> = emptyArray()

    /** Monotonic counter incremented whenever the source set changes. */
    @Volatile internal var version = 0
        private set

    /** When a source last had something playing, for the canceller's tail. */
    @Volatile private var lastAudibleMs = 0L

    /** Last time [onAudible] fired, debounced so 50 Hz audio writes stay quiet. */
    @Volatile private var lastNotifiedMs = -500L

    /** Notified at most twice a second while audio enters the reference. */
    @Volatile var onAudible: (() -> Unit)? = null

    fun add(source: Source) {
        synchronized(sourcesLock) {
            if (!sourcesList.contains(source)) {
                sourcesList.add(source)
                snapshotArray = sourcesList.toTypedArray()
                version++
            }
        }
    }

    fun remove(source: Source) {
        synchronized(sourcesLock) {
            if (sourcesList.remove(source)) {
                snapshotArray = sourcesList.toTypedArray()
                version++
            }
        }
    }

    /**
     * An immutable snapshot view. The mic thread must not walk a live mutable
     * list because Kotlin's toSet reads a one-item list by size and then get(0),
     * and a player stopping between the two threw on that thread.
     */
    fun sources(): List<Source> = snapshotArray.asList()

    internal fun snapshot(): Array<Source> = snapshotArray

    fun audible() {
        val now = try {
            SystemClock.elapsedRealtime()
        } catch (_: RuntimeException) {
            System.nanoTime() / 1_000_000L
        }
        lastAudibleMs = now
        if (now - lastNotifiedMs >= 500L) {
            lastNotifiedMs = now
            onAudible?.invoke()
        }
    }

    /** The output device the last tapped track played to, 0 before the first. */
    @Volatile private var outputDevice = 0

    internal val currentOutputDevice: Int get() = outputDevice

    internal fun seedOutputDevice(id: Int) {
        if (id != 0 && outputDevice == 0) outputDevice = id
    }

    /**
     * A tapped track plays to the output device [id]. When that is another
     * one than the last track's, the echo arrives at another delay and the
     * canceller has to find it again ([SoftwareEcho.outputMoved]).
     */
    fun routed(id: Int) {
        if (id == 0) return
        val last = outputDevice
        outputDevice = id
        if (last != 0 && last != id) {
            TrackClock.measuredByRate.clear()
            SoftwareEcho.outputMoved()
        }
    }

    /** Whether anything played recently enough to still be echoing. */
    fun playedWithin(ms: Long): Boolean =
        SystemClock.elapsedRealtime() - lastAudibleMs < ms
}

/**
 * The part of a tap both kinds share: 16 kHz mono samples queued as the
 * player writes them, handed to the canceller once the speaker has
 * presented them. Positions count 16 kHz samples from the start of the
 * stream, derived from absolute frame counts so rounding never adds up.
 */
abstract class PresentedQueue(rate: Int) : EchoReference.Source {
    protected val lock = Object()

    /** The source's sample rate. Under [lock] once it plays. */
    protected var rate = rate
        private set
    private var resampler = ReferenceResampler(rate, EchoReference.RATE)

    /**
     * The volume the player applies after the tap. It is applied here as the
     * samples are handed out, not as they are written: Android changes a
     * track's volume for what it plays from then on, while a player writes
     * a quarter of a second ahead, so a music duck applied at write time
     * reached the reference that much before the speaker, at the start of
     * every answer.
     */
    @Volatile var gain = 1f

    private var queued = ShortArray(EchoReference.RATE)
    private var queuedHead = 0
    private var queuedLength = 0

    /** The 16 kHz position of logical sample 0 at [queuedHead]. */
    private var queuedFrom = 0L

    private var monoScratch = FloatArray(0)
    private var byteScratch = ByteArray(0)

    private fun copyFromRing(dst: ShortArray, dstOff: Int, ringOff: Int, count: Int) {
        if (count <= 0) return
        val start = (queuedHead + ringOff) % queued.size
        val first = minOf(count, queued.size - start)
        System.arraycopy(queued, start, dst, dstOff, first)
        if (first < count) {
            System.arraycopy(queued, 0, dst, dstOff + first, count - first)
        }
    }

    private fun advanceRing(count: Int) {
        if (count <= 0) return
        queuedHead = (queuedHead + count) % queued.size
        queuedLength -= count
        queuedFrom += count
        if (queuedLength == 0) queuedHead = 0
    }

    private fun ensureRingCapacity(extra: Int) {
        if (queuedLength + extra <= queued.size) return
        val next = ShortArray(maxOf(queued.size * 2, queuedLength + extra))
        copyFromRing(next, 0, 0, queuedLength)
        queued = next
        queuedHead = 0
    }

    /**
     * What the speaker still plays after the player stopped or flushed its
     * track: the samples the mixer had already taken. Android drops what
     * sits in the track's buffer and plays these out, 110 to 180 ms of sound
     * on a Galaxy Tab S8 and an Echo Show 5. Dropped from the reference with
     * the rest, the microphone heard them with nothing to cancel them
     * against, at the end of every stopped song and of every answer the user
     * talked over. Up to [tailReady] they had played when the player
     * stopped, at [tailNs], and the rest plays from then on.
     */
    private var tail = ShortArray(0)
    private var tailLength = 0
    private var tailGiven = 0
    private var tailReady = 0
    private var tailNs = 0L

    /** Closed by its player: it leaves [EchoReference] once its tail is handed out. */
    @Volatile private var closed = false

    @Volatile private var isDrained = false
    override val drained: Boolean get() = isDrained

    /** Source frames written since the stream (re)started. */
    protected var written = 0L

    /**
     * Source frames the speaker has presented since the stream (re)started.
     * Called outside [lock]: a player's own clock may take its own lock,
     * which the player also holds while it writes here.
     */
    protected abstract fun presented(): Long

    /** Queue [frames] frames of PCM from [view], at its position. */
    protected fun queue(view: ByteBuffer, frames: Int, channels: Int, bytesPerSample: Int) {
        if (frames <= 0) return
        if (!SoftwareEcho.enabled) {
            // Nothing listens: count the frames, keep nothing.
            synchronized(lock) {
                written += frames
                queuedHead = 0
                queuedLength = 0
                queuedFrom = written * EchoReference.RATE / rate
                tailLength = 0
                tailGiven = 0
                resampler.reset()
            }
            return
        }
        synchronized(lock) {
            if (queuedLength == 0) {
                queuedHead = 0
                queuedFrom = written * EchoReference.RATE / rate
            }
            if (resampler.hasNative) {
                val maxOut = resampler.maxNativeOutput(frames).coerceAtLeast(1)
                ensureRingCapacity(maxOut)
                val writeAt = (queuedHead + queuedLength) % queued.size
                val produced = when {
                    view.isDirect && !view.isReadOnly -> resampler.processDirectIntoRing(
                        view, view.position(), frames, channels, bytesPerSample,
                        queued, writeAt, queued.size,
                    )
                    view.hasArray() && !view.isReadOnly -> resampler.processBytesIntoRing(
                        view.array(), view.arrayOffset() + view.position(),
                        frames, channels, bytesPerSample,
                        queued, writeAt, queued.size,
                    )
                    else -> {
                        // Media3's TeeAudioProcessor hands SinkTap a read-only
                        // DirectByteBuffer, where JNI GetDirectBufferAddress
                        // returns null and array() throws. Copy into reusable
                        // byteScratch so native NEON resampling still runs.
                        val byteLen = frames * channels * bytesPerSample
                        if (byteScratch.size < byteLen) byteScratch = ByteArray(byteLen)
                        val pos = view.position()
                        view.get(byteScratch, 0, byteLen)
                        view.position(pos)
                        resampler.processBytesIntoRing(
                            byteScratch, 0, frames, channels, bytesPerSample,
                            queued, writeAt, queued.size,
                        )
                    }
                }
                if (produced >= 0) {
                    queuedLength += produced
                    written += frames
                    if (gain > 0f) EchoReference.audible()
                    return
                }
            }
            if (monoScratch.size < frames) monoScratch = FloatArray(frames)
            val mono = if (monoScratch.size == frames) monoScratch else FloatArray(frames)
            var at = view.position()
            for (i in 0 until frames) {
                var sum = 0f
                for (c in 0 until channels) {
                    sum += if (bytesPerSample == 4) {
                        view.getInt(at) / 2147483648f
                    } else {
                        view.getShort(at) / 32768f
                    }
                    at += bytesPerSample
                }
                mono[i] = sum / channels
            }
            val out = resampler.process(if (mono.size == frames) mono else mono.copyOf(frames))
            ensureRingCapacity(out.size)
            var dst = (queuedHead + queuedLength) % queued.size
            val cap = queued.size
            for (i in out.indices) {
                queued[dst] = (out[i].coerceIn(-1f, 1f) * 32767f).toInt().toShort()
                if (++dst == cap) dst = 0
            }
            queuedLength += out.size
            written += frames
        }
        if (gain > 0f) EchoReference.audible()
    }

    /** Start over: nothing queued, nothing written, at [newRate]. */
    protected fun restart(newRate: Int = rate) {
        synchronized(lock) {
            queuedHead = 0
            queuedLength = 0
            queuedFrom = 0
            written = 0
            if (newRate != rate) {
                resampler.close()
                rate = newRate
                resampler = ReferenceResampler(newRate, EchoReference.RATE)
            } else {
                resampler.reset()
            }
        }
    }

    /**
     * The player is about to pause, flush or release its track, with
     * [presented] source frames at the speaker and [mixed] taken by the
     * mixer: what lies between still plays and stays in the reference,
     * handed out as it plays. Call it before the track stops; the flush
     * that follows drops the rest.
     */
    protected fun keepPlaying(presented: Long, mixed: Long, nowNs: Long = System.nanoTime()) {
        synchronized(lock) {
            if (queuedLength == 0) return
            val length = queuedLength.toLong()
            val played = (presented * EchoReference.RATE / rate - queuedFrom).coerceIn(0L, length)
            val playing = (mixed * EchoReference.RATE / rate - queuedFrom)
                .coerceIn(played, minOf(length, played + MAX_TAIL)).toInt()
            if (playing == 0) return
            // A tail still on its way out goes first, and counts as played.
            val pending = dueLocked(Long.MAX_VALUE)
            val next = ShortArray(pending + playing)
            System.arraycopy(tail, tailGiven, next, 0, pending)
            copyFromRing(next, pending, 0, playing)
            tail = next
            tailLength = next.size
            tailGiven = 0
            tailReady = pending + played.toInt()
            tailNs = nowNs
            advanceRing(playing)
        }
    }

    /** How many tail samples have played by [nowNs] and are not handed out yet. Under [lock]. */
    private fun dueLocked(nowNs: Long): Int {
        if (tailGiven >= tailLength) return 0
        if (nowNs == Long.MAX_VALUE) return tailLength - tailGiven
        val played = tailReady + (nowNs - tailNs).coerceAtLeast(0L) * EchoReference.RATE / 1_000_000_000L
        return (minOf(played, tailLength.toLong()) - tailGiven).coerceAtLeast(0L).toInt()
    }

    /**
     * The player is gone. Its tail is still playing, so the source stays
     * with [EchoReference] until the canceller has taken it, and a moment
     * longer: the canceller reads what it takes a few milliseconds later,
     * and drops a source's samples with the source.
     */
    protected fun closeAfterTail() {
        synchronized(lock) {
            closed = true
            queuedHead = 0
            queuedLength = 0
            resampler.close()
            if (tailGiven >= tailLength) tailNs = System.nanoTime()
        }
        if (!SoftwareEcho.enabled) EchoReference.remove(this)
    }

    override fun take(): ShortArray? = take(System.nanoTime())

    internal fun take(nowNs: Long): ShortArray? {
        val presented = if (closed) 0L else presented()
        val (out, done) = synchronized(lock) {
            taken(presented, nowNs) to (closed && tailGiven >= tailLength && nowNs - tailNs > LINGER_NS)
        }
        if (done) EchoReference.remove(this)
        return out
    }

    private fun taken(presented: Long, nowNs: Long): ShortArray? {
        val due = dueLocked(nowNs)
        val presented16 = presented * EchoReference.RATE / rate
        val upto = if (queuedLength == 0) 0 else (presented16 - queuedFrom).coerceIn(0L, queuedLength.toLong()).toInt()
        if (due + upto == 0) {
            isDrained = queuedLength == 0 && tailGiven >= tailLength
            return null
        }
        val out = ShortArray(due + upto)
        System.arraycopy(tail, tailGiven, out, 0, due)
        tailGiven += due
        copyFromRing(out, due, 0, upto)
        val g = gain
        if (g != 1f) for (i in out.indices) out[i] = (out[i] * g).toInt().toShort()
        advanceRing(upto)
        isDrained = queuedLength == 0 && tailGiven >= tailLength
        return out
    }

    private companion object {
        /** The longest tail kept, 300 ms: more than any output holds past its mixer. */
        const val MAX_TAIL = EchoReference.RATE * 3L / 10

        /** How long a closed source stays after its player stopped. */
        const val LINGER_NS = 1_000_000_000L
    }
}

/**
 * Where an AudioTrack's speaker is, in the track's frames since [reset]:
 * the track's timestamp while it is fresh and agrees with the playback
 * head, and otherwise the head minus the latency those timestamps last
 * measured. A timestamp alone is not enough: on a Galaxy Tab S8 it goes
 * wrong the moment a second stream starts, and a reference late by a
 * quarter of a second cancels nothing. Every tap places its reference by
 * this one rule, so the canceller sees the same delay whichever player is
 * talking and keeps the echo path it learned across a chime, an answer
 * and a song.
 */
class TrackClock internal constructor(
    val rate: Int,
    private val bufferFrames: Long,
    private val readHead: () -> Long,
    private val readTimestamp: (LongArray) -> Boolean,
    private val readEstimatedLatencyUs: () -> Long,
    private val nowNs: () -> Long = System::nanoTime,
    private val recordSharedLatency: Boolean = true,
) {
    private val headClock = me.jxl.kiosk_satellite.sendspin.PlaybackClock()
    private val tsOut = LongArray(2)
    private val lock = Object()
    private var headBase = 0L
    private var maxHeadSeen = 0L
    private var flushedFrames = 0L
    private var lastAcceptedRawTs = 0L
    private var settledAfterPos = 0L
    private var startedNs = 0L
    private var refTsPos = 0L
    private var refTsNs = 0L
    private var goodTsSamples = 0
    private var tsRejected = false

    /**
     * The latency the track's timestamps last measured, kept across resets:
     * a talked-over answer flushes the track, and Android's own estimate
     * (109 ms against a measured 85 on a Galaxy Tab S8) put the next
     * answer's reference out of step with its echo just as it started.
     */
    private var measuredLatencyUs = measuredByRate[rate] ?: -1L

    internal companion object {
        /** The last measured latency per sample rate, for the next track at that rate. */
        val measuredByRate = java.util.concurrent.ConcurrentHashMap<Int, Long>()

        /** Records a validated hardware sink latency measurement once head smoothing has converged. */
        fun recordHardwareLatency(rate: Int, latencyUs: Long) {
            if (rate > 0 && latencyUs in 25_000L..250_000L) {
                measuredByRate.compute(rate) { _, prev ->
                    if (prev == null) latencyUs else (prev * 7 + latencyUs) / 8
                }
            }
        }

        /** How old a timestamp may be and still place the speaker. */
        const val FRESH_NS = 500_000_000L

        /** Maximum rate discrepancy between consecutive HAL timestamps (6 ms, matching PresentationClock). */
        private const val MAX_RATE_ERROR_NS = 6_000_000L

        /** Default upper bound on speaker sink latency past the AudioTrack buffer. */
        private const val MAX_SINK_LATENCY_US = 180_000L

        /** Consecutive rate-consistent advancing timestamps required before trusting AudioTimestamp. */
        private const val MIN_VALID_SAMPLES = 3

        private fun bufferFramesOf(track: AudioTrack): Long =
            runCatching { track.bufferSizeInFrames.toLong() }.getOrDefault(0L)

        private fun headReader(track: AudioTrack): () -> Long = {
            runCatching { track.playbackHeadPosition.toLong() and 0xFFFFFFFFL }.getOrDefault(0L)
        }

        private fun timestampReader(track: AudioTrack): (LongArray) -> Boolean {
            val timestamp = AudioTimestamp()
            return { out: LongArray ->
                val ok = runCatching { track.getTimestamp(timestamp) }.getOrDefault(false)
                if (ok) {
                    out[0] = timestamp.framePosition and 0xFFFFFFFFL
                    out[1] = timestamp.nanoTime
                }
                ok
            }
        }

        private fun estimatedLatencyReader(track: AudioTrack): () -> Long = {
            val rate = track.sampleRate
            val buf = bufferFramesOf(track)
            val bufferUs = if (rate > 0) buf * 1_000_000L / rate else 0L
            runCatching {
                val total = (AudioTrack::class.java.getMethod("getLatency").invoke(track) as Int) * 1000L
                (total - bufferUs).coerceIn(0L, 1_000_000L)
            }.getOrDefault(0L)
        }
    }

    /**
     * Whether the track has given a timestamp since [reset]. Until then the
     * speaker's place comes from the playback head, which runs ahead of
     * the speaker by a different amount at every track's start (27 to
     * 133 ms measured on a Galaxy Tab S8 against 75 settled), so a sound
     * that starts before it is placed wrong and then snaps into place,
     * which makes the canceller relearn. Players keep the first few
     * hundred milliseconds silent until this is true ([LeadInProcessor]).
     */
    @Volatile var settled = false
        private set

    init {
        reset()
    }

    constructor(track: AudioTrack, recordSharedLatency: Boolean = true) : this(
        rate = track.sampleRate,
        bufferFrames = bufferFramesOf(track),
        readHead = headReader(track),
        readTimestamp = timestampReader(track),
        readEstimatedLatencyUs = estimatedLatencyReader(track),
        recordSharedLatency = recordSharedLatency,
    ) {
        // Where the track plays, now and whenever Android moves it.
        runCatching {
            track.routedDevice?.let { EchoReference.routed(it.id) }
            track.addOnRoutingChangedListener(
                android.media.AudioRouting.OnRoutingChangedListener { router ->
                    runCatching { router.routedDevice }.getOrNull()?.let { EchoReference.routed(it.id) }
                },
                android.os.Handler(android.os.Looper.getMainLooper()),
            )
        }
    }

    private fun resetTimestampValidationLocked(now: Long) {
        startedNs = now
        refTsPos = 0L
        refTsNs = 0L
        goodTsSamples = 0
        tsRejected = false
        settled = false
    }

    /** The track's frames start over from its head now. */
    fun reset() {
        synchronized(lock) {
            val h = head()
            if (maxHeadSeen > h && maxHeadSeen - h < 0x8000_0000L) {
                // Android resets playbackHeadPosition to 0 on AudioTrack.flush() while
                // keeping AudioTimestamp.framePosition cumulative across flushes.
                flushedFrames += maxHeadSeen - h
            }
            maxHeadSeen = h
            headBase = h
            settledAfterPos = maxOf(h + flushedFrames, lastAcceptedRawTs)
            headClock.reset()
            resetTimestampValidationLocked(nowNs())
        }
    }

    /**
     * The track drained and sat idle past [FRESH_NS] without a flush: keep
     * [headBase] and [measuredLatencyUs] while requiring validated timestamps
     * past the current head before trusting AudioTimestamp on the next sound.
     */
    fun markIdle() {
        synchronized(lock) {
            val h = currentHeadLocked()
            settledAfterPos = maxOf(h + flushedFrames, lastAcceptedRawTs)
            resetTimestampValidationLocked(nowNs())
        }
    }

    private fun latencyUs(): Long {
        if (measuredLatencyUs >= 0) return measuredLatencyUs
        val peer = measuredByRate.values.firstOrNull()
        return peer ?: estimatedLatencyUs()
    }

    private fun head(): Long = readHead()

    /**
     * Reads [head] under [lock] and detects deferred AudioTrack.flush() head
     * resets (when flush() ran while paused and playbackHeadPosition only drops
     * to 0 once play()/write() resumes), preventing negative head - headBase
     * from wrapping to 4.29 billion frames inside [PlaybackClock].
     */
    private fun currentHeadLocked(): Long {
        val h = head()
        if (h < headBase && headBase - h < 0x8000_0000L) {
            flushedFrames += maxOf(maxHeadSeen, headBase)
            headBase = 0L
            maxHeadSeen = h
            settledAfterPos = maxOf(flushedFrames, lastAcceptedRawTs)
            headClock.reset()
            resetTimestampValidationLocked(nowNs())
        } else if (h > maxHeadSeen) {
            maxHeadSeen = h
        }
        return h
    }

    /** Android's own figure for the track's latency past its buffer, when it gives one. */
    private fun estimatedLatencyUs(): Long = readEstimatedLatencyUs()

    /** Frames the mixer has taken since [reset]: the speaker still plays those past [presented]. */
    fun mixed(): Long = synchronized(lock) { (currentHeadLocked() - headBase).coerceAtLeast(0L) }

    /** Frames presented since [reset], never past [written]. */
    fun presented(written: Long): Long = synchronized(lock) {
        val now = nowNs()
        val relHead = (currentHeadLocked() - headBase).coerceAtLeast(0L)
        val head = headClock.position(relHead, now, written, rate, bufferFrames)
        val ok = if (written > 0L && !tsRejected) readTimestamp(tsOut) else false
        if (ok && tsOut[1] >= startedNs && now - tsOut[1] in 0..FRESH_NS) {
            val rawPos = tsOut[0]
            val tsNs = tsOut[1]
            val estUs = estimatedLatencyUs()
            val maxSinkEstimateUs = maxOf(MAX_SINK_LATENCY_US, estUs + 50_000L)
            val maxSinkFrames = rate * maxSinkEstimateUs / 1_000_000L
            if (flushedFrames > 0L &&
                (rawPos < lastAcceptedRawTs ||
                    (flushedFrames > maxSinkFrames && rawPos < headBase + flushedFrames - maxSinkFrames)) &&
                rawPos <= headBase + relHead
            ) {
                // Vendor HAL reset AudioTimestamp.framePosition to 0 on flush() instead of keeping it cumulative.
                flushedFrames = 0L
                lastAcceptedRawTs = 0L
                settledAfterPos = headBase
            }
            if (rawPos > settledAfterPos) {
                val at = rawPos - headBase - flushedFrames +
                    (now - tsNs) * rate / 1_000_000_000L
                val topHead = maxOf(head, relHead)
                val lagUs = if (at in 0..topHead) (relHead - at).coerceAtLeast(0L) * 1_000_000L / rate else -1L
                val knownUs = if (measuredLatencyUs >= 0L) measuredLatencyUs else measuredByRate.values.firstOrNull()
                val minSinkUs = when {
                    knownUs != null && knownUs > 0L -> (knownUs - 40_000L).coerceAtLeast(10_000L)
                    estUs >= 45_000L -> 20_000L
                    else -> 0L
                }
                val maxSinkUs = when {
                    knownUs != null && knownUs > 0L -> knownUs + 40_000L
                    estUs > 0L -> maxOf(estUs + 45_000L, 120_000L).coerceAtMost(MAX_SINK_LATENCY_US)
                    else -> MAX_SINK_LATENCY_US
                }
                val lagOk = lagUs in minSinkUs..maxSinkUs
                if (tsNs != refTsNs) {
                    if (!lagOk) {
                        if (settled) {
                            tsRejected = true
                        } else {
                            refTsNs = 0L
                            refTsPos = 0L
                            goodTsSamples = 0
                        }
                    } else if (refTsNs == 0L) {
                        refTsNs = tsNs
                        refTsPos = rawPos
                        goodTsSamples = 1
                    } else {
                        val deltaNs = tsNs - refTsNs
                        val deltaFrames = rawPos - refTsPos
                        val rateErrorNs = kotlin.math.abs(deltaFrames * 1_000_000_000L / rate - deltaNs)
                        if (deltaNs > 0L && deltaFrames > 0L && rateErrorNs <= MAX_RATE_ERROR_NS) {
                            refTsNs = tsNs
                            refTsPos = rawPos
                            goodTsSamples++
                            if (goodTsSamples >= MIN_VALID_SAMPLES) {
                                lastAcceptedRawTs = rawPos
                                settled = true
                                measuredLatencyUs =
                                    if (measuredLatencyUs < 0L) lagUs else (measuredLatencyUs * 7 + lagUs) / 8
                                if (recordSharedLatency) {
                                    measuredByRate[rate] = measuredLatencyUs
                                }
                            }
                        } else if (settled) {
                            // Reject live timestamp stream once consecutive HAL reports violate audio rate
                            // (e.g. Samsung Tab S8 second-stream stall/retrograde correction) and hold latencyUs().
                            tsRejected = true
                        } else {
                            refTsNs = tsNs
                            refTsPos = rawPos
                            goodTsSamples = 1
                        }
                    }
                }
                if (settled && !tsRejected && lagOk) {
                    return@synchronized at.coerceAtMost(written)
                }
            }
        }
        (head - latencyUs() * rate / 1_000_000L).coerceIn(0L, written)
    }
}

/**
 * One AudioTrack's tap into [EchoReference]. The player hands over what it
 * writes ([wrote]) and says when it drops what is queued ([flushed]). The
 * speaker's position comes from a [TrackClock] on the track, or from a
 * player's own validated clock (Sendspin) passed as [clock].
 */
class TrackTap(
    track: AudioTrack,
    rate: Int,
    private val channels: Int,
    private val bytesPerSample: Int = 2,
    private val clock: (() -> Long)? = null,
    staticClip: Boolean = false,
) : PresentedQueue(rate) {
    private val trackClock = TrackClock(track, recordSharedLatency = !staticClip)

    /** See [TrackClock.settled]. */
    val settled: Boolean get() = clock != null || trackClock.settled

    /** Polls the track's timestamp so [settled] updates between capture reads. */
    fun pollSettled(): Boolean {
        if (settled) return true
        presented()
        return settled
    }

    /** Marks the clock unsettled after the track drained and sat idle. */
    fun afterIdleGap() {
        if (clock == null) trackClock.markIdle()
    }

    init {
        EchoReference.add(this)
    }

    /** The track is about to be released: call it while the track still plays. */
    fun close() {
        stopping()
        closeAfterTail()
    }

    /**
     * The track is about to be paused or flushed: what the mixer already
     * took still plays and stays in the reference ([keepPlaying]).
     */
    fun stopping() {
        keepPlaying(presented(), trackClock.mixed())
    }

    fun wrote(bytes: ByteArray, offset: Int, length: Int) {
        wrote(ByteBuffer.wrap(bytes, offset, length), length)
    }

    /** [length] bytes of PCM from [buffer]'s position, left where it was. */
    fun wrote(buffer: ByteBuffer, length: Int) {
        val view = buffer.duplicate().order(ByteOrder.LITTLE_ENDIAN)
        queue(view, length / (channels * bytesPerSample), channels, bytesPerSample)
    }

    /** The track dropped what it had not played: start over from its head. */
    fun flushed() {
        restart()
        trackClock.reset()
    }

    override fun presented(): Long {
        clock?.let { return it() }
        val written = synchronized(lock) { written }
        return trackClock.presented(written)
    }
}

/**
 * A Media3 player's tap into [EchoReference]: the PCM its audio processors
 * see ([TeeAudioProcessor]), timed by a [TrackClock] on the AudioTrack the
 * sink plays it through, which the sink hands over as it makes it
 * ([trackProvider]). The sink flushes its processors and its track
 * together, so the tee's frames and the track's start over as one.
 */
class SinkTap : PresentedQueue(48000), androidx.media3.exoplayer.audio.TeeAudioProcessor.AudioBufferSink {
    private var channels = 2
    private var pcm16 = true
    @Volatile private var trackClock: TrackClock? = null

    /** See [TrackClock.settled]. */
    val settled: Boolean
        get() {
            val clock = trackClock ?: return false
            if (clock.settled) return true
            presented()
            return clock.settled
        }

    init {
        EchoReference.add(this)
    }

    fun close() {
        closeAfterTail()
    }

    /** For the sink's builder: the tracks it makes, clocked here. */
    fun trackProvider(): androidx.media3.exoplayer.audio.DefaultAudioSink.AudioTrackProvider =
        object : androidx.media3.exoplayer.audio.DefaultAudioSink.AudioTrackProvider {
            private val inner = androidx.media3.exoplayer.audio.DefaultAudioTrackProvider()

            override fun getAudioTrack(
                config: androidx.media3.exoplayer.audio.AudioSink.AudioTrackConfig,
                attributes: androidx.media3.common.AudioAttributes,
                sessionId: Int,
                context: android.content.Context?,
            ): AudioTrack = inner.getAudioTrack(config, attributes, sessionId, context).also {
                trackClock = TrackClock(it)
            }
        }

    override fun flush(sampleRate: Int, channelCount: Int, encoding: Int) {
        // The sink flushes its processors before it stops its track, so the
        // track still says where the speaker and the mixer are.
        trackClock?.let { clock ->
            val rate = synchronized(lock) { rate }
            keepPlaying(presented(), clock.mixed() * rate / clock.rate)
        }
        restart(sampleRate)
        synchronized(lock) {
            channels = channelCount
            pcm16 = encoding == androidx.media3.common.C.ENCODING_PCM_16BIT
        }
        trackClock?.reset()
    }

    override fun handleBuffer(buffer: ByteBuffer) {
        if (!pcm16) return
        val view = buffer.duplicate().order(ByteOrder.LITTLE_ENDIAN)
        queue(view, buffer.remaining() / (channels * 2), channels, 2)
    }

    override fun presented(): Long {
        val clock = trackClock ?: return 0L
        val (written, rate) = synchronized(lock) { written to rate }
        // The track plays at its own rate: the same as the tee's unless
        // the sink resamples in between.
        val frames = clock.presented(written * clock.rate / rate)
        return frames * rate / clock.rate
    }
}

/**
 * Silence ahead of a sound until its track's clock has settled
 * ([TrackClock.settled]), at most [MAX_MS]: the echo canceller then hears
 * every audible frame from a reference placed right, instead of
 * relearning the echo path over the first third of a second of every
 * answer. The sound starts 80 to 250 ms later for it. Chime clips skip
 * it: a late chime is what the user notices, and what follows a chime
 * places itself.
 */
class LeadInProcessor(private val settled: () -> Boolean) :
    androidx.media3.common.audio.BaseAudioProcessor() {
    companion object {
        const val MAX_MS = 480
    }

    private var frameBytes = 2
    private var stepFrames = 160
    private var leadFrames = 0

    override fun onConfigure(
        inputAudioFormat: androidx.media3.common.audio.AudioProcessor.AudioFormat,
    ): androidx.media3.common.audio.AudioProcessor.AudioFormat {
        if (inputAudioFormat.encoding != androidx.media3.common.C.ENCODING_PCM_16BIT) {
            throw androidx.media3.common.audio.AudioProcessor.UnhandledAudioFormatException(inputAudioFormat)
        }
        frameBytes = inputAudioFormat.channelCount * 2
        stepFrames = inputAudioFormat.sampleRate / 100
        leadFrames = inputAudioFormat.sampleRate * MAX_MS / 1000
        return inputAudioFormat
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        if (leadFrames > 0 && !settled()) {
            // A step of silence, and the input waits: the sink queues it
            // again once this output is taken.
            val n = minOf(leadFrames, stepFrames)
            leadFrames -= n
            val out = replaceOutputBuffer(n * frameBytes)
            for (i in 0 until n * frameBytes) out.put(0)
            out.flip()
            return
        }
        leadFrames = 0
        val remaining = inputBuffer.remaining()
        if (remaining == 0) return
        replaceOutputBuffer(remaining).put(inputBuffer).flip()
    }

    override fun onFlush() {
        leadFrames = if (stepFrames > 0) stepFrames * 100 * MAX_MS / 1000 else 0
    }
}

/**
 * A Media3 audio sink whose PCM and track both go to [tap], after a lead-in
 * and the [Equalizer], which sits ahead of the tee so the reference is the
 * equalized sound.
 */
fun tappedSink(
    context: android.content.Context,
    tap: SinkTap,
    vararg before: androidx.media3.common.audio.AudioProcessor,
): androidx.media3.exoplayer.audio.AudioSink =
    androidx.media3.exoplayer.audio.DefaultAudioSink.Builder(context)
        .setAudioProcessors(
            arrayOf(
                LeadInProcessor { tap.settled },
                *before,
                EqualizerProcessor(),
                androidx.media3.exoplayer.audio.TeeAudioProcessor(tap),
            ),
        )
        .setAudioTrackProvider(tap.trackProvider())
        .build()

/** Renderers for a Media3 player whose audio also goes to [tap]. */
fun tappedRenderers(context: android.content.Context, tap: SinkTap) =
    object : androidx.media3.exoplayer.DefaultRenderersFactory(context) {
        override fun buildAudioSink(
            context: android.content.Context,
            enableFloatOutput: Boolean,
            enableAudioTrackPlaybackParams: Boolean,
        ): androidx.media3.exoplayer.audio.AudioSink = tappedSink(context, tap)
    }.setEnableDecoderFallback(true)
