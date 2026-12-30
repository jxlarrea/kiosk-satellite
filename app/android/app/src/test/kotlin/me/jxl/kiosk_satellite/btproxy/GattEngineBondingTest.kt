package me.jxl.kiosk_satellite.btproxy

import android.app.Application
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements
import org.robolectric.annotation.RealObject
import org.robolectric.shadow.api.Shadow
import org.robolectric.shadows.ShadowBluetoothDevice
import org.robolectric.shadows.ShadowBluetoothGatt
import java.time.Duration
import java.util.UUID

/**
 * Exercises [GattEngine] against BLE peripherals (like bonding-required
 * Philips Sonicare Classic models, issue #2240) whose GATT attributes refuse
 * unencrypted reads with 0x0F/0x05, triggering Android's silent internal
 * auth-retry and SMP consent flow.
 */
@RunWith(RobolectricTestRunner::class)
@Config(
    sdk = [34],
    manifest = Config.NONE,
    application = Application::class,
    shadows = [
        GattEngineBondingTest.AuthRetryShadowBluetoothGatt::class,
        GattEngineBondingTest.BondingShadowBluetoothDevice::class,
    ],
)
class GattEngineBondingTest {

    @Implements(BluetoothDevice::class)
    class BondingShadowBluetoothDevice : ShadowBluetoothDevice() {
        var allowDirectPairingConfirmation = false
        var directConfirmationCalls = 0
        var createBondCalls = 0

        @Implementation
        override fun createBond(): Boolean {
            createBondCalls++
            // Matches AOSP BondStateMachine.createBond(): returns false unless
            // current bondState is BOND_NONE.
            if (bondState != BluetoothDevice.BOND_NONE) return false
            setBondState(BluetoothDevice.BOND_BONDING)
            return true
        }

        @Implementation
        override fun setPairingConfirmation(confirm: Boolean): Boolean {
            directConfirmationCalls++
            if (!allowDirectPairingConfirmation) {
                throw SecurityException("Need BLUETOOTH_PRIVILEGED permission")
            }
            return true
        }
    }

    @Implements(BluetoothGatt::class)
    class AuthRetryShadowBluetoothGatt : ShadowBluetoothGatt() {
        @RealObject
        private lateinit var realGatt: BluetoothGatt

        val table = mutableListOf<BluetoothGattService>()
        var requiresEncryption = true
        var encrypted = false
        var deviceBusy = false
        var readCalls = 0
        val valuesByUuid = mutableMapOf<UUID, ByteArray>()
        var onProtectedReadBlockedOnSmp: (() -> Unit)? = null
        private var parkedAuthRead: BluetoothGattCharacteristic? = null

        @Implementation
        public override fun requestMtu(mtu: Int): Boolean {
            Handler(Looper.getMainLooper()).post {
                gattCallback?.onMtuChanged(realGatt, 185, BluetoothGatt.GATT_SUCCESS)
            }
            return true
        }

        @Implementation
        public override fun discoverServices(): Boolean {
            Handler(Looper.getMainLooper()).post {
                gattCallback?.onServicesDiscovered(realGatt, BluetoothGatt.GATT_SUCCESS)
            }
            return true
        }

        @Implementation
        public override fun getServices(): List<BluetoothGattService> = table

        @Implementation
        public fun readCharacteristic(
            characteristic: BluetoothGattCharacteristic,
        ): Boolean {
            if (deviceBusy) return false
            readCalls++
            if (requiresEncryption && !encrypted) {
                // Mirrors AOSP BluetoothGatt.java lines 508-529:
                // initial read gets 0x0F, clears mDeviceBusy = false, swallows
                // callback, re-issues AUTHENTICATION_NO_MITM and parks in native
                // bta_gattc waiting on SMP encryption. If a second read arrives
                // while parkedAuthRead holds native p_q_cmd, mDeviceBusy stays true.
                if (parkedAuthRead == null) {
                    parkedAuthRead = characteristic
                    Handler(Looper.getMainLooper()).post {
                        onProtectedReadBlockedOnSmp?.invoke()
                    }
                } else {
                    deviceBusy = true
                }
                return true
            }
            deviceBusy = true
            val payload = valuesByUuid[characteristic.uuid] ?: ByteArray(0)
            Handler(Looper.getMainLooper()).post {
                deviceBusy = false
                deliverRead(characteristic, payload, BluetoothGatt.GATT_SUCCESS)
            }
            return true
        }

