package me.jxl.kiosk_satellite.btproxy

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.content.ContextCompat
import java.nio.ByteBuffer
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

internal enum class BeaconInterval(val key: String, val androidMode: Int) {
    FAST("100ms", AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY),
    BALANCED("250ms", AdvertiseSettings.ADVERTISE_MODE_BALANCED),
    LOW_POWER("1000ms", AdvertiseSettings.ADVERTISE_MODE_LOW_POWER);

    companion object {
        fun fromKey(key: String?): BeaconInterval =
            entries.firstOrNull { it.key == key } ?: BALANCED
    }
}

internal enum class BeaconTxPower(val key: String, val androidLevel: Int) {
    HIGH("high", AdvertiseSettings.ADVERTISE_TX_POWER_HIGH),
    MEDIUM("medium", AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM),
    LOW("low", AdvertiseSettings.ADVERTISE_TX_POWER_LOW),
    ULTRA_LOW("ultra_low", AdvertiseSettings.ADVERTISE_TX_POWER_ULTRA_LOW);

    companion object {
        fun fromKey(key: String?): BeaconTxPower =
            entries.firstOrNull { it.key == key } ?: MEDIUM
    }
}

internal data class BeaconConfig(
    val uuid: UUID,
    val major: Int,
    val minor: Int,
    val measuredPower: Int,
    val interval: BeaconInterval,
    val txPower: BeaconTxPower,
)

/**
 * Broadcasts an Apple iBeacon advertisement (company ID 0x004C, subtype 0x02,
 * length 0x15) independently of the ESPHome server and BLE scanner.
 *
 * All mutable state runs on the main looper so Bluetooth adapter broadcasts,
 * AdvertiseCallback events and Flutter MethodChannel calls never race.
 */
internal object BleBeaconEngine {
    private const val TAG = "KsIBeacon"
    private const val APPLE_COMPANY_ID = 0x004C

    const val HINT_NO_BLUETOOTH =
        "Not available on this device: it has no Bluetooth."
    const val HINT_NO_BLE =
        "Not available on this device: its Android build has no Bluetooth LE support."
    const val HINT_NO_ADVERTISER =
        "Not available on this device: its Bluetooth hardware cannot broadcast beacons."
    const val ERROR_PERMISSION = "Nearby devices permission not granted."
    const val ERROR_NO_SLOTS =
        "No Bluetooth advertising slots are free on this device."

    /** Maximum UTF-8 byte length of a local name that fits in a 31-byte legacy scan response (2 bytes AD header + 29 bytes name). */
    const val MAX_SCAN_RESPONSE_NAME_BYTES = 29

    private val handler by lazy { Handler(Looper.getMainLooper()) }

    private var appContext: Context? = null
    private var receiverRegistered = false
    private var demanded = false
    private var batterySaverPaused = false
    private var desiredConfig: BeaconConfig? = null
    private var liveConfig: BeaconConfig? = null
    private var activeCallback: AdvertiseCallback? = null
    private var starting = false
    private var advertising = false
    private var forceNameless = false
    private var liveDeviceName: String? = null
    private var featureUnsupported = false
    private var lastError: String? = null

