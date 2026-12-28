package me.jxl.kiosk_satellite

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.content.ContextCompat

/**
 * Lists the cameras again when a USB camera is plugged in or unplugged, and
 * a few times after the start: a kiosk that starts with the device is often
 * up before the camera service lists its USB camera (issue #2140).
 *
 * Driven by the USB broadcasts and a few timed checks, never by Camera2's
 * availability callbacks. On hardware without a camera service those make
 * the platform look for the service every second for good (issue #193).
 *
 * [report] gets every list that could be read, on the main thread, and the
 * receiver of it decides what changed. Main thread only.
 */
internal class UsbCameraWatch(
    private val context: Context,
    private val list: ((CameraList?) -> Unit) -> Unit,
    private val usbCameras: () -> Int,
    private val report: (Listing) -> Unit,
) {
    /**
     * @property facings the lens facings Android lists now.
     * @property usb whether a USB camera came or went before this list.
     * @property unplugged whether one was unplugged, so a camera missing
     *   from [facings] is gone and not one the camera service has yet to list.
     * @property replugged whether an unplugged one is back. The facings can
     *   be the same as before, but a session on it ended.
     * @property unsupported whether a USB camera is connected that Android
     *   does not list. Not every device has Android's external camera support.
     */
    data class Listing(
        val facings: List<String>,
        val usb: Boolean,
        val unplugged: Boolean,
        val replugged: Boolean,
        val unsupported: Boolean = false,
        val labels: Map<String, String> = emptyMap(),
    )

    companion object {
        const val EXTERNAL = "external"
        private const val TAG = "UsbCameraWatch"
        private val START_CHECKS_MS = longArrayOf(5_000, 15_000, 30_000, 60_000, 120_000)

        // The camera service adds and drops a USB camera a moment after the
        // USB event, several seconds after it on a slow device.
        private val USB_CHECKS_MS = longArrayOf(1_000, 3_000, 6_000, 12_000, 25_000)

        /** How long after it is plugged in a camera counts as not listed. */
        private const val UNSUPPORTED_AFTER_MS = 6_000L

        fun isCamera(device: UsbDevice): Boolean =
            device.deviceClass == UsbConstants.USB_CLASS_VIDEO ||
                (0 until device.interfaceCount).any {
                    device.getInterface(it).interfaceClass == UsbConstants.USB_CLASS_VIDEO
                }
    }

    private val main = Handler(Looper.getMainLooper())

    /** The round of checks under way. An answer from an older one is dropped. */
    private var round = 0
    private var running = false
    private var unplugged = false

    /** The ids listed the last time no USB camera was connected, if ever. */
    private var idsWithoutUsb: List<String>? = null
    private var unsupported = false

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            @Suppress("DEPRECATION")
            val device = intent.getParcelableExtra<UsbDevice>(UsbManager.EXTRA_DEVICE) ?: return
            if (!isCamera(device)) return
            when (intent.action) {
                UsbManager.ACTION_USB_DEVICE_ATTACHED -> schedule(USB_CHECKS_MS, attached = true)
                UsbManager.ACTION_USB_DEVICE_DETACHED -> {
                    unplugged = true
                    schedule(USB_CHECKS_MS, attached = false)
                }
            }
        }
    }

    fun start() {
        if (running) return
        running = true
        ContextCompat.registerReceiver(
            context,
            receiver,
            IntentFilter().apply {
                addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
                addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
            },
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        schedule(START_CHECKS_MS, attached = null)
    }

    fun stop() {
        if (!running) return
        running = false
        round++
        main.removeCallbacksAndMessages(null)
        context.unregisterReceiver(receiver)
    }

    /** [attached] is null for the checks after the start. */
    private fun schedule(delaysMs: LongArray, attached: Boolean?) {
        val mine = ++round
        main.removeCallbacksAndMessages(null)
        for (delay in delaysMs) main.postDelayed({ check(mine, attached, delay) }, delay)
    }

    private fun check(mine: Int, attached: Boolean?, afterMs: Long) = list { cameras ->
        // A list that could not be read says nothing about the cameras.
        if (cameras == null || !running || mine != round) return@list
        val facings = cameras.facings
        val connected = usbCameras()
        if (attached != true || afterMs >= UNSUPPORTED_AFTER_MS || connected == 0) {
            noteUnsupported(cameras, connected, pluggedIn = attached == true)
        }
        val external = cameras.externalCount > 0
        val back = attached == true && external && unplugged
        val listing = Listing(facings, usb = attached != null, unplugged = unplugged, replugged = back,
            unsupported = unsupported, labels = cameras.labels)
        if (attached == true && external) unplugged = false
        val done = when (attached) {
            true -> cameras.externalCount >= connected.coerceAtLeast(1)
            false -> cameras.externalCount <= connected
            null -> facings.isNotEmpty() && (cameras.externalCount >= connected || connected == 0)
        }
        if (done) {
            round++
            main.removeCallbacksAndMessages(null)
        }
        report(listing)
    }

    private fun noteUnsupported(cameras: CameraList, connected: Int, pluggedIn: Boolean) {
        if (connected == 0) idsWithoutUsb = cameras.ids
        val before = idsWithoutUsb
        val now = when {
            connected == 0 || cameras.external -> false
            cameras.ids.isEmpty() -> true
            // Plugging it in added no camera.
            pluggedIn && before != null -> before.containsAll(cameras.ids)
            // Already connected at the start. Some panels list a built-in USB
            // camera as the front one, so this only says so when at least one
            // camera listed cannot be it.
            else -> !cameras.legacy && cameras.ids.size > connected
        }
        if (now == unsupported) return
        unsupported = now
        if (now) Log.w(TAG, "a USB camera is connected, but Android lists only ${cameras.ids}")
    }
}

/** How many USB cameras are connected, whether Android lists them or not. */
internal fun usbCameraCount(context: Context): Int = try {
    val manager = context.getSystemService(Context.USB_SERVICE) as? UsbManager
    manager?.deviceList?.values?.count(UsbCameraWatch::isCamera) ?: 0
} catch (_: Exception) {
    0
}
