import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The system image's update as its updater reports it.
@immutable
class SystemUpdateStatus {
  const SystemUpdateStatus({
    required this.current,
    required this.latest,
    required this.available,
    required this.notes,
    required this.url,
    required this.state,
    required this.progress,
    required this.error,
    required this.checkError,
    required this.checked,
    this.rebootMode,
    this.customUrl,
  });

  factory SystemUpdateStatus.fromJson(Map<String, Object?> json) {
    String s(String key) => json[key] is String ? json[key] as String : '';
    String? opt(String key) {
      final v = json[key];
      if (v is! String) return null;
      final t = v.trim();
      return t.isEmpty ? null : t;
    }

    final progress = json['progress'];
    final checked = json['checked'];
    return SystemUpdateStatus(
      current: s('current'),
      latest: s('latest'),
      available: json['available'] == true,
      notes: s('notes'),
      url: s('url'),
      state: s('state').isEmpty ? 'idle' : s('state'),
      progress: progress is num ? progress.toDouble().clamp(0.0, 1.0) : null,
      error: s('error'),
      checkError: s('checkError'),
      checked: checked is num ? checked.toInt() : 0,
      rebootMode: opt('rebootMode'),
      customUrl: json.containsKey('customUrl') ? s('customUrl') : null,
    );
  }

  /// The installed image release, such as 2026.10.4.
  final String current;

  /// The newest release on GitHub, or [current] when there is none.
  final String latest;
  final bool available;

  /// What changed since [current]: every newer release's notes, newest
  /// first, each under a "# Version" heading.
  final String notes;

  /// The newest release's GitHub page.
  final String url;

  /// idle, checking, downloading, verifying, installing, reboot_required or failed.
  final String state;

  /// 0 to 1 while downloading or installing, otherwise null.
  final double? progress;

  /// Why the last install failed, empty when it did not.
  final String error;

  /// Why the last check failed, empty when it did not.
  final String checkError;

  /// When GitHub last answered, in milliseconds since the epoch, 0 before.
  final int checked;

  /// Optional reboot mode reported by the updater: single, dual or seamless.
  final String? rebootMode;

  /// Optional custom OTA feed URL reported by the updater.
  final String? customUrl;

  /// A download or install runs: no check or second install until it ends.
  bool get busy =>
      state == 'downloading' || state == 'verifying' || state == 'installing';

  /// A seamless A/B update finished writing the inactive slot and waits for reboot.
  bool get rebootRequired => state == 'reboot_required';

  Map<String, Object?> toJson() => {
    'supported': true,
    'currentVersion': current,
    'availableVersion': available ? latest : null,
    'availableNotes': available ? notes : null,
    'releaseUrl': url,
    'state': state,
    'progress': progress,
    'lastError': error,
    'checkError': checkError,
    'checked': checked,
    if (rebootMode != null) 'rebootMode': rebootMode,
    if (customUrl != null) 'customUrl': customUrl,
  };
}

/// A newer image the device moves to by hand, because its updater cannot
/// install it: the Echo Dot's LineageOS 18.1 image on a Dot that runs the
/// CM14.1 one, where the move needs an erased data partition.
@immutable
class ImageSuccessor {
  const ImageSuccessor({
    required this.repository,
    required this.device,
    required this.guide,
  });

  /// The new image's repository, as owner/name.
  final String repository;

  /// The device's codename (`ro.product.device`). Each device has releases
  /// of its own in the repository, tagged with its codename and a dash.
  final String device;

  /// How to move to the new image.
  final String guide;

  Uri get releasesUrl => Uri.parse(
    'https://api.github.com/repos/$repository/releases?per_page=100',
  );
}

/// The image's own updater, which checks the image's releases, downloads
/// and installs them. SystemUpdateManager turns it into the remote admin's
/// update rows and the Home Assistant Firmware entity, so another updater
/// plugs in here without touching either.
abstract interface class SystemUpdateSource {
  /// What the Firmware entity calls the image.
  String get title;

