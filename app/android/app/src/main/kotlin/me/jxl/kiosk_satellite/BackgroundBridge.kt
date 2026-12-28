package me.jxl.kiosk_satellite

import android.app.AlarmManager
import android.app.PendingIntent
import android.app.DownloadManager
import android.app.KeyguardManager
import android.app.admin.DevicePolicyManager
import android.app.admin.SystemUpdatePolicy
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.hardware.display.DisplayManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import android.view.Display
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Dart's handle on the three OS grants that background listening needs, and on
 * bringing the app back to the front when it hears something.
 *
 * Uses the application context, not an Activity: the whole point of
 * [bringToFront] is to run when no Activity of ours is on screen (the Activity
 * may have been destroyed while the foreground service kept the process alive),
 * and an Activity reference would be stale exactly then. Starting an Activity
 * from a non-Activity context needs [Intent.FLAG_ACTIVITY_NEW_TASK].
 *
 * Each of the three grants is separate, each is refusable, and none can be
 * assumed — see the comments per method for what happens when one is missing.
 */
class BackgroundBridge(
    private val context: Context,
    messenger: BinaryMessenger,
) {
    companion object {
        private const val CHANNEL = "kiosk_satellite/background"
        private const val RESTART_REQUEST = 7391

        /** The deliberate restart's relaunch (restartProcess below). */
        private fun restartIntent(context: Context, launch: Intent, flags: Int): PendingIntent? {
            launch.addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK,
            )
            return PendingIntent.getActivity(
                context, RESTART_REQUEST, launch, flags or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        fun scheduleRestartAlarm(context: Context) {
            val launch = HomeRole.launchIntent(context) ?: return
            val restart = restartIntent(context, launch, PendingIntent.FLAG_CANCEL_CURRENT)
                ?: return
            val alarm = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            alarm.set(AlarmManager.RTC, System.currentTimeMillis() + 800, restart)
        }

        /** Arrange for a process about to be killed on purpose to come back
         *  with the kiosk on screen (restartProcess, MainThreadWatchdog). */
        fun prepareRelaunch(context: Context) {
            // A restart wants the app BACK, so the self-heal throttle
            // must not stand in its way. This matters most on the
            // watchdog path: an Activity that attaches to an engine
            // that settled headless (a heartbeat relaunch minutes
            // after a crash) wedges on the splash, and only an attach
            // during engine boot recovers - which is exactly what the
            // crash guard's instant fresh-process relaunch provides,
            // unless a self-heal within the last two minutes (the
            // wedged relaunch itself) throttles it. On Android 12+
            // the alarm below is deferred for minutes, so the guard
            // is the relaunch that actually lands; throttled, the
            // wedge repeats every heartbeat instead of ending here.
            // commit(), not apply(): the caller kills the process next.
            context.getSharedPreferences(
                "FlutterSharedPreferences", Context.MODE_PRIVATE)
                .edit().remove("flutter.ks.crash.last_self_heal").commit()
            // Whichever relaunch lands first cancels this alarm
            // (MainActivity.onCreate): on One UI it fired within
            // five seconds, after the guard's relaunch was already
            // up, and its clear-task launch evicted that Activity.
            scheduleRestartAlarm(context)
        }

        /** A kiosk Activity is up, so the relaunch above has nothing left
         *  to do. A no-op when none is pending. */
        fun cancelRestartAlarm(context: Context) {
            try {
                val alarm = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
                // Role changes alter PendingIntent identity. Cancel both
                // routes, including alarms scheduled before this update.
                val launches = listOfNotNull(
                    HomeRole.homeLaunchIntent(context),
                    context.packageManager.getLaunchIntentForPackage(context.packageName),
                )
                for (launch in launches) {
                    val restart = restartIntent(context, launch, PendingIntent.FLAG_NO_CREATE)
                        ?: continue
                    alarm.cancel(restart)
                    restart.cancel()
                    Log.i("BackgroundBridge", "restart alarm cancelled: the kiosk is up")
                }
            } catch (e: Exception) {
                Log.w("BackgroundBridge", "restart alarm cancel failed: $e")
            }
        }

        /** Tell Dart a kiosk Activity attached to the engine, from its
         *  configureFlutterEngine once every Activity-scoped bridge is
         *  registered. Dart's handler is per channel name, so a channel
         *  built here reaches it like this bridge's own. */
        fun notifyActivityAttached(messenger: BinaryMessenger, detail: String) {
            MethodChannel(messenger, CHANNEL).invokeMethod("activityAttached", detail)
        }
    }

    private val channel = MethodChannel(messenger, CHANNEL)
    private val readWorker = MethodWorker("ks-backgroundRead")
    private var lastTouchSeen = 0L

    init {
        CameraDiagnostics.attach(context, messenger)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                // The keep-alive service's inputs (see KioskSatelliteService):
                // which features it is holding the process up for, and
                // whether to hold the CPU through screen-off. The service
                // runs regardless; these only change what it declares and
                // what its notification says.
                "setServiceReasons" -> {
                    val reasons =
                        (call.argument<List<String>>("reasons") ?: emptyList()).toSet()
                    KioskSatelliteService.apply(
                        context, reasons, call.argument<Boolean>("cpuAwake") ?: true)
                    result.success(null)
                }
                "setBatterySaverLocks" -> {
                    BatterySaverLocks.apply(
                        context,
                        multicast = call.argument<Boolean>("multicastLock") ?: false,
                        wifi = call.argument<Boolean>("wifiLock") ?: false,
                        cpu = call.argument<Boolean>("cpuLock") ?: false,
                        screenOn = call.argument<Boolean>("screenOn"),
                    )
                    result.success(null)
                }
                "serviceStatus" -> result.success(KioskSatelliteService.status(context))
                // A real quit, not SystemNavigator.pop (which only finishes the
                // Activity and leaves the foreground service holding the process
                // alive in the background). Stop the service so START_STICKY will
                // not resurrect us, drop the task from recents, then end the
                // process. Runs from the application context so it also works
                // when triggered with no Activity on screen (the remote admin).
                "exit" -> {
                    exitApp()
                    result.success(true)
                }
                "isActivityResumed" -> result.success(ActivityState.resumed)
                "isActivityAttached" -> result.success(ActivityState.attached)
                // The frame watchdog's render wedge probe (issue #830). This
                // handler runs on the main thread, the thread whose EGL
                // binding it has to read.
                "renderProbe" -> result.success(
                    mapOf(
                        "resumed" to ActivityState.resumed,
                        "mainContext" to MainThreadEgl.held(),
                        "rasterSwitches" to MainThreadEgl.rasterSwitches(),
                        "teardownReleases" to MainThreadEgl.teardownReleases,
                    ),
                )
                // Open another app by package name (issue #44). The kiosk
                // stays running behind it; whatever brings the kiosk back —
                // the return gesture, a wake word, an automation — finds it
                // where it was.
                "launchApp" -> result.success(
                    launchApp(
                        call.argument<String>("package"),
                        call.argument<String>("display"),
                    ),
                )
                // The displays an app can open on (issue #1942): the kiosk's
                // own first, then each connected one.
                "listDisplays" -> result.success(listDisplays())
                // Every launchable app on the device, for the app launcher's
                // whitelist pickers (issue #114). Visibility comes from the
                // manifest's LAUNCHER <queries> filter, no QUERY_ALL_PACKAGES.
                // Off the main thread: loading a label per app across a
                // hundred packages is a noticeable stall.
                "listApps" -> Thread {
                    val apps = listApps()
                    Handler(Looper.getMainLooper()).post { result.success(apps) }
                }.start()
                // One app's launcher icon as PNG bytes, for the launcher grid
                // and the on-device picker. Null when the package is gone.
                "appIcon" -> {
                    val pkg = call.argument<String>("package")
                    Thread {
                        val bytes = appIcon(pkg)
                        Handler(Looper.getMainLooper()).post { result.success(bytes) }
                    }.start()
                }
                // A deep link or custom URI for a gesture action (issue #99):
                // whatever app claims the scheme opens over the kiosk.
                "openUri" -> result.success(
                    openUri(call.argument<String>("uri")),
                )
                // The system settings app, for a gesture action (issue #99).
                "openSystemSettings" -> result.success(openSystemSettings())
                // Meta's AI service app on a Portal, where Enable AI logging
                // lives (issue #2015).
                "openPortalAiService" -> result.success(openPortalAiService())
                // The home-launcher role (issue #219). These live on the
                // engine-scoped bridge on purpose: releasing the role is
                // the remote rescue for a kiosk whose UI is unreachable,
                // and the device-owner acquire is what lets a remote flip
                // complete silently. Both must work with no Activity alive.
                "homeRoleStatus" -> result.success(HomeRole.status(context))
                "homeRoleAcquireSilent" ->
                    result.success(HomeRole.acquireSilent(context))
                "homeRoleRelease" -> {
                    HomeRole.release(
                        context, call.argument<String>("previous"))
                    HomeFuse.clear(context)
                    result.success(true)
                }
                "homeFuseClear" -> {
                    HomeFuse.clear(context)
                    result.success(true)
                }
                // Re-engage the alias alone (a settings import landed with
                // home.enabled on but the component still off); the role
                // itself is acquired through the Activity-scoped request.
                "homeAliasEnable" -> {
                    HomeRole.setAliasEnabled(context, true)
                    result.success(true)
                }
                // The device's next alarm, as the clock app set it
                // (issue #42).
                "nextAlarm" -> result.success(nextAlarm())
                // Whether a default network exists RIGHT NOW, for seeding
                // the Dart side's picture of it: the network callback only
                // reports transitions, and a device that starts offline
                // gets no callback at all until one arrives.
                "networkUp" -> result.success(networkUp())
                // The panel's real state, for seeding the logical flag at
                // start: a device that boots (or reinstalls) with its screen
                // already off must not report it as on.
                "isScreenInteractive" -> result.success(
                    (context.getSystemService(Context.POWER_SERVICE)
                        as android.os.PowerManager).isInteractive,
                )
                // Whether the panel is lit, as opposed to whether the device
                // is awake. They disagree on anything with an always-on or
                // ambient display: lockNow sleeps the device and the ROM
                // keeps the panel showing a dim clock (issue #51).
                "displayState" -> result.success(displayState())
                "ambientDisplaySetting" -> result.success(ambientDisplaySetting())
                // The File Manager's shared-storage root. On Android 11+
                // this is "All files access", a settings screen: request()
                // opens it for this app and the person toggles it there.
                // Before 11 no such screen exists and the same door is the
                // legacy storage runtime pair, requested from the Dart side;
                // answering true unconditionally there reported a root the
                // OS then refused to list (issue #175).
                "hasAllFilesAccess" -> result.success(
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        android.os.Environment.isExternalStorageManager()
                    } else {
                        context.checkSelfPermission(
                            android.Manifest.permission.READ_EXTERNAL_STORAGE,
                        ) == android.content.pm.PackageManager.PERMISSION_GRANTED &&
                            context.checkSelfPermission(
                                android.Manifest.permission.WRITE_EXTERNAL_STORAGE,
                            ) == android.content.pm.PackageManager.PERMISSION_GRANTED
                    },
                )
                "requestAllFilesAccess" -> {
                    try {
                        context.startActivity(
                            Intent(
                                android.provider.Settings
                                    .ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                                android.net.Uri.parse("package:${context.packageName}"),
                            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("files", e.message, null)
                    }
                }
                // Below Android 12 Bluetooth scan results ride on location
                // services (issue #240): when the system-wide switch is off,
                // this screen is the only place that can flip it.
                "openLocationSettings" -> {
                    try {
                        context.startActivity(
                            Intent(
                                android.provider.Settings
                                    .ACTION_LOCATION_SOURCE_SETTINGS,
                            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("location", e.message, null)
                    }
                }
                // The Foreground app sensor (issue #192). Which app is on
                // screen is special-grant information ("Usage access", a
                // settings screen like All files access); without it the
                // Dart side falls back to what it can know by itself.
                "hasUsageAccess" -> result.success(hasUsageAccess())
                "requestUsageAccess" -> {
                    try {
                        requestUsageAccess()
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("usage", e.message, null)
                    }
                }
                // The app on screen right now, as usage events report it.
                // Off the main thread: the first query walks hours of
                // events. Null without the grant.
                "foregroundApp" -> readWorker.read(result) { foregroundApp() }
                // MASTER volume: no permission involved. The ESPHome volume
                // entity reads and writes through these. VolumeController
                // decides whether that means STREAM_MUSIC or, on
                // fixed-volume devices (Chromebooks), the software master
                // every in-app player applies (issue #62). The media gain
                // rides along for the Dart-side players (the DLNA overlay),
                // media fader and fixed master included.
                "getVolume" -> {
                    val (level, max) = VolumeController.levelAndMax()
                    result.success(mapOf(
                        "level" to level,
                        "max" to max,
                        "fixed" to VolumeController.isFixed,
                        "gain" to VolumeController.mediaGain.toDouble(),
                    ))
                }
                "setVolume" -> {
                    VolumeController.setLevel(
                        (call.argument<Number>("level"))?.toInt() ?: 0,
                    )
                    result.success(true)
                }
                // The media and assistant faders, pushed from the Dart
                // settings at start and on every slider move (issue #79).
                "setVolumeMix" -> {
                    VolumeController.setMix(
                        (call.argument<Number>("media"))?.toInt() ?: 100,
                        (call.argument<Number>("assistant"))?.toInt() ?: 100,
                    )
                    result.success(true)
                }
                // Adaptive volume's shares of the two faders, as linear
                // gains (issue #1450).
                "setVolumeTrim" -> {
                    VolumeController.setTrim(
                        (call.argument<Number>("media"))?.toFloat() ?: 1f,
                        (call.argument<Number>("assistant"))?.toFloat() ?: 1f,
                    )
                    result.success(true)
                }
                // Kill and relaunch the whole process. The recovery of last
                // resort for a wedged renderer (see the Dart frame watchdog):
                // an Activity relaunch and a WebView rebuild both leave a
                // failed engine re-attach stuck on the splash screen, while a
                // clean process restart reliably comes back.
                "restartProcess" -> {
                    // Into the journal first: this kill fires no exception,
                    // so without the note the death is invisible after the
                    // restart - reporters see a fresh process and an empty
                    // journal and nobody learns the watchdog did it.
                    CrashJournal.note(
                        context,
                        call.argument<String>("reason") ?: "restartProcess",
                    )
                    prepareRelaunch(context)
                    // A chosen restart, not a plugin that took the process down.
                    me.jxl.kiosk_satellite.plugins.PluginBridge.noteDeliberateExit(context)
                    result.success(true)
                    android.os.Process.killProcess(android.os.Process.myPid())
                }
                // WebView downloads (an APK from GitHub, a camera clip):
                // handed to Android's DownloadManager. The kiosk hides the
                // status bar, so the system notification is invisible —
                // completion is pushed BACK to Dart (see the receiver below)
                // for in-app feedback, and openDownload launches the file.
                "download" -> {
                    try {
                        result.success(download(call))
                    } catch (e: Exception) {
                        result.error("download", e.message, null)
                    }
                }
                "openDownload" -> {
                    try {
                        result.success(openDownload(
                            (call.argument<Number>("id"))?.toLong() ?: -1L))
                    } catch (e: Exception) {
                        result.error("openDownload", e.message, null)
                    }
                }
                // Can we start our own Activity while another app is in front?
                // Android 10 forbids it, and "Display over other apps" is the
                // exemption that gets it back. Without it the wake word is heard
                // and nothing happens, which is worse than not listening.
                // The crash journal (issue #21): fatal traces persisted
                // across the restart that follows them, surfaced into the
                // app log at boot so reporters can paste them at leisure.
                "getLastCrash" -> result.success(CrashJournal.read(context))
                "getProcessExitHistory" -> readWorker.read(result) {
                    ProcessExitHistory.read(context)
                }
                "clearLastCrash" -> {
                    CrashJournal.clear(context)
                    result.success(null)
                }
                "canBringToFront" -> result.success(canDrawOverlays())
                // Device restart (issue #528): DevicePolicyManager.reboot is
                // the one reboot an app can ask for without root, and only
                // as device owner. The Dart side asks the owner question
                // first and falls back to Shizuku (ShizukuDeviceBridge) when
                // the answer is no.
                "isDeviceOwner" -> result.success(HomeRole.isDeviceOwner(context))
                "rebootDevice" -> result.success(rebootDevice())
                // Android's own system updates (issue #1292): with lock
                // task hiding the shade, the restart prompt never shows, so
                // the device owner hands the restart to a policy instead.
                "setSystemUpdatePolicy" -> result.success(setSystemUpdatePolicy(
                    call.argument<String>("policy") ?: "ask",
                    call.argument<Number>("start")?.toInt() ?: 0,
                    call.argument<Number>("end")?.toInt() ?: 0))
                // Whether the on-device vision runtimes (face detection,
                // hand gestures) can load here at all (issue #331).
                "visionSupport" -> result.success(VisionRuntime.describe())
                // A Meta Portal's own people detector as the face source
                // (discussion #353): whether its presence service is here
                // at all, and whether the READ_LOGS grant that lets the app
                // read its heartbeat is in the package manager and in
                // effect for this process.
                "personSensorSupport" -> result.success(personSensorSupport())
                "readLogsState" -> result.success(readLogsState())
                // The App Launcher's idle clock (issue #317): while armed,
                // every touch in the other app comes back as "touchSeen",
                // throttled to one a second, so the return timer can
                // restart. Answers whether the watch is actually up.
                "watchTouches" -> {
                    val on = call.argument<Boolean>("on") ?: false
                    TouchWatchOverlay.post {
                        val watching = if (on) {
                            TouchWatchOverlay.start(context) {
                                val now = SystemClock.uptimeMillis()
                                if (now - lastTouchSeen >= 1000) {
                                    lastTouchSeen = now
                                    channel.invokeMethod("touchSeen", null)
                                }
                            }
                        } else {
                            TouchWatchOverlay.stop(context)
                            false
                        }
                        result.success(watching)
                    }
                }
                // The App Launcher's return button over the other app (issue
                // #2076). A tap comes back as "returnTapped". Answers
                // whether the button is actually up.
                "returnButton" -> {
                    val show = call.argument<Boolean>("show") ?: false
                    ReturnButtonOverlay.post {
                        val up = if (show) {
                            ReturnButtonOverlay.show(context) {
                                channel.invokeMethod("returnTapped", null)
                            }
                        } else {
                            ReturnButtonOverlay.hide()
                            false
                        }
                        result.success(up)
                    }
                }
                // Whether another app holds a call (issue #1155): VoIP apps
                // like Zoom put the audio mode in communication for the
                // whole call. This app never sets the mode, so the answer
                // is always someone else's.
                "inCall" -> {
                    val audio = context.getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                    val mode = audio.mode
                    result.success(
                        mode == android.media.AudioManager.MODE_IN_COMMUNICATION ||
                            mode == android.media.AudioManager.MODE_IN_CALL,
                    )
                }
                "requestBringToFront" -> {
                    result.success(startSettings(overlayIntent()))
                }
                // Whether the device has a screen for the grant at all. Some
                // ROMs ship without one (a LineageOS build on an Echo Show
                // was reported with no "Display over other apps" anywhere),
                // and a grant nobody can give must not be asked for, let
                // alone block the setup wizard. adb can still grant it.
                "canRequestBringToFront" -> result.success(resolves(overlayIntent()))
                "canRequestBatteryUnrestricted" ->
                    result.success(resolves(batteryIntent()))
                "permissionCapabilities" -> result.success(permissionCapabilities())
                "isHeadless" -> result.success(Headless.active(context))
                "volumeClaim" -> result.success(
                    (Headless.active(context) || RomProfile.current.buttons.volumeClaim) &&
                        Headless.volumeClaim,
                )
                "romButtons" -> result.success(
                    Headless.active(context) ||
                        Headless.actionBroadcast ||
                        Headless.volumeClaim ||
                        RomProfile.current.buttons.privacyBroadcast,
                )
                "pryon" -> result.success(PryonService.available)
                "bringToFront" -> result.success(bringToFront())
                "isBehindAnotherApp" -> result.success(!ActivityState.frontmost)
                // "Screen on" from the admin or the screensaver: light a
                // genuinely sleeping panel. Brightness restore alone cannot.
                "wakeScreen" -> result.success(wakeScreen())
                // The second screen-on route, for a panel the wake lock
                // left dark: "started", "no_overlay_grant" or "failed".
                "wakeScreenViaActivity" -> result.success(wakeScreenViaActivity())
                // The lock screen the screen-off's lockNow armed, once the
                // panel is lit again: "not_locked", "secure", "started",
                // "in_front", "no_overlay_grant" or "failed" (issue #372).
                "dismissKeyguard" -> result.success(dismissKeyguard())
                // Whether the lock screen is still up, asked a moment after
                // a dismiss: some ROMs refuse the request to every app but
                // their own (Fire OS 8), and the refusal has no callback.
                "keyguardLocked" -> result.success(
                    (context.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager)
                        .isKeyguardLocked,
                )
                // True panel off. Android only grants this to an active
                // device admin (lockNow); plain apps have no API for it.
                "screenOff" -> result.success(screenOff())
                "isScreenOffAvailable" -> result.success(isAdminActive())
                // The standard grant flow: Android's own "activate device
                // admin app?" screen, one tap to approve. Opened on the
                // device whenever "Screen off" is pressed without the grant.
                "requestScreenOffAdmin" -> {
                    context.startActivity(
                        Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN).apply {
                            putExtra(
                                DevicePolicyManager.EXTRA_DEVICE_ADMIN,
                                ComponentName(context, KioskAdminReceiver::class.java),
                            )
                            putExtra(
                                DevicePolicyManager.EXTRA_ADD_EXPLANATION,
                                "Lets Kiosk Satellite turn the screen off on request.",
                            )
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        },
                    )
                    result.success(null)
                }
                // Samsung in particular will stop the service after a few hours
                // of "unused app" regardless of what the foreground-service rules
                // say. This is the only reliable way to be left alone.
                "isBatteryUnrestricted" -> result.success(isBatteryUnrestricted())
                "requestBatteryUnrestricted" -> {
                    result.success(requestBatteryUnrestricted())
                }
                else -> result.notImplemented()
            }
        }
    }

    // Completion events for enqueued downloads, pushed to Dart so the kiosk
    // can show IN-APP feedback: with the status bar hidden by immersive mode,
    // the DownloadManager notification is never seen.
    private val downloadReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            val id = intent?.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1L) ?: return
            if (id < 0) return
            val dm = context.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            var status = -1
            var title: String? = null
            try {
                dm.query(DownloadManager.Query().setFilterById(id)).use { c ->
                    if (c.moveToFirst()) {
                        status = c.getInt(
                            c.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS),
                        )
                        title = c.getString(
                            c.getColumnIndexOrThrow(DownloadManager.COLUMN_TITLE),
                        )
                    }
                }
            } catch (_: Exception) {
            }
            channel.invokeMethod(
                "downloadComplete",
                mapOf(
                    "id" to id,
                    "success" to (status == DownloadManager.STATUS_SUCCESSFUL),
                    "filename" to title,
                ),
            )
        }
    }

    // Hardware volume changes (rocker, other apps), pushed to Dart so the
    // ESPHome volume entity tracks reality instead of drifting until the next
    // poll. Call-volume changes also refresh assistant compensation. Dart
    // still reads STREAM_MUSIC as its master, never the call-volume index.
    private val volumeReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            val stream = intent?.getIntExtra(
                "android.media.EXTRA_VOLUME_STREAM_TYPE", -1) ?: return
            if (stream != android.media.AudioManager.STREAM_MUSIC &&
                stream != android.media.AudioManager.STREAM_VOICE_CALL) return
            VolumeController.systemVolumeChanged()
        }
    }

    // The display going to sleep or waking by any route other than this app:
    // the power button, the OS idle timeout, another app, a lock screen. Dart
    // keeps a logical on/off flag that only its own screenOn/screenOff moved,
    // so every mirror of it (the Screen light, the remote admin) went stale the
    // moment someone touched the power button (issue #41).
    //
    // ACTION_SCREEN_ON/OFF report interactivity rather than literal panel
    // power, which is the honest signal here: a dozing panel is off to the
    // person looking at it, and doze-capable hardware keeps reporting its
    // display as powered while dozing.
    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            val on = when (intent?.action) {
                Intent.ACTION_SCREEN_ON -> true
                Intent.ACTION_SCREEN_OFF -> false
                else -> return
            }
            channel.invokeMethod("screenStateChanged", mapOf("on" to on))
        }
    }

    // The always-on display preference, watched rather than read once: it is
    // changed in Android's own settings while this app is running, and the
    // Home Assistant screen entity withdraws or returns on the answer
    // (issue #51).
    private val dozeObserver = object : ContentObserver(Handler(Looper.getMainLooper())) {
        override fun onChange(selfChange: Boolean) {
            channel.invokeMethod(
                "ambientDisplayChanged",
                mapOf("setting" to ambientDisplaySetting()),
            )
        }
    }

    // The system tells us when the next alarm changes, so the sensor follows
    // an alarm set, moved or dismissed without polling for it.
    private val alarmReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            channel.invokeMethod("nextAlarmChanged", nextAlarm())
        }
    }

    // A display plugged in or unplugged, so the App Launcher's list of
    // displays follows (issue #1942). onDisplayChanged is left out: it
    // fires for every brightness and refresh rate change.
    private val displayListener = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) {
            channel.invokeMethod("displaysChanged", null)
        }

        override fun onDisplayRemoved(displayId: Int) {
            channel.invokeMethod("displaysChanged", null)
        }

        override fun onDisplayChanged(displayId: Int) {}
    }

    // The device owner set or cleared while the app runs, by an image's
    // installer that got to it after the first start. The home role and
    // the real Wi-Fi address both wait for it.
    private val ownerReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            channel.invokeMethod("deviceOwnerChanged", null)
        }
    }

    // Default-network transitions, pushed to Dart so a manager holding a
    // dead connection retries NOW instead of waiting out its own timers
    // (a stale HA page after an offline boot, the glance socket).
    //
    // registerDefaultNetworkCallback replays onAvailable immediately when a
    // network already exists at registration. That replay is not an outage
    // ending, so it is flagged `initial` for the Dart side to drop — but
    // only when a network really was up at registration. When the app boots
    // offline, the first onAvailable IS the recovery, and swallowing it
    // would leave every consumer to its slow path (the Sendspin bridge's
    // blanket skip-the-first had exactly that bug).
    @Volatile private var expectInitialNetworkReplay = false

    /**
     * Whether a default network exists right now. Deliberately the same test
     * the callback registration uses (`activeNetwork`), so a seeded value and
     * a callback-driven one can never disagree. Validation is NOT required: a
     * LAN with no internet still reaches Home Assistant, and demanding
     * NET_CAPABILITY_VALIDATED would report a perfectly usable kiosk offline.
     * Fails open — an unanswerable question must not raise an outage.
     */
    private fun networkUp(): Boolean = try {
        (context.getSystemService(Context.CONNECTIVITY_SERVICE)
            as ConnectivityManager).activeNetwork != null
    } catch (e: Exception) {
        true
    }

    private val networkCallback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) {
            val initial = expectInitialNetworkReplay
            expectInitialNetworkReplay = false
            // NetworkCallback fires on a binder thread; the channel must be
            // driven from the platform main thread.
            Handler(Looper.getMainLooper()).post {
                channel.invokeMethod(
                    "networkChanged",
                    mapOf("up" to true, "initial" to initial),
                )
            }
        }

        override fun onLost(network: Network) {
            expectInitialNetworkReplay = false
            Handler(Looper.getMainLooper()).post {
                channel.invokeMethod(
                    "networkChanged",
                    mapOf("up" to false, "initial" to false),
                )
            }
        }
    }

    // A second init block on purpose: initializers run in declaration order,
    // so downloadReceiver exists by the time this registers it. EXPORTED
    // because ACTION_DOWNLOAD_COMPLETE is not a protected system broadcast;
    // NOT_EXPORTED would silently never receive it on Android 14+.
    init {
        ContextCompat.registerReceiver(
            context,
            downloadReceiver,
            IntentFilter(DownloadManager.ACTION_DOWNLOAD_COMPLETE),
            ContextCompat.RECEIVER_EXPORTED,
        )
        // VOLUME_CHANGED_ACTION is a system broadcast: NOT_EXPORTED
        // receivers still get those, and nothing else may spoof it.
        ContextCompat.registerReceiver(
            context,
            volumeReceiver,
            IntentFilter("android.media.VOLUME_CHANGED_ACTION"),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        // Software-gain changes on fixed-volume devices never hit the
        // system broadcast above (there is no stream change to announce),
        // so relay them to Dart the same way - one path regardless of who
        // moved the volume (ESPHome, remote admin, SendSpin server).
        VolumeController.addListener {
            channel.invokeMethod("volumeChanged", null)
        }
        // ACTION_NEXT_ALARM_CLOCK_CHANGED is a protected system broadcast.
        ContextCompat.registerReceiver(
            context,
            alarmReceiver,
            IntentFilter(AlarmManager.ACTION_NEXT_ALARM_CLOCK_CHANGED),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        try {
            context.contentResolver.registerContentObserver(
                Settings.Secure.getUriFor("doze_always_on"),
                false,
                dozeObserver,
            )
        } catch (e: Exception) {
            android.util.Log.w("kiosk_satellite", "doze observer failed", e)
        }
        // Screen on/off are protected system broadcasts, and they are only
        // ever delivered to receivers registered in code like this one.
        ContextCompat.registerReceiver(
            context,
            screenReceiver,
            IntentFilter().apply {
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_SCREEN_OFF)
            },
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        // A protected system broadcast. API 26 and up, never sent before.
        ContextCompat.registerReceiver(
            context,
            ownerReceiver,
            IntentFilter(DevicePolicyManager.ACTION_DEVICE_OWNER_CHANGED),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        try {
            (context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager)
                .registerDisplayListener(displayListener, Handler(Looper.getMainLooper()))
        } catch (e: Exception) {
            Log.w("BackgroundBridge", "display listener failed: $e")
        }
        try {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE)
                as ConnectivityManager
            // Read BEFORE registering: this is what tells the registration
            // replay apart from a genuine network arrival (offline boot).
            expectInitialNetworkReplay = cm.activeNetwork != null
            cm.registerDefaultNetworkCallback(networkCallback)
        } catch (e: Exception) {
            // Callback limit reached or no such service: network events
            // simply never fire and every consumer keeps its own timers.
            android.util.Log.w("kiosk_satellite", "network callback failed", e)
        }
    }

    // Enqueue a WebView download; returns the DownloadManager id so the
    // completion broadcast above can be matched back to this request.
    private fun download(call: MethodCall): Long {
        val url = call.argument<String>("url")
            ?: throw IllegalArgumentException("url required")
        val filename = call.argument<String>("filename").let {
            if (it.isNullOrBlank()) "download" else it
        }
        fun build(publicDir: Boolean): DownloadManager.Request =
            DownloadManager.Request(Uri.parse(url)).apply {
                setNotificationVisibility(
                    DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED,
                )
                setTitle(filename)
                if (publicDir) {
                    setDestinationInExternalPublicDir(
                        android.os.Environment.DIRECTORY_DOWNLOADS, filename,
                    )
                } else {
                    val dir = context.getExternalFilesDir(
                        android.os.Environment.DIRECTORY_DOWNLOADS,
                    ) ?: throw IllegalStateException("no external files dir")
                    setDestinationUri(Uri.fromFile(java.io.File(dir, filename)))
                }
                call.argument<String>("userAgent")?.takeIf { it.isNotBlank() }
                    ?.let { addRequestHeader("User-Agent", it) }
                // Authenticated hosts (the HA instance itself): forward the
                // WebView's cookies so the download is the logged-in user's.
                android.webkit.CookieManager.getInstance().getCookie(url)
                    ?.let { addRequestHeader("Cookie", it) }
                call.argument<String>("mimeType")?.takeIf { it.isNotBlank() }
                    ?.let { setMimeType(it) }
            }
        val dm = context.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
        return try {
            dm.enqueue(build(publicDir = true))
        } catch (_: Exception) {
            // Pre-Android-10 without the storage grant cannot write the
            // public Downloads folder; the app's own external dir always can.
            dm.enqueue(build(publicDir = false))
        }
    }

    // Launch a completed download: the "Open" action on the in-app snackbar.
    // The DownloadManager hands out a content:// uri with the right grants,
    // so an APK goes straight to the package installer and anything else to
    // its default viewer.
    private fun openDownload(id: Long): Boolean {
        if (id < 0) return false
        val dm = context.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
        val uri = dm.getUriForDownloadedFile(id) ?: return false
        val mime = dm.getMimeTypeForDownloadedFile(id)
        return try {
            context.startActivity(
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, mime ?: "*/*")
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK
                                or Intent.FLAG_GRANT_READ_URI_PERMISSION,
                    )
                },
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun exitApp() {
        // Finish every Activity of ours and clear the task from recents. Works
        // without an Activity reference, so it is valid from this app-context
        // bridge whether or not the kiosk is currently on screen.
        try {
            val am = context.getSystemService(Context.ACTIVITY_SERVICE)
                as android.app.ActivityManager
            for (task in am.appTasks) task.finishAndRemoveTask()
        } catch (_: Exception) {
        }
        val handler = android.os.Handler(android.os.Looper.getMainLooper())
        // A real quit also stands down the crash recovery heartbeat, or the
        // alarm would count the kill as a crash worth undoing.
        CrashSelfHeal.disarm(context)
        // The ESPHome server has no Activity to notice the exit; close its
        // sockets before the process goes.
        me.jxl.kiosk_satellite.btproxy.BluetoothProxyRuntime.stop()
        me.jxl.kiosk_satellite.plugins.PluginBridge.noteDeliberateExit(context)
        if (KioskSatelliteService.isRunning) {
            // The keep-alive foreground service is what fights a clean exit:
            // kill the process on a timer while it is still started and
            // START_STICKY revives everything. So stop it and let its
            // onDestroy end the process, by which point it has left its
            // started state for good.
            KioskSatelliteService.exiting = true
            KioskSatelliteService.stop(context)
            // Safety net only: if onDestroy never lands, still leave. Long
            // enough that the clean path always wins the race.
            handler.postDelayed({
                android.os.Process.killProcess(android.os.Process.myPid())
            }, 2000)
        } else {
            // Nothing keeping the process alive; end it once the
            // task-removal above has drained off the main looper.
            handler.postDelayed({
                android.os.Process.killProcess(android.os.Process.myPid())
            }, 200)
        }
    }

    /// Bring another app to the front. Returns false when the package is
    /// not installed or exposes no launchable activity, so the caller can
    /// say so rather than appearing to do nothing.
    private fun launchApp(packageName: String?, display: String?): Boolean {
        if (packageName.isNullOrBlank()) return false
        val intent = context.packageManager.getLaunchIntentForPackage(packageName)
            ?: return false
        // NEW_TASK because this may be launched with no Activity of ours
        // on screen at all (an automation over ESPHome, the remote admin).
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val options = launchDisplayOptions(display)
        if (options != null) {
            try {
                context.startActivity(intent, options)
                return true
            } catch (e: Exception) {
                // A display the system keeps apps off: the kiosk's own
                // display is where the app opens instead.
                android.util.Log.w(
                    "kiosk_satellite",
                    "launchApp $packageName on display \"$display\" failed, " +
                        "opening on the kiosk display",
                    e,
                )
            }
        }
        return try {
            context.startActivity(intent)
            true
        } catch (e: Exception) {
            android.util.Log.w("kiosk_satellite", "launchApp $packageName failed", e)
            false
        }
    }

    /// Whether apps can open on a display other than the kiosk's own:
    /// Android 8 and a device that hosts activities on secondary displays.
    private fun secondaryDisplays(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            context.packageManager.hasSystemFeature(
                PackageManager.FEATURE_ACTIVITIES_ON_SECONDARY_DISPLAYS,
            )

    /// The displays apps can open on, as [{key, name, id, width, height,
    /// default}], the default display first. [key] is what the setting
    /// stores: empty for the default display, the display's name for any
    /// other, because Android gives a display a new id each time it is
    /// connected. A second display of the same name gets " #2".
    ///
    /// The name is the monitor's own where it tells one (Android 12 and
    /// up), such as the model a TV reports over HDMI, else what Android
    /// calls the display, such as "HDMI Screen".
    private fun listDisplays(): List<Map<String, Any?>> = try {
        val manager = context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
        val others = secondaryDisplays()
        val seen = HashMap<String, Int>()
        manager.displays
            .sortedBy { it.displayId }
            .filter {
                it.displayId == Display.DEFAULT_DISPLAY ||
                    (others && (it.flags and Display.FLAG_PRIVATE) == 0)
            }
            .map { display ->
                val isDefault = display.displayId == Display.DEFAULT_DISPLAY
                val name = productName(display)
                    ?: display.name?.takeIf { it.isNotBlank() }
                    ?: "Display ${display.displayId}"
                val count = (seen[name] ?: 0) + 1
                seen[name] = count
                val size = android.graphics.Point()
                @Suppress("DEPRECATION")
                display.getRealSize(size)
                mapOf(
                    "key" to when {
                        isDefault -> ""
                        count == 1 -> name
                        else -> "$name #$count"
                    },
                    "name" to name,
                    "id" to display.displayId,
                    "width" to size.x,
                    "height" to size.y,
                    "default" to isDefault,
                )
            }
    } catch (e: Exception) {
        android.util.Log.w("kiosk_satellite", "listDisplays failed", e)
        emptyList()
    }

    /// The name a monitor gives itself, null when it gives none or the
    /// Android version cannot read it.
    private fun productName(display: Display): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return null
        return try {
            display.deviceProductInfo?.name?.trim()?.takeIf { it.isNotEmpty() }
        } catch (_: Exception) {
            null
        }
    }

    /// The launch options that open an app on the display stored as [key].
    /// Null leaves the display to Android, as before there was a choice:
    /// on a device with one display or one that cannot do it. With a
    /// second display connected the kiosk's own is named too, for an
    /// empty key and for a display that is not connected, so an app
    /// already open on the other one comes over.
    private fun launchDisplayOptions(key: String?): android.os.Bundle? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val displays = listDisplays()
        if (displays.size < 2) return null
        val options = android.app.ActivityOptions.makeBasic()
        val found = if (key.isNullOrEmpty()) null else displays.firstOrNull { it["key"] == key }
        if (found == null) {
            if (!key.isNullOrEmpty()) {
                android.util.Log.i(
                    "kiosk_satellite",
                    "display \"$key\" is not connected, opening on the kiosk display",
                )
            }
            return options.setLaunchDisplayId(Display.DEFAULT_DISPLAY).toBundle()
        }
        options.setLaunchDisplayId(found["id"] as Int)
        // A display in a desktop mode (Samsung DeX) opens apps as small
        // floating windows and refuses a fullscreen one, so the window is
        // asked for at the size of the display. A display that shows apps
        // fullscreen takes no notice of the bounds.
        val width = found["width"] as? Int ?: 0
        val height = found["height"] as? Int ?: 0
        if (width > 0 && height > 0) {
            options.setLaunchBounds(android.graphics.Rect(0, 0, width, height))
        }
        return options.toBundle()
    }

    /// Every app with a launcher activity, as [{package, label}] sorted by
    /// label. The set a home screen shows — which is also exactly the set
    /// [launchApp] can start, so nothing offered here can fail to open.
    private fun listApps(): List<Map<String, String>> = try {
        val pm = context.packageManager
        val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        @Suppress("DEPRECATION")
        val activities = pm.queryIntentActivities(launcher, 0)
        activities
            .mapNotNull { info ->
                val pkg = info.activityInfo?.packageName ?: return@mapNotNull null
                if (pkg == context.packageName) return@mapNotNull null
                pkg to info.loadLabel(pm).toString()
            }
            // Apps with several launcher activities appear once, by their
            // first (usually main) entry, matching what launchApp opens.
            .distinctBy { it.first }
            .sortedBy { it.second.lowercase() }
            .map { mapOf("package" to it.first, "label" to it.second) }
    } catch (e: Exception) {
        android.util.Log.w("kiosk_satellite", "listApps failed", e)
        emptyList()
    }

    /// One app's launcher icon rendered to PNG bytes, or null when the
    /// package is missing. Rendered through a canvas rather than read as a
    /// resource because adaptive icons are layered drawables, not bitmaps.
    private fun appIcon(packageName: String?): ByteArray? {
        if (packageName.isNullOrBlank()) return null
        return try {
            val drawable = context.packageManager.getApplicationIcon(packageName)
            val size = 192
            val bitmap = android.graphics.Bitmap.createBitmap(
                size, size, android.graphics.Bitmap.Config.ARGB_8888,
            )
            val canvas = android.graphics.Canvas(bitmap)
            drawable.setBounds(0, 0, size, size)
            drawable.draw(canvas)
            val out = java.io.ByteArrayOutputStream()
            bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, out)
            bitmap.recycle()
            out.toByteArray()
        } catch (e: Exception) {
            android.util.Log.w("kiosk_satellite", "appIcon $packageName failed", e)
            null
        }
    }


    /// Whether this is a Meta Portal with Meta's presence service installed
    /// and enabled: the package that owns PresenceManager and logs the
    /// heartbeat. Anything else, including a Portal whose owner disabled
    /// the Meta stack, answers unsupported with the reason.
    private fun personSensorSupport(): Map<String, Any?> {
        val pkg = "com.facebook.alohaservices.presence"
        val info = try {
            context.packageManager.getApplicationInfo(pkg, 0)
        } catch (_: Exception) {
            null
        }
        return when {
            info == null -> mapOf(
                "supported" to false,
                "hint" to "Only on Meta Portal devices.",
            )
            !info.enabled -> mapOf(
                "supported" to false,
                "hint" to "Meta's presence service is disabled on this Portal.",
            )
            else -> mapOf("supported" to true)
        }
    }

    /// The READ_LOGS grant: in the package manager, and in effect for this
    /// process. The grant maps to the `log` group, handed out when the
    /// process is forked, so a grant made while the app runs shows as
    /// granted here but the process cannot read logd until it restarts.
    private fun readLogsState(): Map<String, Any?> {
        val granted = context.checkSelfPermission(
            android.Manifest.permission.READ_LOGS,
        ) == android.content.pm.PackageManager.PERMISSION_GRANTED
        val logGid = android.os.Process.getGidForName("log")
        val effective = try {
            val groups = java.io.File("/proc/self/status").readLines()
                .firstOrNull { it.startsWith("Groups:") }
                ?.removePrefix("Groups:")
                ?.trim()
                ?.split(Regex("\\s+"))
                ?.mapNotNull { it.toIntOrNull() }
                ?: emptyList()
            logGid > 0 && groups.contains(logGid)
        } catch (_: Exception) {
            // Cannot tell: trust the package manager.
            granted
        }
        return mapOf("granted" to granted, "effective" to effective)
    }

    /// Whether "Usage access" is granted: the app-ops gate in front of
    /// UsageStatsManager. MODE_DEFAULT falls through to the manifest
    /// permission check, per the documented convention.
    private fun hasUsageAccess(): Boolean = try {
        val ops = context.getSystemService(Context.APP_OPS_SERVICE)
            as android.app.AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ops.unsafeCheckOpNoThrow(
                android.app.AppOpsManager.OPSTR_GET_USAGE_STATS,
                android.os.Process.myUid(), context.packageName,
            )
        } else {
            @Suppress("DEPRECATION")
            ops.checkOpNoThrow(
                android.app.AppOpsManager.OPSTR_GET_USAGE_STATS,
                android.os.Process.myUid(), context.packageName,
            )
        }
        if (mode == android.app.AppOpsManager.MODE_DEFAULT) {
            context.checkSelfPermission(
                android.Manifest.permission.PACKAGE_USAGE_STATS,
            ) == android.content.pm.PackageManager.PERMISSION_GRANTED
        } else {
            mode == android.app.AppOpsManager.MODE_ALLOWED
        }
    } catch (e: Exception) {
        android.util.Log.w("kiosk_satellite", "hasUsageAccess failed", e)
        false
    }

    /// Open the "Usage access" settings screen. Package-specific first (it
    /// lands on our row where the OS supports that form); some builds only
    /// accept the plain list, which is the same screen one tap higher.
    private fun requestUsageAccess() {
        try {
            context.startActivity(
                Intent(
                    Settings.ACTION_USAGE_ACCESS_SETTINGS,
                    Uri.parse("package:${context.packageName}"),
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        } catch (_: Exception) {
            context.startActivity(
                Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        }
    }

    /** The last app usage events reported in the foreground, and where the
     *  last query ended: each poll only walks what happened since. */
    private var lastForegroundPkg: String? = null
    private var lastUsageQueryEnd = 0L

    /// The app on screen as [{package, label}], or null when the grant is
    /// missing or no foreground event has been seen. ACTIVITY_RESUMED shares
    /// its value with the pre-29 MOVE_TO_FOREGROUND, so one comparison
    /// covers every supported release.
    private fun foregroundApp(): Map<String, String>? {
        if (!hasUsageAccess()) return null
        try {
            val usm = context.getSystemService(Context.USAGE_STATS_SERVICE)
                as android.app.usage.UsageStatsManager
            val now = System.currentTimeMillis()
            // The first ask reaches half a day back to find any foreground
            // event at all; later asks re-walk a small overlap only.
            val begin = if (lastUsageQueryEnd == 0L) now - 12 * 3600_000L
                        else lastUsageQueryEnd - 5_000L
            val events = usm.queryEvents(begin, now)
            val event = android.app.usage.UsageEvents.Event()
            while (events.hasNextEvent()) {
                events.getNextEvent(event)
                if (event.eventType ==
                    android.app.usage.UsageEvents.Event.ACTIVITY_RESUMED
                ) {
                    lastForegroundPkg = event.packageName
                }
            }
            lastUsageQueryEnd = now
            val pkg = lastForegroundPkg ?: return null
            val label = try {
                val pm = context.packageManager
                pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
            } catch (_: Exception) {
                pkg
            }
            return mapOf("package" to pkg, "label" to label)
        } catch (e: Exception) {
            android.util.Log.w("kiosk_satellite", "foregroundApp failed", e)
            return null
        }
    }

    /// Open a URI with whatever app claims it (ACTION_VIEW). Returns false
    /// when nothing on the device can handle it, so the caller can say so.
    private fun openUri(uri: String?): Boolean {
        if (uri.isNullOrBlank()) return false
        return try {
            val intent = Intent(Intent.ACTION_VIEW, android.net.Uri.parse(uri))
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(intent)
            true
        } catch (e: Exception) {
            android.util.Log.w("kiosk_satellite", "openUri $uri failed", e)
            false
        }
    }

    /// Open the Android Settings app.
    private fun openSystemSettings(): Boolean = try {
        val intent = Intent(Settings.ACTION_SETTINGS)
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
        true
    } catch (e: Exception) {
        android.util.Log.w("kiosk_satellite", "openSystemSettings failed", e)
        false
    }

    /// The main screen of Meta's AI service app, by its component: the
    /// package has a second launcher entry (its selfie screen) and the
    /// Enable AI logging option is on this one.
    private fun openPortalAiService(): Boolean = try {
        val intent = Intent(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
            .setClassName(
                "com.facebook.portal.aiservice",
                "com.facebook.alohaapp.app.MainActivity",
            )
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
        true
    } catch (e: Exception) {
        android.util.Log.w("kiosk_satellite", "openPortalAiService failed", e)
        false
    }

    /// The next alarm clock set on the device, whichever app set it: this is
    /// the same value the status bar's alarm icon reflects. Null when none is
    /// set. The package is reported alongside so an automation can tell the
    /// clock app's alarm from some other app's.
    private fun nextAlarm(): Map<String, Any?>? {
        return try {
            val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val info = alarms.nextAlarmClock ?: return null
            mapOf(
                "triggerTime" to info.triggerTime,
                "package" to info.showIntent?.creatorPackage,
            )
        } catch (e: Exception) {
            android.util.Log.w("kiosk_satellite", "nextAlarm read failed", e)
            null
        }
    }

    /**
     * Reboot through the device-owner policy (API 24+, which is minSdk).
     * A map rather than a bare boolean so the refusal reason reaches the
     * caller: not owner, or Android's own refusal (it throws when a phone
     * call is in progress). The process dies with the device, so a note in
     * the crash journal says why the next start finds no clean exit.
     */
    private fun rebootDevice(): Map<String, Any?> {
        val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
        if (!dpm.isDeviceOwnerApp(context.packageName)) {
            return mapOf("ok" to false, "error" to "Kiosk Satellite is not the device owner")
        }
        return try {
            CrashJournal.note(context, "device restart requested")
            dpm.reboot(ComponentName(context, KioskAdminReceiver::class.java))
            mapOf("ok" to true)
        } catch (e: IllegalStateException) {
            mapOf("ok" to false, "error" to "Android refused the restart while a call is in progress")
        } catch (e: Exception) {
            mapOf("ok" to false, "error" to (e.message ?: "Android refused the restart"))
        }
    }

    /**
     * The system update policy as the device owner sets it: `ask` clears
     * it (Android's own prompt), `automatic` installs as soon as an update
     * is ready, `windowed` only between [start] and [end], minutes after
     * local midnight. Android keeps it across reboots and drops it with the
     * device owner. Answers what Android holds afterwards, read back.
     */
    private fun setSystemUpdatePolicy(policy: String, start: Int, end: Int): Map<String, Any?> {
        val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
        if (!dpm.isDeviceOwnerApp(context.packageName)) {
            return mapOf("ok" to false, "error" to "Kiosk Satellite is not the device owner")
        }
        val admin = ComponentName(context, KioskAdminReceiver::class.java)
        return try {
            val wanted = when (policy) {
                "automatic" -> SystemUpdatePolicy.createAutomaticInstallPolicy()
                "windowed" -> SystemUpdatePolicy.createWindowedInstallPolicy(
                    start.coerceIn(0, 1439), end.coerceIn(0, 1439))
                else -> null
            }
            dpm.setSystemUpdatePolicy(admin, wanted)
            val held = dpm.systemUpdatePolicy
            mapOf(
                "ok" to true,
                "applied" to when (held?.policyType) {
                    SystemUpdatePolicy.TYPE_INSTALL_AUTOMATIC -> "automatic"
                    SystemUpdatePolicy.TYPE_INSTALL_WINDOWED -> "windowed"
                    SystemUpdatePolicy.TYPE_POSTPONE -> "postpone"
                    else -> "ask"
                },
                "start" to held?.installWindowStart,
                "end" to held?.installWindowEnd,
            )
        } catch (e: Exception) {
            mapOf("ok" to false, "error" to (e.message ?: "Android refused the policy"))
        }
    }

    private fun canDrawOverlays(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(context)

    private fun isAdminActive(): Boolean = try {
        val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
        dpm.isAdminActive(ComponentName(context, KioskAdminReceiver::class.java))
    } catch (_: Exception) {
        false
    }

    /**
     * Device-admin lockNow, the one true panel off an app can ask for.
     * False only without the grant. A panel already asleep is left as it
     * is and counts as done (issue #440): lockNow there changes nothing
     * on the panel but re-arms the keyguard, and the lock sound plays for
     * every repeat. The same reality check [wakeScreen] makes in the other
     * direction; the Dart side asks it too before calling here.
     */
    private fun screenOff(): Boolean = try {
        val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
        if (dpm.isAdminActive(ComponentName(context, KioskAdminReceiver::class.java))) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            if (!pm.isInteractive) return true
            // Before the lock, not after: the SCREEN_OFF broadcast it causes
            // is what kiosk mode's power-button defence listens for, and it
            // must recognise this one as ours and leave the panel off.
            KioskLock.noteAppScreenOff()
            dpm.lockNow()
            true
        } else {
            false
        }
    } catch (_: Exception) {
        false
    }

    /**
     * The default display's power state: [Display.STATE_OFF] when the panel
     * is genuinely dark, DOZE or ON when something is still lighting it.
     */
    private fun displayState(): Int = try {
        val displays = context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
        displays.getDisplay(Display.DEFAULT_DISPLAY)?.state ?: Display.STATE_UNKNOWN
    } catch (e: Exception) {
        Display.STATE_UNKNOWN
    }

    /**
     * The always-on display preference: 1 on, 0 off, -1 never set.
     *
     * -1 is the interesting case and the reason [displayState] exists: it
     * means the ROM's own default applies, which is not readable and is on
     * for some (the Echo Show 5 among them).
     */
    private fun ambientDisplaySetting(): Int = try {
        Settings.Secure.getInt(context.contentResolver, "doze_always_on", -1)
    } catch (e: Exception) {
        -1
    }

    /**
     * The first screen-on route: a wake lock flagged to wake the device.
     * True when the lock was acquired against a sleeping display, false
     * when the display was already interactive (nothing to do) or the lock
     * could not be had. Whether the panel actually lit is a separate
     * question the Dart side asks a moment later (issue #305).
     */
    private fun wakeScreen(): Boolean {
        return try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            if (pm.isInteractive) return false
            // The deprecated full-wake-lock combination is still the only
            // wake an app can ask for outright; the modern replacement is
            // the Activity route in wakeScreenViaActivity, kept as the
            // fallback because it costs a launch. ON_AFTER_RELEASE counts
            // the release as user activity, so the OS idle timer restarts
            // from a moment it definitely saw.
            @Suppress("DEPRECATION")
            pm.newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK
                        or PowerManager.ACQUIRE_CAUSES_WAKEUP
                        or PowerManager.ON_AFTER_RELEASE,
                "ks:screenWake",
            ).acquire(5000)
            true
        } catch (_: Exception) {
            false
        }
    }

    /**
     * The second screen-on route: launch [WakeActivity], which the system
     * lights the panel for. Android 10+ lets a backgrounded app start an
     * Activity only with the overlay grant, and a refused start fails
     * silently, so a missing grant is named here rather than discovered
     * as a panel that stayed dark.
     */
    private fun wakeScreenViaActivity(): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && !canDrawOverlays()) {
            return "no_overlay_grant"
        }
        return try {
            context.startActivity(
                Intent(context, WakeActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            "started"
        } catch (_: Exception) {
            "failed"
        }
    }

    /**
     * Clear the lock screen a screen-off left armed, if it is one the app
     * may clear: [WakeActivity] asks the keyguard to go once it is showing
     * over it. A secured keyguard is reported, not fought, and a device
     * whose keyguard is already down has nothing to do.
     *
     * A keyguard can read as locked with nothing on screen (issue #1847):
     * while another app holds it off with KeyguardLock.disableKeyguard, a
     * screen-off leaves it marked to show again later, and isKeyguardLocked
     * answers true for that mark. The kiosk is then in front with its
     * window focused, which a lock screen on screen never allows. Launching
     * [WakeActivity] there only puts a window over the kiosk: it takes the
     * focus and brings the system bars back until it finishes, and on a ROM
     * that never answers the request (Fire OS 8) that is its whole 3 s
     * backstop on every wake. So a focused kiosk asks from its own
     * Activity, which also clears a keyguard it is showing over.
     */
    private fun dismissKeyguard(): String {
        val km = context.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        if (!km.isKeyguardLocked) return "not_locked"
        if (WakeActivity.secure(km)) return "secure"
        val kiosk = ActivityState.focusedActivity()
        if (kiosk != null && Build.VERSION.SDK_INT >= 26) {
            return try {
                km.requestDismissKeyguard(kiosk, null)
                "in_front"
            } catch (_: Exception) {
                "failed"
            }
        }
        return wakeScreenViaActivity()
    }

    private fun bringToFront(): Boolean {
        // A sleeping panel first: starting the Activity does not wake the
        // display, so a wake word heard with the screen off would answer
        // into darkness. Same wake-lock pattern as the kiosk's power-button
        // re-wake — and deliberately before the overlay-grant check, since
        // waking the screen needs no grant at all (the common case is the
        // kiosk still frontmost, just dark).
        wakeScreen()
        if (!canDrawOverlays()) return false
        return try {
            // Match the current task type so the Activity and its live
            // WebView stay together when KS is the device's home app.
            val launch = HomeRole.launchIntent(context) ?: return false
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(launch)
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun isBatteryUnrestricted(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        return power.isIgnoringBatteryOptimizations(context.packageName)
    }

    @Suppress("BatteryLife") // The point of the app is to listen continuously.
    private fun requestBatteryUnrestricted(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return startSettings(batteryIntent())
    }

    private fun overlayIntent() = Intent(
        Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
        Uri.parse("package:${context.packageName}"),
    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    @Suppress("BatteryLife")
    private fun batteryIntent() = Intent(
        Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
        Uri.parse("package:${context.packageName}"),
    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    private fun resolves(intent: Intent): Boolean = try {
        intent.resolveActivity(context.packageManager) != null
    } catch (_: Exception) {
        false
    }

    /**
     * Which special-access Settings screens exist on this ROM and which
     * hardware features the ROM declares, so stripped custom ROMs show ADB
     * hints instead of non-functional Grant buttons and omit inapplicable
     * hardware permission rows.
     */
    private fun permissionCapabilities(): Map<String, Boolean> {
        val pkgUri = Uri.parse("package:${context.packageName}")
        val pm = context.packageManager
        val writeSettings = resolves(
            Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS, pkgUri),
        ) || resolves(Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS))
        val allFiles = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            resolves(Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, pkgUri)) ||
                resolves(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
        } else {
            true
        }
        val usageAccess = resolves(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS, pkgUri)) ||
            resolves(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
        val notificationAccess = resolves(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
        val deviceAdmin = resolves(
            Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN).putExtra(
                DevicePolicyManager.EXTRA_DEVICE_ADMIN,
                ComponentName(context, KioskAdminReceiver::class.java),
            ),
        )
        val uiGuard = resolves(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
        val locationSettings = resolves(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
        val hasCamera = try {
            pm.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)
        } catch (_: Exception) {
            true
        }
        val hasBluetooth = try {
            pm.hasSystemFeature(PackageManager.FEATURE_BLUETOOTH_LE) ||
                pm.hasSystemFeature(PackageManager.FEATURE_BLUETOOTH)
        } catch (_: Exception) {
            true
        }
        return mapOf(
            "overlay" to resolves(overlayIntent()),
            "battery" to resolves(batteryIntent()),
            "writeSettings" to writeSettings,
            "allFiles" to allFiles,
            "usageAccess" to usageAccess,
            "notificationAccess" to notificationAccess,
            "deviceAdmin" to deviceAdmin,
            "uiGuard" to uiGuard,
            "locationSettings" to locationSettings,
            "hasCamera" to hasCamera,
            "hasBluetooth" to hasBluetooth,
        )
    }

    /** Open a settings screen; false when the device has none for it. */
    private fun startSettings(intent: Intent): Boolean = try {
        context.startActivity(intent)
        true
    } catch (e: Exception) {
        android.util.Log.w("kiosk_satellite", "no settings screen for $intent: $e")
        false
    }

    fun dispose() {
        readWorker.shutdown()
        channel.setMethodCallHandler(null)
        // Its taps go to an engine that is on its way out.
        ReturnButtonOverlay.post { ReturnButtonOverlay.hide() }
        CameraDiagnostics.detach()
        try {
            context.unregisterReceiver(downloadReceiver)
        } catch (_: Exception) {
        }
        try {
            context.unregisterReceiver(volumeReceiver)
        } catch (_: Exception) {
        }
        try {
            context.unregisterReceiver(screenReceiver)
        } catch (_: Exception) {
        }
        try {
            context.unregisterReceiver(alarmReceiver)
        } catch (_: Exception) {
        }
        try {
            context.unregisterReceiver(ownerReceiver)
        } catch (_: Exception) {
        }
        try {
            context.contentResolver.unregisterContentObserver(dozeObserver)
        } catch (_: Exception) {
        }
        try {
            (context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager)
                .unregisterDisplayListener(displayListener)
        } catch (_: Exception) {
        }
        try {
            (context.getSystemService(Context.CONNECTIVITY_SERVICE)
                as ConnectivityManager).unregisterNetworkCallback(networkCallback)
        } catch (_: Exception) {
        }
    }
}
