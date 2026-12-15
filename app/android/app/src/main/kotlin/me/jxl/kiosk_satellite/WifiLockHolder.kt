package me.jxl.kiosk_satellite

import android.content.Context
import android.net.wifi.WifiManager

/**
 * One process-wide keep-Wi-Fi-awake lock, shared by every feature that must
 * stay reachable while the screen is off.
 *
 * Minutes into a dark spell, OEM Wi-Fi power saving naps the radio. How that
 * lands depends on the hardware: a Galaxy Tab S9 drops the connection outright
 * every 10 to 30 dark minutes, while a Lenovo M10 Plus keeps the association
 * but delays traffic long enough that a keepalive misses its answer
 * every single cycle, flapping the device's Home Assistant entities
 * unavailable about once a minute (issue #184). Either way, everything that
 * makes a dark kiosk reachable — ESPHome, the dashboard's websocket, the remote
 * admin, adb — suffers together.
 *
 * Holder: the Kiosk Satellite Service for its lifetime, so the radio is
 * held whenever the process is. Refcounted so a second owner can join.
 *
 * HIGH_PERF, not LOW_LATENCY: the low-latency mode only applies while the
 * acquiring app is foreground with the screen ON, and the whole point is the
 * screen-off spell. Deprecated on paper, still the mode that holds the radio
 * through screen-off power saving in practice. Wall-powered kiosks pay
 * nothing that matters for it.
 *
 * From Android 14, WifiLockManager silently converts this acquisition to a
 * low-latency lock (gated on the DeviceConfig flag
 * wifi/high_perf_lock_deprecated, default true), which by the rule above is
 * inert for the entire dark spell: dumpsys wifi shows the lock as type=4
 * instead of type=3 and "Current operation mode: 0" once the screen is off.
 * Nothing an app can do restores it; the shell command
 * `device_config put wifi high_perf_lock_deprecated false` does (documented
 * in docs/permissions.md), and a 30-minute dark soak on a Galaxy Tab S8
 * showed the radio napping at minute 12 without it and staying up with it.
 */
object WifiLockHolder {
    private var appContext: Context? = null
    private var lock: WifiManager.WifiLock? = null
    private var refs = 0
    private var suppressed = false

    /** Whether the radio is currently being held, for the status page. */
    val isHeld: Boolean
        get() = synchronized(this) { lock?.isHeld == true }

    /** Whether Battery Saver Mode is holding the Wi-Fi lock off. */
    val isSuppressed: Boolean
        get() = synchronized(this) { suppressed }

    @Synchronized
    fun acquire(context: Context) {
        val app = context.applicationContext ?: context
        appContext = app
        BatterySaverLocks.ensureInitialized(app)
        suppressed = BatterySaverLocks.wifiLockSuppressed
        refs++
        syncLocked()
    }

    @Synchronized
    fun release() {
        if (refs > 0) refs--
        syncLocked()
    }

    @Synchronized
    fun setSuppressed(context: Context, value: Boolean) {
        appContext = context.applicationContext ?: context
        suppressed = value
        syncLocked()
    }

    @Synchronized
    private fun syncLocked() {
        val shouldHold = refs > 0 && !suppressed
        if (shouldHold) {
            if (lock != null) return
            val ctx = appContext ?: return
            try {
                @Suppress("DEPRECATION")
                lock = (ctx.getSystemService(Context.WIFI_SERVICE) as WifiManager)
                    .createWifiLock(
                        WifiManager.WIFI_MODE_FULL_HIGH_PERF, "ks:screen-off-wifi")
                    .also {
                        it.setReferenceCounted(false)
                        it.acquire()
                    }
            } catch (_: Exception) {
                // No Wi-Fi service (ethernet-only hardware): nothing to hold.
            }
        } else {
            lock?.let { runCatching { if (it.isHeld) it.release() } }
            lock = null
        }
    }
}
