import 'dart:async' show unawaited;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/headless.dart';
import '../../core/lifecycle.dart';
import '../../core/permissions.dart';
import '../../core/rom_profile.dart';
import 'background_listening.dart';

/// The OS grants native wake-word detection needs, read in one place.
///
/// Read once and rendered twice: the device's settings screen and the remote
/// admin show the same rows about the same device, and neither may decide for
/// itself what "granted" means.
///
/// Only the device can *give* these — they are Android dialogs and settings
/// screens — so the remote admin shows them and says where to go. That is not a
/// gap: a permission granted from another room would not be much of a
/// permission.
class SystemPermissions {
  const SystemPermissions({
    required this.microphone,
    required this.microphoneBlocked,
    required this.displayOverOtherApps,
    required this.notification,
    required this.batteryUnrestricted,
    required this.camera,
    required this.location,
    required this.bluetooth,
    required this.bluetoothPair,
    this.bluetoothAdvertise = false,
    required this.bluetoothNeedsLocation,
    required this.locationServicesOn,
    required this.deviceAdmin,
    required this.writeSettings,
    required this.allFiles,
    required this.usageAccess,
    this.notificationAccess = false,
    this.locationApproximate = false,
    this.overlayRequestable = true,
    this.batteryRequestable = true,
    this.writeSettingsRequestable = true,
    this.allFilesRequestable = true,
    this.usageAccessRequestable = true,
    this.notificationAccessRequestable = true,
    this.deviceAdminRequestable = true,
    this.uiGuardRequestable = true,
    this.hasCamera = true,
    this.hasBluetooth = true,
    this.romPermissionService = false,
  });

  /// Nothing listens without this one, foreground or not.
  final bool microphone;

  /// Refused for good: Android will not ask again, so only its settings screen
  /// can undo it.
  final bool microphoneBlocked;

  /// Whether we may come forward on a detection from behind another app.
  final bool displayOverOtherApps;

  /// Whether the device may say, on screen, that it is listening.
  final bool notification;

  /// Whether Android will leave the background listener running.
  final bool batteryUnrestricted;

  /// Motion detection, and any page that asks for a camera.
  final bool camera;

  /// Pages (geolocation), Bluetooth scanning and the GPS receiver. Precise
  /// location: Android 12 and later can allow approximate location alone,
  /// which reads false here, since the receiver cannot be read with it.
  final bool location;

  /// Approximate location allowed without precise, possible on Android 12
  /// and later only, so the rows can say why the grant still reads missing.
  final bool locationApproximate;

  /// Whether the proxy can actually scan on this Android: the "Nearby
  /// devices" pair (granted at install below 12) AND the location gate.
  /// Location gates scanning on EVERY version: 11 and older tie scan
  /// results to it outright (issue #240), and on 12+ the app deliberately
  /// scans without the neverForLocation flag, because that flag makes
  /// Android strip iBeacon and Eddystone frames, the exact traffic a
  /// presence setup needs relayed (issue #246); the un-flagged scan then
  /// needs the location permission and services just like old Android.
  final bool bluetooth;

  /// The 12+ runtime pair alone, for the row that shows it separately
  /// from the location half. Reads true below 12 (install-time grants).
  final bool bluetoothPair;

  /// The 12+ BLUETOOTH_ADVERTISE grant for iBeacon broadcasting. Reads true
  /// below 12 (install-time grants) and needs no location grant.
  final bool bluetoothAdvertise;

  /// Kept true on every version now that location gates all scanning;
  /// remote admin pages built from this payload choose the row wording
  /// with it.
  final bool bluetoothNeedsLocation;

  /// The system-wide location switch, so the rows can tell "permission
  /// missing" from "switch off".
  final bool locationServicesOn;

  /// The device admin grant behind the real "Screen off" (lockNow).
  final bool deviceAdmin;

  /// "Modify system settings": writing the panel's real brightness. Without
  /// it brightness falls back to an app-window override that the system
  /// value (and everything mirroring it) never sees.
  final bool writeSettings;

  /// "All files access": the File Manager's shared-storage root. A settings
  /// screen on Android 11+, the legacy storage dialog before that (issue
  /// #175); without it the manager still works on the app's own folder.
  final bool allFiles;

