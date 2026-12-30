package me.jxl.kiosk_satellite.visualizer

import android.util.Log
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Arrays
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.locks.LockSupport
import kotlin.math.max
import kotlin.math.min
import me.jxl.kiosk.plugins.AudioFrame

/** The last seconds of a player's sound by frame number, at 48 kHz at most. */
internal class SoundRing(rate: Int) {
    /** Frames averaged into one, so high resolution audio is measured like the rest. */
    private val step = max(1, (rate + 47_999) / 48_000)
    val rate = rate / step
    private val size = Integer.highestOneBit(this.rate * 2 - 1) * 2
    private val left = FloatArray(size)
    private val right = FloatArray(size)
    @Volatile var written = 0L; private set
    private var first = 0L
    private var next = -1L
    private var sumLeft = 0f
    private var sumRight = 0f
    private var summed = 0

    /** Frames of [buffer] from its position, the first of which is the stream's frame [frame]. */
    fun put(buffer: ByteBuffer, frame: Long, frames: Int, channels: Int, bytesPerSample: Int) {
        if (frame != next) {
            // The first sound since someone listens, or a jump.
            first = frame / step
            written = first
            summed = 0; sumLeft = 0f; sumRight = 0f
        }
        next = frame + frames
        var at = buffer.position()
        var out = written
        val mask = (size - 1).toLong()
        val dstL = this.left
        val dstR = this.right
        if (step == 1 && bytesPerSample == 2) {
            if (channels == 2) {
                for (i in 0 until frames) {
                    val slot = (out and mask).toInt()
                    dstL[slot] = buffer.getShort(at) * INV_32768
                    dstR[slot] = buffer.getShort(at + 2) * INV_32768
                    at += 4
                    out++
                }
            } else {
                val stride = channels * 2
                for (i in 0 until frames) {
                    val slot = (out and mask).toInt()
                    val s = buffer.getShort(at) * INV_32768
                    dstL[slot] = s
                    dstR[slot] = s
                    at += stride
                    out++
                }
            }
            written = out
            return
        }
        val invStep = 1f / step
        val stride = channels * bytesPerSample
        for (i in 0 until frames) {
            val l: Float
            val r: Float
            if (bytesPerSample == 4) {
                l = buffer.getInt(at) * INV_2147483648
                r = if (channels > 1) buffer.getInt(at + 4) * INV_2147483648 else l
            } else {
                l = buffer.getShort(at) * INV_32768
                r = if (channels > 1) buffer.getShort(at + 2) * INV_32768 else l
            }
            at += stride
            sumLeft += l
            sumRight += r
            if (++summed < step) continue
            val slot = (out and mask).toInt()
            dstL[slot] = sumLeft * invStep
            dstR[slot] = sumRight * invStep
            out++
            summed = 0; sumLeft = 0f; sumRight = 0f
        }
        written = out
    }

    /** The samples that end at the ring's frame [end]. What it does not have reads as silence. */
    fun copy(end: Long, outLeft: FloatArray, outRight: FloatArray) {
        val len = outLeft.size
        val curWritten = written
        // A little past the newest sound reads the newest. Far past it the player ran dry.
        val until = if (end - curWritten > rate / 5) end else min(end, curWritten)
        val from = until - len
        val oldest = max(0L, max(first, curWritten - size + len))
        val validStart = max(from, oldest)
        val validEnd = min(until, curWritten)
        if (validStart >= validEnd) {
            Arrays.fill(outLeft, 0f)
            Arrays.fill(outRight, 0f)
            return
        }
        val headZeros = (validStart - from).toInt()
        if (headZeros > 0) {
            Arrays.fill(outLeft, 0, headZeros, 0f)
            Arrays.fill(outRight, 0, headZeros, 0f)
        }
        val validCount = (validEnd - validStart).toInt()
        val tailStart = headZeros + validCount
        if (tailStart < len) {
            Arrays.fill(outLeft, tailStart, len, 0f)
            Arrays.fill(outRight, tailStart, len, 0f)
        }
        val mask = (size - 1).toLong()
        val startSlot = (validStart and mask).toInt()
        val firstChunk = min(validCount, size - startSlot)
        System.arraycopy(left, startSlot, outLeft, headZeros, firstChunk)
        System.arraycopy(right, startSlot, outRight, headZeros, firstChunk)
        val rest = validCount - firstChunk
        if (rest > 0) {
            System.arraycopy(left, 0, outLeft, headZeros + firstChunk, rest)
            System.arraycopy(right, 0, outRight, headZeros + firstChunk, rest)
        }
    }

