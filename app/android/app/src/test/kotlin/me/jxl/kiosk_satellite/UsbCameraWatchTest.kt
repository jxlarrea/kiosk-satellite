package me.jxl.kiosk_satellite

import android.app.Application
import android.content.Context
import android.content.Intent
import android.hardware.usb.UsbConfiguration
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Looper
import android.os.Parcelable
import java.time.Duration
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.util.ReflectionHelpers
import org.robolectric.util.ReflectionHelpers.ClassParameter.from

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, application = Application::class, sdk = [28])
class UsbCameraWatchTest {
    private val context: Context = RuntimeEnvironment.getApplication().also {
        // androidx puts this one in the app's manifest, which is not loaded here.
        shadowOf(it).grantPermissions("${it.packageName}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION")
    }
    private var cameras: List<String>? = emptyList()
    private var ids: List<String>? = null
    private var connected = 0
    private var legacy = false
    private var reads = 0
    private val seen = mutableListOf<UsbCameraWatch.Listing>()
    private val watch = UsbCameraWatch(
        context,
        list = { answer ->
            reads++
            answer(cameras?.let { CameraList(it, ids ?: it, legacy = legacy) })
        },
        usbCameras = { connected },
        report = { seen.add(it) },
    )

    /** Android 9's own classes, whose constructors are hidden. A webcam says
     *  miscellaneous for itself and video for its interfaces. */
    private fun device(interfaceClass: Int): UsbDevice {
        val int = Int::class.javaPrimitiveType
        val text = String::class.java
        val list = Array<Parcelable>::class.java
        val function = ReflectionHelpers.callConstructor(
            UsbInterface::class.java,
            from(int, 0), from(int, 0), from(text, "camera"), from(int, interfaceClass), from(int, 1), from(int, 0),
        )
        ReflectionHelpers.callInstanceMethod<Unit>(function, "setEndpoints", from(list, arrayOf<Parcelable>()))
        val configuration = ReflectionHelpers.callConstructor(
            UsbConfiguration::class.java,
            from(int, 1), from(text, "main"), from(int, 0), from(int, 0),
        )
        ReflectionHelpers.callInstanceMethod<Unit>(
            configuration, "setInterfaces", from(list, arrayOf<Parcelable>(function)))
        val device = ReflectionHelpers.callConstructor(
            UsbDevice::class.java,
            from(text, "/dev/bus/usb/001/002"), from(int, 0x046d), from(int, 0x082d),
            from(int, UsbConstants.USB_CLASS_MISC), from(int, 2), from(int, 1),
            from(text, "Maker"), from(text, "Webcam"), from(text, "1.0"), from(text, "1"),
        )
        ReflectionHelpers.callInstanceMethod<Unit>(
            device, "setConfigurations", from(list, arrayOf<Parcelable>(configuration)))
        return device
    }

    private val webcam = device(UsbConstants.USB_CLASS_VIDEO)

    private fun usb(action: String, device: UsbDevice = webcam) {
        context.sendBroadcast(Intent(action).putExtra(UsbManager.EXTRA_DEVICE, device))
        shadowOf(Looper.getMainLooper()).idle()
    }

