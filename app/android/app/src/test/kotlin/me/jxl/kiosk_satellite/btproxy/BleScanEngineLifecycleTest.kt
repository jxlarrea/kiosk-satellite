package me.jxl.kiosk_satellite.btproxy

import android.app.Application
import android.os.Looper
import java.util.Collections
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28], manifest = Config.NONE, application = Application::class)
class BleScanEngineLifecycleTest {
    @Test
    fun packageReplacementPauseRetainsDemandUntilFailedInstallResumes() {
        val states = Collections.synchronizedList(mutableListOf<ScannerState>())
        val engine = BleScanEngine(
            RuntimeEnvironment.getApplication(),
            onAdvertisement = {},
            onStateChange = { state, _ -> states += state },
        )

        assertTrue(engine.pauseForPackageReplacement())
        assertEquals(listOf(ScannerState.STOPPING), states.toList())

        engine.requestStart(ScannerMode.PASSIVE)
        shadowOf(engine.looper).idle()
        assertEquals(listOf(ScannerState.STOPPING), states.toList())

        engine.resumeAfterPackageReplacementFailure()
        shadowOf(engine.looper).idle()
        assertTrue(states.size > 1)
        assertNotEquals(ScannerState.STOPPING, states.last())

        engine.shutdown()
        shadowOf(engine.looper).idle()
    }

    @Test
    fun defaultEngineRunsOffMainLooperAndQuitsThreadOnShutdown() {
        val callbackThread = arrayOfNulls<Thread>(1)
        val callbackFired = CountDownLatch(1)
        val engine = BleScanEngine(
            RuntimeEnvironment.getApplication(),
            onAdvertisement = {},
            onStateChange = { _, _ ->
                callbackThread[0] = Thread.currentThread()
                callbackFired.countDown()
            },
        )
        val scanThread = engine.looper.thread
        assertNotSame(Looper.getMainLooper(), engine.looper)
        assertNotSame(Looper.getMainLooper().thread, scanThread)
        assertTrue(scanThread.isAlive)

        engine.requestStart(ScannerMode.PASSIVE)
        shadowOf(engine.looper).idle()
        assertTrue(callbackFired.await(2, TimeUnit.SECONDS))
        assertEquals(scanThread, callbackThread[0])

        engine.shutdown()
        shadowOf(engine.looper).idle()
        scanThread.join(2_000)
        assertTrue(!scanThread.isAlive)
    }
}
