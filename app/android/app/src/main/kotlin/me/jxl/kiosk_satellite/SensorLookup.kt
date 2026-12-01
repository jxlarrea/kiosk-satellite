package me.jxl.kiosk_satellite

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorManager
import android.os.Process

/**
 * Finds a sensor of one type, default first and then dynamic, and gets
 * past a stale dynamic sensor list on a process that started before the
 * sensor driver (issue #1674).
 *
 * The Lenovo Smart Clock registers its light and proximity sensors as
 * dynamic sensors a couple of seconds into boot. When something starts the
 * app's process earlier (a notification listener bind does), the
 * framework's SensorManager reads an empty dynamic list, marks it clean and
 * only marks it dirty again on ACTION_DYNAMIC_SENSOR_CHANGED, which that
 * process never sees. Every later lookup then comes back empty until the
 * app restarts.
 *
 * A miss asks a new SensorManager made from a new context, which reads the
 * list straight from SensorService. When it finds the sensor it replaces
 * [manager] for good. Listeners have to be registered on the manager that
 * returned the sensor, since a manager drops events for a dynamic sensor
 * handle missing from its own list.
 *
 * Each new manager registers a broadcast receiver that is never released,
 * so [FreshManagerGate] allows a few, and only in a process that started
 * close to boot. A normal app start never makes one.
 */
internal class SensorLookup(private val context: Context, private val type: Int) {
    var manager: SensorManager =
        context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        private set

    fun find(): Sensor? {
        find(manager)?.let { return it }
        if (!freshGate.allow(Process.getStartElapsedRealtime())) return null
        val fresh = try {
            context.createConfigurationContext(context.resources.configuration)
                .getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        } catch (_: RuntimeException) {
            null
        } ?: return null
        val found = find(fresh) ?: return null
        manager = fresh
        return found
    }

    private fun find(m: SensorManager): Sensor? =
        m.getDefaultSensor(type) ?: m.getDynamicSensorList(type).firstOrNull()

    private companion object {
        /** Shared by every sensor type, so the leak stays bounded per process. */
        val freshGate = FreshManagerGate()
    }
}

/**
 * How many fresh SensorManagers a process may make: [max] in all, and only
 * when it started within [nearBootMs] of boot, where a sensor driver can
 * still be on its way.
 */
internal class FreshManagerGate(
    private val nearBootMs: Long = 5 * 60_000L,
    private val max: Int = 12,
) {
    private var made = 0

    @Synchronized
    fun allow(processStartElapsedMs: Long): Boolean {
        if (processStartElapsedMs > nearBootMs || made >= max) return false
        made++
        return true
    }
}
