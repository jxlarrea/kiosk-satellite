import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/ui/alarms_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keep playing after Stop on an alarm's details page: hidden while the
/// alarm rings its tone, shown once the alarm has music (its own or the
/// default), follows the default switch until flipped and saves its own
/// value on Done (issue #2016).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const sampleMusic = {
    'source': 'ma',
    'item': {
      'id': 'library://radio/4',
      'kind': 'radio',
      'title': 'BBC Radio 4',
    },
    'speaker': '',
    'speakerName': 'Bedroom',
  };

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<AppContainer> openDetails(
    WidgetTester tester, {
    required Map<String, Object> prefs,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final container = AppContainer();
    await tester.runAsync(() async {
      await container.settings.init();
      await container.alarms.init();
    });
    tester.view.physicalSize = const Size(800, 1280);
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
    await tester.tap(find.textContaining('Wake up').first);
    await settle(tester);
    return container;
  }

  Future<void> closeOverlay(WidgetTester tester, AppContainer container) async {
    container.alarms.visible.value = false;
    await settle(tester);
    await tester.runAsync(container.alarms.dispose);
  }

  testWidgets('hidden on a tone-only alarm', (tester) async {
    final container = await openDetails(
      tester,
      prefs: {
        'ks.alarms.list': jsonEncode([
          {'id': 'a', 'time': '07:00', 'label': 'Wake up', 'on': true},
        ]),
      },
    );
    expect(find.text('Keep playing after Stop'), findsNothing);
    await closeOverlay(tester, container);
  });

  testWidgets(
    'shown on an alarm with music, follows default and saves when toggled',
    (tester) async {
      final container = await openDetails(
        tester,
        prefs: {
          'ks.alarms.keep_music': true,
          'ks.alarms.list': jsonEncode([
            {
              'id': 'a',
              'time': '07:00',
              'label': 'Wake up',
              'on': true,
              'music': sampleMusic,
            },
          ]),
        },
      );
      final label = find.text('Keep playing after Stop');
      expect(label, findsOneWidget);
      // Follows the default (on) while unset on the alarm.
      expect(container.alarms.alarms.value.single.keepMusic, isNull);
      await tester.tap(label);
      await settle(tester);
      await tester.runAsync(() async {
        await tester.tap(find.text('Done'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await settle(tester);
      expect(container.alarms.alarms.value.single.keepMusic, isFalse);
      await closeOverlay(tester, container);
    },
  );
}
