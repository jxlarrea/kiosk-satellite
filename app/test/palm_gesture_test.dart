import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/motion/motion_manager.dart';
import 'package:kiosk_satellite/managers/motion/native_motion.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The hand leg of the motion camera (the Show fingers gesture): a hand
/// mapping runs the camera whenever the screen is on, asks the native
/// side for hands and their fingers, and relays its reports as
/// [PalmDetected]; the
/// gesture gates (Lockdown Mode, kiosk Disable Gestures) keep the camera
/// unbound. The camera plugin is mocked at the EventChannel, as in
/// face_detection_test.dart.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var listens = 0;
  Map<Object?, Object?>? lastArgs;
  MockStreamHandlerEventSink? sink;
  final pauses = <bool>[];
  final holds = <bool>[];

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('kiosk_satellite/motion/control'),
          (call) async {
            if (call.method == 'setPaused') {
              pauses.add((call.arguments as Map)['paused'] as bool);
            }
            if (call.method == 'setHandsHeld') {
              holds.add((call.arguments as Map)['held'] as bool);
            }
            return null;
          },
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/permissions/methods'),
          (call) async => switch (call.method) {
            'checkPermissionStatus' => 1,
            _ => null,
          },
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
          const EventChannel('kiosk_satellite/motion'),
          MockStreamHandler.inline(
            onListen: (arguments, events) {
              listens++;
              lastArgs = arguments as Map<Object?, Object?>?;
              sink = events;
            },
            onCancel: (arguments) => sink = null,
          ),
        );
  });

  late EventBus bus;
  late SettingsManager settings;
  late MotionManager motion;

  Future<void> build(Map<String, Object> initial) async {
    listens = 0;
    lastArgs = null;
    sink = null;
    pauses.clear();
    holds.clear();
    SharedPreferences.setMockInitialValues(initial);
    bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    motion = MotionManager(
      bus,
      commands,
      log,
      settings,
      selfLightQuiet: Duration.zero,
    );
    await motion.init();
  }

  Future<void> pump() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  const palmMapping =
      '[{"id":"p1","trigger":{"type":"fingers","fingers":2},'
      '"action":{"type":"screensaver"}}]';
  const clapMapping =
      '[{"id":"c1","trigger":{"type":"claps","claps":2},'
      '"action":{"type":"screensaver"}}]';

  const handOnly = {
    'ks.gestures.mappings': palmMapping,
    'ks.camera.enabled': true,
  };

  test('a hand mapping runs the camera with the screen on, asking for '
      'hands and nothing else', () async {
    await build(handOnly);
    await pump();
    expect(motion.palmEnabled, isTrue);
    expect(listens, 1);
    expect(lastArgs?['fingers'], isTrue);
    expect(lastArgs?['faces'], isFalse);
    expect(lastArgs?['motion'], isFalse);

    // A dark panel: nobody raises a hand at it.
    bus.publish(const ScreenStateChanged(on: false));
    await pump();
    expect(sink, isNull);
    bus.publish(const ScreenStateChanged(on: true));
    await pump();
    expect(listens, 2);
  });

  test('no hand mapping, no camera; adding one starts it, removing it '
      'stops it', () async {
    await build({
      'ks.gestures.mappings': clapMapping,
      'ks.camera.enabled': true,
    });
    await pump();
    expect(motion.palmEnabled, isFalse);
    expect(listens, 0);

    await settings.setFromJson(defs.gestureMappings.key, palmMapping);
    await pump();
    expect(listens, 1);
    expect(lastArgs?['fingers'], isTrue);

    await settings.setFromJson(defs.gestureMappings.key, clapMapping);
    await pump();
    expect(sink, isNull);
  });

  test('the camera master switch gates it', () async {
    await build({'ks.gestures.mappings': palmMapping});
    await pump();
    expect(motion.palmEnabled, isFalse);
    expect(listens, 0);
  });

  test('a hand report becomes PalmDetected with its hand and finger counts; '
      'a null tick stays motion', () async {
    await build(handOnly);
    await pump();
    final palms = <PalmDetected>[];
    final motions = <MotionDetected>[];
    bus.on<PalmDetected>().listen(palms.add);
    bus.on<MotionDetected>().listen(motions.add);

    sink!.success({'palms': 1, 'fingers': 2});
    await pump();
    expect(palms, hasLength(1));
    expect(palms.single.hands, 1);
    expect(palms.single.fingers, 2);

    sink!.success({'palms': 0, 'fingers': -1});
    await pump();
    expect(palms, hasLength(2));
    expect(palms.last.hands, 0);
    expect(palms.last.fingers, isNull);
    expect(motions, isEmpty);

    sink!.success(null);
    await pump();
    expect(motions, hasLength(1));
  });

  test(
    'Lockdown Mode and kiosk Disable Gestures keep the camera unbound',
    () async {
      await build({...handOnly, 'ks.lockdown.enabled': true});
      await pump();
      // The leg is held, not gone: a held hand leg alone keeps no camera.
      expect(motion.palmEnabled, isTrue);
      expect(listens, 0);

      await settings.set(defs.lockdownEnabled, false);
      await pump();
      expect(listens, 1);

      motion.handsHeldOverride = () => true;
      await settings.set(defs.kioskEnabled, true);
      await pump();
      expect(sink, isNull);
    },
  );

  test('Lockdown Mode holds the hand looks of a running camera without '
      'restarting it', () async {
    await build({...handOnly, 'ks.motion.sensor': true});
    await pump();
    expect(listens, 1);
    expect(lastArgs?['fingers'], isTrue);
    expect(lastArgs?['handsHeld'], isFalse);
    final palms = <PalmDetected>[];
    bus.on<PalmDetected>().listen(palms.add);

    await settings.set(defs.lockdownEnabled, true);
    await pump();
    await settings.set(defs.lockdownEnabled, false);
    await pump();
    // Held, then released, on the same session.
    expect(listens, 1);
    expect(sink, isNotNull);
    expect(holds, [true, false]);
    // The hand being tracked is reported gone when the looks are held.
    expect(palms.single.hands, 0);
  });

  test('a session started under Lockdown Mode starts with the hand looks '
      'held', () async {
    await build({
      ...handOnly,
      'ks.motion.sensor': true,
      'ks.lockdown.enabled': true,
    });
    await pump();
    expect(listens, 1);
    expect(lastArgs?['fingers'], isTrue);
    expect(lastArgs?['handsHeld'], isTrue);
  });

  test('the sensor leg holding the camera restarts it with hands when a '
      'mapping appears', () async {
    await build({
      'ks.gestures.mappings': clapMapping,
      'ks.camera.enabled': true,
      'ks.motion.sensor': true,
    });
    await pump();
    expect(listens, 1);
    expect(lastArgs?['fingers'], isFalse);

    await settings.setFromJson(defs.gestureMappings.key, palmMapping);
    await pump();
    expect(listens, 2);
    expect(lastArgs?['fingers'], isTrue);
    expect(lastArgs?['motion'], isTrue, reason: 'the sensor still wants ticks');
  });

  test('a voice interaction idles the native side and drops what crosses; '
      'the tracked hand is reported gone', () async {
    await build(handOnly);
    await pump();
    expect(lastArgs?['paused'], isFalse);
    final palms = <PalmDetected>[];
    bus.on<PalmDetected>().listen(palms.add);

    // A hand is up when the wake word is heard: the gestures manager
    // must see it go, so the hand has to come up again after the turn.
    sink!.success({'palms': 1, 'fingers': 2});
    await pump();
    expect(palms, hasLength(1));

    bus.publish(const WakeWordDetected(model: 'm', phrase: 'hey'));
    await pump();
    expect(pauses, [true]);
    expect(listens, 1, reason: 'the camera stays bound, it is only idled');
    expect(palms, hasLength(2));
    expect(palms.last.hands, 0);

    // The page suspends wake detection a beat later: same turn, no
    // second pause.
    bus.publish(const WakeWordStateChanged(active: false, listening: false));
    await pump();
    expect(pauses, [true]);

    // A report the native side still had on its way across is dropped.
    sink!.success({'palms': 1, 'fingers': 2});
    await pump();
    expect(palms, hasLength(2));

    bus.publish(const WakeWordStateChanged(active: true, listening: true));
    await pump();
    expect(pauses, [true, false]);
    sink!.success({'palms': 1, 'fingers': 2});
    await pump();
    expect(palms, hasLength(3));
    expect(palms.last.hands, 1);
  });

  test('a session bound mid-turn starts idle', () async {
    await build({
      'ks.gestures.mappings': palmMapping,
      'ks.camera.enabled': false,
    });
    await pump();
    expect(listens, 0);
    bus.publish(const WakeWordDetected(model: 'm', phrase: 'hey'));
    await pump();
    expect(pauses, isEmpty, reason: 'nothing to idle without a session');

    await settings.set(defs.cameraEnabled, true);
    await pump();
    expect(listens, 1);
    expect(lastArgs?['paused'], isTrue);

    bus.publish(const WakeWordStateChanged(active: true, listening: true));
    await pump();
    expect(pauses, [false]);
  });

  test(
    'a turn the page never ends releases the camera at the ceiling',
    () async {
      await build(handOnly);
      await pump();
      motion.dispose();
      final log = Logger();
      final commands = CommandRegistry(log);
      motion = MotionManager(
        bus,
        commands,
        log,
        settings,
        selfLightQuiet: Duration.zero,
        pauseCeiling: const Duration(milliseconds: 50),
      );
      await motion.init();
      await pump();
      bus.publish(const WakeWordDetected(model: 'm', phrase: 'hey'));
      await pump();
      expect(pauses, [true]);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await pump();
      expect(pauses, [true, false]);
    },
  );

  test('the hand gesture tester runs the hand leg without a mapping and '
      'takes the reports the gestures manager would get', () async {
    await build({
      'ks.gestures.mappings': clapMapping,
      'ks.camera.enabled': true,
    });
    await pump();
    expect(listens, 0);
    final palms = <PalmDetected>[];
    bus.on<PalmDetected>().listen(palms.add);

    motion.startHandTest();
    await pump();
    expect(motion.handTesting, isTrue);
    expect(listens, 1);
    expect(lastArgs?['fingers'], isTrue);

    sink!.success({
      'palms': 1,
      'fingers': 5,
      'up': [true, true, true, true, true],
    });
    await pump();
    expect(
      palms.map((e) => e.hands),
      [0],
      reason: 'opening the tester clears a pending gesture hold',
    );
    expect(motion.handTest.value?.hands, 1);
    expect(motion.handTest.value?.fingers, 5);
    expect(motion.handTest.value?.fingersUp, everyElement(isTrue));

    sink!.success({'palms': 0, 'fingers': -1});
    await pump();
    expect(motion.handTest.value, isNull);

    motion.stopHandTest();
    await pump();
    expect(motion.handTesting, isFalse);
    expect(sink, isNull, reason: 'a session only the tester wanted ends');
  });

  test(
    'the tester leaves a hand mapping\'s session up and hands it back',
    () async {
      await build(handOnly);
      await pump();
      expect(listens, 1);
      final palms = <PalmDetected>[];
      bus.on<PalmDetected>().listen(palms.add);

      motion.startHandTest();
      await pump();
      expect(listens, 1, reason: 'already bound for hands');
      sink!.success({
        'palms': 1,
        'fingers': 2,
        'up': [false, true, true, false, false],
      });
      await pump();
      expect(palms.map((e) => e.hands), [0]);
      expect(motion.handTest.value?.fingers, 2);

      motion.stopHandTest();
      await pump();
      expect(listens, 1);
      expect(motion.handTest.value, isNull);
      sink!.success({
        'palms': 1,
        'fingers': 2,
        'up': [false, true, true, false, false],
      });
      await pump();
      expect(
        palms.map((e) => e.hands),
        [0, 0, 1],
        reason: 'closing the tester starts a new gesture hold',
      );
      expect(palms.last.fingersUp, [false, true, true, false, false]);
    },
  );

  test('the wire parses hands and fingers', () {
    expect(NativeMotionTick.fromNative({'palms': 2, 'fingers': 5}).palms, 2);
    expect(NativeMotionTick.fromNative({'palms': 2, 'fingers': 5}).fingers, 5);
    expect(
      NativeMotionTick.fromNative({
        'palms': 1,
        'fingers': 4,
        'up': [false, true, true, true, true],
      }).fingersUp,
      [false, true, true, true, true],
    );
    expect(
      NativeMotionTick.fromNative({
        'palms': 1,
        'fingers': 4,
        'up': [true, true],
      }).fingersUp,
      isNull,
      reason: 'anything but five flags is not a hand',
    );
    expect(NativeMotionTick.fromNative({'face': 0.3}).isPalms, isFalse);
    expect(NativeMotionTick.fromNative(null).isPalms, isFalse);
    expect(
      NativeMotionTick.fromNative({
        'palms': 1,
        'fingers': 4,
        'looking': true,
      }).looking,
      isTrue,
    );
    expect(NativeMotionTick.fromNative({'palms': 1, 'fingers': 4}).looking, isFalse);
  });

  test(
    'a finger mapping with looking asks for handGaze without turning on '
    'screensaver face sightings, and relays looking on PalmDetected',
    () async {
      const lookingMapping =
          '[{"id":"p1","trigger":{"type":"fingers","fingers":4,"looking":true},'
          '"action":{"type":"screensaver"}}]';
      await build(handOnly);
      await pump();
      expect(listens, 1);
      expect(lastArgs?.containsKey('handGaze'), isFalse);

      // Toggling looking on an existing mapping restarts with handGaze.
      await settings.setFromJson(defs.gestureMappings.key, lookingMapping);
      await pump();
      expect(listens, 2);
      expect(lastArgs?['fingers'], isTrue);
      expect(lastArgs?['handGaze'], isTrue);
      expect(lastArgs?['faces'], isFalse);

      final palms = <PalmDetected>[];
      bus.on<PalmDetected>().listen(palms.add);
      sink!.success({'palms': 1, 'fingers': 4, 'looking': true});
      await pump();
      expect(palms.single.looking, isTrue);

      motion.startHandTest();
      await pump();
      sink!.success({'palms': 1, 'fingers': 4, 'looking': false});
      await pump();
      expect(motion.handTest.value?.looking, isFalse);
      motion.stopHandTest();
      await pump();
    },
  );
}
