import 'package:flutter/services.dart';

/// Coming back to the front when the wake word is heard behind another app,
/// and the OS grants around it.
///
/// Android freezes cached processes whole. Put the app behind another one and
/// the microphone goes silent, the WebView running Voice Satellite stops, its
/// websocket to Home Assistant stops, and the remote admin's own HTTP server
/// stops answering — all at once, with the process still alive. The Kiosk
/// Satellite Service (ServiceManager) is the exemption, on every install;
/// background listening only adds the microphone to what it declares, so the
/// card's session is still live when a wake word fires and can stream from
/// the pre-roll captured while we were behind another app.
///
/// Two OS grants, each separately refusable:
///
///  - "Display over other apps", without which we hear the wake word and cannot
///    come forward — worse than not listening at all;
///  - a battery-optimisation exemption, or Samsung stops the service after a few
///    hours whatever the foreground-service rules say.
class BackgroundListening {
  static const _channel = MethodChannel('kiosk_satellite/background');

  /// Whether we may start our own Activity from behind another app.
  static Future<bool> canBringToFront() async =>
      await _channel.invokeMethod<bool>('canBringToFront') ?? false;

  /// Whether the device admin grant behind the real "Screen off" is active.
  static Future<bool> isScreenOffAvailable() async =>
      await _channel.invokeMethod<bool>('isScreenOffAvailable') ?? false;

  /// Send the user to the "Display over other apps" settings screen.
  static Future<void> requestBringToFront() =>
      _channel.invokeMethod<void>('requestBringToFront');

  /// Whether this device has that screen at all. Some ROMs ship without
  /// one, and a grant nobody can give is not asked for.
  static Future<bool> canRequestBringToFront() async {
    try {
      return await _channel.invokeMethod<bool>('canRequestBringToFront') ??
          true;
    } catch (_) {
      return true;
    }
  }

  /// Same for the battery optimization exemption's dialog.
  static Future<bool> canRequestBatteryUnrestricted() async {
    try {
      return await _channel.invokeMethod<bool>(
            'canRequestBatteryUnrestricted',
          ) ??
          true;
    } catch (_) {
      return true;
    }
  }

  /// Come to the front. False when the grant is missing, which is the caller's
  /// cue to say so rather than fail silently.
  static Future<bool> bringToFront() async =>
      await _channel.invokeMethod<bool>('bringToFront') ?? false;

  /// A sleeping foreground activity does not count as another app.
  static Future<bool> isBehindAnotherApp() async =>
      await _channel.invokeMethod<bool>('isBehindAnotherApp') ?? false;

  /// Reveal the previous task without closing the dashboard or its session.
  static Future<bool> returnToBackground() async {
    final moved =
        await const MethodChannel(
          'kiosk_satellite/admin',
        ).invokeMethod<bool>('moveTaskToBack') ??
        false;
    if (moved) onReturnedToBackground?.call();
    return moved;
  }

  /// The kiosk went back behind the app it had come forward over, once a
  /// voice interaction or a camera view was done.
  static void Function()? onReturnedToBackground;

  static Future<bool> isBatteryUnrestricted() async =>
      await _channel.invokeMethod<bool>('isBatteryUnrestricted') ?? false;

  /// Whether an Activity is attached to the cached engine right now — the
  /// precondition for creating a platform view. The kiosk screen holds its
  /// WebView build on this (issue #145: the Dart isolate boots in
  /// Application.onCreate, so on slow devices the WebView's create used to
  /// race the Activity attach and die, leaving a black screen).
  static Future<bool> isActivityAttached() async =>
      await _channel.invokeMethod<bool>('isActivityAttached') ?? false;

  /// Hand a WebView download to Android's DownloadManager. Same app-context
  /// bridge as the rest: works whether or not an Activity is up. Returns the
  /// DownloadManager id (-1 on failure), which [onDownloadComplete] reports
  /// back and [openDownload] accepts.
  static Future<int> download({
    required String url,
    String? filename,
    String? userAgent,
    String? mimeType,
  }) async =>
      (await _channel.invokeMethod<num>('download', {
        'url': url,
        'filename': filename,
        'userAgent': userAgent,
        'mimeType': mimeType,
      }))?.toInt() ??
      -1;

  /// Launch a finished download (the snackbar's "Open" action): an APK goes
  /// to the package installer, anything else to its default viewer.
  static Future<bool> openDownload(int id) async =>
      await _channel.invokeMethod<bool>('openDownload', {'id': id}) ?? false;

  /// Completion feedback for [download]. The kiosk hides the status bar, so
  /// the DownloadManager notification is invisible; the platform side pushes
  /// completion through the channel instead and this hands it to the UI.
  /// Setting a handler replaces the previous one.
  static void Function(int id, bool success, String? filename)?
  _onDownloadComplete;

  /// Media volume changed on the device (rocker, another app), pushed from
  /// the platform's volume receiver. The ESPHome Volume entity follows it.
  static void Function()? _onVolumeChanged;

  /// The display woke or slept by any route, pushed from the platform's
  /// screen receiver. The screen manager owns the resulting state.
  static void Function(bool on)? _onScreenStateChanged;

