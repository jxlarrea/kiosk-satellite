import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/navigation/compass_layout.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/compass/compass_controller.dart';
import 'package:kiosk_satellite/ui/compass/compass_stage.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ui.Image> _solidImage([int w = 64, int h = 40]) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = const Color(0xFF336699),
  );
  return recorder.endRecording().toImage(w, h);
}

NativeDashboard _native(String path) => NativeDashboard.fromJson({
  'schema': 1,
  'id': path,
  'path': path,
  'title': path,
  'views': [
    {
      'path': 'main',
      'title': 'main',
      'sections': [
        {
          'cards': [
            {'type': 'heading', 'heading': path},
          ],
        },
      ],
    },
  ],
});

void _stubOverlayCommands(AppContainer c) {
  for (final (open, hide, notifier) in [
    ('openCalendar', 'hideCalendar', c.calendar.visible),
    ('openAlarms', 'hideAlarms', c.alarms.visible),
  ]) {
    c.commands.register(
      Command(
        name: open,
        description: open,
        handler: (_) async {
          notifier.value = true;
          return const CommandResult.ok();
        },
      ),
    );
    c.commands.register(
      Command(
        name: hide,
        description: hide,
        handler: (_) async {
          notifier.value = false;
          return const CommandResult.ok();
        },
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
  });

  testWidgets('camera air swipes animate across the Compass layout, pulse an '
      'elastic bounce on empty arms and respect toggle and swipe blockers', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final shot = await tester.runAsync(() => _solidImage(200, 120));
    addTearDown(() => shot?.dispose());

    SharedPreferences.setMockInitialValues({
      'ks.nav.compass_layout': jsonEncode({
        'center': {'kind': 'native_dashboard', 'path': 'wall'},
        'right': [
          {'kind': 'calendar'},
        ],
        'up': [
          {'kind': 'alarms'},
        ],
      }),
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.nativeDashboards.dashboards.value = {'wall': _native('wall')};
    _stubOverlayCommands(c);

    expect(c.settings.get(defs.navCompassAirSwipe), isFalse);
    expect(c.settings.get(defs.navCompassAirSwipeSensitivity), 50);

    final compass = CompassController(c)..start();
    compass.captureOverride = ({required int width}) async => shot!.clone();
    var disposed = false;
    addTearDown(() async {
      if (!disposed) compass.dispose();
      await c.settings.dispose();
      await c.bus.dispose();
      await c.log.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: appSupportedLocales,
        home: Scaffold(
          body: CompassGestureLayer(
            controller: compass,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Color(0xFF222222)),
                CompassStageView(controller: compass),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // 1. Disabled by default: air swipe events do nothing.
    c.bus.publish(const AirSwipeDetected(direction: 'left'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(compass.current.value, CompassSlot.center);

    // 2. Enabled: waving left pulls right[0] (calendar) across the stage.
    await c.settings.setFromJson(defs.navCompassAirSwipe.key, true);
    var sawBounce = false;
    compass.stage.addListener(() {
      if (compass.stage.value?.bounce == true) sawBounce = true;
    });

    c.bus.publish(const AirSwipeDetected(direction: 'left'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    // 3. Waving left again past right[0] or waving up across right[0] both
    // trigger an elastic stage bounce without changing slots.
    CompassMove? lastBounceMove;
    compass.stage.addListener(() {
      final s = compass.stage.value;
      if (s != null && s.bounce) lastBounceMove = s.move;
    });

    c.bus.publish(const AirSwipeDetected(direction: 'left'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(sawBounce, isTrue);
    expect(lastBounceMove, CompassMove.right);
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    sawBounce = false;
    lastBounceMove = null;
    c.bus.publish(const AirSwipeDetected(direction: 'up'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(sawBounce, isTrue);
    expect(lastBounceMove, CompassMove.down);
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    // 4. Waving right returns to center, then waving down opens up[0] (alarms).
    c.bus.publish(const AirSwipeDetected(direction: 'right'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(compass.current.value, CompassSlot.center);

    c.bus.publish(const AirSwipeDetected(direction: 'down'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(compass.current.value, const CompassSlot(CompassArm.up, 0));

    // 5. Blockers (such as a link overlay) skip air swipes cleanly.
    c.browser.overlayUrl.value = 'https://example.com';
    c.bus.publish(const AirSwipeDetected(direction: 'up'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(compass.current.value, const CompassSlot(CompassArm.up, 0));
    c.browser.overlayUrl.value = null;

    c.bus.publish(const AirSwipeDetected(direction: 'up'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(compass.current.value, CompassSlot.center);

    disposed = true;
    compass.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });
}