  /// The image's source code on GitHub or elsewhere.
  String get repository;

  /// Optional reboot mode: single, dual or seamless.
  String? get rebootMode => null;

  /// Whether the updater accepts a custom offline OTA feed URL.
  bool get supportsCustomUrl => false;

  /// The image this one moves to by hand, or null when its updater has the
  /// newest image.
  ImageSuccessor? get successor;

  /// The updater's status, or null when it did not answer.
  Future<SystemUpdateStatus?> status();

  /// Starts a check for a newer release. The status says when it ends.
  Future<void> check();

  /// Starts downloading and installing the newer release. False when the
  /// updater refused.
  Future<bool> install();

  /// Reboots to finish switching slots on seamless A/B ROM updaters.
  Future<bool> completeReboot() async => false;

  /// Points the ROM updater at a custom release feed URL, or clears it with "".
  Future<bool> setCustomUrl(String url) async => false;

  /// Calls [onChanged] whenever the updater reports a change of its own.
  void listen(VoidCallback onChanged);
}

/// The updater of a Kiosk Satellite Edition ROM or a custom ROM implementing
/// `IRomUpdateService`, reached through SystemUpdateBridge.kt.
abstract class RomSystemUpdateSource implements SystemUpdateSource {
  static const _channel = MethodChannel('kiosk_satellite/system_update');

  static const image = 'jxlarrea/lineageos-echo-kiosk-satellite';

  /// The ROM's updater, read from its property or service on any device:
  /// `biscuit` (`ro.biscuit.ota`), `echo` (`ro.echo.ota`), `rom` or null.
  static Future<String?> detect() => _channel.invokeMethod<String>('updater');

  /// Metadata about the active ROM updater from `SystemUpdateBridge.kt`.
  static Future<Map<String, Object?>?> readConfig() =>
      _channel.invokeMapMethod<String, Object?>('config');

  @override
  String? get rebootMode => null;

  @override
  bool get supportsCustomUrl => false;

  @override
  Future<SystemUpdateStatus?> status() async {
    final raw = await _channel.invokeMethod<String>('status');
    if (raw == null || raw.isEmpty) return null;
    return SystemUpdateStatus.fromJson(
      (jsonDecode(raw) as Map).cast<String, Object?>(),
    );
  }

  @override
  Future<void> check() => _channel.invokeMethod<bool>('check');

  @override
  Future<bool> install() async =>
      await _channel.invokeMethod<bool>('install') ?? false;

  @override
  Future<bool> completeReboot() async =>
      await _channel.invokeMethod<bool>('completeReboot') ?? false;

  @override
  Future<bool> setCustomUrl(String url) async =>
      await _channel.invokeMethod<bool>('setCustomUrl', {'url': url}) ?? false;

  @override
  void listen(VoidCallback onChanged) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') onChanged();
      return null;
    });
  }
}

/// Human-readable Echo model name for a Kiosk Satellite Edition codename.
String? echoDeviceModel(String? codename) => switch (codename) {
  'radar' => 'Echo (2nd gen)',
  'biscuit' => 'Echo Dot (2nd gen)',
  'donut' => 'Echo Dot (3rd gen)',
  'cannoli' => 'Echo Dot (5th gen)',
  'checkers' => 'Echo Show 5 (1st gen)',
  'cronos' => 'Echo Show 5 (2nd gen)',
  'crown' => 'Echo Show 8 (1st gen)',
  'athena' => 'Echo Show 8 (2nd gen)',
  _ => null,
};

String _formatRomTitle(String base, String? model) {
  if (model == null || model.isEmpty) return base;
  if (base.toLowerCase().contains(model.toLowerCase())) return base;
  if (!model.contains('(')) return '$base ($model)';
  if (!base.toLowerCase().contains(' for ')) return '$base for $model';
  return '$base, $model';
}

