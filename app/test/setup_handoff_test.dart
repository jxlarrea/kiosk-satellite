import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/main.dart';
import 'package:kiosk_satellite/managers/js_api/js_api_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart';
import 'package:kiosk_satellite/ui/kiosk_screen.dart';
import 'package:kiosk_satellite/ui/setup_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const backgroundChannel = MethodChannel('kiosk_satellite/background');
  const lockChannel = MethodChannel('kiosk_satellite/kiosk_lock');

  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
  });

  // Issue #1838: the app root picked its home from the start URL on every
  // build, and Flutter builds each route's page again when the app
  // rebuilds. A rebuild while the setup route was still leaving put a
  // second kiosk screen in it, which was disposed with the route and took
  // the native dashboard commands' host with it.
  testWidgets('an app rebuild while setup hands over to the kiosk builds no '
      'second kiosk screen', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    SharedPreferences.setMockInitialValues({});
    final container = AppContainer();
    await container.settings.init();
    container.device.appVersion = 'test';
    container.jsApi = JsApiManager(
      container.bus,
      container.commands,
      container.log,
      container.device.appVersion,
    );
    // Hold the native Activity handshake so the kiosk screen mounts
    // without creating an Android WebView.
    final activityAttached = Completer<bool>();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      backgroundChannel,
      (call) async =>
          call.method == 'isActivityAttached' ? activityAttached.future : null,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      lockChannel,
      (call) async => null,
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      activityAttached.complete(true);
      await tester.pump();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        backgroundChannel,
        null,
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        lockChannel,
        null,
      );
      await container.settings.dispose();
      await container.bus.dispose();
      await container.log.dispose();
    });

    await tester.pumpWidget(KioskSatelliteApp(container: container));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(SetupScreen), findsOneWidget);
    expect(find.byType(KioskScreen), findsNothing);

    // The start URL ends setup: the kiosk screen comes in over the setup
    // screen, which stays until the transition is over.
    await tester.runAsync(
      () => container.settings.set(startUrl, 'http://ha.local:8123/lovelace'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(KioskScreen, skipOffstage: false), findsOneWidget);
    expect(find.byType(SetupScreen, skipOffstage: false), findsOneWidget);

    // A setting the app root rebuilds on, and a locale report from
    // Android, both inside the transition.
    await tester.runAsync(() => container.settings.set(uiTheme, 'dark'));
    await tester.pump();
    expect(find.byType(KioskScreen, skipOffstage: false), findsOneWidget);
    expect(find.byType(SetupScreen, skipOffstage: false), findsOneWidget);
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'GB')];
    await tester.pump();
    expect(find.byType(KioskScreen, skipOffstage: false), findsOneWidget);
    expect(find.byType(SetupScreen, skipOffstage: false), findsOneWidget);

    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    expect(find.byType(KioskScreen, skipOffstage: false), findsOneWidget);
    expect(find.byType(SetupScreen, skipOffstage: false), findsNothing);

    // The commands that draw with the kiosk screen still find it.
    final templates = await tester.runAsync(
      () => container.commands.execute('dashboardTemplates', const {}),
    );
    expect(templates!.ok, isTrue, reason: '${templates.error}');

    // The menu hint the first kiosk screen shows stays up for ten seconds.
    await tester.pump(const Duration(seconds: 11));
    await tester.pump(const Duration(seconds: 1));
  });
}
