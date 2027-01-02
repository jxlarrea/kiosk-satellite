import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../managers/settings/definitions.dart' as defs;
import '../managers/settings/settings_manager.dart';
import 'command_registry.dart';
import 'events.dart';
import 'user_authorities.dart';

class ClientTlsMaterial {
  ClientTlsMaterial(Map<Object?, Object?> data)
    : certificate = data['certificate'] as String,
      privateKey = data['privateKey'] as String,
      subject = (data['subject'] as String? ?? '').trim(),
      issuer = (data['issuer'] as String? ?? '').trim(),
      expires = DateTime.fromMillisecondsSinceEpoch(
        (data['notAfter'] as num).toInt(),
        isUtc: true,
      ),
      notBefore = DateTime.fromMillisecondsSinceEpoch(
        (data['notBefore'] as num? ?? 0).toInt(),
        isUtc: true,
      );

  final String certificate;
  final String privateKey;
  final String subject;
  final String issuer;
  final DateTime expires;
  final DateTime notBefore;

  static const expiringSoonWindow = Duration(days: 3);

  Uint8List get der => base64Decode(
    certificate
        .split('-----BEGIN CERTIFICATE-----')[1]
        .split('-----END CERTIFICATE-----')[0]
        .replaceAll(RegExp(r'\s'), ''),
  );

  String get fingerprint => sha256.convert(der).toString();

  bool get expired => !expires.isAfter(DateTime.now());

  bool get expiringSoon =>
      !expired && !expires.isAfter(DateTime.now().add(expiringSoonWindow));

  Map<String, Object?> get publicInfo => {
    'configured': true,
    'subject': subject,
    'issuer': issuer,
    'fingerprint': fingerprint,
    'expires': expires.toIso8601String(),
    'expired': expired,
    'expiringSoon': expiringSoon,
  };

  Map<String, String> get fleetPayload => {
    'certificate': certificate,
    'privateKey': privateKey,
    'fingerprint': fingerprint,
  };

  SecurityContext buildSecurityContext(List<Uint8List> userAuthorityPems) {
    final context = SecurityContext(withTrustedRoots: true)
      ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2;
    for (final pem in userAuthorityPems) {
      try {
        context.setTrustedCertificatesBytes(pem);
      } on TlsException catch (_) {}
    }
    context
      ..useCertificateChainBytes(utf8.encode(certificate))
      ..usePrivateKeyBytes(utf8.encode(privateKey));
    return context;
  }
}

/// Outbound mTLS client certificate used for Home Assistant and optional
/// companion hosts behind the same reverse proxy. Private keys stay in
/// native Keystore-encrypted storage and never enter SharedPreferences or
/// backup exports.
class HaClientIdentity {
  HaClientIdentity(this.settings);

  final SettingsManager settings;
  static const channel = MethodChannel('kiosk_satellite/tls');

  ClientTlsMaterial? _material;
  SecurityContext? _securityContext;
  Future<void>? _operations;
  StreamSubscription<SettingChanged>? _settingsSub;
  bool _loaded = false;

  bool get configured => _material != null;
  bool get isEnabled =>
      _material != null &&
      (!settings.isInitialized || settings.get(defs.haMtlsEnabled));
  bool get isExpired => _material?.expired ?? false;
  bool get isExpiringSoon => _material?.expiringSoon ?? false;
  String? get subject => _material?.subject;
  String? get fingerprint => _material?.fingerprint;
  ClientTlsMaterial? get current => _material;

  Map<String, Object?> get currentPublicInfo => {
    ...(_material?.publicInfo ?? const {'configured': false}),
    'enabled': settings.isInitialized
        ? settings.get(defs.haMtlsEnabled)
        : false,
    'useForHa': settings.isInitialized
        ? settings.get(defs.haMtlsUseForHa)
        : true,
    'additionalHosts': settings.isInitialized
        ? settings.get(defs.haMtlsHosts)
        : '',
  };

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = (_operations ?? Future<void>.value()).then((_) => action());
    _operations = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  void attachSettingsListener() {
    if (_settingsSub != null) return;
    _settingsSub = settings.bus.on<SettingChanged>().listen((e) {
      if (e.key == defs.haUrl.key ||
          e.key == defs.haMtlsEnabled.key ||
          e.key == defs.haMtlsUseForHa.key ||
          e.key == defs.haMtlsHosts.key ||
          e.key == defs.ignoreSslErrors.key) {
        unawaited(_syncNativeHosts());
      }
    });
  }

