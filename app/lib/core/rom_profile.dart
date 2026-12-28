import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Metadata declared by a custom ROM in `/system/etc/kiosk-satellite/rom.json`
/// or `ro.kiosk_satellite.rom.*` properties (RomProfile.kt).
@immutable
class RomIdentityInfo {
  const RomIdentityInfo({
    this.id,
    this.name,
    this.device,
    this.version,
    this.buildDate,
    this.maintainer,
    this.maintainerUrl,
    this.website,
    this.repository,
    this.guideUrl,
    this.license,
  });

  factory RomIdentityInfo.fromJson(Map<String, Object?> json) {
    String? s(String key) {
      final v = json[key];
      if (v is! String) return null;
      final t = v.trim();
      return t.isEmpty ? null : t;
    }

    return RomIdentityInfo(
      id: s('id'),
      name: s('name'),
      device: s('device') ?? s('model'),
      version: s('version'),
      buildDate: s('buildDate'),
      maintainer: s('maintainer'),
      maintainerUrl: s('maintainerUrl'),
      website: s('website'),
      repository: s('repository'),
      guideUrl: s('guideUrl'),
      license: s('license'),
    );
  }

  final String? id;
  final String? name;
  final String? device;
  final String? version;
  final String? buildDate;
  final String? maintainer;
  final String? maintainerUrl;
  final String? website;
  final String? repository;
  final String? guideUrl;
  final String? license;

  bool get hasAny =>
      name != null ||
      device != null ||
      version != null ||
      buildDate != null ||
      maintainer != null ||
      website != null ||
      repository != null ||
      guideUrl != null ||
      license != null;

  Map<String, Object?> toJson() => {
    if (id != null) 'id': id,
    if (name != null) 'name': name,
    if (device != null) 'device': device,
    if (version != null) 'version': version,
    if (buildDate != null) 'buildDate': buildDate,
    if (maintainer != null) 'maintainer': maintainer,
    if (maintainerUrl != null) 'maintainerUrl': maintainerUrl,
    if (website != null) 'website': website,
    if (repository != null) 'repository': repository,
    if (guideUrl != null) 'guideUrl': guideUrl,
    if (license != null) 'license': license,
  };
}

/// Hardware capabilities and quirks declared by a custom ROM.
@immutable
class RomHardwareInfo {
  const RomHardwareInfo({
    this.headless,
    this.hasBattery,
    this.brightnessMin,
    this.brightnessMax,
    this.disableImpeller,
    this.legacyWebView,
    this.hybridPluginOverlays,
    this.platformVideoFirst,
    this.fixedMicCapture,
    this.micBaseGainDb,
  });

  factory RomHardwareInfo.fromJson(Map<String, Object?> json) =>
      RomHardwareInfo(
        headless: json['headless'] as bool?,
        hasBattery: json['hasBattery'] as bool?,
        brightnessMin: (json['brightnessMin'] as num?)?.toInt(),
        brightnessMax: (json['brightnessMax'] as num?)?.toInt(),
        disableImpeller: json['disableImpeller'] as bool?,
        legacyWebView: json['legacyWebView'] as bool?,
        hybridPluginOverlays: json['hybridPluginOverlays'] as bool?,
        platformVideoFirst: json['platformVideoFirst'] as bool?,
        fixedMicCapture: json['fixedMicCapture'] as bool?,
        micBaseGainDb: json['micBaseGainDb'] as num?,
      );

  final bool? headless;
  final bool? hasBattery;
  final int? brightnessMin;
  final int? brightnessMax;
  final bool? disableImpeller;
  final bool? legacyWebView;
  final bool? hybridPluginOverlays;
  final bool? platformVideoFirst;
  final bool? fixedMicCapture;
  final num? micBaseGainDb;
}

/// Live state of physical privacy switches and camera shutters reported by a
/// custom ROM over `me.jxl.kiosk_satellite.rom.PRIVACY_STATE_CHANGED`.
@immutable
class RomPrivacyInfo {
  const RomPrivacyInfo({
    this.micMuted = false,
    this.micHardwareLocked = false,
    this.cameraBlocked = false,
  });

