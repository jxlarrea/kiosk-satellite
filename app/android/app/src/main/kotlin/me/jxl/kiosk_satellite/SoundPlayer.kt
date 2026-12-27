package me.jxl.kiosk_satellite

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.AudioTimestamp
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.media.audiofx.Visualizer
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.util.Log
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.DecoderReuseEvaluation
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import androidx.media3.exoplayer.audio.TeeAudioProcessor
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.LoadEventInfo
import androidx.media3.exoplayer.source.MediaLoadData
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import kotlin.math.abs

/**
 * Native playback for page-delegated sounds (Voice Satellite chimes and
 * TTS): local files the Dart side fetched, or its loopback relay for
 * still-streaming sources, played on paths that honor the user's speaker
 * selection - the things the WebView's audio cannot do (no device routing,
 * autoplay-gated).
 *
 * Short local files play from decoded PCM on a static AudioTrack; streamed
 * sources play on Media3 ExoPlayer, whose in-process pipeline outputs to an
 * app-owned AudioTrack - the kind whose device pin OEM audio policies honor
 * where MediaPlayer's is ignored (issue #93). MediaPlayer remains only for
 * the Bluetooth call route, where the SCO handling lives.
 *
 * Contract: `play {id, source, volume}` starts (`source` is a file path or
 * an http URL; same id replaces), `stop {id}` ends early. A `started {id}`
 * callback fires when audio actually begins, and every sound reports back
 * exactly once via `ended {id, error?}` - completion, failure and stop all
 * funnel through it, so the Dart side can clean up without special cases.
 */
@androidx.annotation.OptIn(UnstableApi::class)
class SoundPlayer(context: Context, messenger: BinaryMessenger) {
    companion object {
        const val CHANNEL = "kiosk_satellite/sound"
        private const val TAG = "SoundPlayer"

        /** Routing re-assert cap per sound, so a platform that keeps
         *  winning cannot ping-pong the route forever. */
        private const val MAX_ROUTING_REASSERTS = 5

        /** Startup and post-rebuffer targets for streamed sounds. TTS wants
         *  first audio fast; ExoPlayer's 2.5s default reads as lag. */
        private const val STREAM_STARTUP_BUFFER_MS = 250
        private const val STREAM_REBUFFER_MS = 500

        /** How long a stream may send nothing before the read fails. A TTS
         *  answer goes quiet while the conversation agent runs a tool. A
         *  stream with no length cannot resume, so a failed read makes
         *  ExoPlayer drop what it has and load again from byte 0, which
         *  plays the answer twice (issue #1323). The source is always the
         *  loopback relay, so this does not measure the network. Longer than
         *  the voice turn's 120 second playback guard, so a turn ends before
         *  this can fire. */
        private const val STREAM_READ_TIMEOUT_MS = 180_000

        /** Cap on how long ExoPlayer.release() may block its caller (the
         *  main thread) waiting for the internal playback thread. */
        private const val RELEASE_TIMEOUT_MS = 50L

        /** How often a playing stream reports its position to the page. */
        private const val PROGRESS_INTERVAL_MS = 250L

        /** Playback errors that mean the decoder, not the sound: worth one
         *  retry on software decoders, which need no vendor codec service. */
        private val DECODER_ERROR_CODES = setOf(
            PlaybackException.ERROR_CODE_DECODER_INIT_FAILED,
            PlaybackException.ERROR_CODE_DECODER_QUERY_FAILED,
            PlaybackException.ERROR_CODE_DECODING_FAILED,
            PlaybackException.ERROR_CODE_DECODING_RESOURCES_RECLAIMED,
        )

        /** Level-tap envelope: per-window decay (50 ms windows, so a pause
         *  of a few seconds re-adapts), the mean amplitude below which a
         *  sound counts as silent rather than normalized up, and the most
         *  gain normalization may apply - full normalization pegs every
         *  syllable at 1.0, which reads as a bar stuck at the top. */
        private const val ENVELOPE_DECAY = 0.98
        private const val ENVELOPE_FLOOR = 0.008
        private const val MAX_LEVEL_BOOST = 5.0
    }

    private val appContext = context.applicationContext
    private val channel = MethodChannel(messenger, CHANNEL)
    private val mainHandler = Handler(Looper.getMainLooper())

    /** Live call-route players by sound id. Channel calls arrive on the
     *  main thread. */
    private val players = mutableMapOf<String, MediaPlayer>()

    /** Live streamed-sound players by sound id, alongside [players]. */
    private val exoPlayers = mutableMapOf<String, ExoPlayer>()

    /**
     * Each sound's own volume, before the assistant fader. Kept so a
     * fader move mid-utterance (the assistant slider, a fixed-volume
     * master change) can re-derive every live player's effective level
     * (issues #62, #79).
     */
    private val baseVolumes = mutableMapOf<String, Float>()

    /**
     * Sounds whose volume is the caller's alone, outside the assistant
     * fader: the notification chime (issue #320), which is neither
     * assistant speech nor media and has a slider of its own.
     */
    private val absoluteVolumes = mutableSetOf<String>()

    /** [baseVolumes] through the assistant fader, unless [id] stands apart. */
    private fun effectiveVolume(id: String): Float {
        val base = baseVolumes[id] ?: 1f
        val gain = if (id in absoluteVolumes) 1f else VolumeController.assistGain
        return PlaybackVolume.level(base, gain, 1f)
    }

    /** [alarm]: the sound plays on the alarm stream and holds its level
     *  ([AlarmStream]) until it finishes. */
    private class PlaybackRequest(val output: AudioDeviceInfo?, val alarm: Boolean)
    private val requests = java.util.concurrent.ConcurrentHashMap<String, PlaybackRequest>()