        fun completeSmpEncryption(delayAbandonedReadMs: Long = 30L) {
            encrypted = true
            val parked = parkedAuthRead
            parkedAuthRead = null
            if (parked != null) {
                val payload = valuesByUuid[parked.uuid] ?: ByteArray(0)
                Handler(Looper.getMainLooper()).postDelayed({
                    deliverRead(parked, payload, BluetoothGatt.GATT_SUCCESS)
                }, delayAbandonedReadMs)
            }
        }

        fun deliverRead(
            characteristic: BluetoothGattCharacteristic,
            payload: ByteArray,
            status: Int,
        ) {
            gattCallback?.onCharacteristicRead(realGatt, characteristic, payload, status)
        }

        fun deliverDescriptorRead(
            descriptor: BluetoothGattDescriptor,
            payload: ByteArray,
            status: Int,
        ) {
            gattCallback?.onDescriptorRead(realGatt, descriptor, status, payload)
        }

        fun deliverNotify(
            characteristic: BluetoothGattCharacteristic,
            payload: ByteArray,
        ) {
            gattCallback?.onCharacteristicChanged(realGatt, characteristic, payload)
        }
    }

    private val brushAddress = 0x24E5AA112233L
    private val brushMac = "24:E5:AA:11:22:33"
    private val strangerMac = "AA:BB:CC:00:11:22"

    private val batteryServiceUuid = UUID.fromString("0000180f-0000-1000-8000-00805f9b34fb")
    private val batteryCharUuid = UUID.fromString("00002a19-0000-1000-8000-00805f9b34fb")
    private val deviceInfoServiceUuid = UUID.fromString("0000180a-0000-1000-8000-00805f9b34fb")
    private val modelCharUuid = UUID.fromString("00002a24-0000-1000-8000-00805f9b34fb")
    private val serialCharUuid = UUID.fromString("00002a25-0000-1000-8000-00805f9b34fb")
    private val firmwareCharUuid = UUID.fromString("00002a26-0000-1000-8000-00805f9b34fb")
    private val cccdUuid = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")

    private lateinit var app: Application
    private lateinit var adapter: BluetoothAdapter
    private lateinit var device: BluetoothDevice
    private lateinit var deviceShadow: BondingShadowBluetoothDevice
    private val events = mutableListOf<GattEvent>()
    private val logs = mutableListOf<String>()
    private var shizukuHandler: ((String, (Boolean) -> Unit) -> Boolean) = { _, _ -> false }
    private lateinit var engine: GattEngine

    @Before
    fun setUp() {
        app = RuntimeEnvironment.getApplication()
        adapter = (app.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter
        shadowOf(adapter).setEnabled(true)
        device = adapter.getRemoteDevice(brushMac)
        deviceShadow = Shadow.extract(device)
        deviceShadow.setBondState(BluetoothDevice.BOND_NONE)
        engine = GattEngine(
            app,
            deliver = { events += it },
            scanPause = {},
            onLog = { logs += it },
            pairingConfirmer = object : PairingConfirmer {
                override fun confirmAsync(address: String, onResult: (Boolean) -> Unit): Boolean =
                    shizukuHandler(address, onResult)
            },
        )
    }

    @After
    fun tearDown() {
        engine.shutdown()
        idle()
    }

    private fun idle() = shadowOf(Looper.getMainLooper()).idle()

    private fun advance(ms: Long) =
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(ms))

    private data class Handles(
        val battery: Int,
        val batteryCccd: Int,
        val model: Int,
        val serial: Int,
        val firmware: Int,
        val batteryChar: BluetoothGattCharacteristic,
        val batteryCccdDesc: BluetoothGattDescriptor,
        val modelChar: BluetoothGattCharacteristic,
    )