    private val adapterReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != BluetoothAdapter.ACTION_STATE_CHANGED) return
            when (intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR)) {
                BluetoothAdapter.STATE_TURNING_OFF,
                BluetoothAdapter.STATE_OFF -> {
                    // Android invalidates advertiser callbacks when the stack goes down.
                    activeCallback = null
                    liveConfig = null
                    liveDeviceName = null
                    starting = false
                    advertising = false
                }
                BluetoothAdapter.STATE_ON -> reconcile()
            }
        }
    }

    /**
     * Builds the 23-byte Apple manufacturer data payload for an iBeacon frame:
     * 0x02 (iBeacon), 0x15 (21 remaining bytes), 16-byte big-endian UUID,
     * 2-byte big-endian major, 2-byte big-endian minor and 1-byte signed
     * calibrated RSSI at 1 meter.
     */
    fun buildIBeaconPayload(
        uuid: UUID,
        major: Int,
        minor: Int,
        measuredPower: Int,
    ): ByteArray {
        val buf = ByteBuffer.allocate(23)
        buf.put(0x02.toByte())
        buf.put(0x15.toByte())
        buf.putLong(uuid.mostSignificantBits)
        buf.putLong(uuid.leastSignificantBits)
        val maj = major.coerceIn(0, 65535)
        val min = minor.coerceIn(0, 65535)
        buf.put(((maj ushr 8) and 0xFF).toByte())
        buf.put((maj and 0xFF).toByte())
        buf.put(((min ushr 8) and 0xFF).toByte())
        buf.put((min and 0xFF).toByte())
        buf.put(measuredPower.coerceIn(-128, 127).toByte())
        return buf.array()
    }

    /**
     * Whether [name] is non-blank and fits in a 31-byte legacy BLE scan
     * response packet (1 length byte + 1 AD type byte + up to 29 UTF-8 bytes).
     */
    fun canFitScanResponseName(name: String?): Boolean {
        if (name.isNullOrBlank()) return false
        return name.toByteArray(Charsets.UTF_8).size <= MAX_SCAN_RESPONSE_NAME_BYTES
    }

    /**
     * Hardware support probe. When the Bluetooth adapter is currently switched
     * off, Android reports isMultipleAdvertisementSupported = false even on
     * capable hardware, so `known` returns false until the adapter is on.
     */
    fun support(context: Context): Map<String, Any?> {
        val adapter = adapterOf(context)
        if (adapter == null) {
            return mapOf(
                "supported" to false,
                "known" to true,
                "hint" to HINT_NO_BLUETOOTH,
            )
        }
        if (!context.packageManager.hasSystemFeature(PackageManager.FEATURE_BLUETOOTH_LE)) {
            return mapOf(
                "supported" to false,
                "known" to true,
                "hint" to HINT_NO_BLE,
            )
        }
        if (featureUnsupported) {
            return mapOf(
                "supported" to false,
                "known" to true,
                "hint" to HINT_NO_ADVERTISER,
            )
        }
        if (!adapter.isEnabled) {
            return mapOf(
                "supported" to true,
                "known" to false,
                "hint" to null,
            )
        }
        if (!adapter.isMultipleAdvertisementSupported || adapter.bluetoothLeAdvertiser == null) {
            return mapOf(
                "supported" to false,
                "known" to true,
                "hint" to HINT_NO_ADVERTISER,
            )
        }
        return mapOf(
            "supported" to true,
            "known" to true,
            "hint" to null,
        )
    }

    fun configure(
        context: Context,
        enabled: Boolean,
        uuidString: String,
        major: Int,
        minor: Int,
        measuredPower: Int,
        intervalKey: String?,
        txPowerKey: String?,
        paused: Boolean,
    ): Map<String, Any?> = onMain {
        val app = context.applicationContext
        appContext = app
        demanded = enabled
        batterySaverPaused = paused

        if (!enabled) {
            desiredConfig = null
            lastError = null
            stopAdvertisingLocked(adapterOf(app))
            unregisterReceiverLocked()
            return@onMain statusLocked(app)
        }

        val parsedUuid = try {
            UUID.fromString(uuidString.trim())
        } catch (_: IllegalArgumentException) {
            null
        }
        if (parsedUuid == null) {
            desiredConfig = null
            stopAdvertisingLocked(adapterOf(app))
            lastError = "Enter a valid 32-character hexadecimal UUID."
            return@onMain statusLocked(app)
        }

        registerReceiverLocked(app)
        desiredConfig = BeaconConfig(
            uuid = parsedUuid,
            major = major.coerceIn(0, 65535),
            minor = minor.coerceIn(0, 65535),
            measuredPower = measuredPower.coerceIn(-128, 127),
            interval = BeaconInterval.fromKey(intervalKey),
            txPower = BeaconTxPower.fromKey(txPowerKey),
        )
        reconcile()
        statusLocked(app)
    }

    fun stop() {
        onMain {
            demanded = false
            desiredConfig = null
            lastError = null
            stopAdvertisingLocked(appContext?.let(::adapterOf))
            unregisterReceiverLocked()
        }
    }

    fun status(context: Context): Map<String, Any?> = onMain {
        appContext = context.applicationContext
        statusLocked(context.applicationContext)
    }

    @SuppressLint("MissingPermission")
    private fun reconcile() {
        val ctx = appContext ?: return
        val adapter = adapterOf(ctx)
        val want = desiredConfig
        if (!demanded || want == null || batterySaverPaused) {
            stopAdvertisingLocked(adapter)
            if (!demanded || batterySaverPaused) lastError = null
            return
        }
        val sup = support(ctx)
        if (sup["supported"] == false) {
            stopAdvertisingLocked(adapter)
            lastError = sup["hint"] as? String
            return
        }
        if (adapter == null || !adapter.isEnabled) {
            activeCallback = null
            liveConfig = null
            liveDeviceName = null
            starting = false
            advertising = false
            lastError = null
            return
        }
        if (!hasAdvertisePermission(ctx)) {
            stopAdvertisingLocked(adapter)
            lastError = ERROR_PERMISSION
            return
        }
        val candidateName = if (!forceNameless && hasConnectPermission(ctx)) {
            try {
                adapter.name?.takeIf(::canFitScanResponseName)
            } catch (_: SecurityException) {
                null
            }
        } else {
            null
        }
        if (liveConfig == want &&
            liveDeviceName == candidateName &&
            (advertising || starting) &&
            activeCallback != null
        ) {
            return
        }
        stopAdvertisingLocked(adapter)
        val advertiser: BluetoothLeAdvertiser = try {
            adapter.bluetoothLeAdvertiser
        } catch (e: SecurityException) {
            lastError = ERROR_PERMISSION
            return
        } ?: run {
            featureUnsupported = true
            lastError = HINT_NO_ADVERTISER
            return
        }

        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(want.interval.androidMode)
            .setTxPowerLevel(want.txPower.androidLevel)
            .setConnectable(false)
            .setTimeout(0)
            .build()
        val data = AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .setIncludeTxPowerLevel(false)
            .addManufacturerData(
                APPLE_COMPANY_ID,
                buildIBeaconPayload(want.uuid, want.major, want.minor, want.measuredPower),
            )
            .build()
        val scanResponse = if (candidateName != null) {
            AdvertiseData.Builder()
                .setIncludeDeviceName(true)
                .setIncludeTxPowerLevel(false)
                .build()
        } else {
            null
        }

        lateinit var callback: AdvertiseCallback
        callback = object : AdvertiseCallback() {
            override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) {
                handler.post {
                    if (activeCallback !== callback) return@post
                    starting = false
                    advertising = true
                    lastError = null
                    Log.i(
                        TAG,
                        "broadcasting iBeacon ${want.uuid} major=${want.major} " +
                            "minor=${want.minor} interval=${want.interval.key} " +
                            "tx=${want.txPower.key} measured=${want.measuredPower}dBm" +
                            (if (candidateName != null) " scanResponseName=\"$candidateName\"" else " nameless"),
                    )
                }
            }

            override fun onStartFailure(errorCode: Int) {
                handler.post {
                    if (activeCallback !== callback) return@post
                    starting = false
                    if (errorCode == ADVERTISE_FAILED_ALREADY_STARTED) {
                        advertising = true
                        lastError = null
                        return@post
                    }
                    activeCallback = null
                    liveConfig = null
                    liveDeviceName = null
                    advertising = false
                    if (errorCode == ADVERTISE_FAILED_DATA_TOO_LARGE && candidateName != null && !forceNameless) {
                        Log.w(TAG, "scan response name \"$candidateName\" rejected as too large; falling back to nameless iBeacon")
                        forceNameless = true
                        reconcile()
                        return@post
                    }
                    when (errorCode) {
                        ADVERTISE_FAILED_FEATURE_UNSUPPORTED -> {
                            featureUnsupported = true
                            lastError = HINT_NO_ADVERTISER
                        }
                        ADVERTISE_FAILED_TOO_MANY_ADVERTISERS -> {
                            lastError = ERROR_NO_SLOTS
                        }
                        else -> {
                            lastError = "Bluetooth advertising failed (error $errorCode)."
                        }
                    }
                    Log.w(TAG, "iBeacon start failed (code=$errorCode): $lastError")
                }
            }
        }

        activeCallback = callback
        liveConfig = want
        liveDeviceName = candidateName
        starting = true
        advertising = false
        lastError = null
        try {
            if (scanResponse != null) {
                advertiser.startAdvertising(settings, data, scanResponse, callback)
            } else {
                advertiser.startAdvertising(settings, data, callback)
            }
        } catch (e: SecurityException) {
            activeCallback = null
            liveConfig = null
            liveDeviceName = null
            starting = false
            advertising = false
            if (scanResponse != null && !forceNameless) {
                Log.w(TAG, "scan response name refused by permission check; falling back to nameless iBeacon: $e")
                forceNameless = true
                reconcile()
                return
            }
            lastError = ERROR_PERMISSION
            Log.w(TAG, "iBeacon refused by permission check: $e")
        } catch (e: Exception) {
            activeCallback = null
            liveConfig = null
            liveDeviceName = null
            starting = false
            advertising = false
            lastError = e.message ?: "$e"
            Log.w(TAG, "iBeacon start threw: $e")
        }
    }

    @SuppressLint("MissingPermission")
    private fun stopAdvertisingLocked(adapter: BluetoothAdapter?) {
        val cb = activeCallback
        activeCallback = null
        liveConfig = null
        liveDeviceName = null
        starting = false
        val wasAdvertising = advertising
        advertising = false
        if (cb == null || adapter == null || !adapter.isEnabled) return
        try {
            adapter.bluetoothLeAdvertiser?.stopAdvertising(cb)
            if (wasAdvertising) Log.i(TAG, "stopped iBeacon broadcast")
        } catch (_: Exception) {
        }
    }

    private fun statusLocked(context: Context): Map<String, Any?> {
        val sup = support(context)
        val unsupported = sup["supported"] == false && sup["known"] == true
        return mapOf(
            "enabled" to demanded,
            "advertising" to advertising,
            "starting" to starting,
            "paused" to (demanded && batterySaverPaused),
            "deviceName" to liveDeviceName,
            "unsupported" to unsupported,
            "hint" to sup["hint"],
            "error" to lastError,
        )
    }

    private fun hasAdvertisePermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.BLUETOOTH_ADVERTISE,
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun hasConnectPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.BLUETOOTH_CONNECT,
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun adapterOf(context: Context): BluetoothAdapter? =
        (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    private fun registerReceiverLocked(context: Context) {
        if (receiverRegistered) return
        try {
            context.registerReceiver(
                adapterReceiver,
                IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED),
            )
            receiverRegistered = true
        } catch (e: Exception) {
            Log.w(TAG, "could not register Bluetooth state receiver: $e")
        }
    }

    private fun unregisterReceiverLocked() {
        if (!receiverRegistered) return
        receiverRegistered = false
        try {
            appContext?.unregisterReceiver(adapterReceiver)
        } catch (_: Exception) {
        }
    }

    private fun <T> onMain(block: () -> T): T {
        if (Looper.myLooper() == Looper.getMainLooper()) return block()
        val latch = CountDownLatch(1)
        var out: T? = null
        var err: Throwable? = null
        handler.post {
            try {
                out = block()
            } catch (t: Throwable) {
                err = t
            } finally {
                latch.countDown()
            }
        }
        latch.await(3, TimeUnit.SECONDS)
        err?.let { throw it }
        @Suppress("UNCHECKED_CAST")
        return out as T
    }
}
