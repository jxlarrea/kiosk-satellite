import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/logging.dart';
import '../../core/rom_profile.dart';
import 'definitions.dart' as defs;
import 'echo_image_settings.dart';
import 'settings_manager.dart';

/// Applies hardware defaults, equalizer presets, pinned settings, hidden keys
/// and hardware privacy switch state declared by a custom ROM
/// (`/system/etc/kiosk-satellite/rom.json` and `ro.kiosk_satellite.*`).
///
/// Security and credential settings are blocked so a ROM manifest can only
/// configure hardware and UI behavior, never passwords, tokens or PINs.
class RomSettings {
  RomSettings(
    this._settings,
    this._bus,
    this._log, {
    Future<RomProfileData> Function()? profileReader,
  }) : _profileReader = profileReader ?? RomChannel.readProfile;

  final SettingsManager _settings;
  final EventBus _bus;
  final Logger _log;
  final Future<RomProfileData> Function() _profileReader;

  static const defaultsMarkerPrefix = 'rom.defaults.';
  static const equalizerMarkerPrefix = 'rom.equalizer.';
  static const gainResetMarkerPrefix = 'rom.gain_reset.';

  /// Exact keys and prefixes a ROM manifest is never allowed to set, pin or hide.
  static const _blockedKeys = {
    'ha.url',
    'ha.token',
    'remote.password',
    'remote.enabled',
    'kiosk.pin',
    'lockdown.pin',
    'sendspin.ma_url',
    'sendspin.ma_token',
    'immich.url',
    'immich.api_key',
    'ground_control.url',
    'ground_control.api_key',
    'update.source',
    'update.custom_url',
  };

  static const _blockedPrefixes = ['users.', 'tls.', 'fleet.'];

  static bool isAllowedKey(String key) {
    if (_blockedKeys.contains(key)) return false;
    for (final prefix in _blockedPrefixes) {
      if (key.startsWith(prefix)) return false;
    }
    return _byKey.containsKey(key);
  }

  static final Map<String, defs.SettingDef<Object>> _byKey = {
    for (final def in defs.allSettings) def.key: def,
  };

  RomProfileData? _loaded;
  final Map<defs.SettingDef<Object>, Object> _pinned = {};
  StreamSubscription<SettingChanged>? _sub;
  VoidCallback? _privacyListener;

  Future<RomProfileData> _profile() async => _loaded ??= await _profileReader();

