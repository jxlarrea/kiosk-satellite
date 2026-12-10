package me.jxl.kiosk_satellite

import android.content.Context
import android.os.Build

/**
 * Remembers that this device aborted a silent self-update Android allows.
 *
 * On Android 12 and newer an app that is its own installer of record may
 * update itself with no confirmation. Xiaomi's MIUI and HyperOS abort every
 * such install within seconds ("INSTALL_FAILED_ABORTED: Permission denied",
 * issues #768 and #1820). The app still counted as able to install silently,
 * so the remote admin said the update needed no confirmation, the page of
 * the update helper stayed hidden and every update spent an attempt on the
 * refusal before the confirm screen came up.
 *
 * Only a refusal on a Xiaomi device is kept. Elsewhere one aborted install
 * is no proof of a rule, and a kiosk that stopped installing silently for
 * good would be worse than one failed attempt. The refusal is kept for the
 * Android build it happened on, so an OS update or another ROM gets a fresh
 * attempt.
 */
object SilentInstallRefusal {
    private const val PREFS = "ks_installer"
    private const val KEY = "silent_refused_on"

    /** Whether this Android build refused a silent self-update before. */
    fun remembered(context: Context): Boolean =
        applies(prefs(context).getString(KEY, null), Build.FINGERPRINT)

    /** Called when a silent session was aborted with nothing on screen. */
    fun remember(context: Context) {
        if (!lasting(Build.MANUFACTURER)) return
        prefs(context).edit().putString(KEY, Build.FINGERPRINT).apply()
    }

    internal fun lasting(manufacturer: String?): Boolean =
        manufacturer.equals("Xiaomi", ignoreCase = true)

    internal fun applies(refusedOn: String?, fingerprint: String?): Boolean =
        !refusedOn.isNullOrEmpty() && refusedOn == fingerprint

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}
