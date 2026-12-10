package me.jxl.kiosk_satellite

import android.app.Application
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowBuild

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [33], manifest = Config.NONE, application = Application::class)
class SilentInstallRefusalTest {
    private lateinit var context: Application

    @Before
    fun setUp() {
        context = RuntimeEnvironment.getApplication()
        ShadowBuild.setFingerprint("Redmi/pad/pad:16/BP2A.250605.031.A3/1:user/release-keys")
    }

    @Test
    fun nothingIsRememberedBeforeARefusal() {
        ShadowBuild.setManufacturer("Xiaomi")
        assertFalse(SilentInstallRefusal.remembered(context))
    }

    @Test
    fun aRefusalOnAXiaomiDeviceIsRemembered() {
        // Redmi Pad 2 on HyperOS, Android 16 (issue #1820). Redmi and POCO
        // devices report Xiaomi as their manufacturer.
        ShadowBuild.setManufacturer("Xiaomi")
        SilentInstallRefusal.remember(context)
        assertTrue(SilentInstallRefusal.remembered(context))
    }

    @Test
    fun anotherAndroidBuildGetsAFreshAttempt() {
        ShadowBuild.setManufacturer("Xiaomi")
        SilentInstallRefusal.remember(context)
        ShadowBuild.setFingerprint("Redmi/pad/pad:16/BP2A.250705.008/2:user/release-keys")
        assertFalse(SilentInstallRefusal.remembered(context))
    }

    @Test
    fun anAbortedInstallOnAnotherBrandIsNotKept() {
        // One aborted install there is no proof of a rule, and the device
        // would stop installing silently for good.
        ShadowBuild.setManufacturer("samsung")
        SilentInstallRefusal.remember(context)
        assertFalse(SilentInstallRefusal.remembered(context))
    }

    @Test
    fun theManufacturerIsMatchedInAnyCase() {
        assertTrue(SilentInstallRefusal.lasting("xiaomi"))
        assertTrue(SilentInstallRefusal.lasting("Xiaomi"))
        assertFalse(SilentInstallRefusal.lasting("Lenovo"))
        assertFalse(SilentInstallRefusal.lasting(null))
    }

    @Test
    fun aMissingOrEmptyRecordNeverApplies() {
        assertFalse(SilentInstallRefusal.applies(null, "a"))
        assertFalse(SilentInstallRefusal.applies("", ""))
        assertTrue(SilentInstallRefusal.applies("a", "a"))
    }
}
