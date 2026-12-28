package me.jxl.kiosk_satellite.plugins

import android.app.Application
import android.app.PendingIntent
import android.app.admin.DevicePolicyManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.content.res.Configuration
import android.hardware.SensorManager
import android.hardware.usb.UsbManager
import android.media.AudioManager
import android.os.Binder
import android.os.IBinder
import android.view.WindowManager
import java.io.File
import java.nio.file.Files
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import me.jxl.kiosk.plugins.PluginHost
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, application = Application::class, sdk = [30, 34])
class PluginApplicationContextTest {
    private lateinit var app: Application
    private lateinit var tempRoot: File

    @Before fun setUp() {
        app = RuntimeEnvironment.getApplication()
        tempRoot = Files.createTempDirectory("plugin-app-ctx").toFile()
    }

    @After fun tearDown() {
        tempRoot.deleteRecursively()
    }

    private class Holder {
        val alive = AtomicBoolean(true)
        var stopping = false
    }

    private fun createContext(id: String = "led-status", holder: Holder = Holder()): Pair<PluginApplicationContext, Holder> {
        val ctx = PluginApplicationContext.create(
            base = app,
            pluginId = id,
            pluginRoot = File(tempRoot, id),
            isAlive = holder.alive::get,
            isStopping = { holder.stopping },
        )
        return ctx to holder
    }

    @Test fun defaultPluginHostThrowsClearUnsupportedOperationException() {
        val host = object : PluginHost {
            override fun showWindow(title: String?, message: String?, buttonLabel: String?) {}
            override fun hideWindow() {}
            override fun log(message: String?) {}
        }
        val error = assertThrows(UnsupportedOperationException::class.java) { host.applicationContext() }
        assertEquals("Application context is unavailable", error.message)
    }

    @Test fun allowsHardwareServicesAndPendingIntentsWhileBlockingWindowActivityAndDevicePolicy() {
        val (ctx, _) = createContext()
        assertSame(ctx, ctx.applicationContext)
        assertNotNull(ctx.getSystemService(Context.AUDIO_SERVICE))
        assertNotNull(ctx.getSystemService(AudioManager::class.java))
        assertNotNull(ctx.getSystemService(Context.SENSOR_SERVICE))
        assertNotNull(ctx.getSystemService(SensorManager::class.java))
        assertNotNull(ctx.getSystemService(Context.USB_SERVICE))
        assertNotNull(ctx.getSystemService(UsbManager::class.java))
        val pending = PendingIntent.getBroadcast(ctx, 1, Intent("me.jxl.test.USB_PERMISSION"), PendingIntent.FLAG_IMMUTABLE)
        assertNotNull(pending)

        assertThrows(UnsupportedOperationException::class.java) { ctx.getSystemService(Context.WINDOW_SERVICE) }
        assertThrows(UnsupportedOperationException::class.java) { ctx.getSystemService(WindowManager::class.java) }
        assertThrows(UnsupportedOperationException::class.java) { ctx.getSystemService(Context.DEVICE_POLICY_SERVICE) }
        assertThrows(UnsupportedOperationException::class.java) { ctx.getSystemService(DevicePolicyManager::class.java) }
        assertThrows(UnsupportedOperationException::class.java) { ctx.startActivity(Intent(Intent.ACTION_VIEW)) }
        assertThrows(UnsupportedOperationException::class.java) { ctx.startActivities(arrayOf(Intent(Intent.ACTION_VIEW))) }
        assertThrows(UnsupportedOperationException::class.java) { ctx.createWindowContext(0, null) }
        assertThrows(UnsupportedOperationException::class.java) { ctx.createDeviceProtectedStorageContext() }
        assertThrows(UnsupportedOperationException::class.java) { ctx.createPackageContext(app.packageName, 0) }
    }