  /// "Usage access": naming whichever app is on screen, for the ESPHome
  /// Foreground app sensor (issue #192). Without it the sensor still knows
  /// when Kiosk Satellite itself is frontmost, just never who else is.
  final bool usageAccess;

  /// "Notification access": reading other apps' media sessions, for the
  /// Media Session player source. The grant names a listener service that
  /// reads no notifications; Android simply lists sessions to no one else.
  final bool notificationAccess;

  /// Whether the device has a settings screen for the overlay grant and
  /// the battery exemption at all. Some ROMs ship without one (a LineageOS
  /// build on an Echo Show was reported with no "Display over other apps"
  /// anywhere); such a grant is shown with the adb command that gives it
  /// instead of a button, and never blocks the setup wizard.
  final bool overlayRequestable;
  final bool batteryRequestable;
  final bool writeSettingsRequestable;
  final bool allFilesRequestable;
  final bool usageAccessRequestable;
  final bool notificationAccessRequestable;
  final bool deviceAdminRequestable;
  final bool uiGuardRequestable;
  final bool hasCamera;
  final bool hasBluetooth;
  final bool romPermissionService;

  static const _brightnessChannel = MethodChannel('kiosk_satellite/brightness');
  static const _backgroundChannel = MethodChannel('kiosk_satellite/background');
  static const _locationChannel = MethodChannel('kiosk_satellite/location');
  static const _mediaSessionsChannel = MethodChannel(
    'kiosk_satellite/media_sessions',
  );

