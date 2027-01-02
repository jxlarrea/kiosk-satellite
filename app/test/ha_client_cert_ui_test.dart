import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/ha_client_identity.dart';
import 'package:kiosk_satellite/l10n/generated/ui_strings.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:kiosk_satellite/ui/setup_screen.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final clientCertPem = File(
    'test/fixtures/tls/other-cert.pem',
  ).readAsStringSync();
  final clientKeyPem = File(
    'test/fixtures/tls/other-key.pem',
  ).readAsStringSync();

  setUpAll(() async {
    await UiStrings.ensureInitialized();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(HaClientIdentity.channel, null);
  });

  const targetViewports = <(String, Size)>[
    ('Samsung S8 landscape', Size(1200, 800)),
    ('Samsung S8 portrait', Size(800, 1200)),
    ('Echo Show 8', Size(960, 800)),
    ('Echo Show 5', Size(787, 393)),
    ('Phone portrait', Size(360, 780)),
    ('Phone landscape', Size(780, 360)),
  ];

  for (final (label, size) in targetViewports) {
    testWidgets(
      'Device > TLS and mTLS stacked sections and dialogs fit cleanly on $label (${size.width.toInt()}x${size.height.toInt()})',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({
          'ks.ha.url': 'http://192.168.1.10:8123',
          'ks.ha.token': 'token',
        });

        Map<String, Object?> mockState = {'configured': false};
        var mockAuthorities = <Map<String, Object?>>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(HaClientIdentity.channel, (call) async {
              if (call.method == 'userAuthorities') {
                return {'deviceOwner': true, 'authorities': mockAuthorities};
              }
              if (call.method == 'importCaCertificate') {
                mockAuthorities = [
                  {
                    'fingerprint': 'ca-fp-test',
                    'subject': 'CN=Homelab Root CA',
                    'displayName': 'Homelab Root CA',
                    'issuer': 'Homelab Root CA',
                    'notAfter': DateTime.utc(2035, 1, 1).millisecondsSinceEpoch,
                    'expires': '2035-01-01T00:00:00.000Z',
                    'expired': false,
                    'pem': clientCertPem,
                    'source': 'system',
                    'removable': true,
                  },
                ];
                return {'deviceOwner': true, 'authorities': mockAuthorities};
              }
              if (call.method == 'removeCaCertificate') {
                mockAuthorities = [];
                return {'deviceOwner': true, 'authorities': mockAuthorities};
              }
              if (call.method == 'loadClient') return mockState;
              if (call.method == 'importClient') {
                mockState = {
                  'configured': true,
                  'certificate': clientCertPem,
                  'privateKey': clientKeyPem,
                  'subject': 'Living Room Tablet',
                  'issuer': 'Homelab mTLS CA',
                  'notBefore': DateTime.utc(2025, 1, 1).millisecondsSinceEpoch,
                  'notAfter': DateTime.now()
                      .toUtc()
                      .add(const Duration(hours: 24))
                      .millisecondsSinceEpoch,
                };
                return mockState;
              }
              if (call.method == 'removeClient') {
                mockState = {'configured': false};
                return mockState;
              }
              return {'ok': true};
            });

        final container = AppContainer();
        await container.settings.init();
        container.commands.register(
          Command(
            name: 'tlsCertificate',
            description: '',
            handler: (_) async => CommandResult.ok({
              'certificate': 'public certificate',
              'fingerprint': 'abcdef01' * 8,
              'expires': '2027-09-23T12:00:00Z',
              'imported': false,
              'expired': false,
            }),
          ),
        );
        addTearDown(container.settings.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.dark),
            localizationsDelegates: UiStrings.localizationsDelegates,
            supportedLocales: UiStrings.supportedLocales,
            home: SubpageSettingsScreen(
              container: container,
              category: 'Device',
              subpage: 'TLS and mTLS',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('TLS and mTLS'), findsOneWidget);
        expect(find.text('Server Certificate'), findsOneWidget);
        await tester.ensureVisible(find.text('Client Certificate (mTLS)'));
        await tester.pumpAndSettle();
        expect(find.text('Client Certificate (mTLS)'), findsOneWidget);

        // Initially Enable mTLS is off, so all rows below it are hidden.
        expect(find.text('Import client certificate'), findsNothing);
        final enableMtlsSwitch = find.widgetWithText(
          SwitchListTile,
          'Enable mTLS',
        );
        await tester.ensureVisible(enableMtlsSwitch);
        await tester.pumpAndSettle();
        await tester.tap(enableMtlsSwitch);
        await tester.pumpAndSettle();
        expect(container.settings.get(defs.haMtlsEnabled), isTrue);

        // Import client certificate even when HA URL uses plain HTTP.
        final importTile = find.text('Import client certificate');
        await tester.ensureVisible(importTile);
        await tester.pumpAndSettle();
        await tester.tap(importTile);
        await tester.pumpAndSettle();

        expect(find.text('Certificate file'), findsOneWidget);
        expect(find.text('Paste PEM'), findsOneWidget);

        await tester.ensureVisible(find.text('Paste PEM'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Paste PEM'));
        await tester.pumpAndSettle();

        final textFields = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        );
        await tester.enterText(textFields.at(0), clientCertPem);
        await tester.enterText(textFields.at(1), clientKeyPem);
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(FilledButton, 'Import'),
          ),
        );
        await tester.pumpAndSettle();

        // Client Certificate section updates with details, expiration warning and host controls.
        await tester.ensureVisible(find.text('Living Room Tablet'));
        await tester.pumpAndSettle();
        expect(find.text('Living Room Tablet'), findsOneWidget);
        expect(find.text('Homelab mTLS CA'), findsOneWidget);
        expect(
          find.textContaining('Import a renewed certificate before it expires'),
          findsOneWidget,
        );

        // Toggle Use for Home Assistant, edit Additional hosts, then pause mTLS globally without removing the certificate.
        final useHaSwitch = find.widgetWithText(
          SwitchListTile,
          'Use for Home Assistant',
        );
        await tester.ensureVisible(useHaSwitch);
        await tester.pumpAndSettle();
        await tester.tap(useHaSwitch);
        await tester.pumpAndSettle();
        expect(container.settings.get(defs.haMtlsUseForHa), isFalse);

        final hostsTile = find.widgetWithText(ListTile, 'Additional hosts');
        await tester.ensureVisible(hostsTile);
        await tester.pumpAndSettle();
        await tester.tap(hostsTile);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          '*.jxl.me, ma.jxl.me',
        );
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(FilledButton, 'Done'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          container.settings.get(defs.haMtlsHosts),
          '*.jxl.me, ma.jxl.me',
        );

        await tester.ensureVisible(enableMtlsSwitch);
        await tester.pumpAndSettle();
        await tester.tap(enableMtlsSwitch);
        await tester.pumpAndSettle();
        expect(container.settings.get(defs.haMtlsEnabled), isFalse);
        expect(container.settings.clientTls.configured, isTrue);
        expect(container.settings.clientTls.allowsHost('ma.jxl.me'), isFalse);
        // All fields below Enable mTLS hide while mTLS is disabled.
        expect(find.text('Living Room Tablet'), findsNothing);
        expect(find.text('Use for Home Assistant'), findsNothing);
        expect(find.text('Additional hosts'), findsNothing);
        expect(find.text('Replace client certificate'), findsNothing);
        expect(find.text('Remove client certificate'), findsNothing);

        // Turning Enable mTLS back on reveals the stored certificate and settings again.
        await tester.tap(enableMtlsSwitch);
        await tester.pumpAndSettle();
        expect(find.text('Living Room Tablet'), findsOneWidget);
        expect(find.text('Use for Home Assistant'), findsOneWidget);
        expect(find.text('Additional hosts'), findsOneWidget);

        // Section 3: Certificate Authorities import and removal across all 6 target viewports.
        final caHeading = find.text('Certificate Authorities');
        await tester.ensureVisible(caHeading);
        await tester.pumpAndSettle();
        expect(caHeading, findsOneWidget);

        final importCaTile = find.text('Import CA certificate');
        await tester.ensureVisible(importCaTile);
        await tester.pumpAndSettle();
        await tester.tap(importCaTile);
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Paste PEM'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Paste PEM'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          clientCertPem,
        );
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(FilledButton, 'Import'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Homelab Root CA'));
        await tester.pumpAndSettle();
        expect(find.text('Homelab Root CA'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'SetupScreen Step 2 hides Client certificate on HTTP and reveals it on HTTPS',
    (tester) async {
      tester.view.physicalSize = const Size(787, 393);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({
        'ks.remote.password': 'ncmoph',
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            HaClientIdentity.channel,
            (_) async => {'configured': false},
          );

      final container = AppContainer();
      await container.settings.init();
      addTearDown(container.settings.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          localizationsDelegates: UiStrings.localizationsDelegates,
          supportedLocales: UiStrings.supportedLocales,
          home: SetupScreen(container: container),
        ),
      );
      await tester.pumpAndSettle();

      // Advance from Step 1 (Welcome) to Step 2 (Connect).
      await tester.tap(find.widgetWithText(FilledButton, 'Next'));
      await tester.pumpAndSettle();

      expect(find.text('Client certificate'), findsNothing);

      final urlField = find.byType(TextField).first;
      await tester.enterText(urlField, 'http://192.168.1.10:8123');
      await tester.pump();
      expect(find.text('Client certificate'), findsNothing);

      await tester.enterText(urlField, 'https://home.jxl.me');
      await tester.pump();
      expect(find.text('Client certificate'), findsOneWidget);
      expect(
        find.text('Optional, for servers requiring mTLS'),
        findsOneWidget,
      );
    },
  );
}
