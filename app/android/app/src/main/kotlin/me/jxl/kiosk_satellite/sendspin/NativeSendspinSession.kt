package me.jxl.kiosk_satellite.sendspin

import android.content.Context
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Process
import android.os.SystemClock
import android.util.Log
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean
import me.jxl.kiosk_satellite.BatterySaverLocks

/**
 * One native-engine SendSpin session: a sendspin-cpp client (Noise KKpsk2
 * transport, protocol, time sync, decode and scheduling) plus the Android
 * audio output and the feedback loop that drives synchronization.
 */
class NativeSendspinSession(
    context: Context,
    persistenceDir: File,
    playerName: String,
    preferredCodec: String,
    softwareVersion: String,
    initialSyncOffsetMs: Long,
    initialDuckFactor: Float,
    initialMediaGain: Float,
    initialRequirePairing: Boolean,
    private val events: Events,
) {
    /** Bridge-facing events. All fire on native threads, never main. */
    interface Events {
        fun onConnectionChanged(connected: Boolean, paired: Boolean, serverName: String?)
        fun onPersistenceChanged()
        fun onPlaybackStateChanged(state: String?)
        fun onMetadata(
            title: String?,
            artist: String?,
            album: String?,
            artworkUrl: String?,
            positionMs: Long,
            durationMs: Long,
        )
        fun onPositionUpdate(positionMs: Long)
        fun onServerVolume(volume: Int)
        fun onServerMuted(muted: Boolean)
        /** The server's controller state: what it accepts, and the shuffle and repeat it is in. */
        fun onControllerState(commands: List<String>, shuffle: Boolean, repeat: String)
        fun onStreamActiveChanged(active: Boolean)
        /** The server's cover frame changed; see [NativeSendspinCallbacks.onArtwork]. */
        fun onArtwork(seq: Int)
    }

    companion object {
        private const val TAG = "NativeSendspin"

        private const val AUDIO_BUFFER_CAPACITY = 1_000_000
        // 150 ms max chunk at 48 kHz stereo 32-bit + soft-sync headroom (~58 KiB).
        private const val PCM_STAGING_BYTES = 65_536

        private const val FEEDBACK_INTERVAL_MS = 10L
        private const val FEEDBACK_LOCKED_INTERVAL_MS = 20L
        private const val POSITION_PUSH_INTERVAL_MS = 5_000L

        // How long a stream start waits for its music to play, and a seek
        // for its stream to restart, before the position runs regardless.
        private const val AUDIO_START_TIMEOUT_MS = 5_000L

        // Shell-level reconnect: the library reports the connected edge but
        // does not redial on its own.
        private val RECONNECT_DELAYS_MS = longArrayOf(1_000, 2_000, 4_000, 8_000, 15_000, 30_000)
        private const val RECONNECT_PARKED_MS = 60_000L

        private const val PREFS = "sendspin_native"
        private const val PREF_STATIC_DELAY = "static_delay_ms"
    }

    private val appContext = context.applicationContext
    private val prefs = appContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private val output = NativeAudioOutput()
    private val pcmStaging: ByteBuffer =
        ByteBuffer.allocateDirect(PCM_STAGING_BYTES).order(ByteOrder.LITTLE_ENDIAN)

    private val wifiLock: WifiManager.WifiLock? = runCatching {
        val wm = appContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            WifiManager.WIFI_MODE_FULL_LOW_LATENCY
        } else {
            @Suppress("DEPRECATION")
            WifiManager.WIFI_MODE_FULL_HIGH_PERF
        }
        wm?.createWifiLock(mode, "KioskSatellite:Sendspin")?.apply {
            setReferenceCounted(false)
        }
    }.getOrNull()

    private val controlThread = HandlerThread("SendspinNativeControl").also { it.start() }
    private val controlHandler = Handler(controlThread.looper)

    private val feedbackWake = Any()
    private val destroyed = AtomicBoolean(false)
    @Volatile private var wifiWanted = false
    private val wifiSaverListener: (Boolean) -> Unit = {
        syncWifiLock()
    }

    init {
        BatterySaverLocks.ensureInitialized(appContext)
        BatterySaverLocks.addWifiListener(wifiSaverListener)
    }
    @Volatile private var handle = 0L
    @Volatile private var provisionedClientId = ""
    @Volatile private var provisionedPairingToken = ""
    @Volatile private var serverUrl: String? = null
    @Volatile private var connected = false
    @Volatile private var paired = false
    @Volatile private var syncOffsetMs = initialSyncOffsetMs
    @Volatile private var streamActive = false
    private var reconnectAttempt = 0

    @Volatile private var feedbackThread: Thread? = null

    val clientId: String get() = provisionedClientId
    val pairingToken: String get() = provisionedPairingToken
    val isConnected: Boolean get() = connected
    val isPaired: Boolean get() = paired
    val isTimeSynced: Boolean get() = handle != 0L && NativeSendspin.nativeIsTimeSynced(handle)
    val trackProgressMs: Int get() = if (handle != 0L) NativeSendspin.nativeGetTrackProgressMs(handle) else 0

    private val reconnectRunnable = Runnable {
        val url = serverUrl
        if (destroyed.get() || connected || url == null) return@Runnable
        Log.i(TAG, "Reconnecting (attempt ${reconnectAttempt + 1})")
        NativeSendspin.nativeConnect(handle, url)
        reconnectAttempt++
        scheduleReconnect()
    }

    private val pushPositionRunnable = object : Runnable {
        override fun run() {
            if (destroyed.get() || !streamActive) return
            // Before the music plays, the position would only start the UI
            // counting through the silence.
            if (audible.get() && seekSentAt == 0L && handle != 0L) {
                events.onPositionUpdate(displayedProgressMs())
            }
            controlHandler.postDelayed(this, POSITION_PUSH_INTERVAL_MS)
        }
    }

    init {
        output.setDuckGain(initialDuckFactor)
        output.setMediaGain(initialMediaGain)
        runCatching { persistenceDir.mkdirs() }

        // Preference order is what the server picks from; preferred codec
        // first, PCM always last as the universal fallback.
        val codecs = linkedSetOf(
            when (preferredCodec) {
                "opus" -> NativeSendspin.CODEC_OPUS
                "pcm" -> NativeSendspin.CODEC_PCM
                else -> NativeSendspin.CODEC_FLAC
            },
            NativeSendspin.CODEC_FLAC,
            NativeSendspin.CODEC_OPUS,
            NativeSendspin.CODEC_PCM,
        )
        val nativeRate = runCatching {
            val am = appContext.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            am?.getProperty(AudioManager.PROPERTY_OUTPUT_SAMPLE_RATE)?.toIntOrNull()
        }.getOrNull()
        val sampleRates = if (nativeRate == 44_100) {
            intArrayOf(44_100, 48_000)
        } else {
            intArrayOf(48_000, 44_100)
        }
        val supports24Bit = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && runCatching {
            AudioTrack.getMinBufferSize(
                48_000,
                AudioFormat.CHANNEL_OUT_STEREO,
                AudioFormat.ENCODING_PCM_32BIT,
            ) > 0
        }.getOrDefault(false)
        val losslessDepths = if (supports24Bit) intArrayOf(16, 24) else intArrayOf(16)

        // Covers come at the screen's short side, which is as large as Now
        // Playing ever draws one.
        val metrics = context.resources.displayMetrics
        val artworkSize = minOf(metrics.widthPixels, metrics.heightPixels)
        val formats = ArrayList<Int>()
        for (codec in codecs) {
            if (codec == NativeSendspin.CODEC_OPUS) {
                // Opus in Sendspin always decodes at 48 kHz 16-bit.
                for (channels in intArrayOf(2, 1)) {
                    formats.addAll(listOf(codec, channels, 48_000, 16))
                }
            } else {
                for (channels in intArrayOf(2, 1)) {
                    for (rate in sampleRates) {
                        for (depth in losslessDepths) {
                            formats.addAll(listOf(codec, channels, rate, depth))
                        }
                    }
                }
            }
        }

        handle = NativeSendspin.nativeCreate(
            callbacks = NativeCallbacks(),
            persistenceDir = persistenceDir.absolutePath,
            pcmBuffer = pcmStaging,
            name = playerName,
            productName = "Kiosk Satellite",
            manufacturer = "Kiosk Satellite",
            softwareVersion = softwareVersion,
            audioBufferCapacity = AUDIO_BUFFER_CAPACITY,
            fixedDelayUs = 0,
            initialStaticDelayMs = prefs.getInt(PREF_STATIC_DELAY, 0),
            formats = formats.toIntArray(),
            artworkSize = artworkSize,
            unpairedAccessEnabled = !initialRequirePairing,
        )
        if (handle == 0L) {
            Log.e(TAG, "nativeCreate failed")
        } else if (!NativeSendspin.nativeStart(handle)) {
            Log.e(TAG, "Native engine failed to start")
            NativeSendspin.nativeDestroy(handle)
            handle = 0L
        } else {
            provisionedClientId = NativeSendspin.nativeGetClientId(handle)
            provisionedPairingToken = NativeSendspin.nativeGetPairingToken(handle)
        }

        startFeedbackLoop()
    }

    fun connect(url: String) {
        if (destroyed.get() || handle == 0L) return
        serverUrl = url
        reconnectAttempt = 0
        controlHandler.removeCallbacks(reconnectRunnable)
        Log.i(TAG, "Connecting to $url")
        NativeSendspin.nativeConnect(handle, url)
        scheduleReconnect()
    }

    /**
     * Live sync offset, no restart. Implemented as a bias on the playback
     * feedback timestamp: reporting audio as finishing later than it does
     * makes the library schedule everything correspondingly earlier, so a
     * negative offset plays earlier.
     */
    fun setSyncOffset(ms: Long) {
        syncOffsetMs = ms
    }

    fun setRequirePairing(requirePairing: Boolean) {
        if (handle == 0L) return
        NativeSendspin.nativeSetUnpairedAccessEnabled(handle, !requirePairing)
    }

    fun setDuckFactor(factor: Float) = output.setDuckGain(factor)

    fun setMediaGain(gain: Float) = output.setMediaGain(gain)

    fun publishVolume(volumePct: Int, muted: Boolean) {
        if (handle == 0L) return
        NativeSendspin.nativeUpdateVolume(handle, volumePct)
        NativeSendspin.nativeUpdateMuted(handle, muted)
    }

    /**
     * A position adopted ahead of the server: Music Assistant restarts the
     * stream for a seek or a previous but sends no fresh metadata progress
     * for it, so the engine keeps extrapolating from the report before and
     * the UI would show the old place while the audio plays the new one.
     * Carried by every position push until the server's next real metadata
     * report, which re-bases everything.
     */
    private val anchor = PositionAnchor()

    /** The current track's duration from the last metadata report, 0 when unknown. */
    @Volatile private var durationMs = 0L

    /**
     * Whether the current stream's music has started playing. A stream
     * opens with the engine's silence until its first chunk's server
     * timestamp, a second or two after a seek or a restart, and an adopted
     * position only runs from the music on.
     */
    private val audible = AtomicBoolean(false)
    private val audioStartPending = AtomicBoolean(false)

    /** When a seek was sent, while its stream restart is still to come; 0 otherwise. */
    @Volatile private var seekSentAt = 0L

    private val audioStartTimeout = Runnable { onAudioStartTimeout() }

    /** When the current stream started, for the log of how long its music took. */
    @Volatile private var streamStartedAt = 0L

    /** [arg] is the command's value where it takes one: the seek position in ms. */
    fun sendCommand(command: String, arg: Long = 0L): Boolean {
        if (handle == 0L) return false
        val sent = NativeSendspin.nativeSendCommand(handle, command, arg)
        if (sent && command == "seek") seekSent(arg)
        if (sent && command == "previous") anchor.previousSent(SystemClock.elapsedRealtime())
        return sent
    }

    /**
     * Music Assistant answers a seek with a stream restart at the target.
     * The target stands still until the new stream's music plays, and only
     * then goes to the UI, so the bar does not run ahead through the
     * silence before it.
     */
    private fun seekSent(positionMs: Long) {
        val now = SystemClock.elapsedRealtime()
        anchor.set(positionMs, now, running = false)
        seekSentAt = now
        armAudioStartTimeout()
    }

    private fun armAudioStartTimeout() {
        controlHandler.removeCallbacks(audioStartTimeout)
        controlHandler.postDelayed(audioStartTimeout, AUDIO_START_TIMEOUT_MS)
    }

    private fun armPositionPush() {
        controlHandler.removeCallbacks(pushPositionRunnable)
        if (streamActive && !destroyed.get()) {
            controlHandler.postDelayed(pushPositionRunnable, POSITION_PUSH_INTERVAL_MS)
        }
    }

    private fun stopPositionPush() {
        controlHandler.removeCallbacks(pushPositionRunnable)
    }

    /** Playback reached the stream's first music, at [at] (elapsed realtime). */
    private fun onAudible(at: Long) {
        if (!streamActive || !audible.compareAndSet(false, true)) return
        controlHandler.removeCallbacks(audioStartTimeout)
        Log.i(TAG, "Music started ${at - streamStartedAt}ms after the stream start")
        seekSentAt = 0L
        anchor.setRunning(true, at)
        events.onStreamActiveChanged(true)
        anchor.current(at, durationMs)?.let { events.onPositionUpdate(it) }
        armPositionPush()
    }

    /**
     * No music marker came, or no restart after a seek: run the position
     * anyway rather than hold it forever. A seek the server carried out
     * within the running stream counts from when it was sent.
     */
    private fun onAudioStartTimeout() {
        if (!streamActive) {
            seekSentAt = 0L
            return
        }
        val now = SystemClock.elapsedRealtime()
        if (!audible.get()) {
            Log.w(TAG, "No music marker within ${AUDIO_START_TIMEOUT_MS}ms of the stream start")
            onAudible(now)
            return
        }
        val sentAt = seekSentAt
        if (sentAt == 0L) return
        seekSentAt = 0L
        val target = anchor.current(now, 0L) ?: return
        anchor.set(target + (now - sentAt), now, running = true)
        events.onPositionUpdate(displayedProgressMs())
    }

    /**
     * Take [positionMs] as the track's position from now on: a seek just
     * sent, or the server's own queue time when the engine's metadata
     * progress has gone stale (Music Assistant leaves it behind after a
     * queue jump). Carried by every push until the next real report.
     */
    fun rebasePosition(positionMs: Long) {
        if (handle == 0L) return
        anchor.set(positionMs, SystemClock.elapsedRealtime(), streamActive && audible.get())
        events.onPositionUpdate(positionMs)
    }

    /** The adopted position while there is one, the engine's progress otherwise. */
    private fun displayedProgressMs(): Long =
        anchor.current(SystemClock.elapsedRealtime(), durationMs)
            ?: NativeSendspin.nativeGetTrackProgressMs(handle).toLong().coerceAtLeast(0L)

    fun onNetworkAvailable() {
        if (destroyed.get() || handle == 0L) return
        NativeSendspin.nativeSetNetworkReady(handle, true)
        if (!connected && serverUrl != null) {
            reconnectAttempt = 0
            controlHandler.removeCallbacks(reconnectRunnable)
            controlHandler.post(reconnectRunnable)
        }
    }

    /** The shown cover frame's bytes while [seq] is still current. */
    fun artwork(seq: Int): ByteArray? =
        if (handle != 0L) NativeSendspin.nativeGetArtwork(handle, seq) else null

    fun setNetworkReady(ready: Boolean) {
        if (handle != 0L) NativeSendspin.nativeSetNetworkReady(handle, ready)
    }

    fun buildStats(): Map<String, Any?> = mapOf(
        "engine" to "native",
        "outputQueueMs" to output.outputQueueMs(),
        "framesWritten" to output.totalFramesWritten(),
        "audioTrackUnderruns" to output.underrunCount(),
        "sinkLatencyMs" to output.sinkLatencyMs(),
        "timeSynced" to isTimeSynced,
        "progressMs" to trackProgressMs,
        "timing" to output.timingDiagnostics(),
    )

    fun destroy() {
        if (!destroyed.compareAndSet(false, true)) return
        BatterySaverLocks.removeWifiListener(wifiSaverListener)
        controlHandler.removeCallbacksAndMessages(null)
        wakeFeedback()
        feedbackThread?.interrupt()
        feedbackThread = null
        val h = handle
        handle = 0L
        if (h != 0L) {
            NativeSendspin.nativeDestroy(h)
        }
        releaseWifiLock()
        output.release()
        controlThread.quitSafely()
    }

    // ------------------------------------------------------------------

    @Suppress("PLATFORM_CLASS_MAPPED_TO_KOTLIN")
    private fun wakeFeedback() {
        synchronized(feedbackWake) {
            (feedbackWake as Object).notifyAll()
        }
    }

    @Synchronized
    private fun acquireWifiLock() {
        wifiWanted = true
        syncWifiLock()
    }

    @Synchronized
    private fun releaseWifiLock() {
        wifiWanted = false
        syncWifiLock()
    }

    @Synchronized
    private fun syncWifiLock() {
        val shouldHold = wifiWanted && !BatterySaverLocks.wifiLockSuppressed && !destroyed.get()
        runCatching {
            val lock = wifiLock ?: return
            if (shouldHold) {
                if (!lock.isHeld) lock.acquire()
            } else {
                if (lock.isHeld) lock.release()
            }
        }.onFailure { Log.w(TAG, "Failed to sync WifiLock", it) }
    }

    private fun scheduleReconnect() {
        if (destroyed.get()) return
        val delay = RECONNECT_DELAYS_MS.getOrElse(reconnectAttempt) { RECONNECT_PARKED_MS }
        controlHandler.removeCallbacks(reconnectRunnable)
        controlHandler.postDelayed(reconnectRunnable, delay)
    }

    private fun startFeedbackLoop() {
        val thread = Thread {
            Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)
            val progressOut = LongArray(2)
            while (!destroyed.get()) {
                if (!output.isStarted) {
                    @Suppress("PLATFORM_CLASS_MAPPED_TO_KOTLIN")
                    synchronized(feedbackWake) {
                        while (!destroyed.get() && !output.isStarted) {
                            try {
                                (feedbackWake as Object).wait()
                            } catch (_: InterruptedException) {
                                return@Thread
                            }
                        }
                    }
                    if (destroyed.get()) break
                }
                val h = handle
                if (h != 0L && output.isStarted) {
                    val hasProgress = output.takePresentedFramesDelta(progressOut)
                    if (output.takeAudioStarted()) {
                        val at = SystemClock.elapsedRealtime()
                        controlHandler.post { onAudible(at) }
                    }
                    if (hasProgress) {
                        NativeSendspin.nativeNotifyAudioPlayed(
                            h,
                            progressOut[0].toInt(),
                            progressOut[1] - syncOffsetMs * 1000,
                        )
                    }
                }
                val sleepMs = if (audible.get() && output.isClockSettled) {
                    FEEDBACK_LOCKED_INTERVAL_MS
                } else {
                    FEEDBACK_INTERVAL_MS
                }
                try {
                    Thread.sleep(sleepMs)
                } catch (_: InterruptedException) {
                    break
                }
            }
        }
        thread.name = "SendspinNativeFeedback"
        thread.isDaemon = true
        feedbackThread = thread
        thread.start()
    }

    // ------------------------------------------------------------------

    private inner class NativeCallbacks : NativeSendspinCallbacks {

        override fun onAudioWrite(
            length: Int,
            sampleRate: Int,
            channels: Int,
            bitDepth: Int,
            timeoutMs: Int,
        ): Int {
            if (!output.matchesFormat(sampleRate, channels, bitDepth)) {
                if (output.isStarted) {
                    // Mid-stream format switch: let the previous format's
                    // AudioTrack buffer drain into AudioFlinger while
                    // SendspinNativeFeedback reports played frames back.
                    if (output.trackQueueMs() > 12L) {
                        try {
                            Thread.sleep(minOf(timeoutMs.toLong().coerceAtLeast(1L), 15L))
                        } catch (_: InterruptedException) {
                        }
                        return 0
                    }
                    val tailFrames = output.takeUnreportedFrames()
                    if (!output.start(sampleRate, channels, bitDepth)) return 0
                    val h = handle
                    if (tailFrames > 0L && h != 0L) {
                        val readyAtUs = NativeSendspin.nativeMonotonicTimeUs() +
                            output.sinkLatencyMs() * 1000L -
                            syncOffsetMs * 1000L
                        NativeSendspin.nativeNotifyAudioPlayed(
                            h,
                            tailFrames.toInt(),
                            readyAtUs,
                        )
                    }
                } else if (!output.start(sampleRate, channels, bitDepth)) {
                    return 0
                }
                wakeFeedback()
            }
            val markStart = audioStartPending.get()
            if (markStart) {
                output.markAudioStart()
            }
            pcmStaging.position(0).limit(length)
            val written = output.write(pcmStaging, length, timeoutMs)
            if (markStart && written > 0) {
                audioStartPending.set(false)
            }
            return written
        }

        override fun onAudioStart() {
            audioStartPending.set(true)
        }

        override fun onStreamStart(sampleRate: Int, channels: Int, bitDepth: Int) {
            val outDepth = if (bitDepth == 24) 32 else bitDepth
            Log.i(TAG, "Stream start sr=$sampleRate ch=$channels bd=$bitDepth (out=$outDepth)")
            acquireWifiLock()
            // Only warm up AudioTrack when idle. A mid-stream format change
            // reconfigures inside onAudioWrite after the prior format drains.
            if (!output.isStarted && output.start(sampleRate, channels, outDepth)) {
                wakeFeedback()
            }
            audible.set(false)
            streamActive = true
            streamStartedAt = SystemClock.elapsedRealtime()
            if (anchor.onStreamStart(streamStartedAt)) {
                Log.i(TAG, "Previous restarted the track: position reset to 0")
            }
            // Playing as far as everything else is concerned once the
            // music does, so no surface counts through the silence.
            controlHandler.post {
                armAudioStartTimeout()
                armPositionPush()
            }
        }

        override fun onStreamEnd() {
            Log.i(TAG, "Stream end")
            streamActive = false
            audioStartPending.set(false)
            audible.set(false)
            controlHandler.post { stopPositionPush() }
            anchor.setRunning(false, SystemClock.elapsedRealtime())
            output.pause()
            releaseWifiLock()
            events.onStreamActiveChanged(false)
        }

        override fun onVolumeChanged(volume: Int) = events.onServerVolume(volume)

        override fun onMuteChanged(muted: Boolean) = events.onServerMuted(muted)

        override fun onStaticDelayChanged(delayMs: Int) {
            prefs.edit().putInt(PREF_STATIC_DELAY, delayMs).apply()
        }

        override fun onMetadata(
            title: String?,
            artist: String?,
            album: String?,
            albumArtist: String?,
            artworkUrl: String?,
            year: Int,
            track: Int,
            progressMs: Long,
            durationMs: Long,
            timestampUs: Long,
        ) {
            // A real server report: whatever it says about the position
            // outranks a seek the client carried on its own.
            if (progressMs >= 0) anchor.clear()
            this@NativeSendspinSession.durationMs = durationMs.coerceAtLeast(0L)
            events.onMetadata(title, artist, album, artworkUrl, progressMs, durationMs)
        }

        override fun onArtwork(seq: Int) = events.onArtwork(seq)

        override fun onGroupUpdate(playbackState: Int, groupId: String?, groupName: String?) {
            when (playbackState) {
                1 -> events.onPlaybackStateChanged("playing")
                0 -> events.onPlaybackStateChanged("stopped")
            }
        }

        override fun onControllerState(
            commands: String,
            volume: Int,
            muted: Boolean,
            repeat: String,
            shuffle: Boolean,
            seekMaxMs: Long,
        ) {
            events.onControllerState(
                commands.split(',').map { it.trim() }.filter { it.isNotEmpty() },
                shuffle,
                repeat,
            )
        }

        override fun onTimeSyncUpdated(errorUs: Float) {}

        override fun onConnectionChanged(connected: Boolean, paired: Boolean, serverName: String?) {
            this@NativeSendspinSession.connected = connected
            this@NativeSendspinSession.paired = connected && paired
            if (connected) {
                reconnectAttempt = 0
                controlHandler.removeCallbacks(reconnectRunnable)
            } else {
                streamActive = false
                audioStartPending.set(false)
                audible.set(false)
                controlHandler.post { stopPositionPush() }
                anchor.setRunning(false, SystemClock.elapsedRealtime())
                output.pause()
                releaseWifiLock()
                events.onStreamActiveChanged(false)
                if (!destroyed.get() && serverUrl != null) {
                    controlHandler.post { scheduleReconnect() }
                }
            }
            events.onConnectionChanged(connected, connected && paired, serverName)
        }

        override fun onPersistenceChanged() = events.onPersistenceChanged()

        override fun onRequestHighPerformance() {}

        override fun onReleaseHighPerformance() {}
    }
}