  String _markerSuffix(RomProfileData profile) {
    final raw = profile.id ?? profile.rom?.name ?? 'custom';
    final cleaned = raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]'), '_');
    return cleaned.isEmpty ? 'custom' : cleaned;
  }

  /// Apply first-run defaults before provisioning and before managers read
  /// their settings.
  Future<void> applyDefaults() async {
    final profile = await _profile();
    if (!profile.present || profile.defaults.isEmpty) return;
    final marker = '$defaultsMarkerPrefix${_markerSuffix(profile)}';
    if (!_settings.firstRun || _settings.internal(marker).isNotEmpty) return;
    var applied = 0;
    for (final entry in profile.defaults.entries) {
      final resolved = _resolve(entry.key, entry.value);
      if (resolved == null) continue;
      await _settings.set(resolved.$1, resolved.$2, source: 'ROM default');
      applied++;
    }
    if (applied > 0) {
      await _settings.setInternal(marker, '1');
      _log.info('settings', 'applied $applied ROM default setting(s)');
    }
  }

  /// Apply equalizer preset, microphone base gain, battery-less visibility,
  /// hidden keys, pinned values and hardware privacy switch tracking.
  Future<void> init() async {
    final profile = await _profile();
    final suffix = _markerSuffix(profile);

    if (profile.present) {
      await _applyEqualizerPreset(profile, suffix);
      await _applyMicBaseGain(profile, suffix);

      if (profile.hardware.hasBattery == false) {
        for (final def in defs.allSettings) {
          if (def.category == 'Device' && def.subpage == 'Battery Saver Mode') {
            defs.deviceHiddenKeys.add(def.key);
          }
        }
        _pinned[defs.batterySaverEnabled] = false;
      }

      for (final key in profile.hidden) {
        if (!isAllowedKey(key)) {
          _log.warn('settings', 'ignoring blocked or unknown ROM hidden key: $key');
          continue;
        }
        defs.deviceHiddenKeys.add(key);
      }

      for (final entry in profile.pinned.entries) {
        final resolved = _resolve(entry.key, entry.value);
        if (resolved == null) continue;
        _pinned[resolved.$1] = resolved.$2;
      }

      for (final entry in _pinned.entries) {
        defs.devicePinnedKeys.add(entry.key.key);
        await _pin(entry.key, entry.value);
      }
    }

    await RomChannel.readPrivacyState();
    await _syncPrivacyState(RomChannel.privacy.value);
    _privacyListener = () {
      unawaited(_syncPrivacyState(RomChannel.privacy.value));
    };
    RomChannel.privacy.addListener(_privacyListener!);

    _sub = _bus.on<SettingChanged>().listen((e) {
      for (final entry in _pinned.entries) {
        if (entry.key.key == e.key) {
          unawaited(_pin(entry.key, entry.value));
        }
      }
      if (e.key == defs.voiceMute.key) {
        final priv = RomChannel.privacy.value;
        if (priv.micHardwareLocked && priv.micMuted && e.value != true) {
          unawaited(_pin(defs.voiceMute, true));
        }
      }
    });
  }

  Future<void> _applyEqualizerPreset(
    RomProfileData profile,
    String suffix,
  ) async {
    if (profile.equalizerPreset.isEmpty) return;
    final marker = '$equalizerMarkerPrefix$suffix';
    if (_settings.internal(marker).isNotEmpty) return;
    final untouched =
        !_settings.get(defs.equalizerEnabled) &&
        defs.equalizerBands.every((band) => _settings.get(band) == 0);
    if (untouched) {
      for (final entry in profile.equalizerPreset.entries) {
        final resolved = _resolve(entry.key, entry.value);
        if (resolved == null) continue;
        await _settings.set(resolved.$1, resolved.$2, source: 'ROM preset');
      }
      _log.info('settings', 'applied ROM speaker equalizer preset ($suffix)');
    }
    await _settings.setInternal(marker, '1');
  }

  Future<void> _applyMicBaseGain(RomProfileData profile, String suffix) async {
    // EchoImageSettings sets base gain on Echo images; do not reset twice.
    if (profile.id == 'biscuit' || profile.id == 'echo') return;
    final baseGain = profile.hardware.micBaseGainDb;
    if (baseGain == null || baseGain == 0) return;
    EchoImageSettings.micGainBaseDb = baseGain;
    final marker = '$gainResetMarkerPrefix$suffix';
    if (_settings.internal(marker).isEmpty) {
      if (_settings.get(defs.micGainDb) != 0) {
        _log.info(
          'settings',
          '${defs.micGainDb.key} reset to 0 dB once for ROM base gain '
              '($baseGain dB)',
        );
        await _settings.set(defs.micGainDb, 0, source: 'ROM profile');
      }
      await _settings.setInternal(marker, '1');
    }
  }

  Future<void> _syncPrivacyState(RomPrivacyInfo state) async {
    if (state.micHardwareLocked && state.micMuted) {
      if (!_settings.get(defs.voiceMute)) {
        _log.info('settings', 'hardware microphone switch is muted');
        await _settings.set(defs.voiceMute, true, source: 'ROM privacy switch');
      }
    }
  }

  (defs.SettingDef<Object>, Object)? _resolve(String key, Object? raw) {
    if (!isAllowedKey(key)) {
      _log.warn('settings', 'ignoring blocked or unknown ROM setting key: $key');
      return null;
    }
    final def = _byKey[key]!;
    final coerced = _coerce(def, raw);
    if (coerced == null) {
      _log.warn('settings', 'invalid ROM value $raw for $key');
      return null;
    }
    return (def, coerced);
  }

  Object? _coerce(defs.SettingDef<Object> def, Object? raw) {
    if (raw == null) return null;
    switch (def.type) {
      case defs.SettingType.boolean:
        if (raw is bool) return raw;
        if (raw is String) {
          if (raw == 'true' || raw == '1') return true;
          if (raw == 'false' || raw == '0') return false;
        }
        return null;
      case defs.SettingType.number:
        final num? n = raw is num
            ? raw
            : raw is String
            ? num.tryParse(raw.trim())
            : null;
        if (n == null || !n.isFinite) return null;
        var clamped = n;
        if (def.min != null && clamped < def.min!) clamped = def.min!;
        if (def.max != null && clamped > def.max!) clamped = def.max!;
        return def.defaultValue is int ? clamped.round() : clamped;
      case defs.SettingType.select:
        final s = '$raw';
        if (def.options != null && !def.options!.contains(s)) return null;
        return s;
      case defs.SettingType.string:
        return raw is String ? raw : '$raw';
      case defs.SettingType.password:
        return null;
    }
  }

  Future<void> _pin(defs.SettingDef<Object> def, Object value) async {
    if (_settings.get(def) == value) return;
    _log.info('settings', '${def.key} is pinned to $value by ROM profile');
    await _settings.set(def, value, source: 'ROM profile');
  }

  Future<void> dispose() async {
    if (_privacyListener != null) {
      RomChannel.privacy.removeListener(_privacyListener!);
      _privacyListener = null;
    }
    await _sub?.cancel();
  }
}
