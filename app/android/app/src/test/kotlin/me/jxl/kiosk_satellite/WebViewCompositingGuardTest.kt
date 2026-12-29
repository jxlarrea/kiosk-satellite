package me.jxl.kiosk_satellite

import android.app.Application
import android.content.Context
import android.os.Build
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.nio.ByteBuffer

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28], manifest = Config.NONE, application = Application::class)
class WebViewCompositingGuardTest {
    private lateinit var context: Application

    private class FakeFrame : AutoCloseable {
        var closed = false
        override fun close() {
            closed = true
        }
    }

    @Before
    fun setUp() {
        context = RuntimeEnvironment.getApplication()
        context.getSharedPreferences(WebViewCompositingGuard.PREFS, Context.MODE_PRIVATE)
            .edit()
            .clear()
            .commit()
    }

    @Test
    fun acquireFailureTripsTheGuard() {
        val rejected =
            WebViewCompositingGuard.acquireThrows<FakeFrame>(
                tries = 3,
                waitMs = 0L,
                acquire = {
                    throw UnsupportedOperationException(
                        "The producer output buffer format 0x5 doesn't match 0x1",
                    )
                },
                readPlane = { ByteBuffer.allocate(16) },
            )
        assertTrue(rejected)
    }

    @Test
    fun planeLockFailureClosesTheImageAndTripsTheGuard() {
        val frame = FakeFrame()
        val rejected =
            WebViewCompositingGuard.acquireThrows(
                tries = 3,
                waitMs = 0L,
                acquire = { frame },
                readPlane = {
                    throw RuntimeException("lock buffer failed for format 0x1")
                },
            )
        assertTrue(rejected)
        assertTrue(frame.closed)
    }

    @Test
    fun missingPlaneBufferClosesTheImageAndTripsTheGuard() {
        val frame = FakeFrame()
        val rejected =
            WebViewCompositingGuard.acquireThrows(
                tries = 3,
                waitMs = 0L,
                acquire = { frame },
                readPlane = { null },
            )
        assertTrue(rejected)
        assertTrue(frame.closed)
    }

    @Test
    fun readablePlaneAfterInitialEmptyQueueLeavesHybridCompositionOn() {
        val frame = FakeFrame()
        var attempts = 0
        val rejected =
            WebViewCompositingGuard.acquireThrows(
                tries = 3,
                waitMs = 0L,
                acquire = { if (attempts++ == 0) null else frame },
                readPlane = { ByteBuffer.allocate(16) },
            )
        assertFalse(rejected)
        assertTrue(frame.closed)
        assertEquals(2, attempts)
    }

    @Test
    fun upgradeFromProbeV1ReRunsCheckAndEnablesLegacyWebView() {
        val prefs =
            context.getSharedPreferences(WebViewCompositingGuard.PREFS, Context.MODE_PRIVATE)
        prefs.edit().putLong(WebViewCompositingGuard.PROBED, 1L).commit()

        var probes = 0
        WebViewCompositingGuard.check(
            context,
            sdkInt = Build.VERSION_CODES.O_MR1,
            probe = {
                probes++
                true
            },
        )

        assertEquals(1, probes)
        assertEquals(
            WebViewCompositingGuard.PROBE_VERSION,
            prefs.getLong(WebViewCompositingGuard.PROBED, 0L),
        )
        assertTrue(prefs.getBoolean(WebViewCompositingGuard.LEGACY, false))

        // Once stamped at the current version, user overrides stay untouched.
        prefs.edit().putBoolean(WebViewCompositingGuard.LEGACY, false).commit()
        WebViewCompositingGuard.check(
            context,
            sdkInt = Build.VERSION_CODES.O_MR1,
            probe = {
                probes++
                true
            },
        )
        assertEquals(1, probes)
        assertFalse(prefs.getBoolean(WebViewCompositingGuard.LEGACY, true))
    }

    @Test
    fun alreadyEnabledLegacyWebViewStampsVersionWithoutRunningProbe() {
        val prefs =
            context.getSharedPreferences(WebViewCompositingGuard.PREFS, Context.MODE_PRIVATE)
        prefs.edit()
            .putLong(WebViewCompositingGuard.PROBED, 1L)
            .putBoolean(WebViewCompositingGuard.LEGACY, true)
            .commit()

        var probes = 0
        WebViewCompositingGuard.check(
            context,
            sdkInt = Build.VERSION_CODES.O_MR1,
            probe = {
                probes++
                false
            },
        )

        assertEquals(0, probes)
        assertEquals(
            WebViewCompositingGuard.PROBE_VERSION,
            prefs.getLong(WebViewCompositingGuard.PROBED, 0L),
        )
        assertTrue(prefs.getBoolean(WebViewCompositingGuard.LEGACY, false))
    }

    @Test
    fun android10AndNewerSkipTheProbe() {
        val prefs =
            context.getSharedPreferences(WebViewCompositingGuard.PREFS, Context.MODE_PRIVATE)
        var probes = 0
        WebViewCompositingGuard.check(
            context,
            sdkInt = Build.VERSION_CODES.Q,
            probe = {
                probes++
                true
            },
        )
        assertEquals(0, probes)
        assertEquals(0L, prefs.getLong(WebViewCompositingGuard.PROBED, 0L))
        assertFalse(prefs.getBoolean(WebViewCompositingGuard.LEGACY, false))
    }
}
