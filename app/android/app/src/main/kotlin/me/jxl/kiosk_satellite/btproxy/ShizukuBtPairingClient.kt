package me.jxl.kiosk_satellite.btproxy

import android.content.ComponentName
import android.content.Context
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import rikka.shizuku.Shizuku
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/**
 * Asynchronous BLE Just Works pairing confirmation hook for [GattEngine].
 * Returns true if an asynchronous confirmation attempt was dispatched and
 * false when no privileged helper is available.
 */
internal interface PairingConfirmer {
    fun confirmAsync(address: String, onResult: (Boolean) -> Unit): Boolean
    fun shutdown() {}
}

/**
 * Confirms BLE Just Works pairing prompts through [ShizukuBtPairingService]
 * when Shizuku is running and granted to Kiosk Satellite.
 */
internal class ShizukuBtPairingClient(private val context: Context) : PairingConfirmer {
    private val main = Handler(Looper.getMainLooper())
    private val closed = AtomicBoolean(false)
    private val executor = Executors.newSingleThreadExecutor { task ->
        Thread(task, "ks-bt-shizuku-pair").apply { isDaemon = true }
    }

    private fun isReady(): Boolean = try {
        !closed.get() &&
            Shizuku.pingBinder() &&
            !Shizuku.isPreV11() &&
            Shizuku.getVersion() >= 13 &&
            Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED
    } catch (_: Throwable) {
        false
    }

    override fun confirmAsync(address: String, onResult: (Boolean) -> Unit): Boolean {
        if (!isReady()) return false
        return try {
            executor.execute {
                onResult(runCatching { confirmBlocking(address) }.getOrDefault(false))
            }
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun confirmBlocking(address: String): Boolean {
        if (!isReady()) return false
        val args = Shizuku.UserServiceArgs(
            ComponentName(context, ShizukuBtPairingService::class.java),
        )
            .tag("ks-bt-pair-${UUID.randomUUID()}")
            .daemon(false)
            .version(1)
            .processNameSuffix("shizuku_bt_pair")
        val connected = CountDownLatch(1)
        val stopped = AtomicBoolean(false)
        val service = AtomicReference<IShizukuBtPairing>()
        val connection = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName, binder: IBinder) {
                val target = IShizukuBtPairing.Stub.asInterface(binder)
                if (stopped.get()) {
                    Thread { runCatching { target.destroy() } }.start()
                } else {
                    service.set(target)
                    connected.countDown()
                }
            }

            override fun onServiceDisconnected(name: ComponentName) {
                connected.countDown()
            }
        }
        main.post {
            if (!stopped.get()) {
                try {
                    Shizuku.bindUserService(args, connection)
                } catch (_: Throwable) {
                    connected.countDown()
                }
            }
        }
        return try {
            if (!connected.await(2_500, TimeUnit.MILLISECONDS)) return false
            val target = service.get() ?: return false
            target.confirmPairing(address)
        } finally {
            stopped.set(true)
            main.post {
                runCatching { Shizuku.unbindUserService(args, connection, true) }
            }
        }
    }

    override fun shutdown() {
        if (closed.compareAndSet(false, true)) {
            executor.shutdownNow()
        }
    }
}