  static Future<bool> _hasAllFilesAccess() async {
    try {
      return await _backgroundChannel.invokeMethod<bool>('hasAllFilesAccess') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _hasUsageAccess() async {
    try {
      return await _backgroundChannel.invokeMethod<bool>('hasUsageAccess') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _hasNotificationAccess() async {
    try {
      return await _mediaSessionsChannel.invokeMethod<bool>('hasAccess') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static int? _sdkInt;

  /// Below Android 12 there are no runtime Bluetooth permissions: the pair
  /// is granted at install and only the location gate applies (issue #240,
  /// a Fire tablet scanning "actively" and hearing nothing). On 12+ both
  /// halves are real; see [bluetooth].
  static Future<bool> legacyBluetooth() async {
    try {
      _sdkInt ??= (await DeviceInfoPlugin().androidInfo).version.sdkInt;
    } catch (_) {
      return false; // not Android (tests): keep the modern reading
    }
    return _sdkInt! < 31;
  }

  static Future<bool> _bluetoothPairSatisfied() async {
    if (await legacyBluetooth()) return true; // install-time grants
    return await Permission.bluetoothScan.isGranted &&
        await Permission.bluetoothConnect.isGranted;
  }

  static Future<bool> _bluetoothAdvertiseSatisfied() async {
    if (await legacyBluetooth()) return true; // install-time grants
    return await Permission.bluetoothAdvertise.isGranted;
  }

  static bool _syncedAdvertiseGroup = false;

  /// When an existing install updates to a build that newly declares
  /// BLUETOOTH_ADVERTISE, Android 12+ keeps BLUETOOTH_ADVERTISE denied even
  /// when the Nearby devices group (BLUETOOTH_SCAN and BLUETOOTH_CONNECT) was
  /// already granted until the app requests it once. Requesting it while the
  /// group is already approved auto-grants silently with no dialog.
  static Future<void> syncAdvertiseGroupIfHeld() async {
    if (_syncedAdvertiseGroup) return;
    try {
      if (await legacyBluetooth()) {
        _syncedAdvertiseGroup = true;
        return;
      }
      if (await Permission.bluetoothAdvertise.isGranted) {
        _syncedAdvertiseGroup = true;
        return;
      }
      if (!await _bluetoothPairSatisfied()) return;
      if (await RomChannel.hasPermissionService()) {
        _syncedAdvertiseGroup = true;
        await RomChannel.grantPermissions(const ['bluetoothAdvertise']);
        return;
      }
      if (Headless.active || !Lifecycle.onScreen) return;
      _syncedAdvertiseGroup = true;
      await Permission.bluetoothAdvertise.request();
    } catch (_) {}
  }

  static Future<bool> _locationGateSatisfied() async =>
      await Permission.locationWhenInUse.isGranted &&
      (await Permission.location.serviceStatus).isEnabled;

  /// Ask for whatever [bluetooth] needs on this Android, returning whether
  /// scanning is actually unblocked. On 12+ one dialog covers the pair
  /// (they share the "Nearby devices" group; the second request returns
  /// silently), then the location dialog; below 12 the pair is granted at
  /// install and only location is asked. When the location permission is
  /// held but the system-wide location switch is off, the OS location
  /// settings screen is opened, the only place that can flip it.
  static Future<bool> requestBluetooth() async {
    if (await RomChannel.hasPermissionService()) {
      await RomChannel.grantPermissions(const [
        'bluetoothScan',
        'bluetoothConnect',
        'bluetoothAdvertise',
        'location',
      ]);
      if (await _bluetoothPairSatisfied() && await _locationGateSatisfied()) {
        return true;
      }
    }
    if (!await legacyBluetooth()) {
      final scan = await ensureOsPermission(Permission.bluetoothScan);
      final connect = await ensureOsPermission(Permission.bluetoothConnect);
      unawaited(Permission.bluetoothAdvertise.request());
      if (!scan || !connect) return false;
    }
    return requestLocation();
  }

  /// Ask only for the Nearby devices runtime grant iBeacon broadcasting needs,
  /// without asking for Location. Below Android 12 advertising is covered by
  /// install-time permissions.
  static Future<bool> requestBluetoothAdvertise() async {
    if (await RomChannel.hasPermissionService()) {
      await RomChannel.grantPermissions(const [
        'bluetoothScan',
        'bluetoothConnect',
        'bluetoothAdvertise',
      ]);
      if (await _bluetoothAdvertiseSatisfied()) return true;
    }
    if (await legacyBluetooth()) return true;
    final asked = DateTime.now();
    final outcome = await requestOsPermission(Permission.bluetoothAdvertise);
    if (await Permission.bluetoothAdvertise.isGranted) {
      await Permission.bluetoothConnect.request();
      unawaited(Permission.bluetoothScan.request());
      return true;
    }
    final instant =
        DateTime.now().difference(asked) < const Duration(milliseconds: 800);
    if ((outcome == PermissionOutcome.blocked || instant) && !Headless.active) {
      await openOsAppSettings();
    }
    return false;
  }

  /// The location half on its own: the grant, then the OS location
  /// settings screen when the permission is held but the system-wide
  /// switch is off, the only place that can flip it. What the Bluetooth
  /// proxy needs after its pair, and all the location sensors need
  /// (issue #363). Returns whether a position can actually be read.
  ///
  /// With approximate location allowed, Android 12 and later ask to change
  /// it to precise. Once Android will not ask again, after two refusals on
  /// any version, the app's page in the OS settings is the only way left,
  /// so that opens instead of nothing happening.
  static Future<bool> requestLocation() async {
    if (await RomChannel.hasPermissionService()) {
      await RomChannel.grantPermissions(const ['location']);
      if (await _locationGateSatisfied()) return true;
    }
    final asked = DateTime.now();
    final outcome = await requestOsPermission(Permission.locationWhenInUse);
    // Read the grant itself: with approximate location held, the request
    // can come back granted while precise is still refused. An answer
    // faster than anyone could tap means Android showed no dialog.
    if (!await Permission.locationWhenInUse.isGranted) {
      final instant =
          DateTime.now().difference(asked) < const Duration(milliseconds: 800);
      if ((outcome == PermissionOutcome.blocked || instant) &&
          !Headless.active) {
        await openOsAppSettings();
      }
      return false;
    }
    if ((await Permission.location.serviceStatus).isEnabled) return true;
    try {
      await _backgroundChannel.invokeMethod('openLocationSettings');
    } catch (_) {}
    return false;
  }

  static Future<bool> _locationApproximate() async {
    try {
      final grants = await _locationChannel
          .invokeMapMethod<String, Object?>('grants')
          .timeout(const Duration(milliseconds: 500));
      return grants?['approximate'] == true && grants?['precise'] != true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _canWriteSettings() async {
    try {
      return await _brightnessChannel.invokeMethod<bool>('canWrite') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, Object?>> _capabilities() async {
    try {
      return await _backgroundChannel.invokeMapMethod<String, Object?>(
            'permissionCapabilities',
          ) ??
          const {};
    } catch (_) {
      return const {};
    }
  }

  static Future<SystemPermissions> read() async {
    await syncAdvertiseGroupIfHeld();
    final location = await Permission.locationWhenInUse.isGranted;
    final caps = await _capabilities();
    final romGrant = await RomChannel.hasPermissionService();
    bool cap(String key, bool fallback) =>
        romGrant || (caps[key] is bool ? caps[key] as bool : fallback);
    final overlayFallback = await BackgroundListening.canRequestBringToFront();
    final batteryFallback =
        await BackgroundListening.canRequestBatteryUnrestricted();
    return SystemPermissions(
      microphone: await Permission.microphone.isGranted,
      microphoneBlocked: await Permission.microphone.isPermanentlyDenied,
      displayOverOtherApps: await BackgroundListening.canBringToFront(),
      notification: await Permission.notification.isGranted,
      batteryUnrestricted: await BackgroundListening.isBatteryUnrestricted(),
      camera: await Permission.camera.isGranted,
      location: location,
      // Only worth asking when precise reads missing.
      locationApproximate: !location && await _locationApproximate(),
      bluetooth:
          await _bluetoothPairSatisfied() && await _locationGateSatisfied(),
      bluetoothPair: await _bluetoothPairSatisfied(),
      bluetoothAdvertise: await _bluetoothAdvertiseSatisfied(),
      bluetoothNeedsLocation: true,
      locationServicesOn: (await Permission.location.serviceStatus).isEnabled,
      deviceAdmin: await BackgroundListening.isScreenOffAvailable(),
      writeSettings: await _canWriteSettings(),
      allFiles: await _hasAllFilesAccess(),
      usageAccess: await _hasUsageAccess(),
      notificationAccess: await _hasNotificationAccess(),
      overlayRequestable: cap('overlay', overlayFallback),
      batteryRequestable: cap('battery', batteryFallback),
      writeSettingsRequestable: cap('writeSettings', true),
      allFilesRequestable: cap('allFiles', true),
      usageAccessRequestable: cap('usageAccess', true),
      notificationAccessRequestable: cap('notificationAccess', true),
      deviceAdminRequestable: cap('deviceAdmin', true),
      uiGuardRequestable: cap('uiGuard', true),
      hasCamera: caps['hasCamera'] != false,
      hasBluetooth: caps['hasBluetooth'] != false,
      romPermissionService: romGrant,
    );
  }

  /// Nothing we could not read. A platform without these channels answers
  /// everything false, which would draw as a wall of red rather than an honest
  /// "not applicable"; callers use [unknown] to tell the two apart.
  static const unknown = SystemPermissions(
    microphone: false,
    microphoneBlocked: false,
    displayOverOtherApps: false,
    notification: false,
    batteryUnrestricted: false,
    camera: false,
    location: false,
    bluetooth: false,
    bluetoothPair: false,
    bluetoothNeedsLocation: false,
    locationServicesOn: true,
    deviceAdmin: false,
    writeSettings: false,
    allFiles: false,
    usageAccess: false,
  );

  Map<String, Object?> toJson() => {
    'microphone': microphone,
    'microphoneBlocked': microphoneBlocked,
    'displayOverOtherApps': displayOverOtherApps,
    'notification': notification,
    'batteryUnrestricted': batteryUnrestricted,
    'camera': camera,
    'location': location,
    'locationApproximate': locationApproximate,
    'bluetooth': bluetooth,
    'bluetoothPair': bluetoothPair,
    'bluetoothAdvertise': bluetoothAdvertise,
    'bluetoothNeedsLocation': bluetoothNeedsLocation,
    'locationServicesOn': locationServicesOn,
    'deviceAdmin': deviceAdmin,
    'writeSettings': writeSettings,
    'allFiles': allFiles,
    'usageAccess': usageAccess,
    'notificationAccess': notificationAccess,
    'overlayRequestable': overlayRequestable,
    'batteryRequestable': batteryRequestable,
    'writeSettingsRequestable': writeSettingsRequestable,
    'allFilesRequestable': allFilesRequestable,
    'usageAccessRequestable': usageAccessRequestable,
    'notificationAccessRequestable': notificationAccessRequestable,
    'deviceAdminRequestable': deviceAdminRequestable,
    'uiGuardRequestable': uiGuardRequestable,
    'hasCamera': hasCamera,
    'hasBluetooth': hasBluetooth,
    'romPermissionService': romPermissionService,
  };
}
