package me.jxl.kiosk_satellite.btproxy

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.content.Context
import android.os.Binder
import android.os.Process
import java.util.concurrent.atomic.AtomicLong

/**
 * Loaded by Shizuku in its privileged process (shell uid 2000 or root uid 0)
 * to confirm BLE Just Works consent prompts for active proxy GATT links.
 *
 * AOSP grants BLUETOOTH_PRIVILEGED to com.android.shell, so calling the
 * public BluetoothDevice.setPairingConfirmation API from a shell-attributed
 * context completes Just Works SMP without hidden API reflection.
 */
class ShizukuBtPairingService(private val context: Context) : IShizukuBtPairing.Stub() {
    private val ownerUid = context.applicationInfo.uid
    private val lastActiveAt = AtomicLong(System.currentTimeMillis())

    init {
        Thread({
            while (true) {
                Thread.sleep(15_000)
                if (System.currentTimeMillis() - lastActiveAt.get() >= 60_000) {
                    Process.killProcess(Process.myPid())
                }
            }
        }, "shizuku-bt-pair-idle").apply {
            isDaemon = true
            start()
        }
    }

    @SuppressLint("MissingPermission")
    override fun confirmPairing(address: String): Boolean {
        check(Binder.getCallingUid() == ownerUid) { "Caller is not Kiosk Satellite" }
        lastActiveAt.set(System.currentTimeMillis())
        if (!BluetoothAdapter.checkBluetoothAddress(address)) return false
        return try {
            val adapter = resolveAdapter() ?: return false
            if (!adapter.isEnabled) return false
            val device = adapter.getRemoteDevice(address)
            if (device.bondState != BluetoothDevice.BOND_BONDING) return false
            device.setPairingConfirmation(true)
        } catch (_: Throwable) {
            false
        }
    }

    override fun destroy() {
        check(Binder.getCallingUid() in setOf(ownerUid, 0, 2000)) {
            "Caller cannot stop this pairing helper"
        }
        Process.killProcess(Process.myPid())
    }

    @Suppress("DEPRECATION")
    private fun resolveAdapter(): BluetoothAdapter? {
        ensureBluetoothServiceManager()
        if (Process.myUid() == 2000) {
            // Match AttributionSource packageName to uid 2000 so AppOpsManager
            // accepts the Bluetooth call on Android 12 and newer.
            val shellAdapter = runCatching {
                val shellContext = context.createPackageContext("com.android.shell", 0)
                (shellContext.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)
                    ?.adapter
            }.getOrNull()
            if (shellAdapter != null) return shellAdapter
        }
        return BluetoothAdapter.getDefaultAdapter()
    }

    /**
     * Standalone app_process helpers launched by Shizuku do not run
     * ActivityThread.initializeMainlineModules(), leaving
     * BluetoothFrameworkInitializer without a BluetoothServiceManager on
     * Android 13 and newer.
     */
    private fun ensureBluetoothServiceManager() {
        runCatching {
            val initClass = Class.forName("android.bluetooth.BluetoothFrameworkInitializer")
            val existing = initClass.getMethod("getBluetoothServiceManager").invoke(null)
            if (existing == null) {
                val mgrClass = Class.forName("android.os.BluetoothServiceManager")
                val mgr = mgrClass.getDeclaredConstructor().newInstance()
                initClass.getMethod("setBluetoothServiceManager", mgrClass).invoke(null, mgr)
            }
        }
    }
}
