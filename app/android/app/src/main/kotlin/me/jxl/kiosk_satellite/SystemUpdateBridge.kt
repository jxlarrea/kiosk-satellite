package me.jxl.kiosk_satellite

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.os.Parcel
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import me.jxl.kiosk.rom.RomContract
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * The updater service of a Kiosk Satellite Edition ROM or a third-party custom
 * ROM implementing [me.jxl.kiosk.rom.IRomUpdateService].
 *
 * The Echo Dot image runs BiscuitService and the Echo Show images run
 * EchoService. Both use transaction codes 8, 9 and 10. Third-party custom ROMs
 * implement `me.jxl.kiosk.rom.IRomUpdateService` (transaction codes 1 to 5) or
 * declare their package and descriptor in `/system/etc/kiosk-satellite/rom.json`.
 *
 * BiscuitService always wins when both Echo properties are set: Dot releases
 * 2026.10.7 to 2026.10.9 shipped EchoService by mistake and set both.
 */
data class SystemUpdater(
    val id: String,
    val property: String,
    val packageName: String?,
    val descriptor: String,
    val changedAction: String,
    val statusCode: Int,
    val checkCode: Int,
    val installCode: Int,
    val rebootCode: Int? = null,
    val setCustomUrlCode: Int? = null,
    val component: ComponentName? = null,
) {
    companion object {
        val BISCUIT = SystemUpdater(
            id = "biscuit",
            property = "ro.biscuit.ota",
            packageName = "com.amazon.biscuit.service",
            descriptor = "com.amazon.biscuit.service.IBiscuitService",
            changedAction = "com.amazon.biscuit.service.SYSTEM_UPDATE_CHANGED",
            statusCode = 8,
            checkCode = 9,
            installCode = 10,
        )

        val ECHO = SystemUpdater(
            id = "echo",
            property = "ro.echo.ota",
            packageName = "me.jxl.echo.service",
            descriptor = "me.jxl.echo.service.IEchoService",
            changedAction = "me.jxl.echo.service.SYSTEM_UPDATE_CHANGED",
            statusCode = 8,
            checkCode = 9,
            installCode = 10,
        )

        val entries: List<SystemUpdater> = listOf(BISCUIT, ECHO)

        fun custom(
            packageName: String? = null,
            descriptor: String = RomContract.ACTION_UPDATE_SERVICE,
            changedAction: String = RomContract.ACTION_SYSTEM_UPDATE_CHANGED,
            component: ComponentName? = null,
        ) = SystemUpdater(
            id = "rom",
            property = "ro.kiosk_satellite.ota",
            packageName = packageName,
            descriptor = descriptor,
            changedAction = changedAction,
            statusCode = IBinder.FIRST_CALL_TRANSACTION + 0,
            checkCode = IBinder.FIRST_CALL_TRANSACTION + 1,
            installCode = IBinder.FIRST_CALL_TRANSACTION + 2,
            rebootCode = IBinder.FIRST_CALL_TRANSACTION + 3,
            setCustomUrlCode = IBinder.FIRST_CALL_TRANSACTION + 4,
            component = component,
        )

        fun detect(property: (String) -> String): SystemUpdater? {
            entries.firstOrNull { property(it.property) == "1" }?.let { return it }
            val generic = property("ro.kiosk_satellite.ota").trim().lowercase()
            if (generic == "1" || generic == "true") {
                val pkg = property("ro.kiosk_satellite.ota.package").trim().ifEmpty { null }
                return custom(packageName = pkg)
            }
            return null
        }

        fun detect(
            context: Context,
            property: (String) -> String = Headless::property,
            profile: RomProfile = RomProfile.current,
        ): SystemUpdater? {
            entries.firstOrNull { property(it.property) == "1" }?.let { return it }
            val cfg = profile.ota
            if (cfg != null && cfg.enabled) {
                val intent = Intent(cfg.descriptor).apply {
                    if (!cfg.packageName.isNullOrBlank()) setPackage(cfg.packageName)
                }
                val resolved = try {
                    context.packageManager.resolveService(intent, 0)?.serviceInfo
                } catch (_: Exception) {
                    null
                }
                return custom(
                    packageName = resolved?.packageName ?: cfg.packageName,
                    descriptor = cfg.descriptor,
                    changedAction = cfg.changedAction,
                    component = resolved?.let { ComponentName(it.packageName, it.name) },
                )
            }
            val propUpdater = detect(property)
            if (propUpdater != null) return propUpdater
            val resolved = try {
                context.packageManager.resolveService(
                    Intent(RomContract.ACTION_UPDATE_SERVICE),
                    0,
                )?.serviceInfo
            } catch (_: Exception) {
                null
            }
            return if (resolved != null) {
                custom(
                    packageName = resolved.packageName,
                    component = ComponentName(resolved.packageName, resolved.name),
                )
            } else {
                null
            }
        }

        val current: SystemUpdater? by lazy { detect(Headless::property) }
    }
}

