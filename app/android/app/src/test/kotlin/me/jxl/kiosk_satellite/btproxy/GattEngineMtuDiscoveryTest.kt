package me.jxl.kiosk_satellite.btproxy

import android.app.Application
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.Context
import android.os.Handler
import android.os.Looper
import org.junit.After
import org.junit.Assert.assertEquals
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
import org.robolectric.shadows.ShadowBluetoothGatt
import java.time.Duration
import java.util.UUID

/**
 * Exercises [GattEngine] against Android 11 Fluoride's single-slot command
 * queue (bta_gattc p_q_cmd) during initial unbonded GATT discovery (#1991).
 */
@RunWith(RobolectricTestRunner::class)
@Config(
    sdk = [30],
    manifest = Config.NONE,
    application = Application::class,
    shadows = [GattEngineMtuDiscoveryTest.FluorideShadowBluetoothGatt::class],
)
class GattEngineMtuDiscoveryTest {

    @Implements(BluetoothGatt::class)
    class FluorideShadowBluetoothGatt : ShadowBluetoothGatt() {
        @RealObject
        private lateinit var realGatt: BluetoothGatt

        var initialDiscoveryActive = true
        var negotiatedMtu = 185
        var ignoreMtu = false
        var discoverCalls = 0
        var delayServicesDeliveryMs = 0L
        val table = mutableListOf<BluetoothGattService>()

        // Mirrors tBTA_GATTC_CLCB::p_q_cmd: a single pointer, not a queue.
        // Commands arriving while BTA_GATTC_DISCOVER_ST is active and p_q_cmd
        // is non-null are dropped without firing any callback.
        private var pendingCmd: (() -> Unit)? = null

        @Implementation
        public override fun requestMtu(mtu: Int): Boolean {
            if (ignoreMtu) return true
            val fire = {
                gattCallback?.onMtuChanged(realGatt, negotiatedMtu, BluetoothGatt.GATT_SUCCESS)
                Unit
            }
            if (initialDiscoveryActive) {
                if (pendingCmd == null) pendingCmd = fire
            } else {
                Handler(Looper.getMainLooper()).post(fire)
            }
            return true
        }

        @Implementation
        public override fun discoverServices(): Boolean {
            discoverCalls++
            val fire = {
                gattCallback?.onServicesDiscovered(realGatt, BluetoothGatt.GATT_SUCCESS)
                Unit
            }
            if (initialDiscoveryActive) {
                if (pendingCmd == null) pendingCmd = fire
                // Otherwise dropped silently, matching bta_gattc_enqueue.
            } else if (delayServicesDeliveryMs > 0) {
                Handler(Looper.getMainLooper()).postDelayed(fire, delayServicesDeliveryMs)
            } else {
                Handler(Looper.getMainLooper()).post(fire)
            }
            return true
        }

        @Implementation
        public override fun getServices(): List<BluetoothGattService> = table

        fun finishInitialDiscovery() {
            initialDiscoveryActive = false
            val cmd = pendingCmd
            pendingCmd = null
            cmd?.invoke()
        }
    }

    private val lockAddress = 0xAABBCCDDEEFFL
    private val lockMac = "AA:BB:CC:DD:EE:FF"
    private val lockServiceUuid = UUID.fromString("0000fe24-0000-1000-8000-00805f9b34fb")
    private val lockCharUuid = UUID.fromString("bd4ac611-0b45-11e3-8ffd-0800200c9a66")

    private lateinit var app: Application
    private lateinit var adapter: BluetoothAdapter
    private lateinit var device: BluetoothDevice
    private lateinit var engine: GattEngine
    private val events = mutableListOf<GattEvent>()

