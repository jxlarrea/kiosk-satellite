package me.jxl.kiosk_satellite

import android.content.Context
import android.util.Log
import java.io.File

/**
 * Echo cancellation in software: KS-AEC (hybrid adaptive DSP and INT8 dual-head
 * neural canceller) when the CPU supports NEON, WebRTC's AEC3 otherwise and the
 * opt-in custom filter for duplex voice, with everything the kiosk plays
 * ([EchoReference]) as the reference. MicRecorder turns it on with the capture
 * when the setting asks for it and hands every chunk to [process] on its thread
 * before any consumer sees it, so the wake word, Assist, realtime conversations,
 * the intercom and the RTSP stream all receive the cleaned microphone.
 *
 * It only works while something plays and for a short tail after: with
 * nothing in the reference there is no echo to take out and the idle
 * microphone goes through untouched. The canceller itself stays loaded, so
 * what it learned about the room carries over to the next sound.
 */
object SoftwareEcho {
    private const val TAG = "SoftwareEcho"
    private const val RATE = EchoReference.RATE

    /** A frame, 10 ms of 16 kHz PCM16. */
    private const val FRAME = RATE / 100
    private const val FRAME_BYTES = FRAME * 2

    /** How long after the last sound the room can still echo it. */
    private const val TAIL_MS = 1500L

    /** Each source's recent history, longer than any capture chunk. */
    private const val HISTORY = RATE * 400 / 1000

    /** A gap this long without new samples from a source means a new sound started. */
    private const val IDLE_GAP_NS = 250_000_000L

    /** Played-level ring capacity (720 ms) so EchoCheck aligns to the echo delay up to 600 ms. */
    private const val PLAYED_RING = 72

    private val loaded: Boolean = try {
        System.loadLibrary("ks_aec")
        System.loadLibrary("kiosk_echo")
        true
    } catch (e: Throwable) {
        runCatching { Log.w(TAG, "native library unavailable: ${e.message}") }
        false
    }

    /**
     * KS-AEC hybrid adaptive DSP and INT8 neural model shipped as an asset
     * (1.1 MB) and copied to app storage on first use. Runs natively at 10 ms
     * (160-sample) hops with 30 ms total capture latency across 64-bit and
     * 32-bit ARMv7 NEON CPUs without requiring VFPv4.
     */
    private const val KS_AEC_MODEL = "ks_aec_v1_q8.ksaec"

    /** Frame budget (us) for accepting KS-AEC at first load (96% of 10 ms hop). */
    private const val KS_AEC_MAX_BENCH_US = 9_600
    /** Consecutive active chunks exceeding 92% real-time before stepping down to AEC3. */
    private const val KS_AEC_SLOW_CHUNKS = 30

    // KS-AEC voice cleanup mode flags matching ks_dsp_flags_e in ks_aec_api.h.
    private const val KS_DSP_DENOISE_HUMAN = 1 shl 0
    private const val KS_DSP_HUM_NOTCH = 1 shl 1
    private const val KS_DSP_DEREVERB_HUMAN = 1 shl 2
    private const val KS_DSP_AUTO_LEVEL_HUMAN = 1 shl 3
    private const val KS_DSP_FUSE_WAKE_ECHO = 1 shl 5
    private const val KS_DSP_ECHO_POSTFILTER = 1 shl 6
    /** Above this hop benchmark (ms), legacy 32-bit CPUs skip idle denoise and dual-head wake fusion. */
    private const val KS_DSP_LIGHT_CPU_MS = 7.5

    /** Null until first KS-AEC load benchmarks this CPU, false if too slow. */
    @Volatile private var vqeAllowed: Boolean? = null
    @Volatile private var vqeBenchMs = Double.NaN
    private var slowChunks = 0
    private var slowChunkNs = 0L
    private var slowChunkFrames = 0

    @Volatile private var vqeModelName = ""

    /** Maximum physical echo shift persisted across restarts (250 ms at 16 kHz). */
    private const val MAX_PERSISTED_DELAY_SAMPLES = 250 * 16
    private const val PREFS_NAME = "ks_aec_state"
    private const val KEY_DELAY_SAMPLES = "delay_samples"
    private const val KEY_LAG_SAMPLES = "lag_samples"
    private const val KEY_ROUTE_ID = "route_id"
    private const val KEY_FINGERPRINT = "build_fingerprint"

    /** Last locked pre-filter shift and physical echo lag in samples on the current output. */
    @Volatile private var rememberedDelaySamples = -1
    @Volatile private var rememberedLagSamples = -1

    private var appContext: Context? = null

    /** Also receives the canceller's log lines, for the app log (AudioRoutingBridge sets it). */
    @Volatile var onLog: ((String) -> Unit)? = null

    private fun report(message: String) {
        Log.i(TAG, message)
        onLog?.invoke(message)
    }

    /** Why KS-AEC is not the canceller, when it is not. */
    private var vqeWhyNot = ""

    private fun savePersistedDelay(delaySamples: Int, lagSamples: Int) {
        val ctx = appContext ?: return
        if (delaySamples !in 0..MAX_PERSISTED_DELAY_SAMPLES) return
        runCatching {
            ctx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putInt(KEY_DELAY_SAMPLES, delaySamples)
                .putInt(KEY_LAG_SAMPLES, lagSamples)
                .putInt(KEY_ROUTE_ID, EchoReference.currentOutputDevice)
                .putString(KEY_FINGERPRINT, android.os.Build.FINGERPRINT)
                .apply()
        }
    }

    private fun clearPersistedDelay() {
        val ctx = appContext ?: return
        runCatching {
            ctx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .clear()
                .apply()
        }
    }

    /** The application context, for copying the model out of the APK. */
    fun attach(context: Context) {
        val app = context.applicationContext
        appContext = app
        // Remove legacy cached LocalVQE files from earlier releases.
        File(app.filesDir, "localvqe").deleteRecursively()
        runCatching {
            val prefs = app.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val savedFp = prefs.getString(KEY_FINGERPRINT, null)
            val savedDelay = prefs.getInt(KEY_DELAY_SAMPLES, -1)
            val savedLag = prefs.getInt(KEY_LAG_SAMPLES, -1)
            val savedRoute = prefs.getInt(KEY_ROUTE_ID, 0)
            if (savedFp == android.os.Build.FINGERPRINT && savedDelay in 0..MAX_PERSISTED_DELAY_SAMPLES) {
                rememberedDelaySamples = savedDelay
                rememberedLagSamples = savedLag
                EchoReference.seedOutputDevice(savedRoute)
            } else if (savedFp != null) {
                prefs.edit().clear().apply()
            }
        }
    }