/**
 * System updates of a Kiosk Satellite Edition ROM or a custom ROM implementing
 * `IRomUpdateService` ([SystemUpdater]).
 */
class SystemUpdateBridge(
    context: Context,
    messenger: BinaryMessenger,
    private val updater: SystemUpdater? = SystemUpdater.detect(context),
    private val profile: RomProfile = RomProfile.current,
) {
    companion object {
        private const val TAG = "SystemUpdateBridge"
        private const val CHANNEL = "kiosk_satellite/system_update"
        private const val BIND_WAIT_MS = 3000L
    }

    private val context = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val thread = HandlerThread("system-update").apply { start() }
    private val handler = Handler(thread.looper)
    private val lock = Any()
    private var binder: IBinder? = null
    private var bound = false
    private var connected = CountDownLatch(1)

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
            synchronized(lock) { binder = service }
            connected.countDown()
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            synchronized(lock) {
                binder = null
                connected = CountDownLatch(1)
            }
        }
    }

    private val channel = MethodChannel(messenger, CHANNEL)

    init {
        if (updater != null) {
            try {
                val filter = IntentFilter(updater.changedAction)
                val receiver = object : BroadcastReceiver() {
                    override fun onReceive(context: Context, intent: Intent) {
                        main.post { channel.invokeMethod("changed", null) }
                    }
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    this.context.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
                } else {
                    this.context.registerReceiver(receiver, filter)
                }
            } catch (e: Exception) {
                Log.w(TAG, "could not register ${updater.changedAction}: $e")
            }
        }
        channel.setMethodCallHandler { call, result ->
            if (call.method == "updater") {
                result.success(updater?.id)
                return@setMethodCallHandler
            }
            if (call.method == "config") {
                result.success(
                    updater?.let { u ->
                        mapOf(
                            "id" to u.id,
                            "name" to profile.rom?.name,
                            "device" to profile.rom?.device,
                            "repository" to profile.rom?.repository,
                            "rebootMode" to profile.ota?.rebootMode,
                            "supportsCustomUrl" to (
                                u.setCustomUrlCode != null &&
                                    profile.ota?.supportsCustomUrl == true
                                ),
                        )
                    },
                )
                return@setMethodCallHandler
            }
            if (updater == null) {
                result.success(null)
                return@setMethodCallHandler
            }
            val stringArg: String? = if (call.method == "setCustomUrl") {
                call.argument<String>("url") ?: ""
            } else {
                null
            }
            val code = when (call.method) {
                "status" -> updater.statusCode
                "check" -> updater.checkCode
                "install" -> updater.installCode
                "completeReboot" -> updater.rebootCode ?: run {
                    result.success(false)
                    return@setMethodCallHandler
                }
                "setCustomUrl" -> updater.setCustomUrlCode ?: run {
                    result.success(false)
                    return@setMethodCallHandler
                }
                else -> {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
            }
            handler.post {
                try {
                    val reply = transact(updater, code, stringArg)
                    main.post { result.success(reply) }
                } catch (e: Exception) {
                    Log.w(TAG, "${call.method} failed: $e")
                    main.post { result.error("system_update", e.message ?: "$e", null) }
                }
            }
        }
    }

    /** The status JSON for [SystemUpdater.statusCode], true or false for the others. */
    private fun transact(updater: SystemUpdater, code: Int, stringArg: String? = null): Any {
        val service = service(updater)
            ?: throw IllegalStateException("${updater.packageName ?: updater.descriptor} is not reachable")
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        try {
            data.writeInterfaceToken(updater.descriptor)
            if (stringArg != null) data.writeString(stringArg)
            service.transact(code, data, reply, 0)
            reply.readException()
            return if (code == updater.statusCode) reply.readString() ?: "" else reply.readInt() != 0
        } finally {
            data.recycle()
            reply.recycle()
        }
    }

    // Binds on first use and again after the updater restarted.
    private fun service(updater: SystemUpdater): IBinder? {
        val latch = synchronized(lock) {
            binder?.let { return it }
            connected
        }
        if (!bound) {
            val intent = Intent(updater.descriptor).apply {
                if (updater.component != null) {
                    component = updater.component
                } else if (!updater.packageName.isNullOrBlank()) {
                    setPackage(updater.packageName)
                }
            }
            bound = try {
                context.bindService(intent, connection, Context.BIND_AUTO_CREATE)
            } catch (e: Exception) {
                Log.w(TAG, "could not bind ${updater.packageName ?: updater.descriptor}: $e")
                false
            }
        }
        latch.await(BIND_WAIT_MS, TimeUnit.MILLISECONDS)
        return synchronized(lock) { binder }
    }
}