    @Test fun tracksAndAutomaticallyUnregistersLeakedBroadcastReceiversOnClose() {
        val (ctx, _) = createContext()
        val action = "me.jxl.test.TIMER_TICK"
        val received = AtomicInteger()
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                assertFalse(isInitialStickyBroadcast)
                received.incrementAndGet()
            }
        }
        assertNull(ctx.registerReceiver(null, IntentFilter(action)))
        ctx.registerReceiver(receiver, IntentFilter(action), Context.RECEIVER_NOT_EXPORTED)

        ctx.sendBroadcast(Intent(action).setPackage(app.packageName))
        shadowOf(android.os.Looper.getMainLooper()).idle()
        assertEquals(1, received.get())

        // Closing the session without calling unregisterReceiver releases it automatically.
        ctx.close()
        app.sendBroadcast(Intent(action).setPackage(app.packageName))
        shadowOf(android.os.Looper.getMainLooper()).idle()
        assertEquals(1, received.get())

        // A late unregister call from a draining worker thread is ignored cleanly.
        ctx.unregisterReceiver(receiver)
    }

    @Test fun tracksAndAutomaticallyUnbindsLeakedServiceConnectionsOnClose() {
        val (ctx, _) = createContext()
        val component = ComponentName(app.packageName, "com.amazon.biscuit.service.BiscuitService")
        val binder = Binder()
        shadowOf(app).setComponentNameAndServiceForBindService(component, binder)

        val connected = AtomicBoolean(false)
        val connection = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
                connected.set(service === binder)
            }
            override fun onServiceDisconnected(name: ComponentName?) {}
        }
        val intent = Intent("com.amazon.biscuit.service.IBiscuitService").setComponent(component)
        assertTrue(ctx.bindService(intent, connection, Context.BIND_AUTO_CREATE))
        shadowOf(android.os.Looper.getMainLooper()).idle()
        assertTrue(connected.get())
        assertEquals(1, shadowOf(app).boundServiceConnections.size)

        // Closing the session unbinds any connection the plugin forgot to release.
        ctx.close()
        assertEquals(0, shadowOf(app).boundServiceConnections.size)
        assertTrue(shadowOf(app).unboundServiceConnections.contains(connection))

        // A late unbind from a background HandlerThread does not throw.
        ctx.unbindService(connection)
    }

    @Test fun derivedContextsStayScopedAndReleaseRegistrationsOnClose() {
        val (ctx, _) = createContext()
        val derived = ctx.createConfigurationContext(Configuration(app.resources.configuration))
        val attributed = ctx.createAttributionContext("leds")
        assertEquals(ctx.filesDir, derived.filesDir)
        assertEquals(ctx.filesDir, attributed.filesDir)
        assertThrows(UnsupportedOperationException::class.java) { derived.getSystemService(Context.WINDOW_SERVICE) }
        assertThrows(UnsupportedOperationException::class.java) { attributed.getSystemService(Context.DEVICE_POLICY_SERVICE) }

        val hits = AtomicInteger()
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                hits.incrementAndGet()
            }
        }
        val action = "me.jxl.test.ATTRIBUTION_EVENT"
        attributed.registerReceiver(receiver, IntentFilter(action), Context.RECEIVER_NOT_EXPORTED)
        attributed.sendBroadcast(Intent(action).setPackage(app.packageName))
        shadowOf(android.os.Looper.getMainLooper()).idle()
        assertEquals(1, hits.get())

        ctx.close()
        app.sendBroadcast(Intent(action).setPackage(app.packageName))
        shadowOf(android.os.Looper.getMainLooper()).idle()
        assertEquals(1, hits.get())
    }

    @Test fun allowsTeardownDuringStopWhileRefusingNewRegistrationsAndRevokingAfterClose() {
        val (ctx, holder) = createContext()
        val action = "me.jxl.test.CLEAN_STOP"
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {}
        }
        ctx.registerReceiver(receiver, IntentFilter(action), Context.RECEIVER_NOT_EXPORTED)

        val component = ComponentName(app.packageName, "me.jxl.test.LedService")
        shadowOf(app).setComponentNameAndServiceForBindService(component, Binder())
        val connection = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, service: IBinder?) {}
            override fun onServiceDisconnected(name: ComponentName?) {}
        }
        assertTrue(ctx.bindService(Intent().setComponent(component), connection, Context.BIND_AUTO_CREATE))

        // Enter plugin.stop(): alive is false and stopping is true.
        holder.alive.set(false)
        holder.stopping = true

        assertSame(ctx, ctx.applicationContext)
        assertNotNull(ctx.getSystemService(Context.SENSOR_SERVICE))
        ctx.getSharedPreferences("state", Context.MODE_PRIVATE).edit().putBoolean("stopped", true).commit()
        ctx.sendBroadcast(Intent("me.jxl.test.CLEAR_LEDS").setPackage(app.packageName))
        ctx.unregisterReceiver(receiver)
        ctx.unbindService(connection)
        assertEquals(0, shadowOf(app).boundServiceConnections.size)

        // Acquiring new registrations or starting services during stop() is refused.
        assertThrows(IllegalStateException::class.java) {
            ctx.registerReceiver(receiver, IntentFilter(action), Context.RECEIVER_NOT_EXPORTED)
        }
        assertThrows(IllegalStateException::class.java) {
            ctx.bindService(Intent().setComponent(component), connection, Context.BIND_AUTO_CREATE)
        }
        assertThrows(IllegalStateException::class.java) {
            ctx.startService(Intent().setComponent(component))
        }

        // After stop() finishes, every remaining context access is revoked.
        holder.stopping = false
        ctx.close()
        assertThrows(IllegalStateException::class.java) { ctx.applicationContext }
        assertThrows(IllegalStateException::class.java) { ctx.getSystemService(Context.SENSOR_SERVICE) }
        assertThrows(IllegalStateException::class.java) { ctx.filesDir }
        assertThrows(IllegalStateException::class.java) { ctx.getSharedPreferences("state", Context.MODE_PRIVATE) }
        assertThrows(IllegalStateException::class.java) { ctx.sendBroadcast(Intent(action)) }
    }

    @Test fun isolatesFilesDatabasesAndSharedPreferencesFromAppAndOtherPlugins() {
        app.getSharedPreferences("kiosk_plugins", Context.MODE_PRIVATE).edit().putString("installed", "{\"host\":true}").commit()
        File(app.filesDir, "host.txt").writeText("host-secret")

        val (ctxA, _) = createContext("plugin-a")
        val (ctxB, _) = createContext("plugin-b")

        assertEquals(File(tempRoot, "plugin-a/files"), ctxA.filesDir)
        assertEquals(File(tempRoot, "plugin-b/files"), ctxB.filesDir)
        ctxA.openFileOutput("note.txt", Context.MODE_PRIVATE).use { it.write("from-a".toByteArray()) }
        ctxA.cacheDir.resolve("temp.bin").writeBytes(ByteArray(32))
        ctxA.openOrCreateDatabase("items.db", Context.MODE_PRIVATE, null).close()
        assertEquals("from-a", ctxA.openFileInput("note.txt").bufferedReader().use { it.readText() })
        assertArrayEquals(arrayOf("note.txt"), ctxA.fileList())
        assertArrayEquals(arrayOf("items.db"), ctxA.databaseList())
        assertFalse(File(app.filesDir, "note.txt").exists())
        assertFalse(File(ctxB.filesDir, "note.txt").exists())

        for (bad in listOf("", ".", "..", "../host.txt", "sub/file.txt", "sub\\file.txt")) {
            assertThrows(IllegalArgumentException::class.java) { ctxA.getFileStreamPath(bad) }
            assertThrows(IllegalArgumentException::class.java) { ctxA.getSharedPreferences(bad, Context.MODE_PRIVATE) }
        }

        val dirsA = PluginApplicationContext.storageDirs(File(tempRoot, "plugin-a"))
        val totalBytes = dirsA.sumOf { PluginPackage.treeSize(it).first }
        val totalFiles = dirsA.sumOf { PluginPackage.treeSize(it).second }
        assertTrue(totalBytes >= 38L)
        assertEquals(3, totalFiles)

        // Writing to "kiosk_plugins" in a plugin never touches Kiosk Satellite's own SharedPreferences.
        ctxA.getSharedPreferences("kiosk_plugins", Context.MODE_PRIVATE).edit().putString("installed", "tampered").commit()
        ctxA.getSharedPreferences("settings", Context.MODE_PRIVATE).edit().putString("led", "cyan").commit()
        ctxB.getSharedPreferences("settings", Context.MODE_PRIVATE).edit().putString("led", "amber").commit()

        assertEquals("{\"host\":true}", app.getSharedPreferences("kiosk_plugins", Context.MODE_PRIVATE).getString("installed", null))
        assertEquals("cyan", ctxA.getSharedPreferences("settings", Context.MODE_PRIVATE).getString("led", null))
        assertEquals("amber", ctxB.getSharedPreferences("settings", Context.MODE_PRIVATE).getString("led", null))

        // Uninstalling plugin-a deletes only plugin-a's SharedPreferences.
        PluginApplicationContext.deletePluginSharedPreferences(app, "plugin-a")
        assertNull(ctxA.getSharedPreferences("settings", Context.MODE_PRIVATE).getString("led", null))
        assertEquals("amber", ctxB.getSharedPreferences("settings", Context.MODE_PRIVATE).getString("led", null))
        assertEquals("{\"host\":true}", app.getSharedPreferences("kiosk_plugins", Context.MODE_PRIVATE).getString("installed", null))

        // Orphan cleanup removes preferences left by uninstalled plugins while preserving installed ones.
        ctxA.getSharedPreferences("leftover", Context.MODE_PRIVATE).edit().putInt("v", 1).commit()
        PluginApplicationContext.deleteOrphanSharedPreferences(app, setOf("plugin-b"))
        assertNull(ctxA.getSharedPreferences("leftover", Context.MODE_PRIVATE).getString("led", null))
        assertFalse(ctxA.getSharedPreferences("leftover", Context.MODE_PRIVATE).contains("v"))
        assertEquals("amber", ctxB.getSharedPreferences("settings", Context.MODE_PRIVATE).getString("led", null))
    }
}