    private fun connectSonicare(): Pair<Handles, AuthRetryShadowBluetoothGatt> {
        engine.connect(brushAddress, addressType = 0, withCache = false)
        idle()
        val gatt = deviceShadow.bluetoothGatts.last()
        val gattShadow = Shadow.extract<AuthRetryShadowBluetoothGatt>(gatt)

        val batterySvc = BluetoothGattService(
            batteryServiceUuid,
            BluetoothGattService.SERVICE_TYPE_PRIMARY,
        )
        val batteryChar = BluetoothGattCharacteristic(
            batteryCharUuid,
            BluetoothGattCharacteristic.PROPERTY_READ or
                BluetoothGattCharacteristic.PROPERTY_NOTIFY,
            0,
        )
        val batteryCccd = BluetoothGattDescriptor(cccdUuid, 0)
        batteryChar.addDescriptor(batteryCccd)
        batterySvc.addCharacteristic(batteryChar)

        val infoSvc = BluetoothGattService(
            deviceInfoServiceUuid,
            BluetoothGattService.SERVICE_TYPE_PRIMARY,
        )
        val modelChar = BluetoothGattCharacteristic(
            modelCharUuid,
            BluetoothGattCharacteristic.PROPERTY_READ,
            0,
        )
        val serialChar = BluetoothGattCharacteristic(
            serialCharUuid,
            BluetoothGattCharacteristic.PROPERTY_READ,
            0,
        )
        val fwChar = BluetoothGattCharacteristic(
            firmwareCharUuid,
            BluetoothGattCharacteristic.PROPERTY_READ,
            0,
        )
        infoSvc.addCharacteristic(modelChar)
        infoSvc.addCharacteristic(serialChar)
        infoSvc.addCharacteristic(fwChar)

        gattShadow.table += listOf(batterySvc, infoSvc)
        gattShadow.valuesByUuid[batteryCharUuid] = byteArrayOf(87)
        gattShadow.valuesByUuid[modelCharUuid] = "HX962X".toByteArray()
        gattShadow.valuesByUuid[serialCharUuid] = "240511".toByteArray()
        gattShadow.valuesByUuid[firmwareCharUuid] = "1.6.3".toByteArray()

        gattShadow.gattCallback.onConnectionStateChange(
            gatt, BluetoothGatt.GATT_SUCCESS, BluetoothProfile.STATE_CONNECTED,
        )
        idle()

        assertTrue(events.single() is GattEvent.Connected)
        engine.getServices(brushAddress)
        idle()

        val services = events.filterIsInstance<GattEvent.Services>().single().services
        val batteryOut = services[0].characteristics[0]
        val infoChars = services[1].characteristics
        events.clear()

        return Handles(
            battery = batteryOut.handle,
            batteryCccd = batteryOut.descriptors[0].handle,
            model = infoChars[0].handle,
            serial = infoChars[1].handle,
            firmware = infoChars[2].handle,
            batteryChar = batteryChar,
            batteryCccdDesc = batteryCccd,
            modelChar = modelChar,
        ) to gattShadow
    }

    private fun broadcastBondState(target: BluetoothDevice, state: Int, reason: Int = -1) {
        val shadow = Shadow.extract<BondingShadowBluetoothDevice>(target)
        shadow.setBondState(state)
        val intent = Intent(BluetoothDevice.ACTION_BOND_STATE_CHANGED).apply {
            putExtra(BluetoothDevice.EXTRA_DEVICE, target)
            putExtra(BluetoothDevice.EXTRA_BOND_STATE, state)
            if (reason >= 0) {
                putExtra("android.bluetooth.device.extra.REASON", reason)
            }
        }
        app.sendBroadcast(intent)
    }

    private fun broadcastPairingRequest(target: BluetoothDevice, variant: Int = 3) {
        val intent = Intent(BluetoothDevice.ACTION_PAIRING_REQUEST).apply {
            putExtra(BluetoothDevice.EXTRA_DEVICE, target)
            putExtra(BluetoothDevice.EXTRA_PAIRING_VARIANT, variant)
        }
        app.sendBroadcast(intent)
    }