/// BiscuitService, inside the Echo Dot image's system_server. It installs
/// the newest release through TWRP, rebooting twice. Both Dot images have
/// it (`ro.biscuit.ota`), each reading the releases of its own repository.
class BiscuitSystemUpdateSource extends RomSystemUpdateSource {
  BiscuitSystemUpdateSource({
    required this.sdkInt,
    required this.device,
    this.romName,
    this.deviceModel,
  });

  /// The CM14.1 image, which gets no more releases.
  static const _cm14Image = 'jxlarrea/lineageos-biscuit-kiosk-satellite';

  static const guide =
      'https://github.com/${RomSystemUpdateSource.image}/blob/main/docs/'
      'echo-dot.md#moving-from-the-cm141-image';

  /// Android 7.1 on the CM14.1 image, Android 11 on the new one.
  final int sdkInt;
  final String device;
  final String? romName;
  final String? deviceModel;

  bool get _cm14 => sdkInt < 30;

  @override
  String get title {
    final base = (romName != null && romName!.trim().isNotEmpty)
        ? romName!.trim()
        : (_cm14
              ? 'CyanogenMod 14.1 Kiosk Satellite Edition'
              : 'LineageOS 18.1 Kiosk Satellite Edition');
    final model = (deviceModel != null && deviceModel!.trim().isNotEmpty)
        ? deviceModel!.trim()
        : echoDeviceModel(device);
    return _formatRomTitle(base, model);
  }

  @override
  String get repository =>
      'https://github.com/${_cm14 ? _cm14Image : RomSystemUpdateSource.image}';

  @override
  ImageSuccessor? get successor => _cm14
      ? ImageSuccessor(
          repository: RomSystemUpdateSource.image,
          device: device,
          guide: guide,
        )
      : null;
}

/// EchoService, the Echo Show images' updater (`ro.echo.ota`). It reads
/// only the releases tagged with the Show's codename.
class EchoSystemUpdateSource extends RomSystemUpdateSource {
  EchoSystemUpdateSource({
    this.device,
    this.romName,
    this.deviceModel,
  });

  final String? device;
  final String? romName;
  final String? deviceModel;

  @override
  String get title {
    final base = (romName != null && romName!.trim().isNotEmpty)
        ? romName!.trim()
        : 'LineageOS 18.1 Kiosk Satellite Edition';
    final model = (deviceModel != null && deviceModel!.trim().isNotEmpty)
        ? deviceModel!.trim()
        : echoDeviceModel(device);
    return _formatRomTitle(base, model);
  }

  @override
  String get repository => 'https://github.com/${RomSystemUpdateSource.image}';

  @override
  ImageSuccessor? get successor => null;
}

/// Third-party custom ROM updater implementing `me.jxl.kiosk.rom.IRomUpdateService`.
class CustomRomSystemUpdateSource extends RomSystemUpdateSource {
  CustomRomSystemUpdateSource({
    String? title,
    String? deviceModel,
    String? repository,
    this.configuredRebootMode,
    this.customUrlSupported = false,
  }) : title = _formatRomTitle(
         (title != null && title.trim().isNotEmpty)
             ? title.trim()
             : 'Custom ROM',
         deviceModel?.trim(),
       ),
       repository = repository?.trim() ?? '';

  static Future<CustomRomSystemUpdateSource> fromChannel() async {
    final cfg = await RomSystemUpdateSource.readConfig();
    return CustomRomSystemUpdateSource(
      title: cfg?['name'] as String?,
      deviceModel: cfg?['device'] as String?,
      repository: cfg?['repository'] as String?,
      configuredRebootMode: cfg?['rebootMode'] as String?,
      customUrlSupported: cfg?['supportsCustomUrl'] == true,
    );
  }

  @override
  final String title;

  @override
  final String repository;

  final String? configuredRebootMode;
  final bool customUrlSupported;

  @override
  String? get rebootMode => configuredRebootMode;

  @override
  bool get supportsCustomUrl => customUrlSupported;

  @override
  ImageSuccessor? get successor => null;
}