    /** This ring's frame number for the player's [frame]. */
    fun frame(frame: Long) = frame / step

    private companion object {
        const val INV_32768 = 1f / 32768f
        const val INV_2147483648 = 1f / 2147483648f
    }
}

/**
 * The music as it is heard, for the visualizer and for plugins. Every
 * NativeAudioOutput (Sendspin, AirPlay and plugin players) hands over what
 * it writes. While someone listens, one thread looks at the sound the
 * speaker has reached and gives each listener a frame. With no listener the
 * players pay one volatile read per write.
 */
object PlaybackAudio {
    private const val TAG = "PlaybackAudio"

    /** A frame drawn now shows about this much later. */
    private const val LEAD_NS = 45_000_000L
    private const val TICK_NS = 16_600_000L
    /** Without a write for this long the player has stopped. */
    private const val STALE_NS = 1_500_000_000L
    private const val MIC_RATE = 16_000

    /** What one listener asked for and where its frames go. */
    class Listener(
        val bands: Int,
        framesPerSecond: Int,
        val waveform: Boolean,
        val fft: Boolean,
        /** Frames from the microphone reach it too. */
        val microphone: Boolean,
        /** The microphone's waveform and FFT reach it, which is as good as its sound. */
        val microphoneSound: Boolean,
        /** Runs the delivery on the listener's own thread. False when it is gone. */
        private val post: (Runnable) -> Boolean,
        private val onFrame: (AudioFrame) -> Unit,
    ) {
        @Volatile var framesPerSecond = framesPerSecond
        private val busy = AtomicBoolean(false)
        private var lastNs = 0L
        private val analysis = Bands(bands)
        private val spectrumLeft = FloatArray(bands)
        private val spectrumRight = FloatArray(bands)
        private val waveLeft = FloatArray(if (waveform) AudioAnalyzer.WAVE else 0)
        private val waveRight = FloatArray(if (waveform) AudioAnalyzer.WAVE else 0)
        private val rawLeft = FloatArray(if (fft) AudioAnalyzer.SIZE / 2 else 0)
        private val rawRight = FloatArray(if (fft) AudioAnalyzer.SIZE / 2 else 0)
        private val values = AudioFrame.Values()
        /** A beat between two of this listener's frames still reaches it. */
        private var beat = false
        private var downbeat = false

        internal fun offer(a: AudioAnalyzer, sounding: Boolean, mic: Boolean, rate: Int, dt: Float, now: Long, tickNs: Long) {
            if (sounding) analysis.update(a.fftLeft, a.fftRight, rate, a.boostDb, dt) else analysis.settle(dt)
            beat = beat || a.beats.beat
            downbeat = downbeat || a.beats.downbeat
            if (now - lastNs < 1_000_000_000L / framesPerSecond - tickNs / 2) return
            if (!busy.compareAndSet(false, true)) return
            lastNs = now
            System.arraycopy(analysis.left, 0, spectrumLeft, 0, bands)
            System.arraycopy(analysis.right, 0, spectrumRight, 0, bands)
            val sound = !mic || microphoneSound
            if (waveform) for (i in waveLeft.indices) {
                val from = AudioAnalyzer.SIZE - AudioAnalyzer.WAVE + i
                waveLeft[i] = if (sound) (a.left[from] * a.gain).coerceIn(-1f, 1f) else 0f
                waveRight[i] = if (sound) (a.right[from] * a.gain).coerceIn(-1f, 1f) else 0f
            }
            if (fft) for (i in rawLeft.indices) {
                rawLeft[i] = if (sound) a.fftLeft[i] * a.gain else 0f
                rawRight[i] = if (sound) a.fftRight[i] * a.gain else 0f
            }
            val v = values
            v.source = if (mic) AudioFrame.MICROPHONE else AudioFrame.PLAYBACK
            v.timestampNanos = now + LEAD_NS
            v.sampleRate = rate
            v.gain = a.gain
            v.rmsLeft = a.rmsLeft; v.rmsRight = a.rmsRight
            v.peakLeft = a.peakLeft; v.peakRight = a.peakRight
            v.loudness = a.loudness
            v.bass = average(0f, 0.14f); v.mid = average(0.14f, 0.6f); v.treble = average(0.6f, 1f)
            v.onset = a.beats.onset; v.beat = beat; v.downbeat = downbeat
            v.beatPhase = a.beats.phase; v.bpm = a.beats.bpm
            v.spectrumLeft = spectrumLeft; v.spectrumRight = spectrumRight
            v.waveformLeft = waveLeft; v.waveformRight = waveRight
            v.fftLeft = rawLeft; v.fftRight = rawRight
            beat = false
            downbeat = false
            val frame = AudioFrame(v)
            val posted = try {
                post(Runnable { try { onFrame(frame) } finally { busy.set(false) } })
            } catch (_: Exception) { false }
            if (!posted) {
                // Tried again with the next look, its beat included.
                beat = frame.beat()
                downbeat = frame.downbeat()
                lastNs = 0L
                busy.set(false)
            }
        }

        private fun average(from: Float, to: Float): Float {
            val a = (from * bands).toInt()
            val b = max(a + 1, (to * bands).toInt())
            var sum = 0f
            for (i in a until b) sum += analysis.left[i] + analysis.right[i]
            return sum / (2 * (b - a))
        }
    }