  /// The device's next alarm changed: set, moved or dismissed in whichever
  /// clock app owns it. Null when there is no longer one.
  static void Function(Map<String, Object?>? alarm)? _onNextAlarmChanged;

  /// The always-on display preference was changed in Android's settings.
  /// The argument is 1 on, 0 off, -1 never set (the ROM decides).
  static void Function(int setting)? _onAmbientDisplayChanged;

  /// The default network came up or went away. `initial` marks the
  /// callback's registration-time replay of an already-present network,
  /// which is not a transition and must not trigger recovery work.
  static void Function(bool up, bool initial)? _onNetworkChanged;

  /// A touch landed in another app while the App Launcher's touch watch
  /// was up (issue #317); native throttles it to one a second.
  static void Function()? _onTouchSeen;

  /// A kiosk Activity attached to the engine, pushed from its
  /// configureFlutterEngine: the first at start, or a replacement for one
  /// that was evicted while this isolate kept running.
  static void Function(String detail)? _onActivityAttached;

  /// The device owner was set or cleared while the app runs.
  static void Function()? _onDeviceOwnerChanged;

  static set onDeviceOwnerChanged(void Function()? handler) {
    _onDeviceOwnerChanged = handler;
    _installHandler();
  }

  static set onActivityAttached(void Function(String detail)? handler) {
    _onActivityAttached = handler;
    _installHandler();
  }

  static set onDownloadComplete(
    void Function(int id, bool success, String? filename)? handler,
  ) {
    _onDownloadComplete = handler;
    _installHandler();
  }

  static set onVolumeChanged(void Function()? handler) {
    _onVolumeChanged = handler;
    _installHandler();
  }

  static set onScreenStateChanged(void Function(bool on)? handler) {
    _onScreenStateChanged = handler;
    _installHandler();
  }

  static set onNextAlarmChanged(
    void Function(Map<String, Object?>? alarm)? handler,
  ) {
    _onNextAlarmChanged = handler;
    _installHandler();
  }

  static set onAmbientDisplayChanged(void Function(int setting)? handler) {
    _onAmbientDisplayChanged = handler;
    _installHandler();
  }

  static set onNetworkChanged(void Function(bool up, bool initial)? handler) {
    _onNetworkChanged = handler;
    _installHandler();
  }

  static set onTouchSeen(void Function()? handler) {
    _onTouchSeen = handler;
    _installHandler();
  }

  /// The App Launcher's return button over another app was tapped (issue
  /// #2076).
  static void Function()? _onReturnTapped;

  static set onReturnTapped(void Function()? handler) {
    _onReturnTapped = handler;
    _installHandler();
  }

  /// A display was plugged in or unplugged (issue #1942).
  static void Function()? _onDisplaysChanged;

  static set onDisplaysChanged(void Function()? handler) {
    _onDisplaysChanged = handler;
    _installHandler();
  }

  /// One channel, one handler: every native push shares it, so it is
  /// (re)installed whenever any callback changes and removed only when they
  /// are all gone. Setting a handler directly on the channel from elsewhere
  /// would silently replace this one and take the others down with it.
  static void _installHandler() {
    if (_onDownloadComplete == null &&
        _onVolumeChanged == null &&
        _onScreenStateChanged == null &&
        _onNextAlarmChanged == null &&
        _onAmbientDisplayChanged == null &&
        _onNetworkChanged == null &&
        _onTouchSeen == null &&
        _onReturnTapped == null &&
        _onDisplaysChanged == null &&
        _onActivityAttached == null &&
        _onDeviceOwnerChanged == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'downloadComplete') {
        final args = (call.arguments as Map?) ?? const {};
        _onDownloadComplete?.call(
          (args['id'] as num?)?.toInt() ?? -1,
          args['success'] == true,
          args['filename'] as String?,
        );
      }
      if (call.method == 'volumeChanged') _onVolumeChanged?.call();
      if (call.method == 'touchSeen') _onTouchSeen?.call();
      if (call.method == 'returnTapped') _onReturnTapped?.call();
      if (call.method == 'displaysChanged') _onDisplaysChanged?.call();
      if (call.method == 'deviceOwnerChanged') _onDeviceOwnerChanged?.call();
      if (call.method == 'activityAttached') {
        _onActivityAttached?.call('${call.arguments ?? ''}');
      }
      if (call.method == 'screenStateChanged') {
        final args = (call.arguments as Map?) ?? const {};
        _onScreenStateChanged?.call(args['on'] == true);
      }
      if (call.method == 'ambientDisplayChanged') {
        final args = (call.arguments as Map?) ?? const {};
        _onAmbientDisplayChanged?.call(
          (args['setting'] as num?)?.toInt() ?? -1,
        );
      }
      if (call.method == 'nextAlarmChanged') {
        final args = call.arguments;
        _onNextAlarmChanged?.call(
          args is Map ? args.cast<String, Object?>() : null,
        );
      }
      if (call.method == 'networkChanged') {
        final args = (call.arguments as Map?) ?? const {};
        _onNetworkChanged?.call(args['up'] == true, args['initial'] == true);
      }
      return null;
    });
  }

  static Future<void> requestBatteryUnrestricted() =>
      _channel.invokeMethod<void>('requestBatteryUnrestricted');
}
