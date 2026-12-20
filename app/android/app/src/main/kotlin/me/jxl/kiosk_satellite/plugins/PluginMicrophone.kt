package me.jxl.kiosk_satellite.plugins

import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioManager
import android.util.Log

/** What a plugin asked openMicrophone for, checked. */
data class PluginMicrophoneRequest(
    val passive: Boolean,
    val timeoutMs: Long,
) {
    companion object {
        fun parse(options: Map<String, Any?>): PluginMicrophoneRequest {
            require(options.keys.all { it in setOf("passive", "timeoutSeconds") }) { "Unknown microphone option" }
            val passive = options["passive"] ?: false
            require(passive is Boolean) { "Microphone passive must be a boolean" }
            val timeoutSeconds = whole(options["timeoutSeconds"], 0, 0..3600, "Microphone timeoutSeconds must be 0 to 3600")
            return PluginMicrophoneRequest(passive, timeoutSeconds * 1000L)
        }

        private fun whole(value: Any?, default: Int, range: IntRange, message: String): Int {
            if (value == null) return default
            require(value is Number && value.toDouble() == Math.floor(value.toDouble()) && value.toInt() in range) { message }
            return value.toInt()
        }
    }
}

/** Why a microphone claim ended, as the plugin hears it. */
val PLUGIN_MICROPHONE_REASONS = setOf("closed", "timeout", "permission", "no_microphone", "microphone_failed")

/** Whether the device reports built-in microphone support or a connected audio input. */
fun hasMicrophoneHardware(context: Context): Boolean {
    if (context.packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE)) return true
    val audio = context.getSystemService(AudioManager::class.java) ?: return false
    return audio.getDevices(AudioManager.GET_DEVICES_INPUTS).isNotEmpty()
}

/**
 * Hands 16 kHz mono PCM16 chunks from MicRecorder to any plugins listening
 * through openMicrophone. MicRecorder and PluginBridge live in the same
 * process, so frames never cross the Flutter channel.
 */
object PluginMicrophoneFrames {
    const val SAMPLE_RATE = 16000
    const val CHANNELS = 1

    /** Set while at least one plugin holds a microphone claim. Called on the capture thread. */
    @Volatile var sink: ((ByteArray, Long) -> Unit)? = null

    /** A failing frame is a skipped frame: this runs on MicRecorder's capture thread. */
    fun offer(pcm: ByteArray, timestampNanos: Long) {
        val target = sink ?: return
        if (pcm.isEmpty()) return
        try { target(pcm, timestampNanos) } catch (e: Exception) { Log.w("PluginMicrophone", "frame dropped: $e") }
    }
}