  void dispose() {
    _settingsSub?.cancel();
    _settingsSub = null;
  }

  Future<void> _syncNativeHosts() async {
    if (!settings.isInitialized) return;
    final enabled = settings.get(defs.haMtlsEnabled);
    final useForHa = enabled && settings.get(defs.haMtlsUseForHa);
    final haHost = useForHa
        ? (Uri.tryParse(settings.get(defs.haUrl).trim())?.host ?? '')
        : '';
    final extra = enabled
        ? defs.parseMtlsHosts(settings.get(defs.haMtlsHosts))
        : const <String>[];
    final ignoreSsl = settings.get(defs.ignoreSslErrors);
    try {
      await channel.invokeMethod<void>('syncClientHosts', {
        'haHost': haHost,
        'extraHosts': extra,
        'ignoreSslErrors': ignoreSsl,
      });
    } catch (_) {}
  }

  /// Whether [host] should receive the configured mTLS client certificate.
  bool allowsHost(String host) {
    if (!isEnabled || !settings.isInitialized) return false;
    final normalized = host.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    if (settings.get(defs.haMtlsUseForHa)) {
      final haHost =
          Uri.tryParse(settings.get(defs.haUrl).trim())?.host.toLowerCase() ??
          '';
      if (haHost.isNotEmpty && normalized == haHost) return true;
    }
    for (final pattern in defs.parseMtlsHosts(settings.get(defs.haMtlsHosts))) {
      if (matchesMtlsHostPattern(normalized, pattern)) return true;
    }
    return false;
  }

  static bool matchesMtlsHostPattern(String host, String pattern) {
    final h = host.trim().toLowerCase();
    final p = pattern.trim().toLowerCase();
    if (h.isEmpty || p.isEmpty) return false;
    if (p.startsWith('*.')) {
      final suffix = p.substring(1); // '.example.com'
      return h.length > suffix.length && h.endsWith(suffix);
    }
    return h == p;
  }

  /// Live [SecurityContext] for [host], or null when [host] does not use mTLS.
  SecurityContext? contextForHost(String host) {
    if (!allowsHost(host)) return null;
    return _securityContext;
  }

  void _applyLoaded(Map<Object?, Object?>? data) {
    final reason = data?['unreadable'];
    if (reason is String) {
      settings.log.warn(
        'tls',
        'The stored Home Assistant client certificate could not be read '
            'because $reason. It was moved to ha-client-tls.unreadable. '
            'Import your client certificate again to reconnect over mTLS',
      );
    }
    if (data == null || data['configured'] != true) {
      _material = null;
      _securityContext = null;
      return;
    }
    final material = ClientTlsMaterial(data);
    _material = material;
    _securityContext = material.buildSecurityContext(loadedUserAuthorityPems);
  }

  @visibleForTesting
  void setForTesting(ClientTlsMaterial? material) {
    _loaded = true;
    _material = material;
    _securityContext = material?.buildSecurityContext(loadedUserAuthorityPems);
  }

  /// Rebuilds the cached [SecurityContext] when trusted CA authorities change.
  void rebuildSecurityContext() {
    _securityContext = _material?.buildSecurityContext(loadedUserAuthorityPems);
  }

  Future<Map<String, Object?>> load() => _serial(() async {
    attachSettingsListener();
    if (_loaded) return currentPublicInfo;
    try {
      final data = await channel.invokeMapMethod<Object?, Object?>(
        'loadClient',
      );
      _applyLoaded(data);
      _loaded = true;
      if (_material != null &&
          settings.isInitialized &&
          !settings.hasStoredValue(defs.haMtlsEnabled)) {
        await settings.set(defs.haMtlsEnabled, true);
      }
    } on MissingPluginException {
      _loaded = true;
    } catch (e) {
      settings.log.warn('tls', 'could not load client certificate: $e');
      _loaded = true;
    }
    unawaited(_syncNativeHosts());
    return currentPublicInfo;
  });

