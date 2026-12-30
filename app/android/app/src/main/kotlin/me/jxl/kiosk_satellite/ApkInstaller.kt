package me.jxl.kiosk_satellite

import android.app.PendingIntent
import android.app.admin.DevicePolicyManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import me.jxl.kiosk_satellite.btproxy.BluetoothProxyRuntime
import java.io.File
import java.io.OutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Installs a downloaded update through a [PackageInstaller] session instead of
 * the ACTION_VIEW handoff to the system installer app.
 *
 * The session is what makes hands-free fleet updates possible at all: on
 * Android 12+ a session may skip the user confirmation when the committing app
 * is the installer of record of the package being updated. The first update
 * installed through here still shows Android's confirmation screen (that
 * install is also what makes this app its own installer of record); every
 * update after that installs silently, which is what the Home Assistant
 * update entity needs on a wall tablet nobody is standing next to. A device
 * provisioned with this app as device owner installs silently on any version.
 * Otherwise an available ADB helper installs with shell privileges.
 *
 * When confirmation is still required, the session reports
 * STATUS_PENDING_USER_ACTION with an Intent for Android's confirm screen,
 * which is launched here (the draw-over-apps grant covers launching it from
 * the background). After a successful self-update Android kills the process;
 * [UpdateRelaunchReceiver] brings the kiosk back.
 */
class ApkInstaller(private val context: Context, messenger: BinaryMessenger) {
    companion object {
        private const val TAG = "ApkInstaller"
        private const val ACTION_STATUS = "me.jxl.kiosk_satellite.INSTALL_STATUS"
    }

    private val channel = MethodChannel(messenger, "kiosk_satellite/installer")
    private val helper = UpdateHelperClient(context)
    private val shizuku = ShizukuUpdateClient(context)
    private val worker = Executors.newFixedThreadPool(2) { task -> Thread(task, "ks-apk-installer") }
    private val main = Handler(Looper.getMainLooper())
    private val installing = AtomicBoolean(false)
    private val streamLock = Any()
    private var activeStream: StreamingSession? = null

    private class StreamingSession(
        val sessionId: Int,
        val session: PackageInstaller.Session,
        val out: OutputStream,
        val silent: Boolean,
    )

    /**
     * Sessions committed to install with no confirmation, until Android
     * reports their outcome. An abort of one of these was never a person
     * on the confirm screen: no screen was shown. Xiaomi's MIUI and HyperOS
     * abort these installs within seconds even though stock Android allows
     * them (issue #768), and Dart then retries through the confirm screen.
     */
    private val silentSessions = ConcurrentHashMap.newKeySet<Int>()