    /** Null when KS-AEC can run here, else why not. */
    private val vqeUnavailable: String? = when {
        !loaded -> "native library missing"
        else -> try {
            if (nativeVqeSupported()) null else "this CPU has no NEON"
        } catch (e: UnsatisfiedLinkError) {
            "this build has no KS-AEC"
        }
    }

    /** The KS-AEC canceller, 0 while AEC3 runs instead. */
    private var vqe = 0L

    /**
     * How many 10 ms frames KS-AEC's output trails its input: every capture
     * frame comes back this much later, cleaned or not, while it is on.
     */
    private var vqeDelay = 0

    /** The last frames' levels before the canceller and in the reference, for EchoCheck after the delay. */
    private var heardRing = IntArray(1)
    private var heardAt = 0
    private val playedRing = IntArray(PLAYED_RING)
    private var playedAt = 0

    private fun vqeModelFile(name: String): File? {
        val context = appContext ?: return null
        val file = File(context.filesDir, "ks_aec/$name")
        return try {
            val assetHdr = ByteArray(24)
            val hdrRead = context.assets.open("ks_aec/$name").use { it.read(assetHdr) }
            if (hdrRead == 24 && file.isFile && file.length() > 24) {
                val diskHdr = ByteArray(24)
                val diskRead = file.inputStream().use { it.read(diskHdr) }
                if (diskRead == 24 && diskHdr.contentEquals(assetHdr)) return file
            }
            file.parentFile?.mkdirs()
            val tmp = File(file.path + ".tmp")
            context.assets.open("ks_aec/$name").use { input -> tmp.outputStream().use { input.copyTo(it) } }
            if (!tmp.renameTo(file)) null else file
        } catch (e: Exception) {
            Log.w(TAG, "KS-AEC model $name unavailable: ${e.message}")
            null
        }
    }

    /**
     * Whether GTCRN keeps up with this device's echo. A microphone that
     * comes through a vendor's own adaptive canceller carries an echo that
     * moves as that canceller adapts, and no reference-based canceller can
     * follow it: on an Echo Show 8 whose capture ran through Amazon's ASR
     * pipeline GTCRN took 3 to 5 dB off an answer, where it takes 33 dB or
     * more off the raw microphone once it has had 3 s to learn the room.
     * AEC3 copes a little better there. With Echo cancellation method on
     * Automatic, three bad 3 s stretches of playback in a row settle on AEC3
     * for the device and ten good ones on GTCRN. The verdict goes to the
     * setting (AudioRoutingManager), which shows it and keeps it.
     *
     * Someone talking over an answer must not look like leftover echo: a
     * voice passes through the canceller, so on its frames little comes
     * off. Each stretch is judged by its best quarter of frames instead of
     * its median. On recordings of GTCRN working on the raw microphone of an
     * Echo Show 8, that stayed 19 dB or more with a loud talker over 90% of
     * the playback, while the median fell to 11 dB once a talker covered
     * three quarters of it, which is how a device that worked switched to
     * AEC3 in its first conversation. The first 3 s of each new GTCRN, while
     * it learns the room, do not count.
     */
    private object EchoCheck {
        const val WINDOW = 300                 // frames of playback, 3 s
        const val MIN_REMOVED_DB = 12.0        // off the best quarter of a stretch
        const val MAX_ROOM_RATIO = 6.0
        const val STRIKES = 3
        const val GOOD = 10                    // stretches in a row, 30 s of playback
        private const val ROOM_FRAMES = 1000   // the last 10 s of idle microphone
        private val room = IntArray(ROOM_FRAMES)
        private var roomCount = 0
        private var roomAt = 0
        private var roomDirty = true
        private var cachedRoomLevel: Int? = null
        private val heard = IntArray(WINDOW)
        private val left = IntArray(WINDOW)
        private val removed = DoubleArray(WINDOW)
        private var count = 0
        private var learning = 0
        private var strikes = 0
        private var goods = 0

        /** The last measured stretch, for the log: echo left, dB under the microphone, times the room. */
        var lastLeft = -1
        var lastRemovedDb = 0.0
        var lastRoomRatio = 0.0

        /** A new GTCRN: its first stretch learns the room and is not judged. */
        fun started() {
            count = 0
            learning = WINDOW
        }

        /** How far Automatic's test got, for the log. */
        fun progress() = "testing: $goods of $GOOD good and $strikes of $STRIKES bad stretches in a row"

        /** Automatic picked again: judge this device from the start. */
        fun reset() {
            strikes = 0
            goods = 0
            lastLeft = -1
            started()
        }

        /** A frame with nothing playing: the room's own level. */
        fun idle(level: Int) {
            room[roomAt] = level
            roomAt = (roomAt + 1) % ROOM_FRAMES
            if (roomCount < ROOM_FRAMES) roomCount++
            roomDirty = true
        }

        private fun roomLevel(): Int? {
            if (roomCount < 200) return null
            if (!roomDirty) return cachedRoomLevel
            val sorted = room.copyOf(roomCount).also { it.sort() }
            cachedRoomLevel = sorted[roomCount / 5]
            roomDirty = false
            return cachedRoomLevel
        }

        fun roomFloor(): Int? = roomLevel()

        /**
         * A frame the speaker played: [AEC3] once [STRIKES] stretches in a
         * row say GTCRN cannot cope, [GTCRN] once [GOOD] in a row say it
         * does, else null. The stretches run on across playback periods:
         * realtime answers are often shorter than one. With [judge] off
         * (the method is settled) each stretch is only measured, for the
         * log: a canceller that stops working must show there too.
         */
        fun playing(heardLevel: Int, leftLevel: Int, judge: Boolean): String? {
            if (learning > 0) {
                learning--
                return null
            }
            heard[count] = heardLevel
            left[count] = leftLevel
            if (judge) {
                removed[count] = 20 * kotlin.math.log10(maxOf(heardLevel, 1) / maxOf(leftLevel, 1).toDouble())
            }
            if (++count < WINDOW) return null
            count = 0
            val medHeard = heard.copyOf().also { it.sort() }[WINDOW / 2]
            if (medHeard < 50) return null     // too quiet to judge
            val sortedLeft = left.copyOf().also { it.sort() }
            // Unknown until the microphone has had 2 s with nothing playing,
            // which music playing from the start never gives it.
            val roomNow = roomLevel()
            lastLeft = sortedLeft[WINDOW / 2]
            lastRemovedDb = 20 * kotlin.math.log10(medHeard / maxOf(lastLeft, 1).toDouble())
            lastRoomRatio = roomNow?.let { lastLeft / maxOf(it, 10).toDouble() } ?: Double.NaN
            if (!judge) return null
            val best = removed.copyOf().also { it.sort() }[WINDOW * 3 / 4]
            val bestRatio = roomNow?.let { sortedLeft[WINDOW / 4] / maxOf(it, 10).toDouble() }
            // A stretch GTCRN cleans well counts whatever the room. One it
            // does not waits for the room: on a quiet device little comes
            // off because there was little echo to begin with.
            val good = best >= MIN_REMOVED_DB || (bestRatio != null && bestRatio <= MAX_ROOM_RATIO)
            if (!good && bestRatio == null) return null
            val bad = !good
            strikes = if (bad) strikes + 1 else 0
            goods = if (bad) 0 else goods + 1
            return when {
                strikes >= STRIKES -> AEC3
                goods >= GOOD -> GTCRN
                else -> null
            }
        }
    }

