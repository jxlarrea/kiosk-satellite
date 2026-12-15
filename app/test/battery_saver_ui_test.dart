import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/kiosk_drawer.dart';
import 'package:kiosk_satellite/ui/kit.dart';
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> drain(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 11));
    await settle(tester);
  }

  Future<AppContainer> openDeviceSettings(
    WidgetTester tester, {
    Map<String, Object> prefs = const {},
  }) async {
    const detailsChannel = MethodChannel('kiosk_satellite/device_details');
    const bgChannel = MethodChannel('kiosk_satellite/background');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(detailsChannel, (call) async {
          if (call.method == 'plugged') return false;
          if (call.method == 'battery') {
            return <String, Object?>{'present': true, 'level': 65};
          }
          return null;
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bgChannel, (_) async => null);
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(detailsChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(bgChannel, null);
    });
    SharedPreferences.setMockInitialValues({
      'ks.ha.url': 'http://ha.local:8123',
      'ks.ha.token': 'token',
      'ks.voice.runtime': 'dashboard',
      ...prefs,
    });
    final container = AppContainer();
    await container.settings.init();
    await container.batterySaver.init();
    addTearDown(() async {
      await container.batterySaver.dispose();
    });
    container.homeAssistant.connectionOk.value = true;
    tester.view.physicalSize = const Size(500, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(container: container)),
    );
    await settle(tester);
    await tester.tap(find.text('Device').first);
    await settle(tester);
    return container;
  }

  testWidgets(
    'Battery Saver Mode sits after Remote Administration and before TLS on Settings > Device',
    (tester) async {
      await openDeviceSettings(tester);

      final remoteTile = find.widgetWithText(ListTile, 'Remote Administration');
      final saverTile = find.widgetWithText(ListTile, 'Battery Saver Mode');
      final tlsTile = find.widgetWithText(ListTile, 'TLS');

      expect(remoteTile, findsOneWidget);
      expect(saverTile, findsOneWidget);
      expect(tlsTile, findsOneWidget);

      expect(
        tester.getTopLeft(remoteTile).dy,
        lessThan(tester.getTopLeft(saverTile).dy),
      );
      expect(
        tester.getTopLeft(saverTile).dy,
        lessThan(tester.getTopLeft(tlsTile).dy),
      );
      await drain(tester);
    },
  );

  testWidgets(
    'Battery Saver Mode subpage renders master toggle, plugged controls, Settings group and guide link',
    (tester) async {
      final container = await openDeviceSettings(tester);
      await tester.tap(find.widgetWithText(ListTile, 'Battery Saver Mode'));
      await settle(tester);

      expect(
        find.widgetWithText(AppBar, 'Battery Saver Mode'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(SectionHeading, 'Battery Saver Mode'),
        findsNothing,
      );
      expect(find.text('Enable Battery Saver Mode'), findsOneWidget);
      expect(find.text('Show in the kiosk menu'), findsOneWidget);
      expect(
        tester
            .getTopLeft(find.widgetWithText(SwitchListTile, 'Enable Battery Saver Mode'))
            .dy,
        lessThan(
          tester.getTopLeft(find.widgetWithText(ListTile, 'Show in the kiosk menu')).dy,
        ),
      );
      expect(find.text('Disable when plugged in'), findsNothing);
      expect(find.widgetWithText(SectionHeading, 'Settings'), findsOneWidget);
      expect(find.text('Multicast lock'), findsOneWidget);
      expect(find.text('Wi-Fi lock'), findsOneWidget);
      expect(find.text('CPU wake lock'), findsOneWidget);
      expect(find.text('Audio lock'), findsOneWidget);
      expect(find.text('Bluetooth scanning'), findsOneWidget);
      expect(find.text('GPS location'), findsOneWidget);
      expect(find.text('Dashboard WebView'), findsOneWidget);
      expect(find.text('Camera detection'), findsOneWidget);
      expect(find.text('ESPHome connection'), findsOneWidget);
      expect(find.text('Battery Saver Mode guide'), findsOneWidget);

      // Enable master toggle -> status card and Disable when plugged in appear.
      await tester.tap(find.text('Enable Battery Saver Mode'));
      await settle(tester);

      expect(find.text('Disable when plugged in'), findsOneWidget);
      expect(find.textContaining('Battery Saver status'), findsOneWidget);

      // Enable Disable when plugged in -> Minimum battery level slider appears.
      await tester.tap(find.text('Disable when plugged in'));
      await settle(tester);
      expect(find.text('Minimum battery level'), findsOneWidget);

      // Simulate plugged in at 90% (>= 80%) -> status switches to paused text.
      container.bus.publish(
        const BatteryStateUpdated(charging: true, level: 90),
      );
      await settle(tester);
      expect(
        find.text(
          'Paused while plugged in at or above the minimum battery level.',
        ),
        findsOneWidget,
      );
      await drain(tester);
    },
  );

  testWidgets(
    'Battery Saver Mode toggles in Classic drawer and Compass Quick Controls',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'ks.ui.drawer_items': jsonEncode({
          'shown': ['dashboard', 'battery_saver', 'settings'],
          'hidden': ['theme'],
        }),
      });
      final container = AppContainer();
      await container.settings.init();
      container.device.appVersion = 'test';
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await container.settings.dispose();
        await container.bus.dispose();
        await container.log.dispose();
      });
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // Classic sidebar drawer.
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: KioskDrawer(
              container: container,
              onClose: () {},
              onSettings: () {},
            ),
          ),
        ),
      );
      await settle(tester);

      expect(find.text('Turn On Battery Saver Mode'), findsOneWidget);
      await tester.tap(find.text('Turn On Battery Saver Mode'));
      await settle(tester);
      expect(container.settings.get(defs.batterySaverEnabled), isTrue);
      expect(find.text('Turn Off Battery Saver Mode'), findsOneWidget);

      // Restricted drawer respects kiosk.allow_battery_saver.
      await container.settings.set(defs.kioskAllowBatterySaver, false);
      expect(
        KioskDrawer.visibleItems(container, restricted: true),
        isNot(contains('battery_saver')),
      );
      await container.settings.set(defs.kioskAllowBatterySaver, true);
      expect(
        KioskDrawer.visibleItems(container, restricted: true),
        contains('battery_saver'),
      );

      // Compass Quick Controls view (tiles: true).
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: KioskDrawer(
              container: container,
              tiles: true,
              onClose: () {},
              onSettings: () {},
            ),
          ),
        ),
      );
      await settle(tester);

      expect(find.text('Battery Saver Mode'), findsOneWidget);
      expect(find.text('On'), findsOneWidget);
      await tester.tap(find.text('Battery Saver Mode'));
      await settle(tester);
      expect(container.settings.get(defs.batterySaverEnabled), isFalse);
      await drain(tester);
    },
  );
}