    private fun plugIn(device: UsbDevice = webcam) = usb(UsbManager.ACTION_USB_DEVICE_ATTACHED, device)
    private fun unplug() = usb(UsbManager.ACTION_USB_DEVICE_DETACHED)
    private fun pass(seconds: Long) =
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(seconds))

    @Test
    fun findsACameraListedAfterTheStart() {
        watch.start()
        pass(6)
        assertEquals(emptyList<String>(), seen.last().facings)
        cameras = listOf("external")
        pass(10)
        assertEquals(UsbCameraWatch.Listing(listOf("external"), false, false, false), seen.last())
        val after = reads
        pass(600)
        assertEquals("the camera is found, so the checks stop", after, reads)
    }

    @Test
    fun aDeviceWithoutACameraStopsLooking() {
        watch.start()
        pass(3600)
        assertEquals(5, reads)
    }

    @Test
    fun aTabletWithItsOwnCameraChecksOnce() {
        cameras = listOf("front", "back")
        watch.start()
        pass(3600)
        assertEquals(1, reads)
    }

    @Test
    fun aWebcamPluggedInIsReportedOnceListed() {
        cameras = listOf("front")
        watch.start()
        pass(3600)
        seen.clear()
        plugIn()
        pass(2)
        assertEquals(UsbCameraWatch.Listing(listOf("front"), true, false, false), seen.single())
        cameras = listOf("front", "external")
        pass(2)
        assertEquals(UsbCameraWatch.Listing(listOf("front", "external"), true, false, false), seen.last())
        val after = reads
        pass(60)
        assertEquals(after, reads)
    }

    @Test
    fun unpluggingSaysTheCameraIsGone() {
        cameras = listOf("front", "external")
        watch.start()
        pass(10)
        unplug()
        cameras = listOf("front")
        pass(2)
        assertEquals(UsbCameraWatch.Listing(listOf("front"), true, true, false), seen.last())
    }

    @Test
    fun aQuickReplugIsReportedOnTheSameList() {
        cameras = listOf("external")
        watch.start()
        pass(10)
        seen.clear()
        unplug()
        plugIn()
        pass(60)
        assertEquals(listOf(UsbCameraWatch.Listing(listOf("external"), true, true, true)), seen)
        // The next one plugged in is not a replug.
        plugIn()
        pass(60)
        assertFalse(seen.last().replugged)
        assertFalse(seen.last().unplugged)
    }

    @Test
    fun aListThatFailedIsNotReported() {
        cameras = null
        watch.start()
        pass(3600)
        assertTrue(seen.isEmpty())
    }

    @Test
    fun saysSoWhenPluggingInAddsNoCamera() {
        // A tablet without Android's external camera support.
        cameras = listOf("back", "front")
        ids = listOf("0", "1", "2", "3")
        watch.start()
        pass(3600)
        connected = 1
        plugIn()
        pass(4)
        assertFalse("the camera service may still list it", seen.last().unsupported)
        pass(4)
        assertTrue(seen.last().unsupported)
        connected = 0
        unplug()
        pass(2)
        assertFalse(seen.last().unsupported)
    }

    @Test
    fun saysSoWhenItWasConnectedBeforeTheStart() {
        cameras = listOf("back", "front")
        connected = 1
        watch.start()
        pass(6)
        assertTrue(seen.last().unsupported)
    }

    @Test
    fun saysSoWithoutAnyCameraUntilOneIsListed() {
        connected = 1
        watch.start()
        pass(6)
        assertTrue(seen.last().unsupported)
        cameras = listOf("external")
        pass(10)
        assertFalse(seen.last().unsupported)
    }

    @Test
    fun aBuiltInUsbCameraListedAsFrontIsNotUnsupported() {
        cameras = listOf("front")
        connected = 1
        watch.start()
        pass(3600)
        assertFalse(seen.last().unsupported)
        // Another one that adds nothing cannot be told from it, so the page
        // says nothing rather than something wrong.
        connected = 2
        plugIn()
        pass(60)
        assertFalse(seen.last().unsupported)
    }

    @Test
    fun anOldCameraHalIsNotTrustedToTellThemApart() {
        cameras = listOf("back", "front")
        legacy = true
        connected = 1
        watch.start()
        pass(3600)
        assertFalse(seen.last().unsupported)
    }

    @Test
    fun aVendorThatListsAWebcamAsFrontSupportsIt() {
        cameras = listOf("back")
        watch.start()
        pass(10)
        connected = 1
        cameras = listOf("back", "front")
        plugIn()
        pass(60)
        assertFalse(seen.last().unsupported)
    }

    @Test
    fun otherUsbDevicesAreIgnored() {
        cameras = listOf("front")
        watch.start()
        pass(10)
        val after = reads
        plugIn(device(UsbConstants.USB_CLASS_HID))
        pass(60)
        assertEquals(after, reads)
    }

    @Test
    fun stopsWithItsActivity() {
        watch.start()
        watch.stop()
        plugIn()
        pass(3600)
        assertEquals(0, reads)
    }
}