  factory RomPrivacyInfo.fromJson(Map<String, Object?> json) => RomPrivacyInfo(
    micMuted: json['micMuted'] == true,
    micHardwareLocked: json['micHardwareLocked'] == true,
    cameraBlocked: json['cameraBlocked'] == true,
  );

  final bool micMuted;
  final bool micHardwareLocked;
  final bool cameraBlocked;

  Map<String, Object?> toJson() => {
    'micMuted': micMuted,
    'micHardwareLocked': micHardwareLocked,
    'cameraBlocked': cameraBlocked,
  };

  @override
  bool operator ==(Object other) =>
      other is RomPrivacyInfo &&
      other.micMuted == micMuted &&
      other.micHardwareLocked == micHardwareLocked &&
      other.cameraBlocked == cameraBlocked;

  @override
  int get hashCode => Object.hash(micMuted, micHardwareLocked, cameraBlocked);
}

/// Complete parsed ROM profile delivered by `RomBridge` on Android.
@immutable
class RomProfileData {
  const RomProfileData({
    this.present = false,
    this.id,
    this.rom,
    this.hardware = const RomHardwareInfo(),
    this.defaults = const {},
    this.equalizerPreset = const {},
    this.pinned = const {},
    this.hidden = const [],
  });

  factory RomProfileData.fromJson(Map<String, Object?> json) {
    Map<String, Object?> mapOf(String key) {
      final raw = json[key];
      return raw is Map ? raw.cast<String, Object?>() : const {};
    }

    final romRaw = json['rom'];
    final rom = romRaw is Map
        ? RomIdentityInfo.fromJson(romRaw.cast<String, Object?>())
        : null;
    final idRaw = json['id'];
    final hiddenRaw = json['hidden'];
    return RomProfileData(
      present: json['present'] == true,
      id: idRaw is String && idRaw.trim().isNotEmpty ? idRaw.trim() : rom?.id,
      rom: rom != null && rom.hasAny ? rom : null,
      hardware: RomHardwareInfo.fromJson(mapOf('hardware')),
      defaults: mapOf('defaults'),
      equalizerPreset: mapOf('equalizerPreset'),
      pinned: mapOf('pinned'),
      hidden: hiddenRaw is List
          ? [
              for (final item in hiddenRaw)
                if ('$item'.trim().isNotEmpty) '$item'.trim(),
            ]
          : const [],
    );
  }

  static const empty = RomProfileData();

  final bool present;
  final String? id;
  final RomIdentityInfo? rom;
  final RomHardwareInfo hardware;
  final Map<String, Object?> defaults;
  final Map<String, Object?> equalizerPreset;
  final Map<String, Object?> pinned;
  final List<String> hidden;
}

/// Dart bridge to `RomBridge` (`kiosk_satellite/rom`).
abstract final class RomChannel {
  static const _channel = MethodChannel('kiosk_satellite/rom');

  static final privacy = ValueNotifier<RomPrivacyInfo>(const RomPrivacyInfo());
  static bool _listening = false;

  static void ensureListening() {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'privacyChanged' && call.arguments is Map) {
        privacy.value = RomPrivacyInfo.fromJson(
          (call.arguments as Map).cast<String, Object?>(),
        );
      }
      return null;
    });
  }

  static Future<RomProfileData> readProfile() async {
    ensureListening();
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>('profile');
      if (raw == null) return RomProfileData.empty;
      return RomProfileData.fromJson(raw);
    } catch (_) {
      return RomProfileData.empty;
    }
  }

  static Future<RomPrivacyInfo> readPrivacyState() async {
    ensureListening();
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'privacyState',
      );
      if (raw == null) return privacy.value;
      final state = RomPrivacyInfo.fromJson(raw);
      privacy.value = state;
      return state;
    } catch (_) {
      return privacy.value;
    }
  }

  static Future<bool> hasPermissionService() async {
    try {
      return await _channel.invokeMethod<bool>('hasPermissionService') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> grantPermissions(List<String> which) async {
    try {
      return await _channel.invokeMethod<bool>('grantPermissions', {
            'which': which,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @visibleForTesting
  static void resetForTests() {
    privacy.value = const RomPrivacyInfo();
    _listening = false;
  }
}