    @Test
    fun unprivilegedConsentPromptFailsReadWith0x0fPreventsWedgeAndPairsCleanly() {
        val (handles, gattShadow) = connectSonicare()
        gattShadow.onProtectedReadBlockedOnSmp = {
            broadcastBondState(device, BluetoothDevice.BOND_BONDING)
            broadcastPairingRequest(device, variant = 3)
        }

        // 1. Initial protected battery read triggers SMP consent prompt.
        engine.read(brushAddress, handles.battery)
        idle()

        // Must immediately report 0x0F (Insufficient Encryption) instead of
        // waiting 10s and returning 129 while logging the pairing prompt.
        val firstErr = events.single() as GattEvent.OperationError
        assertEquals(handles.battery, firstErr.handle)
        assertEquals(BluetoothGatt.GATT_INSUFFICIENT_ENCRYPTION, firstErr.error)
        assertTrue(logs.any { it.contains("pairing required on device") })
        events.clear()

        // 2. Any extra read while BOND_BONDING is still awaiting user consent
        // must fail fast with 0x0F without touching BluetoothGatt (so mDeviceBusy
        // never gets wedged).
        assertEquals(1, gattShadow.readCalls)
        engine.read(brushAddress, handles.model)
        idle()
        assertEquals(1, gattShadow.readCalls)
        assertFalse(gattShadow.deviceBusy)
        val secondErr = events.single() as GattEvent.OperationError
        assertEquals(handles.model, secondErr.handle)
        assertEquals(BluetoothGatt.GATT_INSUFFICIENT_ENCRYPTION, secondErr.error)
        events.clear()

        // 3. Home Assistant responds to 0x0F by calling client.pair(). Even
        // though device.bondState is ALREADY BOND_BONDING (so createBond()
        // would return false), GattEngine must attach to the ongoing bond
        // with a 30s window instead of failing immediately with 129.
        engine.pair(brushAddress)
        idle()
        assertEquals(0, deviceShadow.createBondCalls)
        assertTrue(events.isEmpty())

        // 18 seconds later (past the old 15s pair timeout), user taps Pair on
        // the tablet. Abandoned battery read finishes draining 30ms later.
        advance(18_000)
        gattShadow.completeSmpEncryption(delayAbandonedReadMs = 30L)
        broadcastBondState(device, BluetoothDevice.BOND_BONDED)
        idle()

        // Settle waits for the abandoned read callback (30ms) before reporting
        // PairResult(true) so p_q_cmd is completely clear.
        assertTrue(events.isEmpty())
        advance(35)
        val pairResult = events.single() as GattEvent.PairResult
        assertTrue(pairResult.paired)
        assertEquals(0, pairResult.error)
        events.clear()

        // 4. Subsequent probe reads all return real data with no cross-talk.
        engine.read(brushAddress, handles.battery)
        engine.read(brushAddress, handles.model)
        engine.read(brushAddress, handles.serial)
        engine.read(brushAddress, handles.firmware)
        idle()

        val reads = events.filterIsInstance<GattEvent.ReadResult>()
        assertEquals(4, reads.size)
        assertEquals(handles.battery, reads[0].handle)
        assertArrayEquals(byteArrayOf(87), reads[0].data)
        assertEquals(handles.model, reads[1].handle)
        assertEquals("HX962X", String(reads[1].data))
        assertEquals(handles.serial, reads[2].handle)
        assertEquals("240511", String(reads[2].data))
        assertEquals(handles.firmware, reads[3].handle)
        assertEquals("1.6.3", String(reads[3].data))
    }

    @Test
    fun privilegedRomAutoConfirmsConsentAndCompletesInitialRead() {
        deviceShadow.allowDirectPairingConfirmation = true
        val (handles, gattShadow) = connectSonicare()
        gattShadow.onProtectedReadBlockedOnSmp = {
            broadcastBondState(device, BluetoothDevice.BOND_BONDING)
            broadcastPairingRequest(device, variant = 3)
        }

        engine.read(brushAddress, handles.battery)
        idle()

        assertEquals(1, deviceShadow.directConfirmationCalls)
        assertTrue(events.isEmpty())

        gattShadow.completeSmpEncryption(delayAbandonedReadMs = 40L)
        broadcastBondState(device, BluetoothDevice.BOND_BONDED)
        idle()
        advance(50)

        val read = events.single() as GattEvent.ReadResult
        assertEquals(handles.battery, read.handle)
        assertArrayEquals(byteArrayOf(87), read.data)
        assertTrue(logs.any { it.contains("auto-confirmed for $brushMac") })
    }

    @Test
    fun shizukuAsyncConsentAutoConfirmsAndCompletesInitialRead() {
        val (handles, gattShadow) = connectSonicare()
        shizukuHandler = { addr, onResult ->
            assertEquals(brushMac, addr)
            Handler(Looper.getMainLooper()).postDelayed({
                gattShadow.completeSmpEncryption(delayAbandonedReadMs = 30L)
                broadcastBondState(device, BluetoothDevice.BOND_BONDED)
                onResult(true)
            }, 400)
            true
        }
        gattShadow.onProtectedReadBlockedOnSmp = {
            broadcastBondState(device, BluetoothDevice.BOND_BONDING)
            broadcastPairingRequest(device, variant = 3)
        }

        engine.read(brushAddress, handles.battery)
        idle()
        assertTrue(events.isEmpty())

        advance(450)
        val read = events.single() as GattEvent.ReadResult
        assertEquals(handles.battery, read.handle)
        assertArrayEquals(byteArrayOf(87), read.data)
        assertTrue(logs.any { it.contains("auto-confirmed via Shizuku") })
    }

    @Test
    fun shizukuConfirmationTimeoutFallsBackTo0x0fWithinThreeSeconds() {
        val (handles, gattShadow) = connectSonicare()
        // Shizuku claims to start async confirmation but hangs.
        shizukuHandler = { _, _ -> true }
        gattShadow.onProtectedReadBlockedOnSmp = {
            broadcastBondState(device, BluetoothDevice.BOND_BONDING)
            broadcastPairingRequest(device, variant = 3)
        }

        engine.read(brushAddress, handles.battery)
        idle()
        assertTrue(events.isEmpty())

        // Must fall back at 3s, well before HA's 5s read timeout.
        advance(3_000)
        val err = events.single() as GattEvent.OperationError
        assertEquals(handles.battery, err.handle)
        assertEquals(BluetoothGatt.GATT_INSUFFICIENT_ENCRYPTION, err.error)
    }