    /**
     * Sessions this app abandoned itself. Android still reports each one as
     * ABORTED, on Android 8.1 twice, and that report must not read as the
     * person declining: it lands in the middle of the attempt that
     * replaced the session and would resume the kiosk over its confirm
     * screen. Never pruned: a few ints per install attempt.
     */
    private val abandoned = ConcurrentHashMap.newKeySet<Int>()

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context, intent: Intent) {
            if (intent.action != ACTION_STATUS) return
            val sessionId = intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)
            if (sessionId in abandoned) {
                Log.i(TAG, "session $sessionId ended after it was abandoned")
                return
            }
            when (val status = intent.getIntExtra(
                    PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
                PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                    // Android wants a confirmation after all, so an abort
                    // from here on is the person declining it.
                    silentSessions.remove(sessionId)
                    val confirm: Intent? =
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                        } else {
                            @Suppress("DEPRECATION")
                            intent.getParcelableExtra(Intent.EXTRA_INTENT)
                        }
                    if (confirm == null) {
                        Log.w(TAG, "pending user action without an intent")
                        abandonQuietly(sessionId)
                        resumeScannerAfterPackageReplacementFailure()
                        channel.invokeMethod(
                            "installFailed", "Android asked for a confirmation it cannot show")
                        return
                    }
                    // A confirmed update kills us without ordinary teardown.
                    // Stop BLE before the screen appears so even a quick tap
                    // cannot strand this process's scanner in a vendor stack.
                    pauseScannerForPackageReplacement()
                    confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    try {
                        ctx.startActivity(confirm)
                    } catch (e: Exception) {
                        abandonQuietly(sessionId)
                        resumeScannerAfterPackageReplacementFailure()
                        Log.w(TAG, "could not show the install confirmation: $e")
                        channel.invokeMethod(
                            "installFailed",
                            "could not show the install confirmation: ${e.message}",
                        )
                    }
                }
                PackageInstaller.STATUS_SUCCESS -> {
                    // A self-update never gets here: Android kills the process
                    // as it swaps the code. Reachable only in odd edge cases.
                    silentSessions.remove(sessionId)
                    Log.i(TAG, "install reported success")
                }
                else -> {
                    val message = intent.getStringExtra(
                        PackageInstaller.EXTRA_STATUS_MESSAGE) ?: "status $status"
                    // The person canceling Android's confirm screen is a normal
                    // outcome, not an error worth alarming anyone over. A
                    // package verifier rejecting the APK arrives as ABORTED
                    // too (a Meta Portal ships one that refuses every
                    // certificate but Meta's own), and that one is an error
                    // with a fix, so it is told apart by its message.
                    val verifier = message.contains("VERIFICATION", ignoreCase = true)
                    val aborted =
                        status == PackageInstaller.STATUS_FAILURE_ABORTED && !verifier
                    val silent = silentSessions.remove(sessionId)
                    // Kept so the next update asks for the confirm screen
                    // outright and both UIs stop calling this device one
                    // that installs silently (issue #1820). A device owner
                    // installs by another rule, which this does not gate.
                    if (aborted && silent && !isDeviceOwner()) {
                        SilentInstallRefusal.remember(ctx)
                    }
                    // Android normally destroys a failed session itself, but
                    // a sealed session left behind keeps a full copy of the
                    // APK in /data/app/vmdl<id>.tmp until it is three days
                    // old (issue #1359). Each retry then adds another copy.
                    abandonQuietly(sessionId)
                    resumeScannerAfterPackageReplacementFailure()
                    Log.w(TAG, "install failed: $message")
                    channel.invokeMethod(
                        when {
                            aborted && silent -> "silentInstallRefused"
                            aborted -> "installDeclined"
                            else -> "installFailed"
                        },
                        if (verifier) {
                            "a package verifier on this device rejected the " +
                                "update ($message); on a Meta Portal turn it off " +
                                "over adb, see the Meta Portal doc"
                        } else {
                            message
                        },
                    )
                }
            }
        }
    }

    init {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(
                receiver, IntentFilter(ACTION_STATUS), Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            context.registerReceiver(receiver, IntentFilter(ACTION_STATUS))
        }
        // Housekeeping only, so nothing it throws may end the process.
        worker.execute {
            try {
                abandonEarlierSessions(atStartup = true)
            } catch (t: Throwable) {
                Log.w(TAG, "could not clean up earlier install sessions: $t")
            }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "installApk" -> {
                    if (!installing.compareAndSet(false, true)) {
                        result.error("install", "An update is already being installed", null)
                    } else {
                        work(result) {
                            try {
                                install(File(requireNotNull(call.argument<String>("path"))),
                                    call.argument<Boolean>("useSystemInstaller") == true,
                                    call.argument<Boolean>("useShizuku") == true)
                            } finally {
                                installing.set(false)
                            }
                        }
                    }
                }
                "abandonEarlierSessions" -> work(result) {
                    abandonEarlierSessions(atStartup = false)
                    null
                }
                "openInstallSession" -> {
                    if (!installing.compareAndSet(false, true)) {
                        result.error("install", "An update is already being installed", null)
                    } else {
                        val rawSize = call.argument<Number>("size")?.toLong() ?: -1L
                        val size = if (rawSize > 0L) rawSize else -1L
                        val useSystemInstaller =
                            call.argument<Boolean>("useSystemInstaller") == true
                        work(result) {
                            var keepInstalling = false
                            try {
                                val sessionId = openInstallSession(size, useSystemInstaller)
                                keepInstalling = sessionId != null
                                sessionId
                            } finally {
                                if (!keepInstalling) installing.set(false)
                            }
                        }
                    }
                }
                "writeInstallSession" -> {
                    val sessionId = requireNotNull(call.argument<Int>("sessionId"))
                    val bytes = requireNotNull(call.argument<ByteArray>("bytes"))
                    work(result) {
                        writeInstallSession(sessionId, bytes)
                        null
                    }
                }
                "commitInstallSession" -> {
                    val sessionId = requireNotNull(call.argument<Int>("sessionId"))
                    work(result) {
                        commitInstallSession(sessionId)
                    }
                }
                "abortInstallSession" -> {
                    val sessionId = requireNotNull(call.argument<Int>("sessionId"))
                    work(result) {
                        abortInstallSession(sessionId)
                        null
                    }
                }
                // Asked before committing, so Dart can stand the kiosk down
                // first when Android's confirm screen is coming: lock task
                // pinning blocks that screen outright (issue #170), and by
                // the time the session reports PENDING_USER_ACTION the
                // launch has already been refused once.
                // Asked for the same reason: the reclaim and the pin would
                // fight the move to the other launcher.
                "stepsAsideForInstall" -> work(result) { UpdateHomeHandoff.wanted(context) }
                "needsConfirmation" -> work(result) {
                    if (call.argument<Boolean>("useShizuku") == true) { shizuku.requireReady(); false }
                    else !canInstallNativelySilently() && helper.status() != "ready"
                }
                "getInstallerStatus" -> work(result) {
                    mapOf(
                        "nativeSilent" to canInstallNativelySilently(),
                        "shizukuReady" to shizuku.ready(),
                        "helper" to helper.status(),
                        "startCommand" to UpdateHelperClient.START_COMMAND,
                    )
                }
                "stopUpdateHelper" -> work(result) { helper.stop() }
                // An uploaded APK (issue #566) is read before it is offered
                // for install: package, version name and version code, or
                // null when Android cannot parse the file as an APK.
                "inspectApk" -> work(result) {
                    inspect(File(requireNotNull(call.argument<String>("path"))))
                }
                // Free bytes on the cache volume, for the upload's space check.
                "freeSpace" -> work(result) { StatFs(context.cacheDir.path).availableBytes }
                "stagesInMemory" -> work(result) {
                    StagedUpdate.inMemory(File(context.cacheDir, "updates"))
                }
                else -> result.notImplemented()
            }
        }
    }

    /**
     * Abandons this app's own earlier install sessions. Android keeps a
     * leftover session, and the APK copy in its stage folder, until it is
     * three days old and only checks at boot (issue #1359). A confirm screen
     * left alone is one: it never reports back, so nothing else ends its
     * session, and each retry used to add another copy. A new install
     * replaces every earlier attempt, and at startup none of them can still
     * complete, since a self-update that went through killed the process and
     * finished its session. Android ignores the abandon of a session it is
     * already installing.
     */
    private fun abandonEarlierSessions(atStartup: Boolean) {
        val installer = context.packageManager.packageInstaller
        val stale = try {
            installer.mySessions
        } catch (e: Exception) {
            Log.w(TAG, "could not list install sessions: $e")
            return
        }
        for (info in stale) {
            // A restart while Android's confirm screen is up must not pull
            // the session from under it. Android 10 and older cannot tell
            // the age: getCreatedMillis only exists from Android 11, and
            // calling it on Android 10 threw NoSuchMethodError on every
            // start with a session left over (issue #1386). Android 10 has
            // getUpdatedMillis, but never sends its value to apps, so it
            // reads 0.
            if (atStartup && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                info.isCommitted &&
                System.currentTimeMillis() - info.createdMillis < 30 * 60_000L) continue
            Log.i(TAG, "abandoning earlier install session ${info.sessionId}")
            abandonQuietly(info.sessionId)
        }
    }

    /** Abandon fails when Android already destroyed the session, which is
     *  the normal end of a failed install, so that is no error. */
    private fun abandonQuietly(sessionId: Int) {
        if (sessionId < 0) return
        abandoned.add(sessionId)
        try {
            context.packageManager.packageInstaller.abandonSession(sessionId)
        } catch (_: Exception) {}
    }

    private fun inspect(apk: File): Map<String, Any>? {
        val info = context.packageManager.getPackageArchiveInfo(apk.path, 0) ?: return null
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode
            else @Suppress("DEPRECATION") info.versionCode.toLong()
        return mapOf(
            "packageName" to info.packageName,
            "versionName" to (info.versionName ?: ""),
            "versionCode" to code,
        )
    }

    /** Whether this install can complete with no confirmation on screen. */
    private fun canInstallNativelySilently(): Boolean {
        if (isDeviceOwner()) return true
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false
        // Android allows the install below, but this device aborted it
        // before, as MIUI and HyperOS do every time.
        if (SilentInstallRefusal.remembered(context)) return false
        // Installer of record of ourselves: true from the first session-based
        // update onward. The system installer holds the role before that.
        return try {
            val source = context.packageManager
                .getInstallSourceInfo(context.packageName)
            source.installingPackageName == context.packageName
        } catch (e: Exception) {
            false
        }
    }

    private fun isDeviceOwner(): Boolean {
        val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE)
            as DevicePolicyManager
        return dpm.isDeviceOwnerApp(context.packageName)
    }

    private fun work(result: MethodChannel.Result, block: () -> Any?) {
        worker.execute {
            try {
                val value = block()
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("install", e.message, null) }
            }
        }
    }

    /** A fallback asks Dart to release kiosk protections before creating a session. */
    private fun install(apk: File, useSystemInstaller: Boolean, useShizuku: Boolean): String {
        abandonEarlierSessions(atStartup = false)
        try {
            if (useShizuku) {
                Log.i(TAG, "installing through Shizuku")
                return shizuku.install(apk) { handedOver(apk) }
            }
            val nativeSilent = canInstallNativelySilently()
            if (!nativeSilent && !useSystemInstaller) {
                Log.i(TAG, "trying the update helper")
                if (helper.install(apk) { handedOver(apk) }) return "silent"
                Log.i(TAG, "update helper unavailable before commit; requesting system installer fallback")
                return "fallback"
            }
            Log.i(TAG, "using Android PackageInstaller (nativeSilent=$nativeSilent)")
            val installer = context.packageManager.packageInstaller
            // useSystemInstaller on a device that could install silently is
            // the retry after the silent install was refused, so it asks for
            // the confirm screen outright.
            val silent = nativeSilent && !useSystemInstaller
            val params = createSessionParams(apk.length(), silent)
            val sessionId = installer.createSession(params)
            var committed = false
            try {
                installer.openSession(sessionId).use { session ->
                    session.openWrite("app.apk", 0, apk.length()).use { out ->
                        apk.inputStream().use { it.copyTo(out) }
                        session.fsync(out)
                    }
                    StagedUpdate.release(apk)
                    val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                    } else {
                        PendingIntent.FLAG_UPDATE_CURRENT
                    }
                    val status = PendingIntent.getBroadcast(
                        context, sessionId,
                        Intent(ACTION_STATUS).setPackage(context.packageName), flags)
                    // Recorded before the commit: the outcome can arrive first.
                    if (silent) silentSessions.add(sessionId)
                    try {
                        if (silent) prepareForSilentReplacement()
                        session.commit(status.intentSender)
                        committed = true
                    } catch (e: Exception) {
                        silentSessions.remove(sessionId)
                        throw e
                    }
                }
            } finally {
                // A write that ran out of space or a refused commit would
                // otherwise leave the session and its partial copy behind.
                if (!committed) abandonQuietly(sessionId)
            }
            Log.i(TAG, "session $sessionId committed (${if (silent) "silent" else "confirm"})")
            return if (silent) "silent" else "confirm"
        } catch (e: Exception) {
            resumeScannerAfterPackageReplacementFailure()
            throw e
        }
    }

    /** The other installer has its own copy of [apk] and only the commit is
     *  left, after which nothing falls back to the file. */
    private fun handedOver(apk: File) {
        StagedUpdate.release(apk)
        prepareForSilentReplacement()
    }

    /** A confirm screen needs no handoff: it stays in front of the kiosk
     *  until the install is over. */
    private fun prepareForSilentReplacement() {
        pauseScannerForPackageReplacement()
        UpdateHomeHandoff.stepAside(context)
    }

    private fun pauseScannerForPackageReplacement() {
        if (!BluetoothProxyRuntime.pauseScannerForPackageReplacement()) {
            Log.w(TAG, "BLE scanner did not stop before the install commit")
        }
    }

    private fun resumeScannerAfterPackageReplacementFailure() {
        BluetoothProxyRuntime.resumeScannerAfterPackageReplacementFailure()
        UpdateHomeHandoff.comeBack(context)
    }

    private fun createSessionParams(size: Long, silent: Boolean): PackageInstaller.SessionParams {
        val params = PackageInstaller.SessionParams(
            PackageInstaller.SessionParams.MODE_FULL_INSTALL,
        )
        params.setAppPackageName(context.packageName)
        // Session params default to INSTALL_LOCATION_INTERNAL_ONLY, and on a
        // tablet whose SD card is formatted as internal (adopted storage)
        // with this app living on it, that makes Android refuse the update
        // outright: "Cannot automatically move <package> from <volume> to
        // internal storage" (issue #424). AUTO keeps an update on whichever
        // volume the app already occupies, which is what the system installer
        // does too.
        params.setInstallLocation(PackageInfo.INSTALL_LOCATION_AUTO)
        if (size > 0L) params.setSize(size)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            params.setRequireUserAction(
                if (silent) PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED
                else PackageInstaller.SessionParams.USER_ACTION_REQUIRED,
            )
        }
        return params
    }

    /**
     * Opens a [PackageInstaller] session so a device whose cache/updates lives
     * in tmpfs can stream the download straight into /data/app/vmdl*.tmp
     * without holding a full 100 MB copy in RAM alongside the session write.
     * Returns null when the ADB update helper should handle a file instead.
     */
    private fun openInstallSession(size: Long, useSystemInstaller: Boolean): Int? {
        val nativeSilent = canInstallNativelySilently()
        if (!nativeSilent && !useSystemInstaller && helper.status() == "ready") {
            return null
        }
        abandonEarlierSessions(atStartup = false)
        val silent = nativeSilent && !useSystemInstaller
        Log.i(TAG, "opening streaming PackageInstaller session (nativeSilent=$nativeSilent, size=$size)")
        val installer = context.packageManager.packageInstaller
        val sessionId = installer.createSession(createSessionParams(size, silent))
        var opened: PackageInstaller.Session? = null
        try {
            val session = installer.openSession(sessionId)
            opened = session
            val out = session.openWrite("app.apk", 0, size)
            synchronized(streamLock) {
                activeStream = StreamingSession(sessionId, session, out, silent)
            }
            return sessionId
        } catch (e: Exception) {
            try { opened?.close() } catch (_: Exception) {}
            abandonQuietly(sessionId)
            throw e
        }
    }

    private fun writeInstallSession(sessionId: Int, bytes: ByteArray) {
        synchronized(streamLock) {
            val stream = activeStream
            if (stream == null || stream.sessionId != sessionId) {
                throw IllegalStateException("Install session $sessionId is no longer open")
            }
            stream.out.write(bytes)
        }
    }

    private fun commitInstallSession(sessionId: Int): String {
        val stream = synchronized(streamLock) {
            val current = activeStream
            if (current == null || current.sessionId != sessionId) {
                throw IllegalStateException("Install session $sessionId is no longer open")
            }
            activeStream = null
            current
        }
        var committed = false
        var preparedSilent = false
        try {
            stream.session.use { session ->
                stream.out.use { out ->
                    session.fsync(out)
                }
                val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val status = PendingIntent.getBroadcast(
                    context,
                    sessionId,
                    Intent(ACTION_STATUS).setPackage(context.packageName),
                    flags,
                )
                if (stream.silent) silentSessions.add(sessionId)
                try {
                    if (stream.silent) {
                        preparedSilent = true
                        prepareForSilentReplacement()
                    }
                    session.commit(status.intentSender)
                    committed = true
                } catch (e: Exception) {
                    silentSessions.remove(sessionId)
                    throw e
                }
            }
            Log.i(TAG, "session $sessionId committed (${if (stream.silent) "silent" else "confirm"})")
            return if (stream.silent) "silent" else "confirm"
        } catch (e: Exception) {
            if (preparedSilent) resumeScannerAfterPackageReplacementFailure()
            throw e
        } finally {
            if (!committed) abandonQuietly(sessionId)
            installing.set(false)
        }
    }

    private fun abortInstallSession(sessionId: Int) {
        val stream = synchronized(streamLock) {
            val current = activeStream
            if (current != null && current.sessionId == sessionId) {
                activeStream = null
                current
            } else {
                null
            }
        } ?: return
        try {
            try { stream.out.close() } catch (_: Exception) {}
            try { stream.session.close() } catch (_: Exception) {}
            abandonQuietly(sessionId)
        } finally {
            installing.set(false)
        }
    }

    fun dispose() {
        synchronized(streamLock) {
            activeStream?.let {
                activeStream = null
                try { it.out.close() } catch (_: Exception) {}
                try { it.session.close() } catch (_: Exception) {}
                abandonQuietly(it.sessionId)
                installing.set(false)
            }
        }
        try { context.unregisterReceiver(receiver) } catch (_: Exception) {}
        channel.setMethodCallHandler(null)
        worker.shutdownNow()
    }
}