  Future<Map<String, Object?>> import(Map<String, Object?> params) =>
      _serial(() async {
        attachSettingsListener();
        final wasConfigured = _material != null;
        final data = await channel.invokeMapMethod<Object?, Object?>(
          'importClient',
          params,
        );
        _applyLoaded(data);
        _loaded = true;
        if (!wasConfigured &&
            _material != null &&
            settings.isInitialized &&
            !settings.get(defs.haMtlsEnabled)) {
          await settings.set(defs.haMtlsEnabled, true);
        }
        await _syncNativeHosts();
        settings.bus.publish(const HaClientIdentityChanged());
        return currentPublicInfo;
      });

  Future<Map<String, Object?>> remove() => _serial(() async {
    attachSettingsListener();
    await channel.invokeMapMethod<Object?, Object?>('removeClient');
    _applyLoaded(null);
    _loaded = true;
    settings.bus.publish(const HaClientIdentityChanged());
    return currentPublicInfo;
  });

  /// Probes [uri] through native Conscrypt when an HTTPS request closed early
  /// (such as TLS 1.3 post-handshake `certificate_required` alerts that
  /// BoringSSL surfaces to `dart:io` as an early EOF) and returns a canonical
  /// client-certificate error code when the server requested and rejected
  /// client authentication.
  Future<String?> probeServerClientAuth(Uri uri) async {
    if (uri.scheme != 'https' || uri.host.isEmpty) return null;
    final presentCert = allowsHost(uri.host);
    try {
      final data = await channel.invokeMapMethod<Object?, Object?>(
        'probeClientAuth',
        {
          'host': uri.host,
          'port': (uri.hasPort && uri.port > 0) ? uri.port : 443,
          'presentCert': presentCert,
        },
      );
      if (data?['clientCertRequested'] == true &&
          data?['rejected'] == true) {
        if (!presentCert || !configured) return 'client certificate required';
        return isExpired
            ? 'client certificate expired'
            : 'client certificate rejected';
      }
    } catch (_) {}
    return null;
  }

  /// Material sent over Fleet Sync when a profile enables `ha.client_cert`.
  Map<String, Object?> exportForFleet() =>
      _material?.fleetPayload ?? const {'configured': false};

  /// Applies client certificate material pushed by the Fleet Sync leader.
  /// Returns true when the local client certificate changed.
  Future<bool> applyFromFleet(Object? payload) async {
    if (payload is! Map) return false;
    final configuredInPayload =
        payload['configured'] != false &&
        payload['certificate'] is String &&
        (payload['certificate'] as String).trim().isNotEmpty &&
        payload['privateKey'] is String &&
        (payload['privateKey'] as String).trim().isNotEmpty;
    if (!configuredInPayload) {
      if (_material == null) return false;
      await remove();
      return true;
    }
    final incomingFp = '${payload['fingerprint'] ?? ''}'.trim();
    if (incomingFp.isNotEmpty && _material?.fingerprint == incomingFp) {
      return false;
    }
    await import({
      'certificate': payload['certificate'],
      'privateKey': payload['privateKey'],
      'allowExpired': true,
    });
    return true;
  }

  void registerCommands() {
    final commands = settings.commands;
    commands
      ..register(
        Command(
          name: 'haClientCertificate',
          description:
              'Home Assistant mTLS client certificate status and metadata.',
          quiet: true,
          handler: (_) async => CommandResult.ok(await load()),
        ),
      )
      ..register(
        Command(
          name: 'importHaClientCertificate',
          description:
              'Import a PKCS#12 (.p12/.pfx) or PEM client certificate for '
              'Home Assistant mTLS.',
          quiet: true,
          secretParams: const {
            'pkcs12',
            'password',
            'certificate',
            'privateKey',
          },
          handler: (p) async {
            try {
              final info = await import(p);
              return CommandResult.ok(info);
            } on PlatformException catch (e) {
              return CommandResult.fail(
                e.message ?? 'Certificate operation failed.',
              );
            } catch (e) {
              return CommandResult.fail('$e');
            }
          },
        ),
      )
      ..register(
        Command(
          name: 'removeHaClientCertificate',
          description: 'Remove the Home Assistant mTLS client certificate.',
          quiet: true,
          handler: (_) async {
            try {
              return CommandResult.ok(await remove());
            } on PlatformException catch (e) {
              return CommandResult.fail(
                e.message ?? 'Certificate operation failed.',
              );
            } catch (e) {
              return CommandResult.fail('$e');
            }
          },
        ),
      );
  }
}
