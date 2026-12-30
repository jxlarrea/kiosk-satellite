import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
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

  testWidgets('swiping past the end of an arm pulls elastically and springs '
      'back in Zoom and Slide modes', (tester) async {
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final shot = await tester.runAsync(() => _solidImage(200, 120));
    addTearDown(() => shot?.dispose());

    SharedPreferences.setMockInitialValues({
      'ks.nav.style': 'compass',
      // Quick Controls joins on the left with the remote admin off, so this
      // row would loop.
      'ks.nav.compass_loop': false,
      'ks.nav.compass_layout': jsonEncode({
        'center': {'kind': 'native_dashboard', 'path': 'wall'},
        'right': [
          {'kind': 'calendar'},
          {'kind': 'alarms'},
        ],
      }),
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.nativeDashboards.dashboards.value = {'wall': _native('wall')};
    _stubOverlayCommands(c);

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

    // Move to the end of the right arm: right[1] (alarms).
    await compass.show(const CompassSlot(CompassArm.right, 1));
    await tester.pump();
    expect(compass.current.value, const CompassSlot(CompassArm.right, 1));

    final samples = <(double, double)>[];
    var sawBounce = false;
    void recordStage() {
      final s = compass.stage.value;
      if (s == null) return;
      if (s.bounce) sawBounce = true;
      s.addListener(() {
        if (s.ready) samples.add((s.progress, s.scale));
      });
    }

    compass.stage.addListener(recordStage);

    // 1. Slow half-screen drag from the right edge past right[1] in Zoom mode:
    // resists past 12%, shrinks subtly instead of dropping to 0.75 and springs
    // back to rest without crossing below zero or switching views.
    final g = await tester.startGesture(const Offset(988, 300));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(-50, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(sawBounce, isTrue);
    expect(compass.stage.value?.bounce, isTrue);
    final peakDrag = samples.map((e) => e.$1).reduce((a, b) => a > b ? a : b);
    final minScale = samples.map((e) => e.$2).reduce((a, b) => a < b ? a : b);
    expect(peakDrag, greaterThan(0.04));
    expect(peakDrag, lessThan(0.12));
    expect(minScale, greaterThan(0.94));
    expect(minScale, lessThan(1.0));

    await g.up();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(compass.stage.value, isNull);
    expect(samples.every((e) => e.$1 >= 0), isTrue);
    expect(compass.current.value, const CompassSlot(CompassArm.right, 1));
    expect(c.alarms.visible.value, isTrue);

    // 2. Slide mode bounce on an empty arm from center keeps scale at 1.0.
    await c.settings.setFromJson(defs.navCompassAnimation.key, 'slide');
    await compass.show(CompassSlot.center);
    await tester.pump();
    samples.clear();
    sawBounce = false;

    // 'up' has no views placed, so dragging down from the top edge bounces.
    final gSlide = await tester.startGesture(const Offset(500, 12));
    for (var i = 0; i < 8; i++) {
      await gSlide.moveBy(const Offset(0, 40));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(sawBounce, isTrue);
    expect(
      samples.map((e) => e.$1).reduce((a, b) => a > b ? a : b),
      greaterThan(0.04),
    );
    expect(samples.every((e) => e.$2 == 1.0), isTrue);
    await gSlide.up();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(compass.stage.value, isNull);
    expect(compass.current.value, CompassSlot.center);

    compass.stage.removeListener(recordStage);
    disposed = true;
    compass.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('fast flicks await capture to bounce, cross-arm swipes bounce '
      'in every unavailable direction and chained reverse swipes interrupt a '
      'settling bounce', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final shot = await tester.runAsync(() => _solidImage(200, 120));
    addTearDown(() => shot?.dispose());

    SharedPreferences.setMockInitialValues({
      'ks.nav.style': 'compass',
      // Quick Controls joins on the left with the remote admin off, so this
      // row would loop.
      'ks.nav.compass_loop': false,
      'ks.media.sendspin.player_active': true,
      'ks.nav.compass_layout': jsonEncode({
        'center': {'kind': 'native_dashboard', 'path': 'wall'},
        'right': [
          {'kind': 'calendar'},
          {'kind': 'now_playing'},
        ],
      }),
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.nativeDashboards.dashboards.value = {'wall': _native('wall')};
    _stubOverlayCommands(c);

    final compass = CompassController(c)..start();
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

    // Move to right[0] (calendar). right[1] is now_playing with nothing
    // playing, so right[0] is currently the reachable end of the right arm.
    await compass.show(const CompassSlot(CompassArm.right, 0));
    await tester.pump();

    var maxBounceProgress = 0.0;
    void watchBounce() {
      final s = compass.stage.value;
      if (s != null && s.bounce) {
        s.addListener(() {
          if (s.ready && s.progress > maxBounceProgress) {
            maxBounceProgress = s.progress;
          }
        });
      }
    }

    compass.stage.addListener(watchBounce);

    // 1. Fast 40ms flick past right[0] when capture takes 55ms still crests
    // and springs back cleanly.
    compass.captureOverride = ({required int width}) async {
      await Future<void>.delayed(const Duration(milliseconds: 55));
      return shot!.clone();
    };
    await tester.timedDragFrom(
      const Offset(988, 300),
      const Offset(-240, 0),
      const Duration(milliseconds: 40),
      frequency: 120,
    );
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(maxBounceProgress, greaterThan(0.03));
    expect(compass.stage.value, isNull);
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    // 2. Swiping across a side (pulling up from the bottom edge while on
    // right[0]) also bounces elastically and springs back to right[0] to show
    // that no view sits below this side slot.
    maxBounceProgress = 0.0;
    CompassMove? crossBounceMove;
    void watchCrossMove() {
      final s = compass.stage.value;
      if (s != null && s.bounce) crossBounceMove = s.move;
    }

    compass.stage.addListener(watchCrossMove);
    compass.captureOverride = ({required int width}) async => shot!.clone();
    await tester.timedDragFrom(
      const Offset(500, 588),
      const Offset(0, -250),
      const Duration(milliseconds: 100),
    );
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    compass.stage.removeListener(watchCrossMove);
    expect(crossBounceMove, CompassMove.down);
    expect(maxBounceProgress, greaterThan(0.03));
    expect(compass.stage.value, isNull);
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    // 3. Chained reverse swipe mid-bounce interrupts the rebound immediately
    // and moves back to center.
    await tester.timedDragFrom(
      const Offset(988, 300),
      const Offset(-240, 0),
      const Duration(milliseconds: 60),
    );
    await tester.pump(const Duration(milliseconds: 60));
    expect(compass.stage.value?.bounce, isTrue);

    await tester.timedDragFrom(
      const Offset(12, 300),
      const Offset(500, 0),
      const Duration(milliseconds: 100),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(compass.current.value, CompassSlot.center);

    compass.stage.removeListener(watchBounce);
    disposed = true;
    compass.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Anywhere on screen mode scrolls vertical lists on a side arm '
      'before bouncing at the scroll boundary and two-finger cross-arm swipes '
      'bounce immediately', (tester) async {
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final shot = await tester.runAsync(() => _solidImage(200, 120));
    addTearDown(() => shot?.dispose());

    SharedPreferences.setMockInitialValues({
      'ks.nav.compass_trigger': 'anywhere',
      'ks.nav.compass_layout': jsonEncode({
        'center': {'kind': 'native_dashboard', 'path': 'wall'},
        'right': [
          {'kind': 'alarms'},
        ],
      }),
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    c.nativeDashboards.dashboards.value = {'wall': _native('wall')};
    _stubOverlayCommands(c);

    final compass = CompassController(c)..start();
    compass.captureOverride = ({required int width}) async => shot!.clone();
    final scrollCtrl = ScrollController();
    var disposed = false;
    addTearDown(() async {
      scrollCtrl.dispose();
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
                ListView.builder(
                  controller: scrollCtrl,
                  itemCount: 30,
                  itemExtent: 80,
                  itemBuilder: (_, i) => Text('row $i'),
                ),
                CompassStageView(controller: compass),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await compass.show(const CompassSlot(CompassArm.right, 0));
    await tester.pump();

    var bounceCount = 0;
    CompassMove? lastBounceMove;
    compass.stage.addListener(() {
      final s = compass.stage.value;
      if (s != null && s.bounce) {
        bounceCount++;
        lastBounceMove = s.move;
      }
    });

    // 1. One-finger interior upward drag scrolls the list without triggering a
    // cross-arm bounce.
    await tester.timedDragFrom(
      const Offset(500, 420),
      const Offset(0, -220),
      const Duration(milliseconds: 120),
    );
    await tester.pumpAndSettle();
    expect(scrollCtrl.offset, greaterThan(100));
    expect(bounceCount, 0);

    // 2. Two-finger parallel upward drag in the middle of the list bounces
    // immediately even when the list can still scroll vertically.
    final f1 = await tester.startGesture(const Offset(460, 400));
    final f2 = await tester.startGesture(const Offset(540, 400));
    for (var i = 0; i < 6; i++) {
      await f1.moveBy(const Offset(0, -35));
      await f2.moveBy(const Offset(0, -35));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await f1.up();
    await f2.up();
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(bounceCount, 1);
    expect(lastBounceMove, CompassMove.down);
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    // 3. Pulling down past the top boundary of the list in Anywhere mode
    // triggers the upward cross-arm bounce cleanly.
    scrollCtrl.jumpTo(0);
    await tester.pump();
    await tester.timedDragFrom(
      const Offset(500, 180),
      const Offset(0, 220),
      const Duration(milliseconds: 120),
    );
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(bounceCount, 2);
    expect(lastBounceMove, CompassMove.up);
    expect(compass.current.value, const CompassSlot(CompassArm.right, 0));

    disposed = true;
    compass.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });
}