    @Test
    fun silentBondFailureAndBondingTimeoutReport0x05WithDetailedLogs() {
        val (handles, gattShadow) = connectSonicare()
        // Case A: Android TV style silent SMP (no ACTION_PAIRING_REQUEST) that
        // fails over the air with BOND_NONE (reason 6 = auth_timeout).
        gattShadow.onProtectedReadBlockedOnSmp = {
            broadcastBondState(device, BluetoothDevice.BOND_BONDING)
        }

        engine.read(brushAddress, handles.battery)
        idle()
        assertTrue(events.isEmpty())

        advance(1_200)
        broadcastBondState(device, BluetoothDevice.BOND_NONE, reason = 6)
        idle()

        val err = events.single() as GattEvent.OperationError
        assertEquals(handles.battery, err.handle)
        assertEquals(BluetoothGatt.GATT_INSUFFICIENT_AUTHENTICATION, err.error)
        assertTrue(logs.any { it.contains("reason=auth_timeout") })
        events.clear()
        logs.clear()

        // Case B: Op times out at 10s while still in BOND_BONDING -> reports
        // 0x05 (not 129) and logs handle + characteristic UUID + bondState.
        engine.read(brushAddress, handles.model)
        idle()
        broadcastBondState(device, BluetoothDevice.BOND_BONDING)
        idle()

        advance(10_000)
        val timeoutErr = events.single() as GattEvent.OperationError
        assertEquals(handles.model, timeoutErr.handle)
        assertEquals(BluetoothGatt.GATT_INSUFFICIENT_AUTHENTICATION, timeoutErr.error)
        assertTrue(logs.any {
            it.contains("handle=${handles.model}") &&
                it.contains(modelCharUuid.toString()) &&
                it.contains("bondState=BOND_BONDING")
        })
    }

    @Test
    fun strayCallbackFromWrongCharacteristicDoesNotCorruptInFlightRead() {
        val (handles, gattShadow) = connectSonicare()
        gattShadow.requiresEncryption = false
        // Pause auto-delivery so we can inject a stray callback for battery
        // while model is the in-flight read.
        var interceptReads = false
        val customEngineReads = mutableListOf<BluetoothGattCharacteristic>()
        gattShadow.requiresEncryption = true
        gattShadow.onProtectedReadBlockedOnSmp = {
            if (interceptReads) {
                // Inject stray read completion for batteryChar while model is in flight!
                gattShadow.deliverRead(
                    handles.batteryChar,
                    byteArrayOf(12),
                    BluetoothGatt.GATT_SUCCESS,
                )
            }
        }

        interceptReads = true
        engine.read(brushAddress, handles.model)
        idle()

        // Stray batteryChar callback must NOT resolve handles.model!
        assertTrue(events.isEmpty())

        // Now deliver the real modelChar callback, as well as a descriptor read
        // and notify via the API 33+ memory-safe callback overloads.
        gattShadow.deliverRead(
            handles.modelChar,
            "HX999X".toByteArray(),
            BluetoothGatt.GATT_SUCCESS,
        )
        gattShadow.deliverNotify(handles.batteryChar, byteArrayOf(64))
        idle()

        assertEquals(2, events.size)
        val modelRes = events[0] as GattEvent.ReadResult
        assertEquals(handles.model, modelRes.handle)
        assertEquals("HX999X", String(modelRes.data))
        val notify = events[1] as GattEvent.NotifyData
        assertEquals(handles.battery, notify.handle)
        assertArrayEquals(byteArrayOf(64), notify.data)
        assertTrue(customEngineReads.isEmpty())
    }

    @Test
    fun unsolicitedPairingRequestForUnownedDeviceIsIgnored() {
        connectSonicare()
        var shizukuCalled = false
        shizukuHandler = { _, _ ->
            shizukuCalled = true
            true
        }
        val stranger = adapter.getRemoteDevice(strangerMac)
        val strangerShadow = Shadow.extract<BondingShadowBluetoothDevice>(stranger)
        strangerShadow.allowDirectPairingConfirmation = true

        broadcastPairingRequest(stranger, variant = 3)
        idle()

        assertEquals(0, strangerShadow.directConfirmationCalls)
        assertFalse(shizukuCalled)
    }
}
