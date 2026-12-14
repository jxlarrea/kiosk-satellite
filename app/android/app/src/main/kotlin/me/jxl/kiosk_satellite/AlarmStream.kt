package me.jxl.kiosk_satellite

import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Resources
import android.media.AudioManager
import android.util.Log
import kotlin.math.roundToInt

/**
 * Who has the alarm stream's level, and what it was before they took it.
 *
 * Two things play on the alarm stream: an alarm's ring at the alarm volume
 * and a notification sound told to ignore the device volume (issue #1929).
 * They can overlap, so neither may save and restore the level on its own:
 * a ring that starts under a sound would save the sound's level and leave
 * the stream there for good. The level from before the first of them is
 * kept here once and put back when the last one ends.
 *
 * A ring sets the stream to its share of the range. A sound sets it to the
 * top and carries its own volume as track gain, which gives it the same
 * fine steps it has on the media stream where the alarm stream has seven.
 * While a ring holds the stream a sound plays under the ring's level.
 */
internal class AlarmStreamHolds {
    private var saved: Int? = null
    private var ring: Double? = null
    private val sounds = mutableSetOf<String>()

    val held: Boolean get() = ring != null || sounds.isNotEmpty()

    fun ring(share: Double, current: Int, max: Int): Int? =
        change(current, max) { ring = share.coerceIn(0.0, 1.0) }

    fun ringEnded(current: Int, max: Int): Int? = change(current, max) { ring = null }

    fun sound(id: String, current: Int, max: Int): Int? = change(current, max) { sounds.add(id) }

    fun soundEnded(id: String, current: Int, max: Int): Int? =
        change(current, max) { sounds.remove(id) }

    /** The level the stream should be set to after [mutate], or null to
     *  leave it where it is. */
    private fun change(current: Int, max: Int, mutate: () -> Unit): Int? {
        val was = held
        mutate()
        if (!held) {
            val back = saved
            saved = null
            return if (was) back else null
        }
        if (!was) saved = current
        val share = ring ?: 1.0
        // Never silent for a share above nothing: one step is the least.
        return (share * max).roundToInt().coerceIn(if (share > 0) 1 else 0, max)
    }
}

/** [AlarmStreamHolds] on the device's alarm stream. */
internal object AlarmStream {
    private const val TAG = "AlarmStream"
    private val holds = AlarmStreamHolds()
    private var single: Boolean? = null

    /**
     * False where Android has one volume for every stream: Android TV, and
     * builds configured that way. The alarm stream is the media volume
     * under another name there, so a sound that set it to the top would
     * turn up everything else that plays. Such a device keeps its sounds
     * on the media stream.
     */
    @Synchronized
    fun apart(context: Context): Boolean {
        single?.let { return !it }
        val one = try {
            val id = Resources.getSystem().getIdentifier("config_single_volume", "bool", "android")
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
                (id != 0 && Resources.getSystem().getBoolean(id))
        } catch (_: Exception) {
            false
        }
        single = one
        return !one
    }

    fun ring(context: Context, share: Double) = apply(context) { c, m -> holds.ring(share, c, m) }

    fun ringEnded(context: Context) = apply(context) { c, m -> holds.ringEnded(c, m) }

    fun sound(context: Context, id: String) = apply(context) { c, m -> holds.sound(id, c, m) }

    fun soundEnded(context: Context, id: String) =
        apply(context) { c, m -> holds.soundEnded(id, c, m) }

    @Synchronized
    private fun apply(context: Context, step: (current: Int, max: Int) -> Int?) {
        try {
            val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val level = step(
                audio.getStreamVolume(AudioManager.STREAM_ALARM),
                audio.getStreamMaxVolume(AudioManager.STREAM_ALARM),
            ) ?: return
            audio.setStreamVolume(AudioManager.STREAM_ALARM, level, 0)
        } catch (e: Exception) {
            // Do Not Disturb policy access on some ROMs: play at the
            // stream's own level rather than not at all.
            Log.w(TAG, "alarm volume not set: $e")
        }
    }
}