    /** One player's output, from its start to its release. */
    class Tap internal constructor(
        private val rate: Int,
        private val channels: Int,
        private val bytesPerSample: Int,
        /** Frames the speaker has played, 0 while the clock settles. */
        private val heard: () -> Long,
    ) {
        @Volatile internal var ring: SoundRing? = null
        @Volatile internal var lastWriteNs = 0L

        /** [length] bytes of PCM from [buffer]'s position, starting at the stream's frame [frame]. */
        fun wrote(buffer: ByteBuffer, length: Int, frame: Long) {
            if (listeners.isEmpty()) { if (ring != null) ring = null; return }
            val target = ring ?: SoundRing(rate).also { ring = it }
            val le = if (buffer.order() == ByteOrder.LITTLE_ENDIAN) buffer else buffer.duplicate().order(ByteOrder.LITTLE_ENDIAN)
            target.put(le, frame, length / (channels * bytesPerSample), channels, bytesPerSample)
            lastWriteNs = System.nanoTime()
        }

        /** The ring's frame that sounds in [LEAD_NS]. */
        internal fun position(ring: SoundRing): Long {
            val played = heard()
            // Until the clock settles, what was written about a buffer ago.
            if (played <= 0) return ring.written - ring.rate * 3 / 10
            return ring.frame(played + rate * LEAD_NS / 1_000_000_000L)
        }

        fun close() {
            taps.remove(this)
            ring = null
            onPlaying?.invoke(playing)
        }
    }

    private val taps = CopyOnWriteArrayList<Tap>()
    private val listeners = CopyOnWriteArrayList<Listener>()
    private val lock = Any()
    @Volatile private var thread: Thread? = null

    /** The room's music counts while the player Now Playing follows plays on another speaker. */
    @Volatile var microphone = false
    @Volatile private var micRing: SoundRing? = null
    @Volatile private var micAtNs = 0L

    fun open(rate: Int, channels: Int, bytesPerSample: Int, heard: () -> Long): Tap =
        Tap(rate, channels, bytesPerSample, heard).also { taps.add(it); onPlaying?.invoke(true) }

    /** Told when the first player of this device opens its output and when the last one closes. On any thread. */
    @Volatile var onPlaying: ((Boolean) -> Unit)? = null

