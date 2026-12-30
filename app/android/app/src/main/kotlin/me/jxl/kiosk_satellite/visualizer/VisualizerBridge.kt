package me.jxl.kiosk_satellite.visualizer

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import me.jxl.kiosk.plugins.AudioFrame
import me.jxl.kiosk_satellite.plugins.PluginVisualizerViews

/**
 * Dart's side of the visualizer, on the channel kiosk_satellite/visualizer.
 *
 *  - listen {id, page, bands, fps, waveform, fft, sound}: frames start. The
 *    built-in visualizers get `frame` with [id, FloatArray], a plugin's page
 *    gets `page` with [id, JSON]. The next one waits for Dart's answer, so a
 *    slow device draws fewer frames and never queues them.
 *  - rate {id, fps}, unlisten {id}.
 *  - microphone {on}: whether the room's music counts, set only while the
 *    followed player plays on another speaker and the microphone is held.
 *  - playing: whether a player of this device has its output open, also sent
 *    here as `playing` when it changes. A plugin's player may use none.
 *  - viewStage, viewTrack, viewCover, viewPlaying: for a plugin's own view.
 */
internal class VisualizerBridge(messenger: BinaryMessenger, private val views: PluginVisualizerViews) {
    private val channel = MethodChannel(messenger, "kiosk_satellite/visualizer")
    private val main = Handler(Looper.getMainLooper())
    private val listeners = HashMap<Int, Listening>()
    private val decoder = Executors.newSingleThreadExecutor { Thread(it, "visualizer-cover").apply { isDaemon = true } }

    private class Listening(id: Int, bands: Int, val page: Boolean) {
        lateinit var listener: PlaybackAudio.Listener
        /** A frame is with Dart. */
        @Volatile var waiting = false
        val packed = if (page) FloatArray(0) else FloatArray(HEAD + bands * 2)
        val jsonBuf = if (page) StringBuilder(1024) else null
        val payload = ArrayList<Any?>(2).apply { add(id); add(null) }
        val done = object : MethodChannel.Result {
            override fun success(result: Any?) { waiting = false }
            override fun error(code: String, message: String?, details: Any?) { waiting = false }
            override fun notImplemented() { waiting = false }
        }
    }

