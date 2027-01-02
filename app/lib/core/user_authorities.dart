import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'certificate_log.dart';
import 'command_registry.dart';
import 'event_bus.dart';
import 'events.dart';

/// User-installed and Kiosk Satellite-managed CA certificates, kept so
/// [HaHttpOverrides] and secondary [SecurityContext] instances (such as mTLS
/// client contexts) hot-reload added and removed private CAs without
/// restarting the app.
List<Uint8List> loadedUserAuthorityPems = const [];

/// Live default [SecurityContext] rebuilt cleanly on every
/// [trustUserAuthorities] refresh so both newly imported and removed CA
/// certificates take effect immediately across Dart HTTP and WebSockets.
SecurityContext? activeUserAuthoritiesContext;

/// Most recent CA status snapshot (`{deviceOwner, authorities}`).
Map<String, Object?> lastUserAuthoritiesStatus = const {
  'deviceOwner': false,
  'authorities': <Object>[],
};

/// Adds the certificate authorities installed in Android's security settings
/// or imported in Kiosk Satellite to [context], or rebuilds
/// [activeUserAuthoritiesContext] and updates [SecurityContext.defaultContext]
/// when [context] is null.
Future<int> trustUserAuthorities({
  MethodChannel channel = const MethodChannel('kiosk_satellite/tls'),
  SecurityContext? context,
}) async {
  final Map<String, Object?> reply;
  try {
    reply =
        await channel.invokeMapMethod<String, Object?>('userAuthorities') ??
        const {};
  } on Exception catch (e) {
    CertificateLog.warn(
      'could not read user-installed certificate authorities: $e',
    );
    return 0;
  }
  final error = reply['error'];
  if (error is String) {
    CertificateLog.warn(
      'could not read user-installed certificate authorities: $error',
    );
  }
  final authorities = (reply['authorities'] as List?) ?? const [];
  if (authorities.isEmpty && error == null) {
    CertificateLog.info('no user-installed certificate authorities');
  }
  final freshProcessContext = context == null
      ? SecurityContext(withTrustedRoots: true)
      : null;
  final target = context ?? SecurityContext.defaultContext;
  final kept = <Uint8List>[];
  var added = 0;
  for (final entry in authorities.whereType<Map>()) {
    final subject = entry['subject'] as String? ?? 'unknown subject';
    final notAfter = entry['notAfter'];
    final expires = notAfter is int
        ? DateTime.fromMillisecondsSinceEpoch(notAfter)
        : null;
    try {
      final pemBytes = Uint8List.fromList(
        utf8.encode(entry['pem'] as String? ?? ''),
      );
      freshProcessContext?.setTrustedCertificatesBytes(pemBytes);
      try {
        target.setTrustedCertificatesBytes(pemBytes);
      } on TlsException catch (_) {
        // SecurityContext.defaultContext throws when a certificate already
        // present from an earlier refresh is added a second time.
        if (context != null) rethrow;
      }
      kept.add(pemBytes);
      added++;
      CertificateLog.info(
        'trusting user-installed certificate authority $subject'
        '${expires == null ? '' : ', expires ${_date(expires)}'}'
        '${expires != null && expires.isBefore(DateTime.now()) ? ' (expired)' : ''}',
      );
    } on TlsException catch (e) {
      // One unreadable certificate must not keep the others out.
      CertificateLog.warn(
        'could not use certificate authority $subject: ${e.message}',
      );
    }
  }
  if (context == null) {
    loadedUserAuthorityPems = List<Uint8List>.unmodifiable(kept);
    activeUserAuthoritiesContext = freshProcessContext;
    lastUserAuthoritiesStatus = {
      'deviceOwner': reply['deviceOwner'] == true,
      'authorities': [
        for (final entry in authorities.whereType<Map>())
          _publicAuthorityEntry(entry),
      ],
    };
  }
  return added;
}

Map<String, Object?> _publicAuthorityEntry(Map<Object?, Object?> entry) => {
  'fingerprint': '${entry['fingerprint'] ?? ''}',
  'subject': '${entry['displayName'] ?? entry['subject'] ?? ''}',
  'issuer': '${entry['issuer'] ?? ''}',
  if (entry['expires'] != null) 'expires': '${entry['expires']}',
  'expired': entry['expired'] == true,
  'source': '${entry['source'] ?? 'app'}',
  'removable': entry['removable'] != false,
};

void registerUserAuthorityCommands({
  required CommandRegistry commands,
  required EventBus bus,
  required VoidCallback onAuthoritiesUpdated,
  MethodChannel channel = const MethodChannel('kiosk_satellite/tls'),
}) {
  commands
    ..register(
      Command(
        name: 'caCertificates',
        description: 'List trusted custom CA certificates on this device.',
        quiet: true,
        handler: (_) async {
          try {
            final reply =
                await channel.invokeMapMethod<String, Object?>(
                  'userAuthorities',
                ) ??
                const {};
            final authorities = (reply['authorities'] as List?) ?? const [];
            final status = <String, Object?>{
              'deviceOwner': reply['deviceOwner'] == true,
              'authorities': [
                for (final entry in authorities.whereType<Map>())
                  _publicAuthorityEntry(entry),
              ],
            };
            lastUserAuthoritiesStatus = status;
            return CommandResult.ok(status);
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
        name: 'importCaCertificate',
        description:
            'Import one or more PEM or DER CA certificates and trust them '
            'immediately across all connections.',
        quiet: true,
        params: const {
          'certificate': 'PEM CA certificate text (optional when using file)',
          'certificateBase64':
              'Base64-encoded PEM or DER CA certificate file bytes (optional)',
        },
        handler: (p) async {
          try {
            final reply =
                await channel.invokeMapMethod<String, Object?>(
                  'importCaCertificate',
                  p,
                ) ??
                const {};
            await trustUserAuthorities(channel: channel);
            onAuthoritiesUpdated();
            bus.publish(const UserAuthoritiesChanged());
            final authorities = (reply['authorities'] as List?) ?? const [];
            return CommandResult.ok({
              'deviceOwner': reply['deviceOwner'] == true,
              'authorities': [
                for (final entry in authorities.whereType<Map>())
                  _publicAuthorityEntry(entry),
              ],
            });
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
        name: 'removeCaCertificate',
        description: 'Remove a custom CA certificate by SHA-256 fingerprint.',
        quiet: true,
        params: const {'fingerprint': 'SHA-256 hex fingerprint of the CA'},
        handler: (p) async {
          try {
            final reply =
                await channel.invokeMapMethod<String, Object?>(
                  'removeCaCertificate',
                  {'fingerprint': '${p['fingerprint'] ?? ''}'},
                ) ??
                const {};
            await trustUserAuthorities(channel: channel);
            onAuthoritiesUpdated();
            bus.publish(const UserAuthoritiesChanged());
            final authorities = (reply['authorities'] as List?) ?? const [];
            return CommandResult.ok({
              'deviceOwner': reply['deviceOwner'] == true,
              'authorities': [
                for (final entry in authorities.whereType<Map>())
                  _publicAuthorityEntry(entry),
              ],
            });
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

String _date(DateTime t) => t.toIso8601String().substring(0, 10);