    /** Whether a player on this device is playing sound KS can measure. */
    val playing: Boolean get() = taps.isNotEmpty()

    /** 16 kHz mono PCM16 before any cleaning, which would take the music out. On the capture thread. */
    fun offerMicrophone(pcm: ByteArray) {
        if (!microphone || listeners.isEmpty()) { if (micRing != null) micRing = null; return }
        val ring = micRing ?: SoundRing(MIC_RATE).also { micRing = it }
        ring.put(ByteBuffer.wrap(pcm).order(ByteOrder.LITTLE_ENDIAN), ring.written, pcm.size / 2, 1, 2)
        micAtNs = System.nanoTime()
    }

    fun add(listener: Listener) = synchronized(lock) {
        listeners.add(listener)
        if (thread == null) {
            // Assigned before it starts: the loop runs while it is the current one.
            val started = Thread(::run, "visualizer-audio").apply { isDaemon = true }
            thread = started
            started.start()
        }
    }

    fun remove(listener: Listener) = synchronized(lock) {
        listeners.remove(listener)
        if (listeners.isEmpty()) {
            thread?.interrupt()
            thread = null
            micRing = null
        }
    }

    private fun tickNs(): Long {
        var maxFps = 10
        for (listener in listeners) {
            val fps = listener.framesPerSecond
            if (fps > maxFps) maxFps = fps
        }
        return if (maxFps >= 60) TICK_NS else 1_000_000_000L / maxFps
    }

    private fun run() {
        android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_DISPLAY)
        val analyzer = AudioAnalyzer()
        var source: Any? = null
        var last = System.nanoTime()
        var next = last
        while (thread === Thread.currentThread()) {
            val now = System.nanoTime()
            val dt = ((now - last) / 1e9f).coerceIn(0.001f, 0.1f)
            last = now
            val stepNs = tickNs()
            try {
                source = tick(analyzer, source, dt, now, stepNs)
            } catch (e: Exception) {
                Log.w(TAG, "tick failed: $e")
            }
            next = max(next + stepNs, System.nanoTime() + 1_000_000L)
            LockSupport.parkNanos(next - System.nanoTime())
        }
    }

    private fun activeTap(now: Long): Tap? {
        var chosen: Tap? = null
        var latest = Long.MIN_VALUE
        for (candidate in taps) {
            val wroteAt = candidate.lastWriteNs
            if (candidate.ring != null && now - wroteAt < STALE_NS && wroteAt > latest) {
                latest = wroteAt
                chosen = candidate
            }
        }
        return chosen
    }

    private fun tick(a: AudioAnalyzer, before: Any?, dt: Float, now: Long, stepNs: Long): Any? {
        val tap = activeTap(now)
        val ring = tap?.ring
        val micRing = micRing
        val micLive = ring == null && microphone && micRing != null && now - micAtNs < STALE_NS
        val source: Any? = ring ?: if (micLive) micRing else null
        if (source !== before && source != null) a.reset(micLive)
        when {
            ring != null -> {
                ring.copy(tap.position(ring), a.left, a.right)
                a.measure(ring.rate, false, dt)
            }
            micLive -> {
                // Chunks land every 80 ms: read one behind and move along
                // it, so the picture does not step with them.
                val elapsed = min((now - micAtNs) * MIC_RATE / 1_000_000_000L, MIC_CHUNK)
                micRing!!.copy(micRing.written - MIC_CHUNK + elapsed, a.left, a.right)
                a.measure(MIC_RATE, true, dt)
            }
            // At rest nothing is sent, so nothing is drawn.
            a.resting -> return null
            else -> a.settle(dt)
        }
        val rate = ring?.rate ?: if (micLive) MIC_RATE else 48_000
        for (listener in listeners) {
            // Playback alone was asked for: the room is silence.
            val sounding = source != null && (!micLive || listener.microphone)
            if (micLive && !listener.microphone) continue
            listener.offer(a, sounding, micLive, rate, dt, now, stepNs)
        }
        return source
    }

    private const val MIC_CHUNK = 1280L
}