    /** Echo cancellation method values (definitions.dart), with Automatic's verdicts. */
    private const val AUTO = "auto"
    private const val GTCRN = "gtcrn"
    private const val AEC3 = "aec3"
    private const val DETECTED = "auto:"

    /** The method this capture runs, from the setting. */
    private var method = AUTO

    /** Automatic still judging the device: GTCRN runs and EchoCheck watches it. */
    private var checking = false

    /** Receives Automatic's verdict, [GTCRN] or [AEC3], for the setting (AudioRoutingBridge sets it). */
    @Volatile var onDetected: ((String) -> Unit)? = null

    private fun detected(verdict: String) {
        checking = false
        onDetected?.invoke(verdict)
    }

    /** GTCRN has shown it cannot keep up: AEC3 takes over once this sound ends. */
    private var aec3Pending = false

    /** Automatic settled on AEC3: swap GTCRN for it (under [lock]). */
    private fun switchToAec3() {
        aec3Pending = false
        val created = nativeCreate(RATE, RATE, false, residualGate.intercomOnly, residualGate.realtime)
        if (created == 0L) return
        nativeVqeDestroy(vqe)
        vqe = 0L
        vqeDelay = 0
        vqeModelName = ""
        handle = created
        usesPrototype = false
        report(
            "echo cancellation: AEC3 (detected: KS-AEC left too much echo: %d, %.0f dB under the microphone, %.0fx the room)".format(
                EchoCheck.lastLeft, EchoCheck.lastRemovedDb, EchoCheck.lastRoomRatio,
            ),
        )
        ran(AEC3, "detected")
        detected(AEC3)
    }

    /** A KS-AEC canceller, or 0 when this device or build cannot run it. */
    private fun createVqe(): Long {
        vqeUnavailable?.let { vqeWhyNot = it; return 0L }
        if (customDuplex || customRealtime) { vqeWhyNot = "the echo prototype build uses AEC3"; return 0L }
        if (vqeAllowed == false) { vqeWhyNot = "KS-AEC exceeded real-time budget on this CPU"; return 0L }
        val file = vqeModelFile(KS_AEC_MODEL)
        if (file == null) {
            vqeWhyNot = "KS-AEC model asset missing"
            return 0L
        }
        var created = nativeVqeCreate(file.path)
        if (created == 0L) {
            // A damaged copy fails the CRC32 header checksum: copy it again once.
            file.delete()
            val again = vqeModelFile(KS_AEC_MODEL)
            if (again != null) created = nativeVqeCreate(again.path)
        }
        if (created == 0L) {
            vqeWhyNot = "KS-AEC did not load the model"
            return 0L
        }
        if (vqeAllowed == null) {
            val frameUs = try {
                nativeVqeBenchHopUs(created)
            } catch (_: UnsatisfiedLinkError) {
                0
            }
            if (frameUs > KS_AEC_MAX_BENCH_US) {
                vqeAllowed = false
                nativeVqeDestroy(created)
                vqeWhyNot = "KS-AEC too slow for this CPU (%.1f ms/frame > %.1f ms)".format(
                    frameUs / 1000.0,
                    KS_AEC_MAX_BENCH_US / 1000.0,
                )
                report(vqeWhyNot)
                return 0L
            }
            vqeAllowed = true
            vqeBenchMs = frameUs / 1000.0
        }
        vqeModelName = KS_AEC_MODEL
        slowChunks = 0
        slowChunkNs = 0L
        slowChunkFrames = 0
        val seeded = rememberedDelaySamples
        if (seeded >= 0) {
            nativeVqeSeedDelay(created, seeded)
            val shownSamples = effectiveLagSamples(rememberedLagSamples, seeded)
            report("KS-AEC starting with previous ${shownSamples / 16} ms delay")
        }
        return created
    }

    private val customDuplex = loaded && nativePrototypeAvailable(false)
    private val customRealtime = loaded && nativePrototypeAvailable(true)
    private var usesPrototype = false

    private val lock = Object()
    private var handle = 0L
    private var working = false
    private var workingSinceNs = 0L
    private var voiceInteractionActive = false
    private var voiceEnrollmentActive = false
    private var appliedDspFlags = -1

    /** Marks whether a live voice turn, prompt or enrollment holds audio focus. */
    fun setVoiceInteraction(active: Boolean, enrollment: Boolean = false) {
        synchronized(lock) {
            voiceInteractionActive = active
            voiceEnrollmentActive = active && enrollment
        }
    }

    /** Hints that a new spoken answer is about to enter the speaker so KS-AEC refreshes neural recurrent state on its onset. */
    fun notifyUtteranceStart() {
        synchronized(lock) {
            if (enabled && vqe != 0L) nativeVqeNotifyUtterance(vqe)
        }
    }

    private fun dspFullBudget(): Boolean =
        vqeBenchMs.isNaN() || vqeBenchMs <= KS_DSP_LIGHT_CPU_MS

    private fun liveHumanStreamOpen(): Boolean =
        voiceInteractionActive ||
            residualGate.intercomOnly ||
            residualGate.realtime ||
            MicRecorder.rtspAudioTap != null ||
            me.jxl.kiosk_satellite.plugins.PluginMicrophoneFrames.sink != null

    private fun wantIdleDsp(): Boolean =
        vqe != 0L && dspFullBudget() && noiseSuppression && !voiceEnrollmentActive && liveHumanStreamOpen()

    internal fun computeDspFlags(
        fullBudget: Boolean,
        noiseSuppression: Boolean,
        voiceInteraction: Boolean,
        realtime: Boolean,
        voiceEnrollment: Boolean,
    ): Int {
        var flags = KS_DSP_ECHO_POSTFILTER
        if (fullBudget) {
            flags = flags or KS_DSP_FUSE_WAKE_ECHO
        }
        if (noiseSuppression && !voiceEnrollment) {
            flags = flags or KS_DSP_HUM_NOTCH
            if (!voiceInteraction && !realtime) {
                flags = flags or KS_DSP_DEREVERB_HUMAN
            }
            if (fullBudget) {
                flags = flags or KS_DSP_DENOISE_HUMAN
            }
        }
        return flags
    }

