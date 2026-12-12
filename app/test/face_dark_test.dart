import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/flashlight/flashlight_manager.dart';
import 'package:kiosk_satellite/managers/ground_control/face_light.dart';
import 'package:kiosk_satellite/managers/motion/motion_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Faces in a dark room: Look for faces in the dark as a session option,
/// and a touch on a screensaver only chosen people dismiss, which starts
/// the face looks and, in a dark frame, the face light. The camera plugin
/// is mocked at its channels.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  var listens = 0;
  Map<Object?, Object?>? lastArgs;
  final controlCalls = <MethodCall>[];

  /// The frame's average brightness the camera answers a nudge with.
  int? frameMean;

  setUpAll(() {
    messenger.setMockMethodCallHandler(
      const MethodChannel('kiosk_satellite/motion/control'),
      (call) async {
        controlCalls.add(call);
        if (call.method == 'visionNudge') return {'mean': frameMean};
        return null;
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (call) async => switch (call.method) {
        'checkPermissionStatus' => 1,
        _ => null,
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('kiosk_satellite/flashlight'),
      (call) async => call.method == 'describe' ? {'present': false} : null,
    );
    messenger.setMockStreamHandler(
      const EventChannel('kiosk_satellite/motion'),
      MockStreamHandler.inline(
        onListen: (arguments, events) {
          listens++;
          lastArgs = arguments as Map<Object?, Object?>?;
        },
        onCancel: (arguments) {},
      ),
    );
  });

  late EventBus bus;
  late SettingsManager settings;
  late MotionManager motion;
  late FaceLight light;
  late List<double?> holds;

  const faces = {
    'ks.screensaver.dismiss_on_face': true,
    'ks.screensaver.dismiss_on_motion': false,
    'ks.camera.enabled': true,
    'ks.ground_control.enabled': true,
    'ks.vision_match.enabled': true,
    'ks.vision_match.face_detection': true,
    'ks.vision_match.face_recognition': true,
  };

  Future<void> build(Map<String, Object> initial) async {
    listens = 0;
    lastArgs = null;
    controlCalls.clear();
    frameMean = null;
    holds = [];
    defs.deviceHiddenKeys.remove(defs.screensaverFaceLightSource.key);
    SharedPreferences.setMockInitialValues(initial);
    bus = EventBus();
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
          handler: (p) async {
            holds.add((p['level'] as num?)?.toDouble());
            return const CommandResult.ok();
          },
        ),
      );
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    final flashlight = FlashlightManager(bus, commands, log, settings);
    await flashlight.init();
    light = FaceLight(bus, commands, log, settings, flashlight);
    await light.init();
    motion = MotionManager(
      bus,
      commands,
      log,
      settings,
      selfLightQuiet: Duration.zero,
    );
    motion.faceLight = light;
    await motion.init();
  }

  Future<void> pump() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Iterable<MethodCall> nudges() =>
      controlCalls.where((c) => c.method == 'visionNudge');

  tearDown(() async {
    await light.dispose();
    defs.deviceHiddenKeys.remove(defs.screensaverFaceLightSource.key);
  });

  test('Look for faces in the dark is asked of the camera session, and '
      'turning it on starts a session that has it', () async {
    await build(faces);
    bus.publish(const ScreensaverStateChanged(active: true));
    await pump();
    expect(listens, 1);
    expect(lastArgs!['remoteFaces'], isTrue);
    expect(lastArgs!.containsKey('darkLooks'), isFalse);

    await settings.set(defs.screensaverFaceDarkLooks, true);
    await pump();
    expect(listens, 2);
    expect(lastArgs!['darkLooks'], isTrue);
  });

  test('without Face Detection on Ground Control the camera is not asked '
      'for looks in the dark', () async {
    await build({
      ...faces,
      'ks.vision_match.face_detection': false,
      'ks.screensaver.face_dark_looks': true,
    });
    bus.publish(const ScreensaverStateChanged(active: true));
    await pump();
    expect(listens, 1);
    expect(lastArgs!.containsKey('darkLooks'), isFalse);
  });

  test('a touch on a screensaver only chosen people dismiss starts the '
      'face looks, and in a lit room that is all', () async {
    await build({...faces, 'ks.screensaver.face_light': true});
    bus.publish(const ScreensaverStateChanged(active: true));
    await pump();
    frameMean = 90;
    bus.publish(const FaceLockTouched());
    await pump();
    expect(nudges(), hasLength(1));
    expect(
      (nudges().single.arguments as Map)['ms'],
      MotionManager.touchLookSpan.inMilliseconds,
    );
    expect(light.source, isNull);
  });

  test('in a dark room the touch also turns the face light on, and the '
      'looks go on while it is lit', () async {
    await build({...faces, 'ks.screensaver.face_light': true});
    bus.publish(const ScreensaverStateChanged(active: true));
    await pump();
    frameMean = 5;
    bus.publish(const FaceLockTouched());
    await pump();
    expect(light.source, 'screen');
    expect(holds, [0.25]);
    // The touch's own nudge, then the light's.
    expect(nudges().length, greaterThanOrEqualTo(2));
    expect(
      (nudges().last.arguments as Map)['ms'],
      FaceLight.lookSpan.inMilliseconds,
    );
  });

  test(
    'with Face light off a touch in the dark only starts the looks',
    () async {
      await build(faces);
      bus.publish(const ScreensaverStateChanged(active: true));
      await pump();
      frameMean = 5;
      bus.publish(const FaceLockTouched());
      await pump();
      expect(nudges(), hasLength(1));
      expect(light.source, isNull);
      expect(holds, isEmpty);
    },
  );

  test('with the camera off a touch asks nothing of it', () async {
    await build({
      ...faces,
      'ks.camera.enabled': false,
      'ks.screensaver.face_light': true,
    });
    bus.publish(const ScreensaverStateChanged(active: true));
    await pump();
    expect(listens, 0);
    frameMean = 5;
    bus.publish(const FaceLockTouched());
    await pump();
    expect(nudges(), isEmpty);
    expect(light.source, isNull);
  });
}