    init {
        PlaybackAudio.onPlaying = { on -> main.post { channel.invokeMethod("playing", on) } }
        channel.setMethodCallHandler { call, result ->
            val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
            fun int(name: String, default: Int) = (args[name] as? Number)?.toInt() ?: default
            when (call.method) {
                "listen" -> { listen(int("id", 0), args); result.success(null) }
                "unlisten" -> { unlisten(int("id", 0)); result.success(null) }
                "rate" -> { listeners[int("id", 0)]?.listener?.framesPerSecond = int("fps", 60).coerceIn(10, 60); result.success(null) }
                "playing" -> result.success(PlaybackAudio.playing)
                "microphone" -> { PlaybackAudio.microphone = args["on"] == true; result.success(null) }
                "viewStage" -> { views.setStage(int("view", -1), args); result.success(null) }
                "viewTrack" -> { views.setTrack(int("view", -1), args); result.success(null) }
                "viewPlaying" -> { views.setPlaying(int("view", -1), args["playing"] == true); result.success(null) }
                "viewCover" -> {
                    val view = int("view", -1)
                    val bytes = args["bytes"] as? ByteArray
                    decoder.execute {
                        val cover = bytes?.let(::decode)
                        main.post { views.setCover(view, cover); result.success(null) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun listen(id: Int, args: Map<*, *>) {
        unlisten(id)
        val page = args["page"] == true
        val sound = args["sound"] == true
        val bands = ((args["bands"] as? Number)?.toInt() ?: 64).coerceIn(16, 256)
        val listening = Listening(id, bands, page)
        val listener = PlaybackAudio.Listener(
            bands,
            ((args["fps"] as? Number)?.toInt() ?: 60).coerceIn(10, 60),
            args["waveform"] == true, args["fft"] == true, microphone = true, microphoneSound = sound,
            post = { task -> !listening.waiting && main.post(task) },
            onFrame = { frame ->
                listening.waiting = true
                listening.payload[1] = if (page) {
                    val sb = listening.jsonBuf!!
                    sb.setLength(0)
                    appendJson(sb, frame)
                    sb.toString()
                } else {
                    packInto(frame, listening.packed)
                }
                channel.invokeMethod(if (page) "page" else "frame", listening.payload, listening.done)
            },
        )
        listening.listener = listener
        listeners[id] = listening
        PlaybackAudio.add(listener)
    }

    private fun unlisten(id: Int) { listeners.remove(id)?.let { PlaybackAudio.remove(it.listener) } }

    internal companion object {
        /** Loudness, bass, mid, treble, onset, beat, then the left and right bands. */
        fun packed(f: AudioFrame): FloatArray = packInto(f, FloatArray(HEAD + f.spectrumLeft().size * 2))

        fun packInto(f: AudioFrame, out: FloatArray): FloatArray {
            val bands = f.spectrumLeft().size
            out[0] = f.loudness(); out[1] = f.bass(); out[2] = f.mid(); out[3] = f.treble()
            out[4] = f.onset(); out[5] = if (f.beat()) 1f else 0f
            System.arraycopy(f.spectrumLeft(), 0, out, HEAD, bands)
            System.arraycopy(f.spectrumRight(), 0, out, HEAD + bands, bands)
            return out
        }

        const val HEAD = 6

        /** The frame by its SDK names, without the timestamp of a clock a page cannot read. Built by hand: JSONObject is too slow for 60 a second. */
        fun json(f: AudioFrame): String = StringBuilder(1024).also { appendJson(it, f) }.toString()

        fun appendJson(sb: StringBuilder, f: AudioFrame): Unit = with(sb) {
            append("{\"source\":\"").append(f.source()).append('"')
            append(",\"sampleRate\":").append(f.sampleRate())
            number("gain", f.gain()); number("rmsLeft", f.rmsLeft()); number("rmsRight", f.rmsRight())
            number("peakLeft", f.peakLeft()); number("peakRight", f.peakRight()); number("loudness", f.loudness())
            number("bass", f.bass()); number("mid", f.mid()); number("treble", f.treble())
            number("onset", f.onset()); number("beatPhase", f.beatPhase()); number("bpm", f.bpm())
            append(",\"beat\":").append(f.beat()).append(",\"downbeat\":").append(f.downbeat())
            numbers("spectrumLeft", f.spectrumLeft(), 1000); numbers("spectrumRight", f.spectrumRight(), 1000)
            numbers("waveformLeft", f.waveformLeft(), 10_000); numbers("waveformRight", f.waveformRight(), 10_000)
            numbers("fftLeft", f.fftLeft(), 100_000); numbers("fftRight", f.fftRight(), 100_000)
            append('}')
        }

        private fun StringBuilder.number(name: String, value: Float) {
            append(",\"").append(name).append("\":")
            fixed(value, 1000)
        }

        private fun StringBuilder.numbers(name: String, values: FloatArray, digits: Int) {
            append(",\"").append(name).append("\":[")
            for (i in values.indices) { if (i > 0) append(','); fixed(values[i], digits) }
            append(']')
        }

        /** A decimal with as many places as [digits] has zeros. */
        private fun StringBuilder.fixed(value: Float, digits: Int) {
            if (value.isNaN() || value.isInfinite()) { append('0'); return }
            var whole = Math.round(value.toDouble() * digits)
            if (whole < 0) { append('-'); whole = -whole }
            append(whole / digits)
            var rest = whole % digits
            if (rest == 0L) return
            append('.')
            var place = digits / 10L
            while (rest > 0) { append(rest / place); rest %= place; place /= 10 }
        }

        /** The cover at 1,024 px at most. */
        fun decode(bytes: ByteArray): Bitmap? = try {
            val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, size)
            var sample = 1
            while (maxOf(size.outWidth, size.outHeight) / (sample * 2) >= 1024) sample *= 2
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
        } catch (_: Exception) { null }
    }
}