    private fun desiredDspFlags(): Int =
        computeDspFlags(
            fullBudget = dspFullBudget(),
            noiseSuppression = noiseSuppression,
            voiceInteraction = voiceInteractionActive,
            realtime = residualGate.realtime,
            voiceEnrollment = voiceEnrollmentActive,
        )

    private fun syncDspFlags() {
        if (vqe == 0L) return
        val target = desiredDspFlags()
        if (target != appliedDspFlags) {
            nativeVqeSetDspFlags(vqe, target)
            appliedDspFlags = target
        }
    }

    /**
     * WebRTC's noise suppressor over every capture chunk, after the
     * canceller: a microphone's hiss is there whether or not anything
     * plays, and it carried straight into intercom calls on an Echo Show
     * 8. Its own module, so it runs while the canceller's rests.
     */
    private var nsHandle = 0L
    private var humanNsHandle = 0L

    /** Whether the suppressor runs. */
    @Volatile var noiseSuppression = false
        private set

    fun setNoiseSuppression(on: Boolean) {
        synchronized(lock) {
            if (on == noiseSuppression) return
            if (on) {
                if (!loaded) return
                val created = nativeNsCreate(RATE)
                if (created == 0L) return
                nsHandle = created
                noiseSuppression = true
            } else {
                noiseSuppression = false
                nativeDestroy(nsHandle)
                nsHandle = 0L
                if (humanNsHandle != 0L) {
                    nativeDestroy(humanNsHandle)
                    humanNsHandle = 0L
                }
            }
            syncDspFlags()
        }
    }

    /**
     * Wake-word detection, Assist STT and Voice Match listen on the consonant-preserving
     * ASR tap while no hands-free Intercom call or Realtime duplex conversation is active.
     */
    internal fun usesAsrTap(intercomOnly: Boolean, realtime: Boolean): Boolean =
        !intercomOnly && !realtime

    /**
     * A source's recent samples, placed in time: [end] is one past the last
     * one the speaker had presented at [endNs]. A capture chunk reads the
     * samples the speaker was playing while it was being captured, by the
     * capture's own clock (MicRecorder's CaptureClock). Placing each chunk
     * by the clock rather than by when this code happens to run keeps the
     * reference the same distance from the microphone every time a sound
     * starts, so the canceller keeps what it learned instead of relearning
     * the delay for a second and a half at the start of every answer. Where
     * the chunk is read from is the [cursor]'s to say.
     */
    private class Stream {
        val samples = ShortArray(HISTORY)
        var length = 0
        var end = 0L
        var endNs = 0L
        var took = false
        var drained = false
        var lastTaken = 0
        val cursor = ReferenceCursor()
    }

    private val streams = HashMap<EchoReference.Source, Stream>()
    private var streamsVersion = -1

    private val residualGate = ResidualEchoGate()
    private var vqe49kHangover = 0

    /**
     * Each player owns its processing request. Stopping one cannot disable
     * another. AEC3 runs with one configuration in every mode, so a call
     * starting or ending keeps the canceller and what it learned from the
     * ring and every sound before it: rebuilt at each call, it started
     * every call empty and let the first far sentence through while it
     * learned. Only an experimental build that swaps in the custom filter
     * for a mode rebuilds.
     */
    internal fun setMode(owner: Any, mode: ResidualEchoGate.Mode?) {
        synchronized(lock) {
            residualGate.set(owner, mode)
            val prototype = (customDuplex && residualGate.intercomOnly) ||
                (customRealtime && residualGate.realtime)
            if (enabled && vqe == 0L && prototype != usesPrototype) {
                val next = nativeCreate(RATE, RATE, false, residualGate.intercomOnly, residualGate.realtime)
                if (next != 0L) {
                    stopWorking()
                    nativeDestroy(handle)
                    handle = next
                    usesPrototype = prototype
                }
            }
        }
    }

    private val mix = ShortArray(FRAME)
    private val mixBytes = ByteArray(FRAME_BYTES)

    /** Whether the capture runs through the canceller. */
    @Volatile var enabled = false
        private set

    internal fun setEnabledForTest(on: Boolean) {
        enabled = on
    }

    /**
     * The canceller this process last ran, "gtcrn" or "aec3", empty until
     * one has, and why: "picked" in Microphone settings, "detected" by
     * Automatic, "testing" while Automatic still judges GTCRN, or
     * "unavailable" when GTCRN cannot run here. Kept after the capture
     * stops, for usage analytics: it is what this kiosk cancels with when
     * it listens, whatever the setting says.
     */
    @Volatile var lastEngine = ""
        private set
    @Volatile var lastWhy = ""
        private set

    @Volatile private var lastFastSettle = false

    /** Notified when [isFastSettle] flips, so Dart can shorten realtime echo settling on locked 200K. */
    @Volatile var onFastSettle: ((Boolean) -> Unit)? = null

    /**
     * True while verified KS-AEC is actively running with a locked acoustic
     * delay on the current output.
     */
    fun isFastSettle(): Boolean =
        enabled &&
            lastEngine == GTCRN &&
            lastWhy != "testing" &&
            vqeModelName == KS_AEC_MODEL &&
            rememberedDelaySamples >= 0 &&
            !outputMoved

    private fun updateFastSettle() {
        val now = isFastSettle()
        if (now == lastFastSettle) return
        lastFastSettle = now
        onFastSettle?.invoke(now)
    }

    private fun ran(engine: String, why: String) {
        lastEngine = engine
        lastWhy = why
        updateFastSettle()
    }

    /** [lastEngine], [lastWhy], whether a capture runs through it now, KS-AEC telemetry and fast-settle readiness. */
    fun state(): Map<String, Any> {
        val dspActive = lastEngine == GTCRN && vqeModelName == KS_AEC_MODEL
        val tel = FloatArray(6)
        var idleActive = false
        val hasLiveVqe = synchronized(lock) {
            if (vqe != 0L) {
                idleActive = wantIdleDsp()
                nativeVqeTelemetry(vqe, tel)
                true
            } else {
                false
            }
        }
        return mapOf(
            "engine" to lastEngine,
            "why" to lastWhy,
            "running" to enabled,
            "model" to if (dspActive) "ks_aec_v1_q8" else "",
            "dsp" to dspActive,
            "dspIdleActive" to idleActive,
            "dspFlags" to if (hasLiveVqe) tel[5].toInt() else 0,
            "vadProb" to if (hasLiveVqe) tel[0].toDouble() else 0.0,
            "speechClarity" to if (hasLiveVqe) tel[1].toDouble() else 0.0,
            "autoLevelGainDb" to if (hasLiveVqe) tel[2].toDouble() else 0.0,
            "humRemovedDb" to if (hasLiveVqe) tel[3].toDouble() else 0.0,
            "humFreqHz" to if (hasLiveVqe) tel[4].toInt() else 0,
            "delayLocked" to (lastEngine == GTCRN && rememberedDelaySamples >= 0 && !outputMoved),
            "fastSettle" to isFastSettle(),
        )
    }

