import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/ha_client_identity.dart';
import 'package:kiosk_satellite/core/ha_http_overrides.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/home_assistant/home_assistant_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final serverCertPem = File('test/fixtures/tls/cert.pem').readAsStringSync();
  final serverKeyPem = File('test/fixtures/tls/key.pem').readAsStringSync();
  final clientCertPem = File(
    'test/fixtures/tls/other-cert.pem',
  ).readAsStringSync();
  final clientKeyPem = File(
    'test/fixtures/tls/other-key.pem',
  ).readAsStringSync();

  ClientTlsMaterial makeClientMaterial({DateTime? expires}) =>
      ClientTlsMaterial({
        'certificate': clientCertPem,
        'privateKey': clientKeyPem,
        'subject': 'Living Room Tablet',
        'issuer': 'Homelab Authority',
        'notBefore': DateTime.utc(2025, 1, 1).millisecondsSinceEpoch,
        'notAfter': (expires ?? DateTime.utc(2035, 1, 1)).millisecondsSinceEpoch,
      });

  tearDown(() {
    HttpOverrides.global = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(HaClientIdentity.channel, null);
  });

  test(
    'HaHttpOverrides presents client certificate strictly to allowed mTLS hosts and hot-swaps live',
    () async {
      final serverContext = SecurityContext()
        ..useCertificateChainBytes(utf8.encode(serverCertPem))
        ..usePrivateKeyBytes(utf8.encode(serverKeyPem))
        ..setTrustedCertificatesBytes(utf8.encode(clientCertPem));

      final haServer = await HttpServer.bindSecure(
        '127.0.0.1',
        0,
        serverContext,
        requestClientCertificate: true,
      );
      addTearDown(() => haServer.close(force: true));

      haServer.listen((req) async {
        final peer = req.certificate;
        if (WebSocketTransformer.isUpgradeRequest(req)) {
          if (peer == null) {
            req.response.statusCode = HttpStatus.forbidden;
            await req.response.close();
            return;
          }
          final ws = await WebSocketTransformer.upgrade(req);
          ws.add('mtls-ws:${peer.subject}');
          await ws.close();
          return;
        }
        req.response.statusCode = peer != null ? 200 : 403;
        req.response.write(peer != null ? 'cert-present' : 'no-cert');
        await req.response.close();
      });

      final thirdPartyServer = await HttpServer.bindSecure(
        'localhost',
        0,
        serverContext,
        requestClientCertificate: true,
      );
      addTearDown(() => thirdPartyServer.close(force: true));

      thirdPartyServer.listen((req) async {
        final peer = req.certificate;
        req.response.statusCode = 200;
        req.response.write(peer != null ? 'cert-present' : 'no-cert');
        await req.response.close();
      });

      SharedPreferences.setMockInitialValues({
        'ks.ha.url': 'https://127.0.0.1:${haServer.port}',
        'ks.browser.ignore_ssl_errors': true,
      });
      final bus = EventBus();
      final log = Logger();
      final commands = CommandRegistry(log);
      final settings = SettingsManager(bus, commands, log);
      await settings.init();
      addTearDown(settings.dispose);

      HttpOverrides.global = HaHttpOverrides(settings);

      // Long-lived HttpClient created BEFORE client certificate is loaded.
      final persistentClient = HttpClient();
      addTearDown(() => persistentClient.close(force: true));

      Future<String> getText(HttpClient c, String url) async {
        final req = await c.getUrl(Uri.parse(url));
        req.headers.set(HttpHeaders.connectionHeader, 'close');
        final res = await req.close();
        return utf8.decodeStream(res);
      }

      // 1. Before importing client cert: HA sees no client cert.
      expect(
        await getText(
          persistentClient,
          'https://127.0.0.1:${haServer.port}/api/',
        ),
        'no-cert',
      );

      // 2. Enable mTLS and hot-swap client cert in memory: same persistentClient now presents it.
      await settings.set(defs.haMtlsEnabled, true);
      settings.clientTls.setForTesting(makeClientMaterial());
      expect(
        await getText(
          persistentClient,
          'https://127.0.0.1:${haServer.port}/api/',
        ),
        'cert-present',
      );

      // WebSocket.connect (with HttpClient() from HaHttpOverrides, matching
      // HaConnectionHub and every HA socket) presents the client certificate.
      final wsClient = HttpClient();
      addTearDown(() => wsClient.close(force: true));
      final ws = await WebSocket.connect(
        'wss://127.0.0.1:${haServer.port}/api/websocket',
        customClient: wsClient,
      );
      final firstFrame = await ws.first as String;
      expect(firstFrame, startsWith('mtls-ws:'));
      await ws.close();

      // 3. Unrelated host ('localhost') requesting a client cert does NOT get it.
      expect(
        await getText(
          persistentClient,
          'https://localhost:${thirdPartyServer.port}/',
        ),
        'no-cert',
      );

      // 4. Adding 'localhost' to ha.mtls_hosts grants it immediately.
      await settings.set(defs.haMtlsHosts, 'localhost, *.home.arpa');
      expect(
        await getText(
          persistentClient,
          'https://localhost:${thirdPartyServer.port}/',
        ),
        'cert-present',
      );

      // 5. Portless wss:// and ws:// URIs resolve to default ports 443 and 80
      // (never port 0 from dart:io WebSocket.connect's Uri conversion).
      await expectLater(
        WebSocket.connect(
          'wss://127.0.0.1/api/websocket',
          customClient: HttpClient(),
        ),
        throwsA(
          predicate<Object>(
            (e) => !'$e'.contains('port = 0') && !'$e'.contains(':0'),
          ),
        ),
      );
    },
  );

  test(
    'wildcard host matching and publicInfo / config export isolation',
    () async {
      SharedPreferences.setMockInitialValues({
        'ks.ha.url': 'https://home.jxl.me',
        'ks.ha.mtls_hosts': '*.jxl.me, immich.local:2283',
      });
      final bus = EventBus();
      final log = Logger();
      final commands = CommandRegistry(log);
      final settings = SettingsManager(bus, commands, log);
      await settings.init();
      addTearDown(settings.dispose);

      settings.clientTls.setForTesting(makeClientMaterial());
      // Default ha.mtls_enabled is false until enabled or imported.
      expect(settings.clientTls.allowsHost('home.jxl.me'), isFalse);
      await settings.set(defs.haMtlsEnabled, true);
      expect(settings.clientTls.allowsHost('home.jxl.me'), isTrue);
      expect(settings.clientTls.allowsHost('ma.jxl.me'), isTrue);
      expect(settings.clientTls.allowsHost('cam.sub.jxl.me'), isTrue);
      expect(settings.clientTls.allowsHost('jxl.me'), isFalse);
      expect(settings.clientTls.allowsHost('immich.local'), isTrue);
      expect(settings.clientTls.allowsHost('evil.example.com'), isFalse);

      // Turning off Use for Home Assistant suppresses home.jxl.me unless matched by Additional hosts.
      await settings.set(defs.haMtlsHosts, 'ma.jxl.me, immich.local:2283');
      expect(settings.clientTls.allowsHost('home.jxl.me'), isTrue);
      await settings.set(defs.haMtlsUseForHa, false);
      expect(settings.clientTls.allowsHost('home.jxl.me'), isFalse);
      expect(settings.clientTls.allowsHost('ma.jxl.me'), isTrue);

      // Disabling Enable mTLS suppresses all hosts while retaining the certificate.
      await settings.set(defs.haMtlsEnabled, false);
      expect(settings.clientTls.configured, isTrue);
      expect(settings.clientTls.isEnabled, isFalse);
      expect(settings.clientTls.allowsHost('ma.jxl.me'), isFalse);
      await settings.set(defs.haMtlsEnabled, true);
      expect(settings.clientTls.allowsHost('ma.jxl.me'), isTrue);

      final info = settings.clientTls.currentPublicInfo;
      expect(info['configured'], isTrue);
      expect(info['subject'], 'Living Room Tablet');
      expect(info.containsKey('privateKey'), isFalse);
      expect(info.containsKey('certificate'), isFalse);
      expect(
        jsonEncode(settings.export(withSecrets: true)),
        isNot(contains('PRIVATE KEY')),
      );
    },
  );

  test(
    'HomeAssistantManager.checkConnection classifies Nginx and TLS mTLS errors',
    () async {
      SharedPreferences.setMockInitialValues({
        'ks.ha.url': 'https://home.jxl.me',
        'ks.ha.token': 'token',
      });
      final bus = EventBus();
      final log = Logger();
      final commands = CommandRegistry(log);
      final settings = SettingsManager(bus, commands, log);
      await settings.init();
      addTearDown(settings.dispose);
      final ha = HomeAssistantManager(bus, commands, log, settings);

      // Nginx 400 when no client certificate was sent.
      expect(
        await http.runWithClient(
          ha.checkConnection,
          () => MockClient(
            (_) async => http.Response(
              '<html><body><center>No required SSL certificate was sent</center></body></html>',
              400,
            ),
          ),
        ),
        'client certificate required',
      );

      // TLS 1.3 alert when no client certificate was configured.
      expect(
        await http.runWithClient(
          ha.checkConnection,
          () => MockClient(
            (_) async => throw const HandshakeException(
              'Handshake error in client (OS Error: TLSV13_ALERT_CERTIFICATE_REQUIRED)',
            ),
          ),
        ),
        'client certificate required',
      );

      // Nginx 400 SSL certificate error with an active but wrong-CA cert.
      await settings.set(defs.haMtlsEnabled, true);
      settings.clientTls.setForTesting(makeClientMaterial());
      expect(
        await http.runWithClient(
          ha.checkConnection,
          () => MockClient(
            (_) async => http.Response(
              '<html><body><center>The SSL certificate error</center></body></html>',
              400,
            ),
          ),
        ),
        'client certificate rejected',
      );

      // Expired client certificate reports expired instead of generic rejected.
      settings.clientTls.setForTesting(
        makeClientMaterial(expires: DateTime.utc(2020, 1, 1)),
      );
      expect(
        await http.runWithClient(
          ha.checkConnection,
          () => MockClient(
            (_) async => http.Response(
              '<html><body><center>The SSL certificate error</center></body></html>',
              400,
            ),
          ),
        ),
        'client certificate expired',
      );
    },
  );

  test(
    'Fleet Sync applyFromFleet imports, skips identical fingerprints and removes when cleared',
    () async {
      SharedPreferences.setMockInitialValues({'ks.ha.url': 'https://home.jxl.me'});
      var importCalls = 0;
      var removeCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(HaClientIdentity.channel, (call) async {
            if (call.method == 'importClient') {
              importCalls++;
              return {
                'configured': true,
                'certificate': call.arguments['certificate'],
                'privateKey': call.arguments['privateKey'],
                'subject': 'Fleet Cert',
                'issuer': 'Homelab CA',
                'notBefore': DateTime.utc(2025, 1, 1).millisecondsSinceEpoch,
                'notAfter': DateTime.utc(2035, 1, 1).millisecondsSinceEpoch,
              };
            }
            if (call.method == 'removeClient') {
              removeCalls++;
              return {'configured': false};
            }
            return {'configured': false};
          });

      final bus = EventBus();
      final log = Logger();
      final commands = CommandRegistry(log);
      final settings = SettingsManager(bus, commands, log);
      await settings.init();
      addTearDown(settings.dispose);

      final leaderMaterial = makeClientMaterial();
      final payload = leaderMaterial.fleetPayload;

      // First push imports the certificate.
      expect(await settings.clientTls.applyFromFleet(payload), isTrue);
      expect(importCalls, 1);
      expect(settings.clientTls.configured, isTrue);

      // Subsequent push with same fingerprint is a no-op.
      expect(await settings.clientTls.applyFromFleet(payload), isFalse);
      expect(importCalls, 1);

      // Leader clearing certificate removes it on follower.
      expect(
        await settings.clientTls.applyFromFleet(const {'configured': false}),
        isTrue,
      );
      expect(removeCalls, 1);
      expect(settings.clientTls.configured, isFalse);
    },
  );

  test(
    'ClientTlsMaterial expiringSoon uses a 3-day window and separates expired certificates',
    () {
      final healthy = makeClientMaterial(
        expires: DateTime.now().toUtc().add(const Duration(days: 4)),
      );
      expect(healthy.expired, isFalse);
      expect(healthy.expiringSoon, isFalse);

      final withinThreeDays = makeClientMaterial(
        expires: DateTime.now().toUtc().add(const Duration(hours: 24)),
      );
      expect(withinThreeDays.expired, isFalse);
      expect(withinThreeDays.expiringSoon, isTrue);

      final expired = makeClientMaterial(
        expires: DateTime.now().toUtc().subtract(const Duration(minutes: 1)),
      );
      expect(expired.expired, isTrue);
      expect(expired.expiringSoon, isFalse);
    },
  );
}
