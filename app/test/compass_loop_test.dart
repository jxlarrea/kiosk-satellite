import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/managers/navigation/compass_layout.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/compass/compass_controller.dart';
import 'package:kiosk_satellite/ui/compass/compass_stage.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ui.Image> _solidImage(int w, int h) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = const Color(0xFF336699),
  );
  return recorder.endRecording().toImage(w, h);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
  });

  testWidgets('a swipe past the end of a row brings the other end in from '
      'right next to it and Loop views off springs back', (tester) async {
    tester.view.physicalSize = const Size(1000, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shot = await tester.runAsync(() => _solidImage(200, 120));
    addTearDown(() => shot?.dispose());

    SharedPreferences.setMockInitialValues({
      'ks.nav.compass_layout': jsonEncode({
        'center': {'kind': 'menu'},
        'left': [
          {'kind': 'todo'},
          {'kind': 'calendar'},
        ],
        'right': [
          {'kind': 'alarms'},
        ],
      }),
    });
    final c = AppContainer();
    await c.settings.init();
    c.device.appVersion = 'test';
    for (final (name, notifier, value) in [
      ('openCalendar', c.calendar.visible, true),
      ('hideCalendar', c.calendar.visible, false),
      ('openAlarms', c.alarms.visible, true),
      ('hideAlarms', c.alarms.visible, false),
    ]) {
      c.commands.register(
        Command(
          name: name,
          description: name,
          handler: (_) async {
            notifier.value = value;
            return const CommandResult.ok();
          },
        ),
      );
    }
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

    const alarms = CompassSlot(CompassArm.right, 0);
    const calendar = CompassSlot(CompassArm.left, 1);
    expect(c.settings.get(defs.navCompassLoop), isTrue);
    await compass.show(alarms);
    await tester.pump();

    /// Drags in from a side edge and returns the stage before letting go.
    Future<CompassStageModel?> swipe(double from, double by) async {
      final g = await tester.startGesture(Offset(from, 300));
      for (var i = 0; i < 12; i++) {
        await g.moveBy(Offset(by, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final stage = compass.stage.value;
      await g.up();
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      return stage;
    }

    List<(String, int, int)> tiles(CompassStageModel stage) => [
      for (final t in stage.tiles) (t.view.key, t.dx, t.dy),
    ];

    // Past alarms, the calendar comes in from the right.
    var stage = await swipe(988, -50);
    expect(stage?.bounce, isFalse);
    expect(stage?.travel, const Offset(1, 0));
    expect(
      tiles(stage!),
      unorderedEquals([
        ('alarms', 0, 0),
        ('menu', -1, 0),
        ('calendar', 1, 0),
        ('todo', 2, 0),
      ]),
    );
    expect(compass.current.value, calendar);
    expect(c.calendar.visible.value, isTrue);
    expect(c.alarms.visible.value, isFalse);

    // The swipe back leads to alarms again, in from the left.
    stage = await swipe(12, 50);
    expect(stage?.travel, const Offset(-1, 0));
    expect(
      tiles(stage!),
      unorderedEquals([
        ('calendar', 0, 0),
        ('todo', 1, 0),
        ('alarms', -1, 0),
        ('menu', -2, 0),
      ]),
    );
    expect(compass.current.value, alarms);

    // With the setting off the row ends at alarms.
    await c.settings.setFromJson(defs.navCompassLoop.key, false);
    stage = await swipe(988, -50);
    expect(stage?.bounce, isTrue);
    expect(compass.current.value, alarms);

    disposed = true;
    compass.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });
}