    /**
     * On or off with the capture's settings, with the Echo cancellation
     * method: [AUTO], [GTCRN], [AEC3], or Automatic's verdict ("auto:gtcrn",
     * "auto:aec3").
     */
    fun setEnabled(on: Boolean, method: String = AUTO) {
        synchronized(lock) {
            if (on == enabled) return
            if (on) {
                if (!loaded) return
                // Automatic picked again after a verdict or another method
                // judges this device from the start.
                if (method == AUTO && this.method != AUTO) {
                    EchoCheck.reset()
                    report("echo cancellation: Automatic test starts over")
                }
                this.method = method
                val pick = method.removePrefix(DETECTED)
                val why = when {
                    method.startsWith(DETECTED) -> "detected"
                    method == AUTO -> "automatic"
                    else -> "picked in Microphone settings"
                }
                vqe = if (pick == AEC3) 0L else createVqe()
                if (vqe != 0L) {
                    vqeDelay = nativeVqeLatencyFrames()
                    heardRing = IntArray(vqeDelay + 1)
                    heardAt = 0
                    playedRing.fill(0)
                    playedAt = 0
                    enabled = true
                    checking = method == AUTO
                    loggedDelay = -1
                    loggedLag = -1
                    loggedKept = false
                    outputMoved = false
                    appliedDspFlags = -1
                    syncDspFlags()
                    ran(GTCRN, if (checking) "testing" else if (method.startsWith(DETECTED)) "detected" else "picked")
                    EchoCheck.started()
                    val testing = if (checking) ", ${EchoCheck.progress()}" else ""
                    val variant = if (vqeBenchMs.isNaN()) "KS-AEC INT8"
                    else "KS-AEC INT8, %.2f ms/frame".format(vqeBenchMs)
                    report("echo cancellation: KS-AEC ($variant, $why$testing), capture ${vqeDelay * 10} ms late")
                    return
                }
                val created = nativeCreate(RATE, RATE, false, residualGate.intercomOnly, residualGate.realtime)
                if (created == 0L) return
                handle = created
                vqeModelName = ""
                usesPrototype = (customDuplex && residualGate.intercomOnly) || (customRealtime && residualGate.realtime)
                enabled = true
                checking = false
                ran(AEC3, if (pick != AEC3) "unavailable" else if (method.startsWith(DETECTED)) "detected" else "picked")
                if (pick == AEC3) {
                    report("echo cancellation: AEC3 ($why)")
                } else {
                    report("echo cancellation: AEC3 (KS-AEC unavailable: $vqeWhyNot)")
                    // A CPU that cannot run KS-AEC never will: Automatic settles here.
                    if (method == AUTO && vqeUnavailable != null) detected(AEC3)
                }
            } else {
                enabled = false
                stopWorking()
                val wasVqe = vqe != 0L
                if (vqe != 0L) nativeVqeDestroy(vqe)
                vqe = 0L
                vqeDelay = 0
                appliedDspFlags = -1
                nativeDestroy(handle)
                handle = 0L
                usesPrototype = false
                streams.clear()
                streamsVersion = -1
                residualGate.reset()
                vqe49kHangover = 0
                updateFastSettle()
                report("echo cancellation: ${if (wasVqe) "KS-AEC" else "AEC3"} off")
            }
        }
    }

    /** Each frame's level after the canceller and before the gate, for [MicLevels]. */
    private var levels = DoubleArray(0)
    private var idleHeard = IntArray(0)
    private var refChunk = ShortArray(0)
    private var activeHeard = IntArray(0)
    private var activePlayed = IntArray(0)
    private var activeLeft = IntArray(0)

    /** One capture chunk of 16 kHz mono PCM16 whose last frame was heard at [heardNs], cleaned in place. */
    fun process(chunk: ByteArray, heardNs: Long) {
        process(chunk, heardNs, null)
    }

    /**
     * Clean [chunk] in place (using the ASR tap during normal wake-word and Assist listening,
     * or the Human-Ear tap during Intercom and Realtime duplex calls). When [humanChunk] is
     * provided during ASR-tap listening, it receives the simultaneous full-suppression
     * Human-Ear tap for RTSP audio streaming and this method returns true.
     */
    fun process(chunk: ByteArray, heardNs: Long, humanChunk: ByteArray?): Boolean {
        if (!enabled && !noiseSuppression) return false
        synchronized(lock) {
            val asrTapMode = usesAsrTap(residualGate.intercomOnly, residualGate.realtime)
            val wantAsr = vqe != 0L && asrTapMode
            val splitTarget = if (humanChunk != null && humanChunk.size >= chunk.size) humanChunk else null
            // Arbitration's levels come before the gate and the suppressor,
            // which only make the floor quieter.
            val cancelled = cancel(chunk, heardNs, wantAsr, if (wantAsr) splitTarget else null)
            if (cancelled) MicLevels.add(levels, chunk.size / FRAME_BYTES)
            else MicLevels.measure(chunk)
            var split = cancelled && wantAsr && splitTarget != null
            // KS-AEC cleans the voice tap with neural denoising, dereverberation and hum removal
            // while keeping the wake tap untouched. When AEC3, a light-budget CPU or raw capture
            // runs instead, run WebRTC NS on the voice tap so wake word detection stays untouched.
            val ns = if (vqe != 0L && dspFullBudget()) 0L else nsHandle
            if (ns != 0L) {
                if (splitTarget != null && asrTapMode) {
                    if (!split) {
                        System.arraycopy(chunk, 0, splitTarget, 0, chunk.size)
                        split = true
                    }
                    if (liveHumanStreamOpen()) {
                        var hat = 0
                        while (hat + FRAME_BYTES <= splitTarget.size) {
                            nativeNsProcess(ns, splitTarget, hat)
                            hat += FRAME_BYTES
                        }
                    }
                } else {
                    var at = 0
                    while (at + FRAME_BYTES <= chunk.size) {
                        nativeNsProcess(ns, chunk, at)
                        at += FRAME_BYTES
                    }
                }
            }
            return split
        }
    }

