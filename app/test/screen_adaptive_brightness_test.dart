import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/btproxy/esp_entities.dart';
import 'package:kiosk_satellite/managers/screen/adaptive_brightness.dart';
import 'package:kiosk_satellite/managers/screen/screen_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
// ignore: depend_on_referenced_packages
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';

/// Adaptive brightness (issue #343) in the screen manager: the ceiling is
/// the bright-room level (Maximum brightness, or the screensaver's own
/// slider), the panel gets it times the factor the room's light sets, the
/// screensaver deals in ceilings, and everything else turns the knob:
/// Default brightness, or Maximum brightness with the switch on.
class _NoopWakelock extends WakelockPlusPlatformInterface {
  @override
  Future<void> toggle({required bool enable}) async {}

  @override
  Future<bool> get enabled async => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('kiosk_satellite/brightness');

  /// The fake panel and the fake light sensor.
  late double panel;
  late List<double> writes;
  late List<BrightnessChanged> published;
  late bool present;
  late double? lux;
  late EventBus bus;
  late SettingsManager settings;
  late CommandRegistry commands;
  late ScreenManager screen;

  /// Let a write's platform round trip and the bus delivery after it run.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 20));

  Future<void> build(
    Map<String, Object> initial, {
    bool sensor = true,
    double? startLux = 5,
    bool startLive = false,
    double startPanel = 0.5,
    Duration gap = Duration.zero,
    Duration delayUnit = Duration.zero,
    Duration interactionHold = Duration.zero,
    DateTime Function()? now,
  }) async {
    panel = startPanel;
    writes = [];
    published = [];
    present = sensor;
    lux = startLux;
    wakelockPlusPlatformInstance = _NoopWakelock();
    SharedPreferences.setMockInitialValues(initial);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'get':
              return panel;
            case 'set':
              final level = (call.arguments as Map)['level'] as double;
              panel = level;
              writes.add(level);
              return true;
            default:
              return null;
          }
        });
    bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log);
    // The adaptive light manager's probe, as the screen manager sees it.
    commands.register(
      Command(
        name: 'getAdaptiveLight',
        description: 'fake',
        handler: (_) async => CommandResult.ok({
          'source': present ? 'sensor' : 'none',
          'lux': present ? lux : null,
          'live': present && startLive,
        }),
      ),
    );
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    bus.on<BrightnessChanged>().listen(published.add);
    screen = ScreenManager(
      bus,
      commands,
      log,
      settings,
      adaptiveWriteGap: gap,
      adaptiveDelayUnit: delayUnit,
      adaptiveInteractionHold: interactionHold,
      now: now,
    );
    await screen.init();
    // The bus delivers on a microtask: let init's publishes land.
    await settle();
  }

  /// The native observer reporting a system value that moved the panel.
  Future<void> observe(double level) async {
    panel = level;
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('brightnessChanged', level),
          ),
          (_) {},
        );
    await settle();
  }

  /// A new reading from the light adaptive brightness follows.
  AdaptiveLightChanged light(double lux, {String source = 'sensor'}) =>
      AdaptiveLightChanged(source: source, lux: lux, live: true);

  Future<double?> ceiling() async =>
      (await commands.execute('getBrightness', const {'ceiling': true})).data
          as double?;
  Future<double?> panelLevel() async =>
      (await commands.execute('getBrightness', const {'panel': true})).data
          as double?;
  Future<double?> knob() async =>
      (await commands.execute('getBrightness', const {})).data as double?;

  /// Adaptive on with Minimum 20% and Maximum 80%: a floor of 0.25.
  const on = {
    'ks.screen.adaptive_brightness': true,
    'ks.screen.adaptive_min_brightness': 0.2,
    'ks.screen.adaptive_max_brightness': 0.8,
    'ks.screen.adaptive_dark_lux': 5,
    'ks.screen.adaptive_bright_lux': 500,
  };

  tearDown(() => screen.dispose());

  test('a session starting in the dark lands at Maximum brightness dimmed '
      'to Minimum, and Default brightness stands down', () async {
    await build({
      ...on,
      'ks.screen.set_brightness_on_launch': true,
      'ks.screen.default_brightness': 0.5,
    });
    expect(writes, [closeTo(0.2, 0.001)]);
    expect(await ceiling(), 0.8);
    expect(await panelLevel(), closeTo(0.2, 0.001));
    // The Screen light reads Maximum brightness; the event carries the
    // panel too, for the diagnostic sensor.
    expect(await knob(), 0.8);
    expect(published.single.level, 0.8);
    expect(published.single.panel, closeTo(0.2, 0.001));
  });

  test('the room brightening lifts the panel toward Maximum, with no '
      'setting moving, and the panel sensor hears each step', () async {
    await build(on);
    published.clear();
    bus.publish(light(500));
    await settle();
    expect(writes.last, closeTo(0.8, 0.001));
    expect(published.single.panel, closeTo(0.8, 0.001));
    expect(published.single.level, 0.8);
    expect(await ceiling(), 0.8);
  });

  test('a step the eye cannot see is not written', () async {
    await build(on);
    // 5 -> 5.5 lx moves the factor by a hair.
    bus.publish(light(5.5));
    await settle();
    expect(writes, hasLength(1));
  });

  // Issue #2274: with a fixed 3% step the panel stopped just under 3%.
  test('a dark room reaches a Minimum brightness below 1%', () async {
    await build({
      ...on,
      'ks.screen.adaptive_min_brightness': 0.004,
    }, startLux: 500);
    expect(panel, closeTo(0.8, 1e-9));
    bus.publish(light(5.8));
    await settle();
    expect(panel, closeTo(0.03, 0.001));
    bus.publish(light(5));
    await settle();
    expect(panel, closeTo(0.004, 1e-9));
  });

  test('a small step is written where the panel is nearly dark', () async {
    await build({...on, 'ks.screen.adaptive_min_brightness': 0.004});
    expect(panel, closeTo(0.004, 1e-9));
    // 0.4% to about 1.2%: nothing at 80%, three times as bright here.
    bus.publish(light(5.25));
    await settle();
    expect(panel, closeTo(0.0124, 0.001));
  });

  test('the screensaver sets a ceiling and reads back what it set, in any '
      'light', () async {
    await build(on);
    await commands.execute('setBrightness', {'level': 0.2, 'ceiling': true});
    await settle();
    expect(writes.last, closeTo(0.05, 0.001));
    expect(await ceiling(), 0.2);
    bus.publish(light(500));
    await settle();
    expect(writes.last, closeTo(0.2, 0.001));
    expect(await ceiling(), 0.2);
  });

  test('a knob write (Home Assistant) with the switch on sets Maximum '
      'brightness, and the panel follows through the curve', () async {
    await build(on);
    // ESPHome carries a float32: 0.4 arrives as 0.4000000059604645.
    await commands.execute('setBrightness', {'level': 0.4000000059604645});
    await settle();
    expect(settings.get(defs.adaptiveMaxBrightness), 0.4);
    // Minimum 0.2 over Maximum 0.4 is a floor of 0.5 at 5 lx.
    expect(writes.last, closeTo(0.2, 0.001));
    expect(await knob(), 0.4);
    expect(published.last.level, 0.4);
    expect(published.last.panel, closeTo(0.2, 0.001));
    bus.publish(light(500));
    await settle();
    expect(writes.last, closeTo(0.4, 0.001));
  });

  test('a knob write below Minimum is refused and the mirrors go back to '
      'the level that stands', () async {
    await build(on);
    published.clear();
    final res = await commands.execute('setBrightness', {'level': 0.1});
    await settle();
    expect(res.ok, isFalse);
    expect(res.error, contains('Maximum brightness must be above'));
    expect(settings.get(defs.adaptiveMaxBrightness), 0.8);
    expect(writes, hasLength(1));
    expect(published.last.level, 0.8);
  });

  test('a knob write with the switch off sets Default brightness and the '
      'panel, whether or not the launch gate is on', () async {
    await build({});
    await commands.execute('setBrightness', {'level': 0.3});
    await settle();
    expect(settings.get(defs.defaultBrightness), 0.3);
    expect(writes.last, closeTo(0.3, 0.001));
    expect(await knob(), closeTo(0.3, 0.001));
  });

  test(
    'ESPHome can save zero brightness and write zero to the panel',
    () async {
      await build({});
      final surface = EspEntitySurface(bus, commands, Logger(), settings);
      await surface.handleService('set_brightness', {'brightness': 0});
      await settle();
      expect(settings.get(defs.defaultBrightness), 0.0);
      expect(writes.last, 0.0);
      expect(await knob(), 0.0);
      expect(published.last.level, 0.0);
      expect(published.last.panel, 0.0);
    },
  );

  test('a knob turned under a screensaver that leaves brightness alone '
      'lands at once', () async {
    await build({});
    bus.publish(const ScreensaverStateChanged(active: true));
    await settle();
    // A clock with Screensaver brightness off: no ceiling write came in.
    await commands.execute('setBrightness', {'level': 0.4});
    await settle();
    expect(settings.get(defs.defaultBrightness), 0.4);
    expect(writes.last, closeTo(0.4, 0.001));
    // Same with the switch on: Maximum lands, dimmed for the room.
    await build(on);
    bus.publish(const ScreensaverStateChanged(active: true));
    await settle();
    await settings.set(defs.adaptiveMaxBrightness, 0.4);
    await settle();
    expect(writes.last, closeTo(0.2, 0.001));
  });

  test('a knob turned under the screensaver waits for it to end', () async {
    await build(on);
    bus.publish(const ScreensaverStateChanged(active: true));
    await settle();
    await commands.execute('setBrightness', {'level': 0.2, 'ceiling': true});
    await settle();
    expect(writes.last, closeTo(0.05, 0.001));
    await commands.execute('setBrightness', {'level': 0.4});
    await settle();
    expect(settings.get(defs.adaptiveMaxBrightness), 0.4);
    expect(writes.last, closeTo(0.05, 0.001));
    // The mirrors already read the new level.
    expect(published.last.level, 0.4);
    // The screensaver restores what it saved, then the knob lands.
    await commands.execute('setBrightness', {'level': 0.8, 'ceiling': true});
    bus.publish(const ScreensaverStateChanged(active: false));
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(await ceiling(), 0.4);
    expect(writes.last, closeTo(0.2, 0.001));
  });

  test('a screensaver that dims before announcing itself owns the panel '
      '(issue #569)', () async {
    // start() applies the visuals, then publishes: the black mode's dim
    // reaches the screen manager before ScreensaverStateChanged does.
    await build({});
    await commands.execute('setBrightness', {'level': 0.0, 'ceiling': true});
    await settle();
    expect(writes.last, 0.0);
    bus.publish(const ScreensaverStateChanged(active: true));
    await settle();
    // The slider moved from the remote admin while the screensaver shows.
    await commands.execute('setBrightness', {'level': 0.5});
    await settle();
    expect(settings.get(defs.defaultBrightness), 0.5);
    expect(writes.last, 0.0, reason: 'a black screensaver stays dark');
    // Dismissal: the screensaver restores what it saved, then the knob
    // lands instead of being lost to that restore.
    await commands.execute('setBrightness', {'level': 0.8, 'ceiling': true});
    bus.publish(const ScreensaverStateChanged(active: false));
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(writes.last, closeTo(0.5, 0.001));
  });

  test('Maximum brightness moving re-anchors the ceiling at once', () async {
    await build(on);
    await settings.set(defs.adaptiveMaxBrightness, 0.4);
    await settle();
    expect(writes.last, closeTo(0.2, 0.001));
    expect(await ceiling(), 0.4);
  });

  test('turning the switch off goes back to Default brightness where it is '
      'set, else to the ceiling undimmed', () async {
    await build({
      ...on,
      'ks.screen.set_brightness_on_launch': true,
      'ks.screen.default_brightness': 0.6,
    });
    await settings.set(defs.adaptiveBrightness, false);
    await settle();
    expect(writes.last, closeTo(0.6, 0.001));

    await build(on);
    await settings.set(defs.adaptiveBrightness, false);
    await settle();
    expect(writes.last, closeTo(0.8, 0.001));
    expect(await panelLevel(), closeTo(0.8, 0.001));
  });

  test('turning it on writes Maximum brightness dimmed for the room', () async {
    await build({
      'ks.screen.adaptive_min_brightness': 0.2,
      'ks.screen.adaptive_max_brightness': 0.8,
    }, startPanel: 0.7);
    await settings.set(defs.adaptiveBrightness, true);
    await settle();
    expect(writes.last, closeTo(0.2, 0.001));
    expect(await ceiling(), 0.8);
  });

  test("the observer's echo of this app's own write is not a new ceiling; "
      'a change made elsewhere is', () async {
    await build(on, startLux: 500);
    published.clear();
    await observe(0.8);
    expect(published, isEmpty);
    // Quick settings moved the panel to 50% with the factor at 1.
    await observe(0.5);
    expect(published.single.panel, 0.5);
    expect(await ceiling(), 0.5);
    // At the floor now: the external value is undone by the factor.
    bus.publish(light(5));
    await settle();
    expect(writes.last, closeTo(0.125, 0.001));
    await observe(0.05);
    expect(await ceiling(), closeTo(0.2, 0.001));
  });

  test('without adaptive brightness ceiling and panel are one number, and '
      'Default brightness works as before', () async {
    await build({
      'ks.screen.set_brightness_on_launch': true,
      'ks.screen.default_brightness': 0.6,
    });
    expect(writes, [0.6]);
    await observe(0.3);
    expect(published.last.level, 0.3);
    expect(published.last.panel, 0.3);
    expect(await ceiling(), 0.3);
    expect(await panelLevel(), 0.3);
  });

  // Issue #911: the switch no longer needs the device's sensor. With
  // nothing to read the curve holds Maximum, and a Home Assistant entity
  // standing in for the sensor drives it like the sensor would.
  test('without a reading the switch holds Maximum brightness', () async {
    await build({
      ...on,
      'ks.screen.set_brightness_on_launch': true,
      'ks.screen.default_brightness': 0.6,
    }, sensor: false);
    expect(writes, [0.8]);
    expect(await knob(), 0.8);
  });

  test('an entity reading drives the panel like the sensor', () async {
    await build(on, sensor: false);
    expect(writes, [0.8]);
    bus.publish(light(5, source: 'entity'));
    await settle();
    expect(writes.last, closeTo(0.2, 0.001));
  });

  test('a source with no reading yet leaves the panel alone', () async {
    await build(on);
    expect(writes, [closeTo(0.2, 0.001)]);
    bus.publish(
      const AdaptiveLightChanged(source: 'entity', lux: null, live: false),
    );
    await settle();
    expect(writes, hasLength(1));
  });

  test(
    'an adaptive step right after another write waits out the gap',
    () async {
      await build(on, gap: const Duration(milliseconds: 60));
      await commands.execute('setBrightness', {'level': 0.8, 'ceiling': true});
      bus.publish(light(500));
      await settle();
      expect(writes, hasLength(2));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(writes, hasLength(3));
      expect(writes.last, closeTo(0.8, 0.001));
    },
  );

  // The curve's middle points (issue #742): a sensor that reads low in the
  // evening gets its climb where the readings actually are.
  test('the middle points shape the panel between the ends', () async {
    await build({
      ...on,
      'ks.screen.adaptive_point2_position': AdaptiveCurve.positionFor(
        10,
        5,
        500,
      ),
      'ks.screen.adaptive_point2_level': AdaptiveCurve.shareFor(0.3, 0.2, 0.8),
      'ks.screen.adaptive_point3_position': AdaptiveCurve.positionFor(
        15,
        5,
        500,
      ),
      'ks.screen.adaptive_point3_level': AdaptiveCurve.shareFor(0.7, 0.2, 0.8),
    });
    bus.publish(light(10));
    await settle();
    expect(writes.last, closeTo(0.3, 0.001));
    bus.publish(light(15));
    await settle();
    expect(writes.last, closeTo(0.7, 0.001));
    // Moving a middle point from the editor lands at once.
    await settings.set(
      defs.adaptivePoint3Level,
      AdaptiveCurve.shareFor(0.5, 0.2, 0.8),
    );
    await settle();
    expect(writes.last, closeTo(0.5, 0.001));
  });

  test('Home Assistant turning Maximum down stretches the middle points '
      'with it', () async {
    await build({
      ...on,
      'ks.screen.adaptive_point2_position': AdaptiveCurve.positionFor(
        10,
        5,
        500,
      ),
      'ks.screen.adaptive_point2_level': 0.5,
    }, startLux: 10);
    // Half way from Minimum 20% to Maximum 80%.
    expect(writes.last, closeTo(0.5, 0.001));
    await screen.setBrightness(0.6);
    await settle();
    // Half way from 20% to 60%.
    expect(writes.last, closeTo(0.4, 0.001));
  });

  // Issue #923: an e-ink reader's backlight, on in the dark and off in
  // daylight. Inverted, Dark room sits at Maximum and Bright room at
  // Minimum, and Home Assistant's Screen light still turns the top.
  test('an inverted curve dims the panel as the room brightens', () async {
    await build({
      ...on,
      'ks.screen.adaptive_min_brightness': 0,
      'ks.screen.adaptive_max_brightness': 1,
      'ks.screen.adaptive_dark_lux': 5,
      'ks.screen.adaptive_bright_lux': 6,
      'ks.screen.adaptive_inverted': true,
    }, startLux: 2);
    expect(writes.last, closeTo(1.0, 0.001));
    bus.publish(light(400));
    await settle();
    expect(writes.last, 0.0);
    bus.publish(light(3));
    await settle();
    expect(writes.last, closeTo(1.0, 0.001));
    await screen.setBrightness(0.6);
    await settle();
    expect(writes.last, closeTo(0.6, 0.001));
    expect(settings.get(defs.adaptiveMaxBrightness), closeTo(0.6, 0.001));
    // Turning it back over from the editor lands at once.
    await settings.set(defs.adaptiveInverted, false);
    await settle();
    expect(writes.last, 0.0);
  });

  // Vision Match > Face light: its screen light borrows the panel the way
  // an alarm's sunrise does.
  test('the face light holds the panel, keeps what was written meanwhile '
      'and hands it back', () async {
    await build({}, startPanel: 0.0);
    final before = writes.length;
    expect(
      (await commands.execute('faceLightBrightness', {'level': 0.25})).ok,
      isTrue,
    );
    expect(writes.last, 0.25);
    // The screensaver restoring its level under the light waits for it.
    await screen.setBrightness(0.8, ceiling: true);
    await settle();
    expect(writes.last, 0.25);
    await commands.execute('faceLightBrightness', const {'level': null});
    expect(writes.last, 0.8);
    expect(writes.length, before + 2);
  });

  test('the face light with nothing written meanwhile goes back to the '
      'level from before', () async {
    await build({}, startPanel: 0.1);
    await commands.execute('faceLightBrightness', {'level': 0.3});
    expect(writes.last, 0.3);
    await commands.execute('faceLightBrightness', const {'level': null});
    expect(writes.last, closeTo(0.1, 0.001));
    // Letting go twice writes nothing more.
    final count = writes.length;
    await commands.execute('faceLightBrightness', const {'level': null});
    expect(writes.length, count);
  });

  test('an alarm keeps the panel from the face light and takes it over '
      'from one that is on', () async {
    await build({}, startPanel: 0.1);
    await commands.execute('alarmBrightness', {'level': 0.6});
    expect(
      (await commands.execute('faceLightBrightness', {'level': 0.25})).ok,
      isFalse,
    );
    expect(writes.last, 0.6);
    // The face light letting go of a hold it never had changes nothing.
    await commands.execute('faceLightBrightness', const {'level': null});
    expect(writes.last, 0.6);
    await commands.execute('alarmBrightness', const {'level': null});
    expect(writes.last, closeTo(0.1, 0.001));

    await commands.execute('faceLightBrightness', {'level': 0.25});
    await commands.execute('alarmBrightness', {'level': 0.7});
    expect(writes.last, 0.7);
    // The alarm has it now: the face light's end does not drop the panel.
    await commands.execute('faceLightBrightness', const {'level': null});
    expect(writes.last, 0.7);
    await commands.execute('alarmBrightness', const {'level': null});
    expect(writes.last, closeTo(0.1, 0.001));
  });

  // Discussion #2004: passing bezel shadows and hands at the screen or
  // buttons must not pump the panel down and back up.
  test('a brief shadow clears inside the default 4s response delay with '
      'no panel write, while brightening still applies at once', () async {
    await build(
      on,
      startLux: 500,
      startLive: true,
      delayUnit: const Duration(milliseconds: 30),
    );
    expect(settings.get(defs.adaptiveResponseDelay), 4);
    expect(writes, [closeTo(0.8, 0.001)]);
    // A hand shades the bezel sensor for 60ms (< 4 * 30ms = 120ms), then
    // moves away.
    bus.publish(light(2));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(writes, hasLength(1));
    bus.publish(light(500));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(writes, hasLength(1));

    // Lights really go out and stay out past 120ms: the panel dims, and
    // turning the lights back on brightens at once without waiting 120ms.
    bus.publish(light(2));
    await Future<void>.delayed(const Duration(milliseconds: 160));
    expect(writes.last, closeTo(0.2, 0.001));
    bus.publish(light(500));
    await settle();
    expect(writes.last, closeTo(0.8, 0.001));
  });

  test('the first live reading of a session dims at once even with a '
      'response delay configured', () async {
    await build(
      {...on, 'ks.screen.adaptive_response_delay': 10},
      startLux: 500,
      startLive: false,
      delayUnit: const Duration(seconds: 1),
    );
    expect(writes, [closeTo(0.8, 0.001)]);
    // First live sample says the room is actually dark: no 10s wait.
    bus.publish(light(2));
    await settle();
    expect(writes.last, closeTo(0.2, 0.001));
  });

  test('dark-end sensor jitter does not starve dimming, and a late hand '
      'shadow cannot ride in on an earlier small dip', () async {
    var clock = DateTime(2026, 12, 18, 12);
    await build(
      on,
      startLux: 500,
      startLive: true,
      delayUnit: const Duration(milliseconds: 40),
      now: () => clock,
    );
    expect(writes, [closeTo(0.8, 0.001)]);

    // Lights go off and the sensor jitters between 2 lx and 10 lx inside
    // the 160ms (4 * 40ms) window: it still dims on schedule to the 10 lx
    // high-water mark instead of resetting the clock forever.
    bus.publish(light(2));
    await settle();
    clock = clock.add(const Duration(milliseconds: 60));
    bus.publish(light(10));
    await settle();
    clock = clock.add(const Duration(milliseconds: 50));
    bus.publish(light(3));
    await settle();
    clock = clock.add(const Duration(milliseconds: 50));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final levelAt10 = AdaptiveCurve.fromSettings(
      minLevel: 0.2,
      maxLevel: 0.8,
      darkLux: 5,
      brightLux: 500,
      point2Position: 1 / 3,
      point2Level: 1 / 3,
      point3Position: 2 / 3,
      point3Level: 2 / 3,
    ).levelAt(10);
    expect(writes.last, closeTo(levelAt10, 0.005));

    // Reset back to bright, then dip slightly (150 lx) and cast a deep
    // hand shadow (2 lx) right before the 160ms window closes.
    bus.publish(light(500));
    await settle();
    final before = writes.length;
    bus.publish(light(150));
    await settle();
    clock = clock.add(const Duration(milliseconds: 130));
    bus.publish(light(2));
    await settle();
    clock = clock.add(const Duration(milliseconds: 30));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(writes.length, greaterThan(before));
    // Panel stepped only to ~150 lx, never all the way down to 0.2.
    expect(writes.last, greaterThan(0.5));
    // Hand moves away back to 150 lx before the 2 lx sample matures.
    bus.publish(light(150));
    await settle();
    clock = clock.add(const Duration(milliseconds: 200));
    await Future<void>.delayed(const Duration(milliseconds: 180));
    expect(writes.last, greaterThan(0.5));
  });

  test('touches and hardware button presses hold darkening back on the '
      'device sensor, while a Home Assistant entity is unaffected', () async {
    await build(
      on,
      startLux: 500,
      startLive: true,
      delayUnit: const Duration(milliseconds: 25),
      interactionHold: const Duration(milliseconds: 120),
    );
    expect(writes, [closeTo(0.8, 0.001)]);

    // Tapping and pressing volume repeatedly shades the sensor past the
    // 100ms (4 * 25ms) response delay, yet the interaction hold keeps the
    // panel steady until the hand leaves and 500 lx returns.
    bus.publish(const UserInputObserved());
    bus.publish(light(2));
    for (var i = 0; i < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      bus.publish(const VolumeKeyPressed(direction: 'up'));
    }
    expect(writes, hasLength(1));
    // Hand moves away before the 120ms interaction hold expires.
    await Future<void>.delayed(const Duration(milliseconds: 40));
    bus.publish(light(500));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(writes, hasLength(1));

    // Following a Home Assistant entity: touching the tablet does not
    // hold the room entity back past the 100ms response delay.
    bus.publish(light(500, source: 'entity'));
    await settle();
    bus.publish(const ActivityDetected(source: 'touch'));
    bus.publish(light(2, source: 'entity'));
    await Future<void>.delayed(const Duration(milliseconds: 140));
    expect(writes.last, closeTo(0.2, 0.001));
  });

  test('setting response delay to 0 applies a waiting drop at once', () async {
    await build(
      {...on, 'ks.screen.adaptive_response_delay': 10},
      startLux: 500,
      startLive: true,
      delayUnit: const Duration(seconds: 1),
    );
    bus.publish(light(2));
    await settle();
    expect(writes, hasLength(1));
    await settings.set(defs.adaptiveResponseDelay, 0);
    await settle();
    expect(writes.last, closeTo(0.2, 0.001));
  });
}
