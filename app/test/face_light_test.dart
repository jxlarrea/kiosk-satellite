import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/flashlight/flashlight_manager.dart';
import 'package:kiosk_satellite/managers/ground_control/face_light.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/ui/face_light_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Vision Match > Face light: the screen light or the flashlight for a
/// face Ground Control finds too dark to recognize, when it comes on and
/// what turns it off.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const torch = MethodChannel('kiosk_satellite/flashlight');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late EventBus bus;
  late CommandRegistry commands;
  late SettingsManager settings;
  late FaceLight light;

  /// What the flashlight was switched to, and what the panel was held at
  /// (null: handed back).
  late List<Object?> torchSets;
  late List<double?> holds;
  late double panel;
  late bool alarm;

  void build(
    FakeAsync async, {
    Map<String, Object> stored = const {},
    bool flash = true,
    double startPanel = 0,
  }) {
    SharedPreferences.setMockInitialValues({
      'ks.screensaver.face_light': true,
      ...stored,
    });
    defs.deviceHiddenKeys.remove(defs.screensaverFaceLightSource.key);
    torchSets = [];
    holds = [];
    panel = startPanel;
    alarm = false;
    messenger.setMockMethodCallHandler(torch, (call) async {
      if (call.method == 'describe') return {'present': flash};
      if (call.method == 'set') torchSets.add((call.arguments as Map)['on']);
      return null;
    });
    bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log)
      ..register(
        Command(
          name: 'getBrightness',
          description: 'fake',
          handler: (_) async => CommandResult.ok(panel),
        ),
      )
      ..register(
        Command(
          name: 'faceLightBrightness',
          description: 'fake',
          handler: (p) async {
            if (alarm) return const CommandResult.fail('An alarm holds it.');
            holds.add((p['level'] as num?)?.toDouble());
            return const CommandResult.ok();
          },
        ),
      );
    settings = SettingsManager(bus, commands, log);
    settings.init();
    async.flushMicrotasks();
    final flashlight = FlashlightManager(bus, commands, log, settings);
    flashlight.init();
    async.flushMicrotasks();
    light = FaceLight(bus, commands, log, settings, flashlight);
    light.init();
    async.flushMicrotasks();
  }

  void screensaver(FakeAsync async, bool active) {
    bus.publish(ScreensaverStateChanged(active: active));
    async.flushMicrotasks();
  }

  /// Ground Control asks for a light. Answers the light that came on.
  String? want(FakeAsync async) {
    String? got;
    light.wanted().then((source) => got = source);
    async.flushMicrotasks();
    return got;
  }

  tearDown(() {
    messenger.setMockMethodCallHandler(torch, null);
    defs.deviceHiddenKeys.remove(defs.screensaverFaceLightSource.key);
  });

  test('the screen light fades in over the screensaver up to its '
      'brightness and raises a dark panel for it', () {
    fakeAsync((async) {
      build(async);
      screensaver(async, true);
      expect(want(async), 'screen');
      expect(holds, [0.25]);
      final screen = light.screen.value!;
      expect(screen.opacity, 1.0);
      expect(screen.fade, const Duration(seconds: 3));
      expect(torchSets, isEmpty);
    });
  });

  test('its brightness and its fade follow their settings', () {
    fakeAsync((async) {
      build(
        async,
        stored: {
          'ks.screensaver.face_light_brightness': 0.1,
          'ks.screensaver.face_light_fade': 6.5,
        },
      );
      screensaver(async, true);
      expect(want(async), 'screen');
      expect(holds, [0.1]);
      expect(light.screen.value!.fade, const Duration(milliseconds: 6500));
    });
  });

  test('a panel already brighter is left alone and the light stops at the '
      'opacity that gives the same light', () {
    fakeAsync((async) {
      build(async, startPanel: 0.5);
      screensaver(async, true);
      expect(want(async), 'screen');
      expect(holds, isEmpty);
      expect(light.screen.value!.opacity, closeTo(0.5, 0.001));
      bus.publish(const FaceInViewChanged(id: 'ana', name: 'Ana'));
      async.flushMicrotasks();
      async.elapse(FaceLight.fadeOut);
      // Nothing was held, so nothing is handed back.
      expect(holds, isEmpty);
    });
  });

  test('no screen light without a screensaver: a dashboard is not covered', () {
    fakeAsync((async) {
      build(async);
      expect(want(async), isNull);
      expect(light.screen.value, isNull);
      expect(holds, isEmpty);
      // Nothing came on, so nothing rests: it can light once one shows.
      screensaver(async, true);
      expect(want(async), 'screen');
    });
  });

  test('a name turns the light off and the panel goes back once it faded', () {
    fakeAsync((async) {
      build(async);
      screensaver(async, true);
      want(async);
      bus.publish(const FaceInViewChanged(id: 'ana', name: 'Ana'));
      async.flushMicrotasks();
      expect(light.source, isNull);
      expect(light.screen.value, isNull);
      // Still held while the view fades out.
      expect(holds, [0.25]);
      async.elapse(FaceLight.fadeOut);
      expect(holds, [0.25, null]);
    });
  });

  test('nobody known in view leaves the light on', () {
    fakeAsync((async) {
      build(async);
      screensaver(async, true);
      want(async);
      bus.publish(const FaceInViewChanged());
      async.flushMicrotasks();
      expect(light.source, 'screen');
    });
  });

  test('it goes off when nobody looks at the kiosk anymore', () {
    fakeAsync((async) {
      build(async);
      screensaver(async, true);
      want(async);
      // Looks with a face looking at the kiosk keep it on.
      for (var i = 0; i < 4; i++) {
        async.elapse(const Duration(seconds: 1));
        light.look(facing: true);
      }
      expect(light.source, 'screen');
      // A face turned away, or no face, does not.
      async.elapse(const Duration(seconds: 1));
      light.look(facing: false);
      async.elapse(FaceLight.away);
      expect(light.source, isNull);
    });
  });

  test('it goes off after its longest time even with someone looking', () {
    fakeAsync((async) {
      build(async);
      screensaver(async, true);
      want(async);
      for (var i = 0; i < FaceLight.maxOn.inSeconds - 1; i++) {
        async.elapse(const Duration(seconds: 1));
        light.look(facing: true);
      }
      expect(light.source, 'screen');
      async.elapse(const Duration(seconds: 1));
      expect(light.source, isNull);
    });
  });

  test('it rests after it was on, so a face with no name does not make it '
      'blink', () {
    fakeAsync((async) {
      build(async);
      screensaver(async, true);
      want(async);
      async.elapse(FaceLight.away);
      expect(light.source, isNull);
      expect(light.resting, isTrue);
      expect(want(async), isNull);
      async.elapse(FaceLight.cooldown - const Duration(seconds: 1));
      expect(want(async), isNull);
      async.elapse(const Duration(seconds: 1));
      expect(want(async), 'screen');
    });
  });

  test('a second ask while it is on changes nothing', () {
    fakeAsync((async) {
      build(async);
      screensaver(async, true);
      expect(want(async), 'screen');
      expect(want(async), isNull);
      expect(holds, [0.25]);
    });
  });

  test('the screensaver going takes the screen light with it', () {
    fakeAsync((async) {
      build(async);
      screensaver(async, true);
      want(async);
      screensaver(async, false);
      expect(light.source, isNull);
      expect(light.screen.value, isNull);
      async.elapse(FaceLight.fadeOut);
      expect(holds, [0.25, null]);
    });
  });

  test('an alarm that holds the panel keeps the screen light off', () {
    fakeAsync((async) {
      build(async);
      screensaver(async, true);
      alarm = true;
      expect(want(async), isNull);
      expect(light.screen.value, isNull);
      expect(light.resting, isFalse);
    });
  });

  test('the flashlight comes on with no screensaver and goes back off', () {
    fakeAsync((async) {
      build(async, stored: {'ks.screensaver.face_light_source': 'flashlight'});
      expect(want(async), 'flashlight');
      expect(torchSets, [true]);
      expect(light.screen.value, isNull);
      expect(holds, isEmpty);
      bus.publish(const FaceInViewChanged(id: 'ana', name: 'Ana'));
      async.flushMicrotasks();
      expect(torchSets, [true, false]);
      // The Flashlight switch was never touched.
      expect(settings.get(defs.cameraFlashlight), isFalse);
    });
  });

  test('a flashlight that is on by its switch stays on after', () {
    fakeAsync((async) {
      build(
        async,
        stored: {
          'ks.screensaver.face_light_source': 'flashlight',
          'ks.camera.flashlight': true,
        },
      );
      torchSets.clear();
      expect(want(async), 'flashlight');
      async.elapse(FaceLight.maxOn);
      expect(light.source, isNull);
      expect(torchSets, isEmpty);
    });
  });

  test('a device without a flash hides the choice and uses the screen', () {
    fakeAsync((async) {
      build(
        async,
        flash: false,
        stored: {'ks.screensaver.face_light_source': 'flashlight'},
      );
      expect(
        defs.deviceHiddenKeys,
        contains(defs.screensaverFaceLightSource.key),
      );
      screensaver(async, true);
      expect(want(async), 'screen');
      expect(torchSets, isEmpty);
    });
  });

  test('turned off, it lights nothing and a light that is on goes off', () {
    fakeAsync((async) {
      build(async);
      screensaver(async, true);
      want(async);
      settings.set(defs.screensaverFaceLight, false);
      async.flushMicrotasks();
      expect(light.source, isNull);
      async.elapse(FaceLight.cooldown);
      expect(want(async), isNull);
    });
  });

  test('a touch in the dark lights it at once, rest or not, and waits for '
      'a face before nobody looking counts', () {
    fakeAsync((async) {
      build(async);
      screensaver(async, true);
      // A light that was on and ran out leaves it resting.
      want(async);
      async.elapse(FaceLight.away);
      async.elapse(FaceLight.fadeOut);
      expect(light.resting, isTrue);
      holds.clear();

      String? got;
      light.touched().then((source) => got = source);
      async.flushMicrotasks();
      expect(got, 'screen');
      expect(holds, [0.25]);
      // No face yet: it stays past the time nobody looking would end it.
      async.elapse(FaceLight.away + const Duration(seconds: 1));
      expect(light.source, 'screen');
      // Once a face looked at the kiosk, it leaving turns the light off.
      light.look(facing: true);
      async.elapse(FaceLight.away);
      expect(light.source, isNull);
    });
  });

  test('a touch with Face light off lights nothing', () {
    fakeAsync((async) {
      build(async, stored: {'ks.screensaver.face_light': false});
      screensaver(async, true);
      String? got = 'unset';
      light.touched().then((source) => got = source);
      async.flushMicrotasks();
      expect(got, isNull);
      expect(light.screen.value, isNull);
    });
  });

  test('while the light is on the face looks are asked to go on, and no '
      'longer once it is off', () {
    fakeAsync((async) {
      build(async);
      var asked = 0;
      light.keepLooking = () => asked++;
      screensaver(async, true);
      want(async);
      expect(asked, 1);
      light.look(facing: true);
      async.elapse(FaceLight.lookSpan);
      expect(asked, 2);
      bus.publish(const FaceInViewChanged(id: 'ana', name: 'Ana'));
      async.flushMicrotasks();
      async.elapse(FaceLight.lookSpan * 3);
      expect(asked, 2);
      // A preview needs no looks.
      commands.execute('faceLightPreview', const {});
      async.flushMicrotasks();
      async.elapse(FaceLight.maxOn);
      expect(asked, 2);
    });
  });

  test('a preview shows the light with no screensaver, nobody looking and '
      'the setting off, and is not a use', () {
    fakeAsync((async) {
      build(async, stored: {'ks.screensaver.face_light': false});
      CommandResult? result;
      commands.execute('faceLightPreview', const {}).then((r) => result = r);
      async.flushMicrotasks();
      expect(result!.data, {'light': 'screen'});
      expect(holds, [0.25]);
      expect(light.screen.value, isNotNull);
      // A second one while it shows is refused.
      commands.execute('faceLightPreview', const {}).then((r) => result = r);
      async.flushMicrotasks();
      expect(result!.ok, isFalse);
      // It stays for its whole time with nobody looking.
      async.elapse(FaceLight.maxOn - const Duration(seconds: 1));
      expect(light.source, 'screen');
      async.elapse(const Duration(seconds: 1));
      expect(light.source, isNull);
      expect(light.resting, isFalse);
      async.elapse(FaceLight.fadeOut);
      expect(holds, [0.25, null]);
    });
  });

  testWidgets('the overlay fades the light in and out and answers no touch', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'ks.screensaver.face_light': true});
    messenger.setMockMethodCallHandler(
      torch,
      (call) async => call.method == 'describe' ? {'present': false} : null,
    );
    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log)
      ..register(
        Command(
          name: 'getBrightness',
          description: 'fake',
          handler: (_) async => const CommandResult.ok(0.0),
        ),
      )
      ..register(
        Command(
          name: 'faceLightBrightness',
          description: 'fake',
          handler: (_) async => const CommandResult.ok(),
        ),
      );
    final settings = SettingsManager(bus, commands, log);
    await settings.init();
    final flashlight = FlashlightManager(bus, commands, log, settings);
    await flashlight.init();
    final light = FaceLight(bus, commands, log, settings, flashlight);
    await light.init();
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
              ),
            ),
            FaceLightOverlay(light: light),
          ],
        ),
      ),
    );
    double? alpha() {
      final box = find.descendant(
        of: find.byType(FaceLightOverlay),
        matching: find.byType(ColoredBox),
      );
      if (box.evaluate().isEmpty) return null;
      return tester.widget<ColoredBox>(box).color.a;
    }

    expect(alpha(), isNull);
    bus.publish(const ScreensaverStateChanged(active: true));
    await tester.pump();
    expect(await light.wanted(), 'screen');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1500));
    expect(alpha(), closeTo(0.5, 0.02));
    light.look(facing: true);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(alpha(), closeTo(1.0, 0.001));
    await tester.tap(find.byType(FaceLightOverlay), warnIfMissed: false);
    expect(taps, 1);
    bus.publish(const FaceInViewChanged(id: 'ana', name: 'Ana'));
    await tester.pump();
    await tester.pump();
    await tester.pump(FaceLight.fadeOut ~/ 2);
    expect(alpha(), closeTo(0.5, 0.05));
    await tester.pump(FaceLight.fadeOut);
    expect(alpha(), isNull);
    // Let the rest run out: no timer is left behind.
    await tester.pump(FaceLight.cooldown);
  });
}