    /**
     * The canceller's share of [process], under [lock]. True when it ran,
     * with each frame's level before the gate in [levels].
     */
    private fun cancel(
        chunk: ByteArray,
        heardNs: Long,
        wantAsr: Boolean,
        splitHumanOut: ByteArray?,
    ): Boolean {
        if (!enabled) return false
        run {
            val h = if (vqe != 0L) vqe else handle
            if (h == 0L) return false
            val sources = EchoReference.snapshot()
            val refVersion = EchoReference.version
            val frames = chunk.size / FRAME_BYTES
            val need = frames * FRAME
            var fresh = false
            if (streams.isNotEmpty()) {
                for (stream in streams.values) {
                    stream.took = false
                    stream.drained = false
                    stream.lastTaken = 0
                }
            }
            for (source in sources) {
                val takenNs = System.nanoTime()
                val taken = source.take()
                val drained = source.drained
                if (taken != null) {
                    val stream = streams.getOrPut(source) { Stream() }
                    // Clear stale audio from a previous sound after an idle gap
                    // so a new answer never replays the end of the last one.
                    if (stream.endNs != 0L && takenNs - stream.endNs > IDLE_GAP_NS) {
                        stream.length = 0
                        stream.cursor.reset()
                    }
                    append(stream, taken)
                    if (!drained || taken.size >= need || stream.cursor.at == ReferenceCursor.UNPLACED) {
                        stream.endNs = takenNs
                    }
                    stream.took = true
                    stream.drained = drained
                    stream.lastTaken = taken.size
                    fresh = true
                }
            }
            if (streams.isNotEmpty() && refVersion != streamsVersion) {
                val iter = streams.keys.iterator()
                while (iter.hasNext()) {
                    if (!sources.contains(iter.next())) iter.remove()
                }
            }
            streamsVersion = refVersion
            if (!EchoReference.playedWithin(TAIL_MS) && !fresh) {
                stopWorking()
                // AEC3 takes over between sounds, so it starts at the beginning
                // of the next one: created in the middle of an answer on an
                // Echo Show 8 it found a delay of 0 to 16 ms against the real 96
                // and let the answer through.
                if (aec3Pending && vqe != 0L) switchToAec3()
                if (vqe != 0L) {
                    syncDspFlags()
                    val vqeWantAsr = wantAsr && vqe != 0L
                    idleThroughVqe(
                        chunk,
                        frames,
                        vqeWantAsr,
                        if (vqeWantAsr) splitHumanOut else null,
                        wantIdleDsp(),
                    )
                    return true
                }
                return false
            }
            syncDspFlags()
            if (!working) {
                working = true
                workingSinceNs = System.nanoTime()
                // The line at the end of this sound reports what was measured in it.
                EchoCheck.lastLeft = -1
            }
            if (outputMoved) {
                outputMoved = false
                if (vqe != 0L) {
                    nativeVqeRelock(vqe)
                    loggedDelay = -1
                    loggedLag = -1
                    loggedKept = false
                    report("KS-AEC echo delay measured again: the sound moved to another output")
                }
            }
            if (levels.size < frames) levels = DoubleArray(frames)
            for (stream in streams.values) {
                if (stream.took && (!stream.drained || stream.cursor.at == ReferenceCursor.UNPLACED)) {
                    val heard = stream.end - (stream.endNs - heardNs) * RATE / 1_000_000_000L
                    val target = heard - need
                    // Always allow placement and settling adjustments over the first 500 ms,
                    // while preventing partial end-of-utterance tail chunks from rewinding a settled cursor.
                    if (stream.cursor.at == ReferenceCursor.UNPLACED ||
                        stream.cursor.isSettling ||
                        stream.lastTaken >= need / 2 ||
                        target >= stream.cursor.at
                    ) {
                        stream.cursor.place(target)
                    }
                }
            }
            var switchTo = false
            val watchCpu = vqe != 0L && !aec3Pending
            val chunkStartNs = if (watchCpu) System.nanoTime() else 0L
            if (vqe != 0L) {
                if (refChunk.size < need) refChunk = ShortArray(need)
                if (activeHeard.size < frames) activeHeard = IntArray(frames)
                if (activePlayed.size < frames) activePlayed = IntArray(frames)
                if (activeLeft.size < frames) activeLeft = IntArray(frames)
                mixFrames(frames, need)
                val pcmArg: ByteArray
                val asrArg: ByteArray?
                if (wantAsr && splitHumanOut != null) {
                    System.arraycopy(chunk, 0, splitHumanOut, 0, chunk.size)
                    pcmArg = splitHumanOut
                    asrArg = chunk
                } else {
                    pcmArg = chunk
                    asrArg = if (wantAsr) chunk else null
                }
                nativeVqeActiveChunk(
                    h, pcmArg, asrArg, refChunk, frames,
                    activeHeard, activePlayed, activeLeft, levels, delayInfo,
                )
                for (f in 0 until frames) {
                    val heard = rememberHeard(activeHeard[f])
                    val played = rememberPlayed(activePlayed[f])
                    val left = activeLeft[f]
                    if (played >= 100) {
                        when (EchoCheck.playing(heard, left, checking)) {
                            AEC3 -> switchTo = true
                            GTCRN -> {
                                report("echo cancellation: KS-AEC (detected: %.0f dB under the microphone)".format(EchoCheck.lastRemovedDb))
                                ran(GTCRN, "detected")
                                detected(GTCRN)
                            }
                        }
                    }
                }
            } else {
                var at = 0
                for (f in 0 until frames) {
                    mixFrame(f)
                    for (i in 0 until FRAME) {
                        val v = mix[i].toInt()
                        mixBytes[i * 2] = v.toByte()
                        mixBytes[i * 2 + 1] = (v shr 8).toByte()
                    }
                    val heard = meanAbs(chunk, at)
                    val played = meanAbs(mixBytes, 0)
                    nativeRender(h, mixBytes, 0)
                    nativeCapture(h, chunk, at)
                    levels[f] = MicLevels.meanSquare(chunk, at)
                    val left = meanAbs(chunk, at)
                    if (residualGate.suppress(heard, played, left, subtractionOnly = usesPrototype)) {
                        java.util.Arrays.fill(chunk, at, at + FRAME_BYTES, 0)
                    }
                    at += FRAME_BYTES
                }
            }
            if (watchCpu && frames > 0) {
                val elapsedNs = System.nanoTime() - chunkStartNs
                if (elapsedNs > frames * 9_200_000L) {
                    slowChunks++
                    slowChunkNs += elapsedNs
                    slowChunkFrames += frames
                    if (slowChunks >= KS_AEC_SLOW_CHUNKS) {
                        val avgMs = (slowChunkNs / 1_000_000.0) / maxOf(slowChunkFrames, 1)
                        vqeAllowed = false
                        aec3Pending = true
                        report("KS-AEC sustained %.2f ms/frame, stepping down to AEC3".format(avgMs))
                    }
                } else if (slowChunks > 0) {
                    slowChunks = 0
                    slowChunkNs = 0L
                    slowChunkFrames = 0
                }
            }
            for (stream in streams.values) stream.cursor.advance(need)
            if (vqe != 0L) reportDelay(alreadyLoaded = true)
            if (switchTo) aec3Pending = true
        }
        return true
    }

