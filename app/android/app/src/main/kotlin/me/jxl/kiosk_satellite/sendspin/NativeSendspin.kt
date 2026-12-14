package me.jxl.kiosk_satellite.sendspin

import java.nio.ByteBuffer

/**
 * Callbacks from the native sendspin-cpp bridge (libsendspin_jni).
 *
 * Threading: [onAudioWrite] fires on the native sync task thread and is the
 * hot path. All other callbacks fire on the native main loop thread. None of
 * these run on the Android main thread.
 */
interface NativeSendspinCallbacks {
    /**
     * Write [length] bytes of decoded PCM from the session's shared direct
     * staging buffer to the audio output, blocking at most [timeoutMs].
     * [bitDepth] is 16 or 32 (24-bit streams are unpacked to 32-bit signed
     * little-endian on the native side). Returns the number of output bytes
     * written, rounded to a whole number of PCM frames.
     */
    fun onAudioWrite(
        length: Int,
        sampleRate: Int,
        channels: Int,
        bitDepth: Int,
        timeoutMs: Int,
    ): Int

    /** The next write is the stream's first music rather than the engine's leading silence. */
    fun onAudioStart()

    fun onStreamStart(sampleRate: Int, channels: Int, bitDepth: Int)

    fun onStreamEnd()

    fun onVolumeChanged(volume: Int)

    fun onMuteChanged(muted: Boolean)

    fun onStaticDelayChanged(delayMs: Int)

    /** Absent strings arrive null and absent numerics arrive -1. */
    fun onMetadata(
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
    )

    /**
     * The server's cover changed: [seq] names the frame now shown, 0 when it
     * was cleared. The bytes stay native until [NativeSendspin.nativeGetArtwork].
     */
    fun onArtwork(seq: Int)

    /** playbackState: -1 unknown, 0 stopped, 1 playing. */
    fun onGroupUpdate(playbackState: Int, groupId: String?, groupName: String?)

    /** [commands] is a comma-separated list of protocol command names. */
    fun onControllerState(
        commands: String,
        volume: Int,
        muted: Boolean,
        repeat: String,
        shuffle: Boolean,
        seekMaxMs: Long,
    )

    fun onTimeSyncUpdated(errorUs: Float)

    /** [serverName] is populated once the server's hello info is available. */
    fun onConnectionChanged(connected: Boolean, paired: Boolean, serverName: String?)

    /** A persistent identity or pairing record file changed on disk. */
    fun onPersistenceChanged()

    fun onRequestHighPerformance()

    fun onReleaseHighPerformance()
}

/**
 * JNI surface of the native SendSpin engine. The protocol, Noise KKpsk2
 * transport, time sync, decoding and playback scheduling live in sendspin-cpp,
 * while Kotlin provides the audio output and reports playback progress back via
 * [nativeNotifyAudioPlayed].
 */
object NativeSendspin {
    // Matches sendspin::SendspinGoodbyeReason.
    const val REASON_ANOTHER_SERVER = 0
    const val REASON_SHUTDOWN = 1
    const val REASON_RESTART = 2
    const val REASON_USER_REQUEST = 3

    // Codec ids in the flattened formats array.
    const val CODEC_FLAC = 0
    const val CODEC_OPUS = 1
    const val CODEC_PCM = 2

    init {
        System.loadLibrary("sendspin_jni")
    }

    /**
     * [persistenceDir] stores the device's static X25519 keypair, pairing
     * records and output delay. [pcmBuffer] is a direct ByteBuffer reused
     * across every [NativeSendspinCallbacks.onAudioWrite] call. [formats] is a
     * flattened list of supported formats, four ints each: codec id, channels,
     * sample rate and bit depth, in advertised preference order. [artworkSize]
     * is the side of the square box the server fits covers into. Returns 0 on
     * failure.
     */
    external fun nativeCreate(
        callbacks: NativeSendspinCallbacks,
        persistenceDir: String,
        pcmBuffer: ByteBuffer,
        name: String,
        productName: String,
        manufacturer: String,
        softwareVersion: String,
        audioBufferCapacity: Int,
        fixedDelayUs: Int,
        initialStaticDelayMs: Int,
        formats: IntArray,
        artworkSize: Int,
        unpairedAccessEnabled: Boolean,
    ): Long

    external fun nativeStart(handle: Long): Boolean

    /** The 43-char base64url(X25519 public key) client_id provisioned at [nativeStart]. */
    external fun nativeGetClientId(handle: Long): String

    /** The 107-char SP:-prefixed pairing token provisioned at [nativeStart]. */
    external fun nativeGetPairingToken(handle: Long): String

    external fun nativeSetUnpairedAccessEnabled(handle: Long, enabled: Boolean)

    external fun nativeIsPaired(handle: Long): Boolean

    external fun nativeConnect(handle: Long, url: String)

    external fun nativeDisconnect(handle: Long, reason: Int)

    external fun nativeDestroy(handle: Long)

    /** Thread-safe, called from the playback feedback loop. */
    external fun nativeNotifyAudioPlayed(handle: Long, frames: Int, timestampUs: Long)

    external fun nativeUpdateVolume(handle: Long, volume: Int)

    external fun nativeUpdateMuted(handle: Long, muted: Boolean)

    external fun nativeUpdateStaticDelay(handle: Long, delayMs: Int)

    /** [command] is a protocol command name, e.g. "play", and [arg] carries volume/seek values. */
    external fun nativeSendCommand(handle: Long, command: String, arg: Long): Boolean

    external fun nativeSetNetworkReady(handle: Long, ready: Boolean)

    external fun nativeIsConnected(handle: Long): Boolean

    external fun nativeIsTimeSynced(handle: Long): Boolean

    external fun nativeGetTrackProgressMs(handle: Long): Int

    external fun nativeGetTrackDurationMs(handle: Long): Int

    /** The cover's encoded bytes while [seq] is still the shown frame, else null. */
    external fun nativeGetArtwork(handle: Long, seq: Int): ByteArray?

    /** SendspinClient::now_us() (CLOCK_MONOTONIC_RAW), the clock domain of [nativeNotifyAudioPlayed]. */
    external fun nativeMonotonicTimeUs(): Long

    /** 0 none .. 5 verbose, matching sendspin::LogLevel. */
    external fun nativeSetLogLevel(level: Int)
}
