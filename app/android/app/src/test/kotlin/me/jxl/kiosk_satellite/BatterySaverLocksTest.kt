package me.jxl.kiosk_satellite

import android.app.Application
import org.junit.After
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, application = Application::class, sdk = [28])
class BatterySaverLocksTest {
    @Before
    fun setUp() {
        BatterySaverLocks.resetForTests()
        val ctx = RuntimeEnvironment.getApplication()
        ctx.getSharedPreferences("ks_service", Application.MODE_PRIVATE)
            .edit().clear().commit()
    }

    @After
    fun tearDown() {
        WifiLockHolder.release()
        BatterySaverLocks.resetForTests()
    }

    @Test
    fun managedMulticastLockReleasesAndReacquiresAroundSuppression() {
        val ctx = RuntimeEnvironment.getApplication()
        val lock = ManagedMulticastLock(ctx, "ks:test-mdns")
        lock.acquire()
        assertTrue(lock.isHeld)

        BatterySaverLocks.apply(ctx, multicast = true, wifi = false, cpu = false, screenOn = true)
        assertFalse(lock.isHeld)

        BatterySaverLocks.apply(ctx, multicast = false, wifi = false, cpu = false, screenOn = true)
        assertTrue(lock.isHeld)

        lock.release()
        assertFalse(lock.isHeld)
    }

    @Test
    fun wifiLockHolderHonorsSuppressionAndRestoresWhenLifted() {
        val ctx = RuntimeEnvironment.getApplication()
        WifiLockHolder.acquire(ctx)
        assertTrue(WifiLockHolder.isHeld)

        BatterySaverLocks.apply(ctx, multicast = false, wifi = true, cpu = false, screenOn = false)
        assertTrue(WifiLockHolder.isSuppressed)
        assertFalse(WifiLockHolder.isHeld)

        BatterySaverLocks.apply(ctx, multicast = false, wifi = false, cpu = false, screenOn = true)
        assertFalse(WifiLockHolder.isSuppressed)
        assertTrue(WifiLockHolder.isHeld)
    }
}