    /**
     * The sound moved to another output (a speaker, headphones), where the
     * echo arrives at another delay: GTCRN finds it again at the next sound.
     * It keeps a delay for good once it has heard 4 s of a sound, and a
     * delay later than the real one cancels nothing. AEC3 follows the delay
     * on its own.
     */
    @Volatile private var outputMoved = false

    fun outputMoved() {
        rememberedDelaySamples = -1
        rememberedLagSamples = -1
        clearPersistedDelay()
        outputMoved = true
        updateFastSettle()
    }

    internal fun effectiveLagSamples(lagSamples: Int, shiftSamples: Int): Int =
        if (lagSamples >= 0) lagSamples else shiftSamples

    internal fun resolvedDelayMs(
        nativeDelayMs: Double,
        rememberedLag: Int,
        rememberedShift: Int,
    ): Double {
        if (!nativeDelayMs.isNaN()) return nativeDelayMs
        val fallback = effectiveLagSamples(rememberedLag, rememberedShift)
        return if (fallback >= 0) fallback / 16.0 else Double.NaN
    }

    /** GTCRN's echo delay as last logged: pre-filter shift, physical lag and lock state. */
    private var loggedDelay = -1
    private var loggedLag = -1
    private var loggedKept = false
    private val delayInfo = IntArray(4)

    /**
     * A line when GTCRN's echo delay changes or settles. Until it has heard
     * 4 s of a sound it follows each new estimate, and an estimate from a
     * short sound can be wrong: the log then shows it move to the right one.
     */
    private fun reportDelay(alreadyLoaded: Boolean = false) {
        if (!alreadyLoaded) nativeVqeDelayInfo(vqe, delayInfo)
        val delay = delayInfo[0]
        val lag = delayInfo[1]
        val kept = delayInfo[2] == 1
        if (delay < 0) return
        if (lag >= 0) loggedLag = lag
        if (kept) {
            rememberedDelaySamples = delay
            if (lag >= 0) rememberedLagSamples = lag
            if (delayInfo[3] >= 8) {
                savePersistedDelay(delay, rememberedLagSamples)
            }
            updateFastSettle()
        }
        if (delay == loggedDelay && kept == loggedKept) return
        loggedDelay = delay
        loggedKept = kept
        val shownMs = effectiveLagSamples(lag, delay) / 16
        report("KS-AEC echo delay %d ms (filter shift %d ms)%s".format(
            shownMs, delay / 16,
            if (kept) ", kept from here on" else ", still measuring (${delayInfo[3]} of 10 windows of sound)",
        ))
    }

    /** Records this frame's raw mic level and returns the level [vqeDelay] frames back. */
    private fun rememberHeard(heard: Int): Int {
        heardRing[heardAt] = heard
        heardAt = (heardAt + 1) % heardRing.size
        return heardRing[heardAt]
    }

    /** Records this frame's reference level and returns the level aligned to the echo delay. */
    private fun rememberPlayed(played: Int): Int {
        playedRing[playedAt] = played
        val lagSamples = effectiveLagSamples(
            if (loggedLag >= 0) loggedLag else rememberedLagSamples,
            if (loggedDelay >= 0) loggedDelay else rememberedDelaySamples,
        )
        val lagFrames = (if (lagSamples > 0) lagSamples / FRAME else 0).coerceIn(0, PLAYED_RING - vqeDelay - 1)
        val idx = (playedAt - vqeDelay - lagFrames + PLAYED_RING * 2) % PLAYED_RING
        playedAt = (playedAt + 1) % PLAYED_RING
        return playedRing[idx]
    }

    /** Nothing plays: pass the whole chunk through KS-AEC's delay (and on-demand Tap 1 cleanup when [work] is true) in one JNI call. */
    private fun idleThroughVqe(
        chunk: ByteArray,
        frames: Int,
        wantAsr: Boolean,
        splitHumanOut: ByteArray?,
        work: Boolean,
    ) {
        if (frames <= 0) return
        if (idleHeard.size < frames) idleHeard = IntArray(frames)
        if (levels.size < frames) levels = DoubleArray(frames)
        val pcmArg: ByteArray
        val asrArg: ByteArray?
        if (wantAsr && splitHumanOut != null) {
            System.arraycopy(chunk, 0, splitHumanOut, 0, chunk.size)
            pcmArg = splitHumanOut
            asrArg = chunk
        } else {
            pcmArg = chunk
            asrArg = if (wantAsr) chunk else null
        }
        nativeVqeIdleChunk(vqe, pcmArg, asrArg, frames, idleHeard, levels, work)
        for (f in 0 until frames) {
            val level = idleHeard[f]
            rememberHeard(level)
            rememberPlayed(0)
            EchoCheck.idle(level)
        }
    }

    /** Mean |sample| of the frame at [at]. */
    private fun meanAbs(pcm: ByteArray, at: Int): Int {
        var sum = 0
        for (i in 0 until FRAME) {
            val v = (pcm[at + i * 2].toInt() and 0xFF) or (pcm[at + i * 2 + 1].toInt() shl 8)
            sum += kotlin.math.abs(v.toShort().toInt())
        }
        return sum / FRAME
    }

    /** Scales the 10 ms PCM16 frame at [at] in place by [scale] (0..1). */
    private fun attenuateFrame(pcm: ByteArray, at: Int, scale: Float) {
        for (i in 0 until FRAME) {
            val idx = at + i * 2
            val raw = ((pcm[idx].toInt() and 0xFF) or (pcm[idx + 1].toInt() shl 8)).toShort().toInt()
            val out = (raw * scale).toInt().coerceIn(-32768, 32767)
            pcm[idx] = out.toByte()
            pcm[idx + 1] = (out shr 8).toByte()
        }
    }

