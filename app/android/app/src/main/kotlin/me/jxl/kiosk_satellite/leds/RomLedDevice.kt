package me.jxl.kiosk_satellite.leds

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.util.Log
import me.jxl.kiosk.rom.IRomLedService
import me.jxl.kiosk.rom.RomContract
import me.jxl.kiosk_satellite.RomLedConfig
import me.jxl.kiosk_satellite.RomProfile
import org.json.JSONObject
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Status lights exposed by a custom Android ROM over [IRomLedService].
 *
 * Metadata (`id`, `name`, `pixels`, `layout`) can come either statically from
 * `rom.json` under `leds` or dynamically from [IRomLedService.describe].
 * Layouts supported are `"ring"`, `"strip"` and `"single"`.
 */
class RomLedDevice internal constructor(
    private val context: Context,
    private val bindIntent: Intent,
    override val id: String,
    override val name: String,
    override val pixels: Int,
    override val layout: String,
) : LedDevice {
    companion object {
        private const val TAG = "RomLedDevice"
        private const val DESCRIBE_WAIT_MS = 2000L
        private val VALID_LAYOUTS = setOf("ring", "strip", "single")

        fun probe(
            context: Context,
            profile: RomProfile = RomProfile.current,
        ): RomLedDevice? {
            val appContext = context.applicationContext
            val cfg = profile.leds
            val intent = resolveIntent(appContext, cfg) ?: return null
            val staticPixels = cfg?.pixels?.takeIf { it > 0 }
            if (staticPixels != null) {
                val layout = normalizeLayout(cfg.layout, staticPixels)
                return RomLedDevice(
                    context = appContext,
                    bindIntent = intent,
                    id = cfg.id?.ifBlank { null } ?: "rom_leds",
                    name = cfg.name?.ifBlank { null } ?: "Status lights",
                    pixels = staticPixels,
                    layout = layout,
                )
            }
            val described = readRemoteDescription(appContext, intent) ?: return null
            return parseDescription(appContext, intent, cfg, described)
        }

        internal fun parseDescription(
            context: Context,
            intent: Intent,
            cfg: RomLedConfig?,
            rawJson: String,
        ): RomLedDevice? = try {
            val json = JSONObject(rawJson)
            val pixels = json.optInt("pixels", 0)
            if (pixels <= 0) {
                null
            } else {
                val rawLayout = cfg?.layout ?: json.optString("layout", "")
                val layout = normalizeLayout(rawLayout, pixels)
                val id = cfg?.id?.ifBlank { null }
                    ?: json.optString("id", "").trim().ifEmpty { "rom_leds" }
                val name = cfg?.name?.ifBlank { null }
                    ?: json.optString("name", "").trim().ifEmpty { "Status lights" }
                RomLedDevice(context, intent, id, name, pixels, layout)
            }
        } catch (e: Exception) {
            Log.w(TAG, "invalid LED description JSON: $e")
            null
        }

        internal fun normalizeLayout(raw: String?, pixels: Int): String {
            if (pixels == 1) return "single"
            val cleaned = raw?.trim()?.lowercase().orEmpty()
            return if (cleaned in VALID_LAYOUTS) cleaned else "strip"
        }

        private fun resolveIntent(context: Context, cfg: RomLedConfig?): Intent? {
            val candidates = buildList {
                if (cfg != null) {
                    add(
                        Intent(cfg.descriptor).apply {
                            if (!cfg.packageName.isNullOrBlank()) setPackage(cfg.packageName)
                        },
                    )
                }
                add(Intent(RomContract.ACTION_LED_SERVICE))
            }
            for (candidate in candidates) {
                val resolved = try {
                    context.packageManager.resolveService(candidate, 0)
                } catch (_: Exception) {
                    null
                }
                if (resolved?.serviceInfo != null) {
                    return Intent(candidate).setComponent(
                        ComponentName(
                            resolved.serviceInfo.packageName,
                            resolved.serviceInfo.name,
                        ),
                    )
                }
            }
            return null
        }

        private fun readRemoteDescription(context: Context, intent: Intent): String? {
            val latch = CountDownLatch(1)
            var binder: IBinder? = null
            val conn = object : ServiceConnection {
                override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
                    binder = service
                    latch.countDown()
                }

                override fun onServiceDisconnected(name: ComponentName?) {}
            }
            var bound = false
            return try {
                bound = context.bindService(intent, conn, Context.BIND_AUTO_CREATE)
                if (!bound || !latch.await(DESCRIBE_WAIT_MS, TimeUnit.MILLISECONDS)) return null
                IRomLedService.Stub.asInterface(binder ?: return null).describe()
            } catch (e: Exception) {
                Log.w(TAG, "could not describe ROM LED service: $e")
                null
            } finally {
                if (bound) {
                    try {
                        context.unbindService(conn)
                    } catch (_: Exception) {
                    }
                }
            }
        }
    }

    private val thread = HandlerThread("rom-led").apply { start() }
    private val handler = Handler(thread.looper)
    private val lock = Any()
    private var service: IRomLedService? = null
    private var bound = false
    private var pending: String? = null
    private var last: String? = null

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            synchronized(lock) {
                service = binder?.let(IRomLedService.Stub::asInterface)
                if (pending == null) pending = last
                last = null
            }
            handler.post(::drain)
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            synchronized(lock) { service = null }
        }
    }

    private fun ensureBound() {
        if (bound) return
        bound = try {
            context.bindService(bindIntent, connection, Context.BIND_AUTO_CREATE)
        } catch (e: Exception) {
            Log.w(TAG, "could not bind ROM LED service: $e")
            false
        }
    }

    override fun frame(colors: IntArray) {
        val hex = StringBuilder(pixels * 6)
        for (i in 0 until pixels) {
            val c = colors.getOrElse(i) { 0 }
            hex.append(String.format("%06X", c and 0xFFFFFF))
        }
        submit(hex.toString())
    }

    override fun clear() = submit("")

    override fun invalidate() {
        handler.post { last = null }
    }

    private fun submit(frame: String) {
        synchronized(lock) { pending = frame }
        handler.post {
            ensureBound()
            drain()
        }
    }

    private fun drain() {
        val (target, frame) = synchronized(lock) {
            val f = pending ?: return
            val s = service ?: return
            pending = null
            s to f
        }
        if (frame == last) return
        try {
            if (frame.isEmpty()) {
                target.clear()
            } else {
                target.setFrame(frame)
            }
            last = frame
        } catch (e: Exception) {
            Log.w(TAG, "ROM LED call failed: $e")
        }
    }

    override fun release() {
        handler.post {
            if (bound) {
                try {
                    context.unbindService(connection)
                } catch (_: Exception) {
                }
            }
            bound = false
            thread.quitSafely()
        }
    }
}
