package me.jxl.kiosk_satellite

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * The ambient light sensor as a stream of lux values, so Home Assistant can
 * automate screen brightness from the light in the room.
 *
 * Damped at the source ([LuxDamper]): a light sensor fires on every flicker
 * and passing shadow, and each event crossing the platform channel wakes
 * Dart. An event is forwarded when the value moved at least 1 lx and 10%
 * since the last one sent, and at most every 2 seconds, with the last
 * reading of a burst sent when the window closes; the first reading always
 * passes so the entity is never blank. The 1 lx floor is what adaptive
 * brightness needs at the dark end of its curve, where 1 lx and 4 lx are
 * different rooms. The Ambient light entity is limited again on the Dart
 * side (LuxLimiter, issue #521): a token bucket that passes a real
 * transition untouched and collapses a driver flapping between two values,
 * which clears the deadband every time, to one recorder row per half
 * minute. Adaptive brightness reads this stream, not the entity.
 *
 * TYPE_LIGHT needs no permission on any Android version. Devices without the
 * sensor (several Fire tablets) answer hasSensor=false and never get a
 * stream, so the entity is simply absent rather than dead.
 *
 * Some devices (the Lenovo Smart Clock, issue #290) expose their light
 * sensor only through the dynamic sensor API: getDefaultSensor returns null
 * while getDynamicSensorList carries a working TYPE_LIGHT sensor. The
 * default sensor is preferred; a dynamic one is the fallback, and a
 * DynamicSensorCallback re-attaches the stream when a dynamic sensor comes
 * or goes while it is live. A process that started before the Smart
 * Clock's sensor driver gets neither the callback nor a fresh list
 * (issue #1674), so lookups go through [SensorLookup], and Dart asks
 * hasSensor again for a while after a miss at boot.
 */
class LightSensor(context: Context, messenger: BinaryMessenger) {
    private val lookup = SensorLookup(context, Sensor.TYPE_LIGHT)

    /** The manager every listener and the dynamic callback sit on. */
    private var sensorManager: SensorManager = lookup.manager

    private val methods = MethodChannel(messenger, "kiosk_satellite/light_sensor")
    private val events = EventChannel(messenger, "kiosk_satellite/light_sensor_stream")

    private var sensor: Sensor? = null
    private var listener: SensorEventListener? = null
    private var sink: EventChannel.EventSink? = null
    private val handler = Handler(Looper.getMainLooper())

    // Everything here runs on the main looper: the sensor listener is
    // registered without a handler from the main thread, the flush is
    // posted to it, and the channel callbacks arrive on it.
    private val flush: Runnable = Runnable { damper.flush() }
    private val damper: LuxDamper = LuxDamper(
        now = { SystemClock.elapsedRealtime() },
        schedule = { delay -> handler.postDelayed(flush, delay) },
        cancel = { handler.removeCallbacks(flush) },
        send = { lux -> sink?.success(lux.toDouble()) },
    )

    /** Set by the first delivered sample; the register nudge stops on it. */
    @Volatile private var receivedAny = false

    /**
     * The default TYPE_LIGHT sensor, else the first dynamic one. When the
     * lookup had to use a fresh manager, everything moves over to it.
     */
    private fun findSensor(): Sensor? {
        val s = lookup.find()
        val current = lookup.manager
        if (current !== sensorManager) {
            listener?.let { sensorManager.unregisterListener(it) }
            listener = null
            sensor = null
            sensorManager.unregisterDynamicSensorCallback(dynamicCallback)
            sensorManager = current
            current.registerDynamicSensorCallback(dynamicCallback, handler)
            diagnostic("found on a fresh sensor list")
        }
        return s
    }

    private fun diagnostic(message: String, warning: Boolean = false) {
        methods.invokeMethod("diagnostic", mapOf(
            "level" to if (warning) "warn" else "info",
            "message" to message,
        ))
    }

    private fun describe(s: Sensor): String =
        "name=${s.name}, vendor=${s.vendor}, type=${s.type} (${s.stringType}), " +
            "reportingMode=${s.reportingMode}, wakeUp=${s.isWakeUpSensor}, " +
            "dynamic=${s.isDynamicSensor}, minDelay=${s.minDelay} us, " +
            "resolution=${s.resolution} lx, maxRange=${s.maximumRange} lx"

    // Delivered on [handler] (the main looper), same thread as the channel
    // callbacks, so sensor/listener/sink need no locking.
    private val dynamicCallback = object : SensorManager.DynamicSensorCallback() {
        override fun onDynamicSensorConnected(connected: Sensor) {
            if (connected.type != Sensor.TYPE_LIGHT) return
            if (sensor != null) return
            reattach()
        }

        override fun onDynamicSensorDisconnected(disconnected: Sensor) {
            if (disconnected !== sensor) return
            diagnostic("disconnected: ${describe(disconnected)}", warning = true)
            listener?.let { sensorManager.unregisterListener(it) }
            listener = null
            sensor = null
            reattach()
        }
    }

    /** Point a live stream at whatever light sensor exists now, if any. */
    private fun reattach() {
        val target = sink ?: return
        val s = findSensor() ?: return
        attach(s, target)
    }

    private fun attach(s: Sensor, sink: EventChannel.EventSink) {
        listener?.let { sensorManager.unregisterListener(it) }
        sensor = s
        damper.reset()
        receivedAny = false
        diagnostic("selected: ${describe(s)}")
        val l = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) {
                val lux = event.values.firstOrNull() ?: return
                if (!receivedAny) diagnostic("first reading: $lux lx")
                receivedAny = true
                damper.offer(lux)
            }

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
        }
        listener = l
        fun register(attempt: Int) {
            try {
                val registered = sensorManager.registerListener(
                    l, s, SensorManager.SENSOR_DELAY_NORMAL)
                diagnostic(
                    "registration attempt $attempt/4: " +
                        if (registered) "succeeded" else "failed (registerListener returned false)",
                    warning = !registered,
                )
            } catch (e: RuntimeException) {
                diagnostic("registration attempt $attempt/4 failed: " +
                    "${e.javaClass.simpleName}: ${e.message}", warning = true)
            }
        }
        register(1)
        // On-change sensors owe one sample at registration, but some
        // drivers (the Echo Show's amazon-oss one) lose it when the
        // register races boot. In a room where the light then never
        // changes, that silence lasts until morning and the entity
        // sits on "unknown". Re-registering coerces the initial
        // sample; give the driver a few chances, then leave it to
        // the first genuine change.
        fun nudge(remaining: Int) {
            handler.postDelayed({
                if (receivedAny || listener !== l) return@postDelayed
                if (remaining == 0) {
                    diagnostic("no readings after 4 registration attempts over 16 seconds. " +
                        "The sensor is detected but has not delivered a sample. " +
                        "Sensor: ${describe(s)}", warning = true)
                    return@postDelayed
                }
                sensorManager.unregisterListener(l)
                register(5 - remaining)
                nudge(remaining - 1)
            }, 4_000)
        }
        nudge(3)
    }

    init {
        sensorManager.registerDynamicSensorCallback(dynamicCallback, handler)
        methods.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasSensor" -> result.success(findSensor() != null)
                else -> result.notImplemented()
            }
        }
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, sink: EventChannel.EventSink) {
                this@LightSensor.sink = sink
                val s = findSensor()
                if (s == null) {
                    // A dynamic sensor answered hasSensor and has since
                    // gone away. Keep the stream open rather than ending
                    // it; dynamicCallback attaches when one returns.
                    sensor = null
                    diagnostic("sensor disappeared before streaming started. " +
                        "Waiting for a dynamic light sensor", warning = true)
                    return
                }
                attach(s, sink)
            }

            override fun onCancel(args: Any?) {
                listener?.let { sensorManager.unregisterListener(it) }
                listener = null
                sensor = null
                sink = null
                damper.reset()
            }
        })
    }

    fun dispose() {
        sink = null
        damper.reset()
        listener?.let { sensorManager.unregisterListener(it) }
        listener = null
        sensorManager.unregisterDynamicSensorCallback(dynamicCallback)
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
    }
}