    /** All [frames] ([need] samples) of this chunk from every source, summed into [refChunk]. */
    private fun mixFrames(frames: Int, need: Int) {
        java.util.Arrays.fill(refChunk, 0, need, 0)
        var firstStream = true
        for (stream in streams.values) {
            if (stream.length == 0 || stream.cursor.at == ReferenceCursor.UNPLACED) continue
            val first = stream.end - stream.length
            val cursorAt = stream.cursor.at
            val startIdx = (first - cursorAt).coerceIn(0L, need.toLong()).toInt()
            val endIdx = (first + stream.length - cursorAt).coerceIn(0L, need.toLong()).toInt()
            if (startIdx >= endIdx) continue
            val srcOff = (cursorAt + startIdx - first).toInt()
            val len = endIdx - startIdx
            if (firstStream) {
                System.arraycopy(stream.samples, srcOff, refChunk, startIdx, len)
                firstStream = false
            } else {
                for (i in 0 until len) {
                    val dst = startIdx + i
                    refChunk[dst] = (refChunk[dst] + stream.samples[srcOff + i])
                        .coerceIn(-32768, 32767)
                        .toShort()
                }
            }
        }
    }

    /** Frame [f] of this chunk from every source, read at its cursor and summed into [mix]. */
    private fun mixFrame(f: Int) {
        java.util.Arrays.fill(mix, 0)
        for (stream in streams.values) {
            if (stream.length == 0 || stream.cursor.at == ReferenceCursor.UNPLACED) continue
            val first = stream.end - stream.length
            val from = stream.cursor.at + f * FRAME
            for (i in 0 until FRAME) {
                val at = from + i - first
                if (at < 0 || at >= stream.length) continue
                mix[i] = (mix[i] + stream.samples[at.toInt()]).coerceIn(-32768, 32767).toShort()
            }
        }
    }

    private fun append(stream: Stream, samples: ShortArray) {
        val buffer = stream.samples
        if (samples.size >= buffer.size) {
            System.arraycopy(samples, samples.size - buffer.size, buffer, 0, buffer.size)
            stream.length = buffer.size
        } else {
            val drop = maxOf(0, stream.length + samples.size - buffer.size)
            if (drop > 0) {
                System.arraycopy(buffer, drop, buffer, 0, stream.length - drop)
                stream.length -= drop
            }
            System.arraycopy(samples, 0, buffer, stream.length, samples.size)
            stream.length += samples.size
        }
        stream.end += samples.size
    }

    /**
     * Back to idle, and a line for the log: how long it worked and the echo
     * delay it found (the time from a sound playing to its echo in the
     * microphone, 110 to 130 ms on a Galaxy Tab S8).
     */
    private fun stopWorking() {
        if (!working) return
        working = false
        residualGate.reset()
        vqe49kHangover = 0
        for (stream in streams.values) {
            stream.length = 0
            stream.endNs = 0L
            stream.cursor.reset()
        }
        val delayMs = when {
            vqe != 0L -> resolvedDelayMs(nativeVqeDelayMs(vqe), rememberedLagSamples, rememberedDelaySamples)
            handle != 0L -> nativeStats(handle)[1]
            else -> return
        }
        val seconds = (System.nanoTime() - workingSinceNs) / 1_000_000_000.0
        val measured = if (vqe != 0L && EchoCheck.lastLeft >= 0) {
            ", echo left %d (%.0f dB under the microphone%s)".format(
                EchoCheck.lastLeft, EchoCheck.lastRemovedDb,
                if (EchoCheck.lastRoomRatio.isNaN()) "" else ", %.1fx the room".format(EchoCheck.lastRoomRatio),
            )
        } else ""
        report("%s cancelled for %.1f s, echo delay %s%s%s".format(
            if (vqe != 0L) "KS-AEC" else "AEC3",
            seconds, if (delayMs.isNaN()) "not found" else "${delayMs.toInt()} ms", measured,
            if (checking) ", ${EchoCheck.progress()}" else "",
        ))
    }

    @JvmStatic private external fun nativeCreate(captureRate: Int, renderRate: Int, noiseSuppression: Boolean, intercom: Boolean, realtime: Boolean): Long
    @JvmStatic private external fun nativePrototypeAvailable(realtime: Boolean): Boolean
    @JvmStatic private external fun nativeRender(handle: Long, pcm: ByteArray, offset: Int)
    @JvmStatic private external fun nativeCapture(handle: Long, pcm: ByteArray, offset: Int)
    @JvmStatic private external fun nativeStats(handle: Long): DoubleArray
    @JvmStatic private external fun nativeDestroy(handle: Long)
    @JvmStatic private external fun nativeNsCreate(rate: Int): Long
    @JvmStatic private external fun nativeNsProcess(handle: Long, pcm: ByteArray, offset: Int)
    @JvmStatic private external fun nativeVqePrefer200K(): Boolean
    @JvmStatic private external fun nativeVqeSupported(): Boolean
    @JvmStatic private external fun nativeVqeCreate(modelPath: String): Long
    @JvmStatic private external fun nativeVqeLatencyFrames(): Int
    @JvmStatic private external fun nativeVqeBenchHopUs(handle: Long): Int
    @JvmStatic private external fun nativeVqeRender(handle: Long, pcm: ByteArray, offset: Int)
    @JvmStatic private external fun nativeVqeCapture(handle: Long, pcm: ByteArray, offset: Int, work: Boolean)
    @JvmStatic private external fun nativeVqeIdleChunk(handle: Long, pcm: ByteArray, asrPcm: ByteArray?, frames: Int, inMeanAbs: IntArray, outMeanSq: DoubleArray, work: Boolean)
    @JvmStatic private external fun nativeVqeActiveChunk(
        handle: Long,
        pcm: ByteArray,
        asrPcm: ByteArray?,
        refPcm: ShortArray,
        frames: Int,
        inMeanAbs: IntArray,
        refMeanAbs: IntArray,
        outMeanAbs: IntArray,
        outMeanSq: DoubleArray,
        delayOut: IntArray,
    )
    @JvmStatic private external fun nativeVqeDelayMs(handle: Long): Double
    @JvmStatic private external fun nativeVqeDelayInfo(handle: Long, out: IntArray)
    @JvmStatic private external fun nativeVqeRelock(handle: Long)
    @JvmStatic private external fun nativeVqeSeedDelay(handle: Long, delaySamples: Int)
    @JvmStatic private external fun nativeVqeSetDspFlags(handle: Long, flags: Int)
    @JvmStatic private external fun nativeVqeNotifyUtterance(handle: Long)
    @JvmStatic private external fun nativeVqeTelemetry(handle: Long, out: FloatArray)
    @JvmStatic private external fun nativeVqeDestroy(handle: Long)
}