    /** Media, like everything the kiosk plays: Android puts the master on it. */
    private val mediaAttributes: AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
        .build()

    /**
     * The alarm stream, for a notification sound set to ignore the master
     * volume (issue #1929). Android keeps that stream's level apart from
     * the media volume and plays it with the media stream muted.
     */
    private val alarmAttributes: AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_ALARM)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()

    /** Per-sound level taps, feeding the page's reactive bar. */
    private val visualizers = mutableMapOf<String, Visualizer>()

    /** Sounds whose SCO link this player brought up itself (call-route
     *  output selected while the mic does not hold the link). */
    private val scoOwnedSounds = mutableSetOf<String>()

    /** Routing re-asserts done per live sound, against [MAX_ROUTING_REASSERTS].
     *  Mutated only on the main thread (the listeners land on [mainHandler]). */
    private val routingReasserts = mutableMapOf<String, Int>()

    /**
     * Decoding and clip playback, off the main thread.
     *
     * Nothing here may run on the main thread: the dashboard's WebView
     * renders on it, and holding it is what the whole clip path exists to
     * avoid. Everything that talks to Dart is posted back to [mainHandler].
     */
    private val worker = HandlerThread("ks-sound").apply { start() }
    private val workerHandler = Handler(worker.looper)

    /** Live clip playbacks by sound id, alongside [players]. */
    private val tracks = mutableMapOf<String, AudioTrack>()

    /** What each clip and stream plays, for the software echo canceller. */
    private val clipTaps = java.util.concurrent.ConcurrentHashMap<String, TrackTap>()
    private val streamTaps = java.util.concurrent.ConcurrentHashMap<String, SinkTap>()

    private fun tapGain(id: String) {
        val e = effectiveVolume(id)
        clipTaps[id]?.gain = e
        streamTaps[id]?.gain = e
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "duration" -> {
                    val source = call.argument<String>("source") ?: ""
                    workerHandler.post {
                        val reader = MediaMetadataRetriever()
                        val seconds = try {
                            reader.setDataSource(source)
                            reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                                ?.toDoubleOrNull()?.div(1000.0)
                        } catch (_: Exception) {
                            null
                        } finally {
                            try { reader.release() } catch (_: Exception) {}
                        }
                        mainHandler.post { result.success(seconds) }
                    }
                }
                "play", "playDiagnostic" -> result.success(
                    play(
                        call.argument<String>("id") ?: "",
                        call.argument<String>("source") ?: "",
                        call.argument<Double>("volume") ?: 1.0,
                        call.argument<Boolean>("absolute") ?: false,
                        call.method == "play" && (call.argument<Boolean>("alarm") ?: false),
                        if (call.method == "playDiagnostic")
                            call.argument<String>("exoDecoder") ?: "default" else null,
                    ),
                )
                "stop" -> {
                    val id = call.argument<String>("id") ?: ""
                    // Whichever path it took; only one of these does anything.
                    finish(id, null)
                    result.success(true)
                }
                "setVolume" -> {
                    val id = call.argument<String>("id") ?: ""
                    val v = (call.argument<Double>("volume") ?: 1.0)
                        .toFloat().coerceIn(0f, 1f)
                    players[id]?.let {
                        baseVolumes[id] = v
                        val e = effectiveVolume(id)
                        try { it.setVolume(e, e) } catch (_: IllegalStateException) {}
                    }
                    exoPlayers[id]?.let {
                        baseVolumes[id] = v
                        it.volume = effectiveVolume(id)
                    }
                    synchronized(tracks) { tracks[id] }?.let {
                        baseVolumes[id] = v
                        try { it.setVolume(effectiveVolume(id)) } catch (_: Exception) {}
                    }
                    tapGain(id)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        // A fader moved mid-utterance - the assistant slider, or a
        // fixed-volume master change - and must reach the sound already
        // playing.
        VolumeController.addListener {
            for ((id, mp) in players) {
                val e = effectiveVolume(id)
                try { mp.setVolume(e, e) } catch (_: IllegalStateException) {}
            }
            for ((id, exo) in exoPlayers) {
                exo.volume = effectiveVolume(id)
            }
            val live = synchronized(tracks) { tracks.toMap() }
            for ((id, track) in live) {
                try { track.setVolume(effectiveVolume(id)) } catch (_: Exception) {}
            }
            for (id in clipTaps.keys + streamTaps.keys) tapGain(id)
        }
    }

    private fun play(
        id: String,
        source: String,
        volume: Double,
        absolute: Boolean = false,
        alarmStream: Boolean = false,
        exoDecoder: String? = null,
    ): Boolean {
        if (id.isEmpty() || source.isEmpty()) return false
        if (exoDecoder != null && exoDecoder !in setOf("default", "software")) return false
        // Same id twice = replace: the page re-firing a chime wants the new
        // one, not two overlapped copies.
        val target = AudioRouting.currentOutput()
        finish(id, null)
        val callRouteWanted =
            target != null && target.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO
        // The Bluetooth call route only carries communication audio, so a
        // sound bound for it stays off the alarm stream. So does every
        // sound on a device whose streams share one volume.
        val alarm = alarmStream && !callRouteWanted && AlarmStream.apart(appContext)
        val request = PlaybackRequest(target, alarm)
        requests[id] = request
        val v = volume.toFloat().coerceIn(0f, 1f)
        baseVolumes[id] = v
        // On the alarm stream the volume is the caller's alone too: the
        // assistant fader is a share of the media volume.
        if (absolute || alarm) absoluteVolumes.add(id) else absoluteVolumes.remove(id)
        if (alarm) AlarmStream.sound(appContext, id)
        if (exoDecoder != null) {
            if (callRouteWanted) {
                finish(id, "ExoPlayer diagnostic replay is unavailable on the Bluetooth call route")
                return false
            }
            return playWithExo(
                id, source, target,
                softwareDecoders = exoDecoder == "software",
                diagnosticReplay = true,
            )
        }
        // The call route stays on MediaPlayer, where the SCO handling
        // already lives. A short local file plays from decoded PCM: no
        // codec spin-up, no teardown, and none of it on this thread.
        // Everything else - streamed TTS above all - goes to ExoPlayer.
        if (callRouteWanted) return playWithMediaPlayer(id, source, target)
        if (!source.startsWith("http")) {
            workerHandler.post { startClip(id, source, target, request) }
            return true
        }
        return playWithExo(id, source, target)
    }

    /**
     * The general path: anything streamed, long, or bound for the call
     * route. Reads its volume from [baseVolumes], which the caller has
     * already set, so the clip path can fall back into it unchanged.
     */
    private fun playWithMediaPlayer(
        id: String,
        source: String,
        target: AudioDeviceInfo?,
    ): Boolean {
        // The Bluetooth CALL route only carries communication audio: a
        // media-usage stream pinned to it plays into nothing (and while the
        // link is up, the same headset's A2DP profile is suspended, so the
        // call route is the ONLY way to be heard there). Play call-route
        // sounds as communication audio; everything else stays media.
        val callRoute =
            target != null && target.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO
        val mp = MediaPlayer()
        players[id] = mp
        return try {
            mp.setAudioAttributes(
                if (callRoute) AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()
                else mediaAttributes,
            )
            if (callRoute) ensureScoLink(id, target!!)
            mp.setDataSource(source)
            val e = effectiveVolume(id)
            mp.setVolume(e, e)
            mp.setOnPreparedListener { player ->
                if (players[id] !== player) return@setOnPreparedListener
                if (Build.VERSION.SDK_INT >= 28) {
                    target?.let {
                        player.preferredDevice = it
                        enforceRouting(id, player)
                    }
                }
                player.start()
                // The page times stop-word arming and its speaking UI off
                // real audio start, not off the play call.
                channel.invokeMethod("started", mapOf("id" to id))
                startLevelCapture(id, player)
                reportProgress(id) {
                    val live = players[id]
                    if (live !== player) null
                    else live.currentPosition.toLong() to live.duration.toLong()
                }
            }
            mp.setOnCompletionListener { if (players[id] === it) finish(id, null) }
            mp.setOnErrorListener { player, what, extra ->
                if (players[id] === player) finish(id, "MediaPlayer error $what/$extra")
                true
            }
            mp.prepareAsync()
            true
        } catch (e: Exception) {
            Log.w(TAG, "play($id) failed: ${e.message}")
            finish(id, e.message ?: "play failed")
            false
        }
    }

    /**
     * Play a decoded clip on the worker thread.
     *
     * Falls back to a MediaPlayer when the file is not one [SoundClips] can
     * hold - a long download, or something it could not decode - so the
     * caller never has to know which path a sound took.
     */
    private fun startClip(id: String, source: String, target: AudioDeviceInfo?, request: PlaybackRequest) {
        if (requests[id] !== request) return
        val clip = SoundClips.get(source)
        if (requests[id] !== request) return
        if (clip == null) {
            mainHandler.post { if (requests[id] === request) playWithExo(id, source, target) }
            return
        }
        val channelMask = if (clip.channels >= 2) {
            AudioFormat.CHANNEL_OUT_STEREO
        } else {
            AudioFormat.CHANNEL_OUT_MONO
        }
        val track = try {
            AudioTrack.Builder()
                .setAudioAttributes(if (request.alarm) alarmAttributes else mediaAttributes)
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(clip.sampleRate)
                        .setChannelMask(channelMask)
                        .build(),
                )
                // The whole clip lives in the track: one write, then play. A
                // streaming track rather than a static one: a static track's
                // playback head starts the echo canceller's reference off by
                // a varying 60 to 140 ms until its first timestamp, where a
                // streaming one is steady (measured on a Galaxy Tab S8).
                .setTransferMode(AudioTrack.MODE_STREAM)
                .setBufferSizeInBytes(clip.pcm.size)
                .build()
        } catch (e: Exception) {
            Log.w(TAG, "clip track failed for $id: ${e.message}")
            mainHandler.post { if (requests[id] === request) playWithExo(id, source, target) }
            return
        }
        try {
            // Pin before the write. A pin rebuilds the track, and a rebuilt
            // streaming track starts empty, so a clip written first is lost
            // and the chime plays silence (issue #868).
            // Some builds (Android 11 on the Echo Show 5) only mark the track
            // invalid here and rebuild it on the write's first buffer
            // request, which drops the whole clip (issue #1035). Reading the
            // position rebuilds it now, while it is still empty.
            if (Build.VERSION.SDK_INT >= 28) {
                target?.let {
                    track.preferredDevice = it
                    enforceRouting(id, track)
                    track.playbackHeadPosition
                }
            }
            // No lead-in for a chime (see LeadInProcessor): a chime is short,
            // what follows it places itself, and a chime that starts late
            // is what the user notices.
            // Equalized into a copy, since the decoded clip is kept for
            // the next time: the track and the tap get the same samples.
            val channels = if (clip.channels >= 2) 2 else 1
            val equalizer = Equalizer.Stream(clip.sampleRate, channels)
            val pcm = if (equalizer.idle()) {
                clip.pcm
            } else {
                clip.pcm.copyOf().also { equalizer.process(it, 0, it.size) }
            }
            track.write(pcm, 0, pcm.size)
            track.setVolume(effectiveVolume(id))
            clipTaps.remove(id)?.close()
            clipTaps[id] = TrackTap(track, clip.sampleRate, channels, staticClip = true).also {
                it.gain = effectiveVolume(id)
                it.wrote(pcm, 0, pcm.size)
            }
            synchronized(tracks) {
                if (requests[id] !== request) {
                    track.release()
                    return
                }
                tracks[id] = track
                track.play()
            }
        } catch (e: Exception) {
            Log.w(TAG, "clip play failed for $id: ${e.message}")
            synchronized(tracks) { if (tracks[id] === track) tracks.remove(id) }
            try { track.release() } catch (_: Exception) {}
            mainHandler.post { if (requests[id] === request) playWithExo(id, source, target) }
            return
        }
        mainHandler.post {
            if (requests[id] === request) channel.invokeMethod("started", mapOf("id" to id))
        }
        emitClipLevels(id, clip, request)
        awaitClipDrain(id, track, clip, request)
    }

    private fun awaitClipDrain(id: String, track: AudioTrack, clip: SoundClips.Clip, request: PlaybackRequest) {
        val beganNs = System.nanoTime()
        val timeoutNs = beganNs + (clip.durationMs + 5000L) * 1_000_000L
        val drain = ClipDrain(clip.frames.toLong(), clip.sampleRate)
        val timestamp = AudioTimestamp()
        // The playback head precedes the speaker on buffered output paths.
        // Use the driver's latency only when presentation timestamps fail.
        val latencyNs = runCatching {
            (AudioTrack::class.java.getMethod("getLatency").invoke(track) as Int)
                .coerceIn(20, 2000).toLong() * 1_000_000L
        }.getOrDefault(500_000_000L)
        val poll = object : Runnable {
            override fun run() {
                if (requests[id] !== request) return
                val now = System.nanoTime()
                val head = runCatching { track.playbackHeadPosition.toLong() and 0xffff_ffffL }.getOrDefault(0L)
                val valid = runCatching { track.getTimestamp(timestamp) }.getOrDefault(false) &&
                    timestamp.nanoTime >= beganNs - 100_000_000L
                val done = drain.complete(now, head,
                    if (valid) timestamp.framePosition else null,
                    if (valid) timestamp.nanoTime else null, latencyNs)
                if (done || now >= timeoutNs) {
                    Log.d(TAG, "clip drain $id: elapsed=${(now - beganNs) / 1_000_000}ms duration=${clip.durationMs}ms head=$head frames=${clip.frames} timestamp=$valid")
                    mainHandler.post {
                        if (requests[id] === request) finish(id,
                            if (done) null else "AudioTrack playback did not finish")
                    }
                } else workerHandler.postDelayed(this, 25)
            }
        }
        workerHandler.postDelayed(poll, clip.durationMs.toLong())
    }

    /**
     * Streamed playback on Media3 ExoPlayer. Its whole pipeline runs in
     * this process, so the output is an app-owned AudioTrack: the kind of
     * track whose device pin OEM audio policies honor where MediaPlayer's
     * is ignored, and the sink re-applies the pin to every track it
     * rebuilds mid-stream (format change, sink error). A TeeAudioProcessor
     * taps the decoded PCM for the page's reactive bar, replacing the
     * Visualizer and its RECORD_AUDIO dependency for these sounds.
     */
    private fun playWithExo(
        id: String,
        source: String,
        target: AudioDeviceInfo?,
        softwareDecoders: Boolean = false,
        diagnosticReplay: Boolean = false,
    ): Boolean {
        return try {
            val diagnostics = ExoDiagnostics()
            val player = ExoPlayer.Builder(
                appContext, exoRenderersFactory(id, softwareDecoders, diagnosticReplay, diagnostics),
            )
                // Media3's default HTTP stack announces itself, not the app;
                // a Home Assistant access log should name the kiosk that
                // pulled the TTS clip. A WAV streamed with no length takes
                // its duration from the audio, not the header (issue #1030).
                .setMediaSourceFactory(
                    DefaultMediaSourceFactory(
                        DefaultDataSource.Factory(
                            appContext,
                            DefaultHttpDataSource.Factory()
                                .setUserAgent(AppIdentity.userAgent)
                                .setReadTimeoutMs(STREAM_READ_TIMEOUT_MS),
                        ),
                        StreamedWavExtractorsFactory(),
                    ),
                )
                .setLoadControl(
                    DefaultLoadControl.Builder()
                        .setBufferDurationsMs(
                            DefaultLoadControl.DEFAULT_MIN_BUFFER_MS,
                            DefaultLoadControl.DEFAULT_MAX_BUFFER_MS,
                            STREAM_STARTUP_BUFFER_MS,
                            STREAM_REBUFFER_MS,
                        )
                        .build(),
                )
                // release() waits synchronously on the internal playback
                // thread up to this long. The default 500ms is a real main-
                // thread stall on slow codec teardown (measured on the Echo
                // Show's MediaTek HAL); these are one-shot TTS/chime sounds,
                // so let the teardown finish in the background instead of
                // holding the thread that draws the dashboard.
                .setReleaseTimeoutMs(RELEASE_TIMEOUT_MS)
                .build()
            exoPlayers[id] = player
            val alarm = requests[id]?.alarm == true
            player.setAudioAttributes(
                androidx.media3.common.AudioAttributes.Builder()
                    .setUsage(if (alarm) C.USAGE_ALARM else C.USAGE_MEDIA)
                    .setContentType(
                        if (alarm) C.AUDIO_CONTENT_TYPE_SONIFICATION else C.AUDIO_CONTENT_TYPE_MUSIC,
                    )
                    .build(),
                /* handleAudioFocus = */ false,
            )
            target?.let { player.setPreferredAudioDevice(it) }
            player.volume = effectiveVolume(id)
            diagnostic(id, "ExoPlayer prepare software=$softwareDecoders replay=$diagnosticReplay " +
                "output=${target?.type}")
            player.addAnalyticsListener(object : AnalyticsListener {
                override fun onAudioDecoderInitialized(
                    eventTime: AnalyticsListener.EventTime,
                    decoderName: String,
                    initializedTimestampMs: Long,
                    initializationDurationMs: Long,
                ) {
                    diagnostics.decoder = decoderName
                    diagnostic(id, "decoder=$decoderName initialized=${initializationDurationMs}ms")
                }

                override fun onAudioInputFormatChanged(
                    eventTime: AnalyticsListener.EventTime,
                    format: Format,
                    decoderReuseEvaluation: DecoderReuseEvaluation?,
                ) {
                    diagnostic(id, "format=${format.sampleMimeType} rate=${format.sampleRate} " +
                        "channels=${format.channelCount} delay=${format.encoderDelay} padding=${format.encoderPadding}")
                }

                override fun onAudioPositionAdvancing(
                    eventTime: AnalyticsListener.EventTime,
                    playoutStartSystemTimeMs: Long,
                ) {
                    diagnostics.positionAdvanced = true
                    diagnostic(id, "audio position advancing")
                }

                override fun onLoadCompleted(
                    eventTime: AnalyticsListener.EventTime,
                    loadEventInfo: LoadEventInfo,
                    mediaLoadData: MediaLoadData,
                ) {
                    diagnostics.loadCompleted = true
                    diagnostic(id, "player load complete bytes=${loadEventInfo.bytesLoaded} " +
                        "elapsed=${loadEventInfo.loadDurationMs}ms")
                }

                override fun onAudioUnderrun(
                    eventTime: AnalyticsListener.EventTime,
                    bufferSize: Int,
                    bufferSizeMs: Long,
                    elapsedSinceLastFeedMs: Long,
                ) {
                    // One report per player keeps a broken track from filling App Logs.
                    if (!diagnostics.underrun) {
                        diagnostics.underrun = true
                        diagnostic(id, "audio underrun buffer=$bufferSize " +
                            "lastFeed=${elapsedSinceLastFeedMs}ms")
                    }
                }
            })
            player.addListener(object : Player.Listener {
                private var reported = false
                override fun onIsPlayingChanged(isPlaying: Boolean) {
                    if (!isPlaying || reported) return
                    if (exoPlayers[id] !== player) return
                    reported = true
                    // This is the player's playing state. Position advancement
                    // is logged separately and neither proves audible output.
                    diagnostic(id, "player isPlaying=true")
                    channel.invokeMethod("started", mapOf("id" to id))
                    scheduleRoutingKicks(id, player)
                    reportProgress(id) {
                        if (exoPlayers[id] !== player) null
                        else player.currentPosition to player.duration
                    }
                }

                override fun onPlaybackStateChanged(state: Int) {
                    diagnostic(id, "player state=$state position=${player.currentPosition}ms " +
                        "buffered=${player.bufferedPosition}ms duration=${player.duration}ms")
                    if (state == Player.STATE_ENDED && exoPlayers[id] === player) {
                        finish(id, null)
                    }
                }

                override fun onPlayerError(error: PlaybackException) {
                    if (exoPlayers[id] !== player) return
                    // The same timeout code covers stalled playback, buffering
                    // and teardown. Keep the cause in the page's diagnostic log.
                    val causes = generateSequence(error.cause) { it.cause }
                        .take(4)
                        .joinToString(" <- ") { "${it.javaClass.simpleName}: ${it.message}" }
                    val description = if (causes.isEmpty()) error.errorCodeName
                        else "${error.errorCodeName}: $causes"
                    val progress = "position=${player.currentPosition}ms " +
                        "buffered=${player.bufferedPosition}ms duration=${player.duration}ms " +
                        diagnostics.summary()
                    Log.w(
                        TAG,
                        "sound $id failed: $description ($progress output=${target?.type})",
                        error,
                    )
                    // A vendor codec service can be crashed outright (issue
                    // #234's MediaTek HAL: every hardware MP3 decode dies
                    // with DEAD_OBJECT). Software decoders run in-process
                    // and keep working - retry the sound on them once.
                    if (!diagnosticReplay && !softwareDecoders && error.errorCode in DECODER_ERROR_CODES) {
                        Log.w(
                            TAG,
                            "sound $id decoder failed (${error.errorCodeName}); " +
                                "retrying with software decoders",
                        )
                        exoPlayers.remove(id)
                        try { player.release() } catch (_: Exception) {}
                        // Re-resolved: the original AudioDeviceInfo may be stale.
                        playWithExo(
                            id, source, AudioRouting.currentOutput(),
                            softwareDecoders = true,
                        )
                        return
                    }
                    finish(id, "$description ($progress)")
                }
            })
            player.setMediaItem(MediaItem.fromUri(source))
            player.prepare()
            player.playWhenReady = true
            true
        } catch (e: Exception) {
            Log.w(TAG, "exo play($id) failed: ${e.message}")
            finish(id, e.message ?: "play failed")
            false
        }
    }

    /**
     * Reports a playing stream's position and duration (ms) to the page
     * every [PROGRESS_INTERVAL_MS] until [read] returns null (the sound is
     * over or replaced), so it can pace what it shows to what is heard. A
     * streamed TTS answer has no duration until all of it has arrived: -1.
     */
    private fun reportProgress(id: String, read: () -> Pair<Long, Long>?) {
        mainHandler.post(object : Runnable {
            override fun run() {
                val (position, duration) = read() ?: return
                channel.invokeMethod(
                    "progress",
                    mapOf(
                        "id" to id,
                        "position" to position,
                        "duration" to if (duration == C.TIME_UNSET || duration <= 0) -1L else duration,
                    ),
                )
                mainHandler.postDelayed(this, PROGRESS_INTERVAL_MS)
            }
        })
    }

    /**
     * Some policies shove a fresh track onto their own preferred device
     * right around playback start (issue #93's Lenovo does it to every
     * sound). Re-setting the preference on the live sink re-issues the pin
     * on the actual AudioTrack, which is exactly the nudge that pulled clip
     * tracks back. Re-resolved per kick: device ids are transient.
     */
    private fun scheduleRoutingKicks(id: String, player: ExoPlayer) {
        for (delay in longArrayOf(300, 1200)) {
            mainHandler.postDelayed({
                if (exoPlayers[id] !== player) return@postDelayed
                val selected = AudioRouting.currentOutput() ?: return@postDelayed
                player.setPreferredAudioDevice(selected)
            }, delay)
        }
    }

    /** An audio-only renderers factory whose sink taps decoded PCM for the
     *  page's reactive bar. One per sound: the tap closure carries the id.
     *  With [softwareDecoders], only software codecs are eligible - the
     *  retry path for a crashed vendor codec service (issue #234). */
    private fun exoRenderersFactory(
        id: String,
        softwareDecoders: Boolean,
        diagnosticReplay: Boolean,
        diagnostics: ExoDiagnostics,
    ): DefaultRenderersFactory {
        val echoTap = SinkTap().also {
            it.gain = effectiveVolume(id)
            streamTaps.put(id, it)?.close()
        }
        return object : DefaultRenderersFactory(appContext) {
            override fun buildAudioSink(
                context: Context,
                enableFloatOutput: Boolean,
                enableAudioTrackPlaybackParams: Boolean,
            ): AudioSink = object : ForwardingAudioSink(
                tappedSink(
                    context,
                    echoTap,
                    FrameAlignedAudioProcessor { bytes ->
                        diagnostics.incompletePcmBytes += bytes
                        diagnostic(id, "discarded incomplete final PCM frame bytes=$bytes")
                    },
                    levelTap(id),
                ),
            ) {
                override fun playToEndOfStream() {
                    if (!diagnostics.sinkEosRequested) {
                        diagnostics.sinkEosRequested = true
                        diagnostic(id, "renderer requested sink end of stream")
                    }
                    super.playToEndOfStream()
                }

                override fun isEnded(): Boolean {
                    val ended = super.isEnded()
                    if (ended && diagnostics.sinkEosRequested && !diagnostics.sinkEnded) {
                        diagnostics.sinkEnded = true
                        diagnostic(id, "audio sink ended")
                    }
                    return ended
                }
            }
        }.apply {
            setEnableDecoderFallback(true)
            if (softwareDecoders) setMediaCodecSelector(
                if (diagnosticReplay) MediaCodecSelector { mime, secure, tunneling ->
                    MediaCodecSelector.DEFAULT.getDecoderInfos(mime, secure, tunneling)
                        .filter { it.softwareOnly }
                } else softwareCodecSelector,
            )
        }
    }

    private class ExoDiagnostics {
        var decoder = "unknown"
        var loadCompleted = false
        var positionAdvanced = false
        var underrun = false
        @Volatile var sinkEosRequested = false
        @Volatile var sinkEnded = false
        @Volatile var incompletePcmBytes = 0

        fun summary(): String = "decoder=$decoder loadComplete=$loadCompleted " +
            "positionAdvanced=$positionAdvanced sinkEos=$sinkEosRequested sinkEnded=$sinkEnded " +
            "incompletePcmBytes=$incompletePcmBytes"
    }

    private fun diagnostic(id: String, message: String) {
        Log.d(TAG, "sound $id: $message")
        if (Looper.myLooper() == Looper.getMainLooper()) {
            channel.invokeMethod("diagnostic", mapOf("id" to id, "message" to message))
        } else {
            mainHandler.post {
                channel.invokeMethod("diagnostic", mapOf("id" to id, "message" to message))
            }
        }
    }

    /** [MediaCodecSelector.DEFAULT] narrowed to software decoders, which
     *  need no vendor codec service. Empty results fall back to the full
     *  list: a mime only a hardware decoder handles keeps its one chance. */
    private val softwareCodecSelector =
        MediaCodecSelector { mimeType, requiresSecureDecoder, requiresTunnelingDecoder ->
            val all = MediaCodecSelector.DEFAULT.getDecoderInfos(
                mimeType, requiresSecureDecoder, requiresTunnelingDecoder,
            )
            val software = all.filter { it.softwareOnly }
            software.ifEmpty { all }
        }

    /**
     * Levels per [SoundClips.LEVEL_WINDOW_MS] of the PCM flowing into the
     * sink, for the page's reactive bar. Each window's mean |amplitude| is
     * reported relative to a slowly decaying envelope of the sound's own
     * recent peaks, not as an absolute: the Visualizer this replaces
     * normalized its waveform toward full scale, and the bar is tuned for
     * that look - raw speech PCM averages a tenth of full scale and would
     * barely move it.
     *
     * The tap sees PCM as it enters the sink, which runs a track buffer
     * ahead of the speaker (and the whole startup burst arrives at once),
     * so emissions are scheduled on the stream's own clock: window k of a
     * sound is posted at first-audio time plus k windows, which is when
     * that audio is actually heard. A rebuffer would drift the remainder;
     * for one TTS utterance on a LAN that trade is fine.
     */
    private fun levelTap(id: String): TeeAudioProcessor =
        TeeAudioProcessor(object : TeeAudioProcessor.AudioBufferSink {
            private var sampleRate = 44100
            private var channels = 2
            private var pcm16 = true
            private var sum = 0L
            private var count = 0
            private var envelope = 0.0
            private var streamStartUptime = 0L
            private var windowsEmitted = 0L
            private var lastSent = -1.0

            override fun flush(sampleRate: Int, channelCount: Int, encoding: Int) {
                this.sampleRate = sampleRate
                this.channels = channelCount
                pcm16 = encoding == C.ENCODING_PCM_16BIT
                sum = 0
                count = 0
                streamStartUptime = 0
                windowsEmitted = 0
                lastSent = -1.0
            }

            override fun handleBuffer(buffer: ByteBuffer) {
                if (!pcm16) return
                val window = sampleRate * channels * SoundClips.LEVEL_WINDOW_MS / 1000
                var i = buffer.position()
                val limit = buffer.limit()
                while (i + 1 < limit) {
                    val s = (
                        (buffer.get(i + 1).toInt() shl 8) or
                            (buffer.get(i).toInt() and 0xFF)
                        ).toShort().toInt()
                    sum += abs(s)
                    count++
                    if (count >= window) {
                        val mean = sum.toDouble() / count / 32768.0
                        sum = 0
                        count = 0
                        envelope = maxOf(envelope * ENVELOPE_DECAY, mean)
                        val gain =
                            minOf(MAX_LEVEL_BOOST, 1.0 / maxOf(envelope, ENVELOPE_FLOOR))
                        val level = (mean * gain).coerceIn(0.0, 1.0)
                        if (streamStartUptime == 0L) {
                            streamStartUptime = android.os.SystemClock.uptimeMillis()
                        }
                        val due = streamStartUptime +
                            windowsEmitted * SoundClips.LEVEL_WINDOW_MS
                        windowsEmitted++
                        // Near-identical consecutive levels are visual no-ops
                        // (the page quantizes to 0.05 steps); skip the bridge
                        // round-trip for them, like the Visualizer path does.
                        if (abs(level - lastSent) < 0.008) {
                            i += 2
                            continue
                        }
                        lastSent = level
                        mainHandler.postAtTime({
                            if (exoPlayers.containsKey(id)) {
                                channel.invokeMethod(
                                    "level",
                                    mapOf("id" to id, "level" to level),
                                )
                            }
                        }, due)
                    }
                    i += 2
                }
            }
        })

    /**
     * Walk the clip's precomputed envelope in step with playback, so the
     * page's reactive bar moves for a clip exactly as it does for anything
     * else. No Visualizer, which means no RECORD_AUDIO and no per-sound
     * effect attach.
     */
    private fun emitClipLevels(id: String, clip: SoundClips.Clip, request: PlaybackRequest) {
        val step = SoundClips.LEVEL_WINDOW_MS.toLong()
        var lastSent = -1f
        for ((i, level) in clip.levels.withIndex()) {
            // Near-identical consecutive levels are visual no-ops (the page
            // quantizes to 0.05 steps); don't schedule a bridge round-trip
            // for them.
            if (abs(level - lastSent) < 0.008f) continue
            lastSent = level
            workerHandler.postDelayed({
                val live = requests[id] === request && synchronized(tracks) { tracks.containsKey(id) }
                if (!live) return@postDelayed
                mainHandler.post {
                    channel.invokeMethod(
                        "level",
                        mapOf("id" to id, "level" to level.toDouble()),
                    )
                }
            }, i * step)
        }
    }

    /** Stop and release a detached clip on the audio worker. */
    private fun releaseTrack(track: AudioTrack) {
        try {
            track.pause()
            track.flush()
            track.stop()
        } catch (_: Exception) {
        }
        try {
            track.release()
        } catch (_: Exception) {
        }
    }

    /**
     * Stream playback levels to the page at the capture rate (<= 20 Hz) so
     * its reactive bar can animate to audio it never touches. The measure is
     * mean |amplitude| normalized 0..1, matching what the page's analyser
     * computes from getByteTimeDomainData for element playback. Best-effort:
     * Visualizer needs RECORD_AUDIO and an OEM that implements it - without
     * either the sound still plays, the bar just stays dark.
     */
    private fun startLevelCapture(id: String, mp: MediaPlayer) {
        try {
            val vis = Visualizer(mp.audioSessionId)
            vis.captureSize = Visualizer.getCaptureSizeRange()[0]
            var last = -1f
            vis.setDataCaptureListener(
                object : Visualizer.OnDataCaptureListener {
                    override fun onWaveFormDataCapture(
                        v: Visualizer,
                        waveform: ByteArray,
                        samplingRate: Int,
                    ) {
                        var sum = 0
                        for (b in waveform) sum += abs((b.toInt() and 0xFF) - 128)
                        val level = sum.toFloat() / waveform.size / 128f
                        // Near-identical consecutive levels are visual no-ops;
                        // skip the bridge round-trip for them.
                        if (abs(level - last) < 0.008f) return
                        last = level
                        mainHandler.post {
                            if (players[id] != null) {
                                channel.invokeMethod(
                                    "level",
                                    mapOf("id" to id, "level" to level.toDouble()),
                                )
                            }
                        }
                    }

                    override fun onFftDataCapture(
                        v: Visualizer,
                        fft: ByteArray,
                        samplingRate: Int,
                    ) {}
                },
                minOf(Visualizer.getMaxCaptureRate(), 20000),
                true,
                false,
            )
            vis.enabled = true
            visualizers[id] = vis
        } catch (e: Exception) {
            Log.w(TAG, "level capture unavailable: ${e.message}")
        }
    }

    /**
     * Watch a live player's actual route and pull it back when the platform
     * moves it off the selected output. Some builds invalidate and rebuild a
     * track mid-start (a "dead IAudioTrack" restore, seen on Lenovo when the
     * voice_communication capture on the USB card closes just as TTS begins),
     * and the rebuilt track follows default routing - the USB device - instead
     * of the pin (issue #93). The selector is re-resolved on every kick
     * because the reroute that caused it can re-enumerate device ids, which
     * would make the originally pinned AudioDeviceInfo stale.
     */
    private fun enforceRouting(id: String, router: android.media.AudioRouting) {
        if (Build.VERSION.SDK_INT < 28) return
        router.addOnRoutingChangedListener(
            android.media.AudioRouting.OnRoutingChangedListener { r ->
                val live = players.containsKey(id) ||
                    synchronized(tracks) { tracks.containsKey(id) }
                if (!live) return@OnRoutingChangedListener
                val selected = AudioRouting.currentOutput()
                    ?: return@OnRoutingChangedListener
                val routed = r.routedDevice ?: return@OnRoutingChangedListener
                if (routed.type == selected.type && routed.address == selected.address) {
                    return@OnRoutingChangedListener
                }
                val tries = routingReasserts[id] ?: 0
                if (tries >= MAX_ROUTING_REASSERTS) return@OnRoutingChangedListener
                routingReasserts[id] = tries + 1
                Log.w(
                    TAG,
                    "sound $id rerouted to ${routed.productName} (type ${routed.type}); " +
                        "re-pinning to ${selected.productName} (type ${selected.type}) " +
                        "[${tries + 1}/$MAX_ROUTING_REASSERTS]",
                )
                try {
                    if (!r.setPreferredDevice(selected)) {
                        Log.w(TAG, "re-pin rejected for $id (setPreferredDevice=false)")
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "re-pin failed for $id: ${e.message}")
                }
            },
            mainHandler,
        )
    }

    /**
     * A call-route sound needs the SCO link up. When a Bluetooth mic is
     * selected the mic already holds it for the life of capture; otherwise
     * bring it up for this sound and remember to tear it down at its end.
     * The first moments can be quiet while the link ramps - selecting the
     * Bluetooth mic alongside is the combination that avoids that.
     */
    private fun ensureScoLink(id: String, target: AudioDeviceInfo) {
        if (Build.VERSION.SDK_INT < 31) return
        val am = appContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (am.communicationDevice?.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO) return
        val comm = am.availableCommunicationDevices.firstOrNull {
            it.type == target.type && it.address == target.address
        } ?: am.availableCommunicationDevices.firstOrNull { it.type == target.type }
        val up = try {
            comm != null && am.setCommunicationDevice(comm)
        } catch (e: IllegalArgumentException) {
            Log.w(TAG, "call-route link rejected: ${e.message}")
            false
        }
        if (up) scoOwnedSounds.add(id) else Log.w(TAG, "call-route link unavailable for $id")
    }

    private fun finish(id: String, error: String?) {
        val beganNs = System.nanoTime()
        val request = synchronized(tracks) { requests.remove(id) } ?: return
        val track = synchronized(tracks) { tracks.remove(id) }
        if (request.alarm) AlarmStream.soundEnded(appContext, id)
        clipTaps.remove(id)?.close()
        streamTaps.remove(id)?.close()
        visualizers.remove(id)?.let {
            try {
                it.enabled = false
                it.release()
            } catch (_: Exception) {}
        }
        if (scoOwnedSounds.remove(id) && scoOwnedSounds.isEmpty() &&
            !AudioRouting.micHoldsCommDevice && Build.VERSION.SDK_INT >= 31
        ) {
            val am = appContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            am.clearCommunicationDevice()
        }
        baseVolumes.remove(id)
        absoluteVolumes.remove(id)
        routingReasserts.remove(id)
        val mp = players.remove(id)
        val exo = exoPlayers.remove(id)
        // The ended event goes out BEFORE any teardown. Everything the user
        // is waiting for hangs off it - the page's completion logic and the
        // done chime it fires - and player release is pure cleanup. It used
        // to be sent last, after an ExoPlayer release that blocks this
        // (main) thread for up to its 500ms internal timeout on a slow
        // codec teardown; that block, plus its place in the main queue, is
        // exactly the silent gap users heard between TTS and the done
        // chime (with the reactive bar frozen, since level events and the
        // ended event ride the same thread).
        channel.invokeMethod("ended", mapOf("id" to id, "error" to error))
        // Releasing a MediaPlayer tears down the decoder and its track,
        // which is tens of milliseconds of this thread - and this thread is
        // the one drawing the dashboard. The player is already out of the
        // map, so nothing can reach it while the worker lets it go.
        // ExoPlayer must be released from its application thread (this
        // one); the builder caps how long that call may block.
        if (mp != null || track != null) {
            workerHandler.post {
                track?.let { releaseTrack(it) }
                try { mp?.release() } catch (_: Exception) {}
            }
        }
        try { exo?.release() } catch (_: Exception) {}
        Log.d(TAG, "sound finish $id: main=${(System.nanoTime() - beganNs) / 1_000_000}ms error=$error")
    }
}
