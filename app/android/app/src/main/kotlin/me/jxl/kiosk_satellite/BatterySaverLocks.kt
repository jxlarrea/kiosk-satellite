package me.jxl.kiosk_satellite

import android.content.Context
import android.net.wifi.WifiManager
import android.os.PowerManager
import java.util.Collections
import java.util.WeakHashMap
import java.util.concurrent.CopyOnWriteArraySet

/**
 * Process-wide coordinator for Android system locks governed by Battery Saver
 * Mode. Persisted in [PREFS] so sticky service restarts and boot receivers
 * honor the user's choices before the Dart engine finishes booting.
 */
object BatterySaverLocks {
    private const val PREFS = "ks_service"
    private const val KEY_MULTICAST = "bs_multicast_lock"
    private const val KEY_WIFI = "bs_wifi_lock"
    private const val KEY_CPU = "bs_cpu_lock"

    @Volatile private var initialized = false
    @Volatile var multicastSuppressed = false
        private set
    @Volatile var wifiLockSuppressed = false
        private set
    @Volatile var cpuLockSuppressed = false
        private set
    @Volatile var screenInteractive = true
        private set

    /** True while multicast locks are suppressed and the screen is off. */
    val multicastIdle: Boolean
        get() = multicastSuppressed && !screenInteractive

    private val multicastLocks: MutableSet<ManagedMulticastLock> =
        Collections.synchronizedSet(Collections.newSetFromMap(WeakHashMap()))
    private val multicastIdleListeners = CopyOnWriteArraySet<(Boolean) -> Unit>()
    private val wifiListeners = CopyOnWriteArraySet<(Boolean) -> Unit>()
    private val cpuListeners = CopyOnWriteArraySet<(Boolean) -> Unit>()

    @Synchronized
    fun ensureInitialized(context: Context) {
        if (initialized) return
        val app = context.applicationContext ?: context
        val prefs = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        multicastSuppressed = prefs.getBoolean(KEY_MULTICAST, false)
        wifiLockSuppressed = prefs.getBoolean(KEY_WIFI, false)
        cpuLockSuppressed = prefs.getBoolean(KEY_CPU, false)
        val pm = app.getSystemService(Context.POWER_SERVICE) as? PowerManager
        if (pm != null) screenInteractive = pm.isInteractive
        initialized = true
        WifiLockHolder.setSuppressed(app, wifiLockSuppressed)
    }

    fun isMulticastSuppressed(context: Context): Boolean {
        ensureInitialized(context)
        return multicastSuppressed
    }

    fun isWifiSuppressed(context: Context): Boolean {
        ensureInitialized(context)
        return wifiLockSuppressed
    }

    fun isCpuSuppressed(context: Context): Boolean {
        ensureInitialized(context)
        return cpuLockSuppressed
    }

    fun apply(
        context: Context,
        multicast: Boolean,
        wifi: Boolean,
        cpu: Boolean,
        screenOn: Boolean? = null,
    ) {
        val app = context.applicationContext ?: context
        ensureInitialized(app)
        val prevMulticast: Boolean
        val prevWifi: Boolean
        val prevCpu: Boolean
        val prevIdle: Boolean
        val nextIdle: Boolean
        synchronized(this) {
            prevMulticast = multicastSuppressed
            prevWifi = wifiLockSuppressed
            prevCpu = cpuLockSuppressed
            prevIdle = multicastIdle
            multicastSuppressed = multicast
            wifiLockSuppressed = wifi
            cpuLockSuppressed = cpu
            if (screenOn != null) screenInteractive = screenOn
            nextIdle = multicastIdle
            app.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putBoolean(KEY_MULTICAST, multicast)
                .putBoolean(KEY_WIFI, wifi)
                .putBoolean(KEY_CPU, cpu)
                .apply()
        }
        if (prevMulticast != multicast) {
            val snapshot = synchronized(multicastLocks) { multicastLocks.toList() }
            for (lock in snapshot) lock.sync()
        }
        if (prevIdle != nextIdle) {
            for (listener in multicastIdleListeners) listener(nextIdle)
        }
        if (prevWifi != wifi) {
            WifiLockHolder.setSuppressed(app, wifi)
            for (listener in wifiListeners) listener(wifi)
        }
        if (prevCpu != cpu) {
            if (cpu && !screenInteractive) CrashSelfHeal.disarm(app)
            for (listener in cpuListeners) listener(cpu)
        }
    }

    fun onScreenInteractiveChanged(context: Context, interactive: Boolean) {
        val app = context.applicationContext ?: context
        ensureInitialized(app)
        val prevIdle: Boolean
        val nextIdle: Boolean
        synchronized(this) {
            prevIdle = multicastIdle
            screenInteractive = interactive
            nextIdle = multicastIdle
        }
        if (prevIdle != nextIdle) {
            for (listener in multicastIdleListeners) listener(nextIdle)
        }
    }

    fun addMulticastIdleListener(listener: (Boolean) -> Unit) {
        multicastIdleListeners.add(listener)
    }

    fun removeMulticastIdleListener(listener: (Boolean) -> Unit) {
        multicastIdleListeners.remove(listener)
    }

    fun addWifiListener(listener: (Boolean) -> Unit) {
        wifiListeners.add(listener)
    }

    fun removeWifiListener(listener: (Boolean) -> Unit) {
        wifiListeners.remove(listener)
    }

    fun addCpuListener(listener: (Boolean) -> Unit) {
        cpuListeners.add(listener)
    }

    fun removeCpuListener(listener: (Boolean) -> Unit) {
        cpuListeners.remove(listener)
    }

    internal fun registerMulticastLock(lock: ManagedMulticastLock) {
        multicastLocks.add(lock)
    }

    /** Reset in-memory state between unit tests. */
    internal fun resetForTests() {
        synchronized(this) {
            initialized = false
            multicastSuppressed = false
            wifiLockSuppressed = false
            cpuLockSuppressed = false
            screenInteractive = true
        }
        val snapshot = synchronized(multicastLocks) { multicastLocks.toList() }
        for (lock in snapshot) lock.sync()
    }
}

/**
 * Wrapper around [WifiManager.MulticastLock] that holds the platform lock only
 * while the caller wants it AND [BatterySaverLocks.multicastSuppressed] is off.
 */
class ManagedMulticastLock(context: Context, private val tag: String) {
    private val appContext: Context = context.applicationContext ?: context
    private var lock: WifiManager.MulticastLock? = null
    private var wanted = false

    init {
        BatterySaverLocks.ensureInitialized(appContext)
        BatterySaverLocks.registerMulticastLock(this)
    }

    val isHeld: Boolean
        get() = synchronized(this) { lock?.isHeld == true }

    @Synchronized
    fun acquire() {
        wanted = true
        sync()
    }

    @Synchronized
    fun release() {
        wanted = false
        sync()
    }

    @Synchronized
    fun refresh() {
        if (!wanted) return
        releaseUnderlying()
        sync()
    }

    @Synchronized
    internal fun sync() {
        val shouldHold = wanted && !BatterySaverLocks.multicastSuppressed
        if (shouldHold) {
            if (lock?.isHeld == true) return
            runCatching {
                val wm = appContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                lock = wm?.createMulticastLock(tag)?.apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }
        } else {
            releaseUnderlying()
        }
    }

    @Synchronized
    private fun releaseUnderlying() {
        val current = lock ?: return
        lock = null
        runCatching {
            if (current.isHeld) current.release()
        }
    }
}
