import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/ui/alarms_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Set on the time wheel saves a new alarm with Sunrise on new alarms
/// (issue #1902), and with Sunrise off while that setting is off.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The list ticks with the clock, so it never settles for good.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<bool> setOne(WidgetTester tester, {required bool sunriseOnNew}) async {
    SharedPreferences.setMockInitialValues({
      'ks.alarms.list': '[]',
      'ks.alarms.sunrise_on_new': sunriseOnNew,
    });
    final container = AppContainer();
    // Real storage and timers: outside the test's fake clock.
    await tester.runAsync(() async {
      await container.settings.init();
      await container.alarms.init();
    });
    tester.view.physicalSize = const Size(480, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: appSupportedLocales,
        home: Scaffold(
          body: Stack(children: [AlarmsOverlay(container: container)]),
        ),
      ),
    );
    container.alarms.visible.value = true;
    await settle(tester);
    await tester.tap(find.text('Set an alarm').last);
    await settle(tester);
    await tester.runAsync(() async {
      await tester.tap(find.text('Set').last);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await settle(tester);
    final sunrise = container.alarms.alarms.value.single.sunrise;
    container.alarms.visible.value = false;
    await settle(tester);
    await tester.runAsync(container.alarms.dispose);
    return sunrise;
  }

  testWidgets('a new alarm follows Sunrise on new alarms', (tester) async {
    expect(await setOne(tester, sunriseOnNew: true), isTrue);
  });

  testWidgets('a new alarm has no sunrise by default', (tester) async {
    expect(await setOne(tester, sunriseOnNew: false), isFalse);
  });
}
