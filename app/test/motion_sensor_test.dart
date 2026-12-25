import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/motion/motion_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The standalone motion sensor leg: "Motion sensor" (Camera > Motion
/// Detection) runs the camera on its own, with no screensaver switches and
/// no screen-state gate, feeding the ESPHome binary sensor. The camera plugin
/// is mocked at the EventChannel, so a test can see the stream being
/// listened to (the camera "running") and push motion ticks through it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var listens = 0;
  MockStreamHandlerEventSink? sink;

  setUpAll(() {
    // Camera permission granted, so _start reaches the stream.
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
              sink = events;
            },
            onCancel: (arguments) => sink = null,
          ),
        );
  });

  late EventBus bus;
  late CommandRegistry commands;
  late SettingsManager settings;
  late MotionManager motion;

  Future<void> build(
    Map<String, Object> initial, {
    Duration selfLightQuiet = const Duration(milliseconds: 2500),
    Duration retryFloor = const Duration(milliseconds: 20),
    int maxStartFailures = 4,
  }) async {
    listens = 0;
    sink = null;
    SharedPreferences.setMockInitialValues(initial);
    bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    motion = MotionManager(
      bus,
      commands,
      log,
      settings,
      selfLightQuiet: selfLightQuiet,
      retryFloor: retryFloor,
      maxStartFailures: maxStartFailures,
    );
    await motion.init();
  }

  /// Lets the channel plumbing (mock stream listen/cancel, event delivery)
  /// and the bus deliver.
  Future<void> pump() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('the sensor leg runs the camera alone, screen off included', () async {
    await build({
      'ks.camera.enabled': true,
      'ks.motion.sensor': true,
      // Deliberately no screensaver switches: the sensor stands alone.
      // Zero quiet window: this test's tick follows a screen-state event,
      // and the self-light gate has its own test below.
    }, selfLightQuiet: Duration.zero);
    await pump();
    expect(listens, 1, reason: 'the camera must run for the sensor');
    // The screensaver legs stay off: the sensor toggle is not a third
    // way into dismiss/postpone.
    expect(motion.enabled, isFalse);

    // A dark panel is the sensor's headline use (motion wakes it via an
    // HA automation), so the screen going off must NOT stop the camera.
    bus.publish(const ScreenStateChanged(on: false));
    await pump();
    expect(sink, isNotNull, reason: 'screen off must not stop the camera');

    // A native motion tick surfaces as the bus event ESPHome publishes.
    var detected = 0;
    bus.on<MotionDetected>().listen((_) => detected++);
    sink!.success(null);
    await pump();
    expect(detected, 1);
  });

  test('Lockdown Mode going on or off keeps the camera running when the '
      'session stays the same', () async {
    await build({
      'ks.camera.enabled': true,
      'ks.motion.sensor': true,
      'ks.lockdown.enabled': true,
    }, selfLightQuiet: Duration.zero);
    await pump();
    expect(listens, 1);
    // No finger gestures are set up, so the session asks for the same
    // things either way: a restart would cost a camera rebind and the
    // names in view (a screensaver waiting for a face then waited about 3
    // seconds for the next look).
    await settings.set(defs.lockdownEnabled, false);
    await pump();
    await settings.set(defs.lockdownEnabled, true);
    await pump();
    expect(listens, 1);
    expect(sink, isNotNull);
  });

  test('a voice interaction drops motion ticks and face sightings still '
      'crossing, and nothing else', () async {
    await build({
      'ks.camera.enabled': true,
      'ks.motion.sensor': true,
    }, selfLightQuiet: Duration.zero);
    await pump();
    var detected = 0;
    var faces = 0;
    bus.on<MotionDetected>().listen((_) => detected++);
    bus.on<FaceDetected>().listen((_) => faces++);

    bus.publish(const WakeWordStateChanged(active: false, listening: false));
    await pump();
    expect(sink, isNotNull, reason: 'the camera is idled, not released');
    sink!.success(null);
    sink!.success({'face': 0.3});
    await pump();
    expect(detected, 0);
    expect(faces, 0);

    bus.publish(const WakeWordStateChanged(active: true, listening: true));
    // The resume relights the room from the camera's point of view (the
    // turn's overlay leaving); the zero quiet window above makes the
    // next tick count at once.
    await pump();
    sink!.success(null);
    sink!.success({'face': 0.3});
    await pump();
    expect(detected, 1);
    expect(faces, 1);
  });

  test('without the toggle (or the camera master) nothing runs', () async {
    await build({'ks.camera.enabled': true});
    await pump();
    expect(listens, 0);

    await build({'ks.motion.sensor': true});
    await pump();
    expect(
      listens,
      0,
      reason: 'a disabled camera means no camera feature runs',
    );
  });

  test(
    'own light changes (screensaver transitions) suppress motion ticks',
    () async {
      await build({
        'ks.camera.enabled': true,
        'ks.motion.sensor': true,
      }, selfLightQuiet: const Duration(milliseconds: 200));
      await pump();
      expect(listens, 1);
      var detected = 0;
      bus.on<MotionDetected>().listen((_) => detected++);

      // The screensaver starting relights the room with the app's own
      // display; the tick the camera then produces is that light bouncing
      // back (plus the AE resettle), not a body. Unsuppressed, it dismisses
      // the screensaver the instant it starts, forever.
      bus.publish(const ScreensaverStateChanged(active: true));
      await pump();
      sink!.success(null);
      await pump();
      expect(detected, 0, reason: 'the transition must not read as motion');

      // Past the quiet window the same tick is a body again.
      await Future<void>.delayed(const Duration(milliseconds: 250));
      sink!.success(null);
      await pump();
      expect(detected, 1);

      // A slideshow swapping photos mid-session relights the room the same
      // way (a dark-to-bright Immich slide) and gates the same way.
      bus.publish(const ScreensaverSlideChanged());
      await pump();
      sink!.success(null);
      await pump();
      expect(detected, 1, reason: 'the slide swap must not read as motion');
    },
  );

  test('a camera revoked mid-session (stream error) is rebound after the '
      'backoff', () async {
    await build({'ks.camera.enabled': true, 'ks.motion.sensor': true});
    await pump();
    expect(listens, 1);

    // The OS revoking the camera (the panel powering off, another app
    // taking the sensor) surfaces as a stream error from the native side.
    sink!.error(code: 'camera', message: 'camera revoked by the OS (error 6)');
    await pump();
    expect(sink, isNull, reason: 'the dead session must be torn down');
    expect(
      listens,
      1,
      reason:
          'no immediate rebind: the revoker may still '
          'hold the camera',
    );

    await Future<void>.delayed(const Duration(milliseconds: 150));
    await pump();
    expect(listens, 2, reason: 'the backoff timer must rebind');
  });

  test(
    'revoked with the screen off, the rebind waits for the screen',
    () async {
      await build({'ks.camera.enabled': true, 'ks.motion.sensor': true});
      await pump();
      expect(listens, 1);

      // The panel powers off; five seconds later the OS revokes the camera
      // (measured on Android 16). Rebinding under a dark panel would be
      // refused the same way, so nothing should be scheduled.
      bus.publish(const ScreenStateChanged(on: false));
      await pump();
      sink!.error(
        code: 'camera',
        message: 'camera revoked by the OS (error 6)',
      );
      await pump();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await pump();
      expect(listens, 1, reason: 'no rebind attempts against a dark panel');

      // The screen coming back is the moment a rebind can work.
      bus.publish(const ScreenStateChanged(on: true));
      await pump();
      expect(listens, 2, reason: 'screen on must rebind the sensor camera');
    },
  );

  test('a session torn down with its Activity waits for the next attach, '
      'then rebinds', () async {
    await build({'ks.camera.enabled': true, 'ks.motion.sensor': true});
    await pump();
    expect(listens, 1);

    // A second Activity attaching to the cached engine evicts the first,
    // whose native camera bridge is disposed with it: the session says so
    // on the way out. Nothing native is left to rebind on until the new
    // Activity's bridges are registered, so no backoff timer.
    sink!.error(
      code: 'detached',
      message: 'camera session torn down with its Activity',
    );
    await pump();
    expect(sink, isNull, reason: 'the dead session must be torn down');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await pump();
    expect(listens, 1, reason: 'no timed rebind against a missing bridge');

    bus.publish(const ActivityAttached());
    await pump();
    expect(listens, 2, reason: 'the new Activity attaching is the rebind');
  });

  test('a session still held when an Activity attaches is stale and is '
      'rebound', () async {
    await build({'ks.camera.enabled': true, 'ks.motion.sensor': true});
    await pump();
    expect(listens, 1);

    // The old bridge went without a word (an older native side, or the
    // error lost in flight): the subscription here has nothing behind it.
    bus.publish(const ActivityAttached());
    await pump();
    expect(listens, 2, reason: 'a held session is rebound on the attach');
  });

  test('a session moves when its USB camera comes or goes', () async {
    await build({
      'ks.camera.enabled': true,
      'ks.motion.sensor': true,
      'ks.camera.device': 'external',
    });
    await pump();
    expect(listens, 1);

    bus.publish(
      const CamerasChanged(facings: ['front'], changed: {'external'}),
    );
    await pump();
    expect(listens, 2, reason: 'the camera left stands in');

    bus.publish(
      const CamerasChanged(
        facings: ['front', 'external'],
        changed: {'external'},
      ),
    );
    await pump();
    expect(listens, 3, reason: 'the USB camera is back');

    bus.publish(const CamerasChanged(facings: [], changed: {'external'}));
    await pump();
    expect(listens, 3, reason: 'no camera to bind');
    expect(sink, isNull);
  });

  test('a session on another camera keeps running', () async {
    await build({'ks.camera.enabled': true, 'ks.motion.sensor': true});
    await pump();
    expect(listens, 1);
    bus.publish(
      const CamerasChanged(
        facings: ['front', 'external'],
        changed: {'external'},
      ),
    );
    await pump();
    expect(listens, 1);
  });

  test('a camera bound under a dark panel is restarted on wake', () async {
    await build({'ks.camera.enabled': true});
    await pump();
    expect(listens, 0);

    // The panel is already off when the sensor comes on (a relaunch racing
    // a screen-off does the same): the bind happens blind. One UI rejects
    // that open with "disabled by policy" and CameraX parks the session
    // with no error and no frames, so the app cannot tell a dead bind
    // from a quiet room.
    bus.publish(const ScreenStateChanged(on: false));
    await pump();
    await settings.set(defs.motionSensor, true);
    await pump();
    expect(listens, 1, reason: 'the sensor leg binds even under a dark panel');

    // No frame arrived while the panel was off, so the session is suspect
    // and the wake must restart it.
    bus.publish(const ScreenStateChanged(on: true));
    await pump();
    expect(listens, 2, reason: 'a blind bind must be restarted on wake');
  });

  test('a motion tick clears the blind-bind suspicion', () async {
    await build({'ks.camera.enabled': true}, selfLightQuiet: Duration.zero);
    await pump();
    bus.publish(const ScreenStateChanged(on: false));
    await pump();
    await settings.set(defs.motionSensor, true);
    await pump();
    expect(listens, 1);

    // Older Android opens the camera fine under a dark panel; a motion
    // tick is the proof the session is live, so the wake must leave it
    // alone instead of blipping a working sensor.
    sink!.success(null);
    await pump();
    bus.publish(const ScreenStateChanged(on: true));
    await pump();
    expect(listens, 1, reason: 'a session that framed while off is healthy');
  });

  test('the off_delay is entity-side only: changing it never restarts the '
      'camera', () async {
    await build({'ks.camera.enabled': true, 'ks.motion.sensor': true});
    await pump();
    expect(listens, 1);

    await settings.set(defs.motionSensorOffDelay, 120);
    await pump();
    expect(
      listens,
      1,
      reason:
          'off_delay lives in the HA discovery config, not the '
          'camera session',
    );

    // A real tuning change by contrast does restart the stream.
    await settings.set(defs.motionFps, 5);
    await pump();
    expect(listens, 2);
  });

  test('the first-frame ready signal clears blind-bind suspicion without '
      'emitting motion', () async {
    await build({'ks.camera.enabled': true}, selfLightQuiet: Duration.zero);
    await pump();
    var detected = 0;
    bus.on<MotionDetected>().listen((_) => detected++);

    bus.publish(const ScreenStateChanged(on: false));
    await pump();
    await settings.set(defs.motionSensor, true);
    await pump();
    expect(listens, 1);

    sink!.success({'ready': true});
    await pump();
    expect(detected, 0);
    bus.publish(const ScreenStateChanged(on: true));
    await pump();
    expect(listens, 1, reason: 'a session whose first frame arrived stays up');
  });

  test('repeated zero-frame failures pause retries and surface cameraFailed '
      'until camera settings change', () async {
    await build({
      'ks.camera.enabled': true,
      'ks.motion.sensor': true,
    }, maxStartFailures: 3);
    await pump();
    expect(listens, 1);
    expect(motion.cameraFailed.value, isFalse);

    // Attempt 1 fails with no frames -> schedules retry 1 (20ms).
    sink!.error(code: 'camera', message: 'recoverable camera error (error 3)');
    await pump();
    expect(motion.cameraFailed.value, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    await pump();
    expect(listens, 2);

    // Attempt 2 fails with no frames -> schedules retry 2 (40ms).
    sink!.error(code: 'camera', message: 'recoverable camera error (error 3)');
    await pump();
    expect(motion.cameraFailed.value, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await pump();
    expect(listens, 3);

    // Attempt 3 hits maxStartFailures -> stops retrying and flags cameraFailed.
    sink!.error(code: 'camera', message: 'recoverable camera error (error 3)');
    await pump();
    expect(motion.cameraFailed.value, isTrue);
    final status = await commands.execute('getCameraAnalysisStatus', const {});
    expect(status.data, {'failed': true});
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await pump();
    expect(listens, 3, reason: 'no further retries after hitting failure cap');

    // Switching cameras clears the failure state and tries the new camera.
    await settings.set(defs.cameraDevice, 'back');
    await pump();
    expect(motion.cameraFailed.value, isFalse);
    expect(listens, 4);
  });

  test('transient camera-in-use errors keep retrying without tripping '
      'cameraFailed', () async {
    await build({
      'ks.camera.enabled': true,
      'ks.motion.sensor': true,
    }, maxStartFailures: 2);
    await pump();
    expect(listens, 1);

    for (var i = 0; i < 3; i++) {
      sink!.error(
        code: 'camera',
        message: 'camera in use (error 2)',
        details: {'transient': true},
      );
      await pump();
      expect(motion.cameraFailed.value, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await pump();
    }
    expect(listens, 4);
  });
}