    @Before
    fun setUp() {
        app = RuntimeEnvironment.getApplication()
        adapter = (app.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter
        shadowOf(adapter).setEnabled(true)
        device = adapter.getRemoteDevice(lockMac)
        engine = GattEngine(
            app,
            deliver = { events += it },
            scanPause = {},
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

    private fun activeGatt(): Pair<BluetoothGatt, FluorideShadowBluetoothGatt> {
        val gatt = shadowOf(device).bluetoothGatts.last()
        val shadow = Shadow.extract<FluorideShadowBluetoothGatt>(gatt)
        return gatt to shadow
    }

    private fun populateLockService(shadow: FluorideShadowBluetoothGatt) {
        val service = BluetoothGattService(
            lockServiceUuid,
            BluetoothGattService.SERVICE_TYPE_PRIMARY,
        )
        service.addCharacteristic(
            BluetoothGattCharacteristic(
                lockCharUuid,
                BluetoothGattCharacteristic.PROPERTY_WRITE or
                    BluetoothGattCharacteristic.PROPERTY_NOTIFY,
                0,
            ),
        )
        shadow.table += service
    }

    @Test
    fun augustLockTwoSecondInitialDiscoveryCompletesAndReturnsServices() {
        engine.connect(lockAddress, addressType = 1, withCache = false)
        idle()

        val (gatt, shadow) = activeGatt()
        populateLockService(shadow)

        // Link comes up. Android begins internal unbonded discovery (~2.09s)
        // and parks requestMtu(517) in p_q_cmd.
        shadow.gattCallback.onConnectionStateChange(
            gatt, BluetoothGatt.GATT_SUCCESS, BluetoothProfile.STATE_CONNECTED)
        idle()

        // Past the old 1.5s timeout: discovery must NOT have been called yet.
        advance(2_090)
        assertEquals(0, shadow.discoverCalls)
        assertTrue(events.isEmpty())

        // Android finishes internal discovery and executes the parked MTU req.
        shadow.finishInitialDiscovery()
        idle()

        assertEquals(1, shadow.discoverCalls)
        assertConnected(185)

        engine.getServices(lockAddress)
        idle()
        val servicesEvent = events.filterIsInstance<GattEvent.Services>().single()
        assertEquals(1, servicesEvent.services.size)
        assertEquals(1, servicesEvent.services.single().characteristics.size)
    }

    @Test
    fun lateMtuPastFallbackTimeoutReissuesDroppedDiscovery() {
        engine.connect(lockAddress, addressType = 1, withCache = false)
        idle()

        val (gatt, shadow) = activeGatt()
        populateLockService(shadow)

        shadow.gattCallback.onConnectionStateChange(
            gatt, BluetoothGatt.GATT_SUCCESS, BluetoothProfile.STATE_CONNECTED)
        idle()

        // Extremely slow link: 5s MTU fallback fires while initial discovery
        // is still running, so Fluoride drops this first discoverServices().
        advance(5_000)
        assertEquals(1, shadow.discoverCalls)
        assertTrue(events.isEmpty())

        // At 5.5s internal discovery finishes and delivers onMtuChanged(185).
        advance(500)
        shadow.finishInitialDiscovery()
        idle()

        // After the brief settle delay, GattEngine re-issues discoverServices()
        // against the warm cache and completes the connection.
        advance(150)
        assertEquals(2, shadow.discoverCalls)
        assertConnected(185)
    }

    @Test
    fun lateMtuRacingAcceptedDiscoveryDoesNotDuplicateSearch() {
        engine.connect(lockAddress, addressType = 1, withCache = false)
        idle()

        val (gatt, shadow) = activeGatt()
        populateLockService(shadow)
        shadow.initialDiscoveryActive = false
        shadow.ignoreMtu = true
        shadow.delayServicesDeliveryMs = 20

        shadow.gattCallback.onConnectionStateChange(
            gatt, BluetoothGatt.GATT_SUCCESS, BluetoothProfile.STATE_CONNECTED)
        idle()

        // Fallback starts an accepted discovery whose callback arrives in 20ms,
        // and a late onMtuChanged lands 5ms into that window.
        advance(5_000)
        assertEquals(1, shadow.discoverCalls)
        advance(5)
        shadow.gattCallback.onMtuChanged(gatt, 185, BluetoothGatt.GATT_SUCCESS)
        idle()

        advance(200)
        assertEquals(1, shadow.discoverCalls)
        assertConnected(185)
    }

    @Test
    fun stackThatSwallowsMtuCallbackStillFallsBackToDiscovery() {
        engine.connect(lockAddress, addressType = 1, withCache = false)
        idle()

        val (gatt, shadow) = activeGatt()
        populateLockService(shadow)
        shadow.initialDiscoveryActive = false
        shadow.ignoreMtu = true

        shadow.gattCallback.onConnectionStateChange(
            gatt, BluetoothGatt.GATT_SUCCESS, BluetoothProfile.STATE_CONNECTED)
        idle()

        advance(5_000)
        assertEquals(1, shadow.discoverCalls)
        assertConnected(23)
    }

    private fun assertConnected(expectedMtu: Int) {
        assertEquals(1, events.size)
        val connected = events.single() as GattEvent.Connected
        assertEquals(lockAddress, connected.address)
        assertEquals(expectedMtu, connected.mtu)
    }
}
