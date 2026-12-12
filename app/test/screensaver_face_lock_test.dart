import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/screensaver/screensaver_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Screensaver > Face Detection > Ground Control Vision Match > Only chosen
/// people dismiss it: nothing at the kiosk but a chosen face ends the
/// screensaver, while Kiosk Satellite and Home Assistant still can.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/permissions/methods'),
          (call) async => switch (call.method) {
            'checkPermissionStatus' => 0,
            'requestPermissions' => <dynamic, dynamic>{},
            _ => null,
          },
        );
  });

  late EventBus bus;
  late CommandRegistry commands;
  late SettingsManager settings;
  late ScreensaverManager saver;

  const ana = FaceInViewChanged(
    id: 'ana',
    name: 'Ana',
    people: [(id: 'ana', name: 'Ana')],
  );
  const leo = FaceInViewChanged(
    id: 'leo',
    name: 'Leo',
    people: [(id: 'leo', name: 'Leo')],
  );

  /// A screensaver up after its 5 s timeout, with Ana chosen.
  void up(
    FakeAsync async, {
    bool lock = true,
    bool motion = true,
    Map<String, Object> prefs = const {},
  }) {
    SharedPreferences.setMockInitialValues({
      'ks.screensaver.enabled': true,
      'ks.screensaver.timeout_seconds': 5,
      // Dismiss on motion takes precedence over faces without the lock.
      'ks.screensaver.dismiss_on_motion': motion,
      'ks.screensaver.dismiss_on_face': true,
      'ks.screensaver.dismiss_on_proximity': true,
      'ks.camera.enabled': true,
      'ks.ground_control.enabled': true,
      'ks.vision_match.enabled': true,
      'ks.vision_match.face_detection': true,
      'ks.vision_match.face_recognition': true,
      'ks.screensaver.face_who': 'people',
      'ks.screensaver.face_people': '[{"id":"ana","name":"Ana"}]',
      'ks.screensaver.face_lock': lock,
      ...prefs,
    });
    bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    settings.init();
    async.flushMicrotasks();
    saver = ScreensaverManager(bus, commands, log, settings);
    // The manager's clock follows the fake one.
    final start = DateTime(2026, 11, 25);
    saver.clock = () => start.add(async.elapsed);
    saver.init();
    async.flushMicrotasks();
    async.elapse(const Duration(seconds: 6));
    async.flushMicrotasks();
    expect(saver.isActive, isTrue);
  }

  void face(FakeAsync async, FaceInViewChanged who) {
    bus.publish(who);
    bus.publish(const FaceDetected());
    async.flushMicrotasks();
  }

  test('nothing at the kiosk but a chosen face ends it', () {
    fakeAsync((async) {
      up(async);
      expect(saver.faceLocked.value, isTrue);
      for (final source in [
        'touch',
        'pane_touch',
        'tap',
        'screensaver_touch',
        'key',
        'close',
        'motion',
        'proximity',
        'person',
      ]) {
        saver.notifyActivity(source);
        async.flushMicrotasks();
        expect(saver.isActive, isTrue, reason: source);
      }
      bus.publish(const MotionDetected());
      async.flushMicrotasks();
      expect(saver.isActive, isTrue);
      // Leo was not chosen.
      face(async, leo);
      expect(saver.isActive, isTrue);
      // Ana was, and her face counts even with Dismiss on motion on.
      face(async, ana);
      expect(saver.isActive, isFalse);
      expect(saver.faceLocked.value, isFalse);
    });
  });

  test('an ignored touch still says someone is there, other sources do '
      'not', () {
    fakeAsync((async) {
      up(async);
      var touched = 0;
      bus.on<FaceLockTouched>().listen((_) => touched++);
      for (final source in ['key', 'close', 'motion', 'proximity', 'person']) {
        saver.notifyActivity(source);
      }
      async.flushMicrotasks();
      expect(touched, 0);
      saver.notifyActivity('touch');
      saver.notifyActivity('screensaver_touch');
      async.flushMicrotasks();
      expect(touched, 2);
      expect(saver.isActive, isTrue);
    });
  });

  test('Kiosk Satellite and Home Assistant still end it', () {
    fakeAsync((async) {
      up(async);
      commands.execute('stopScreensaver', const {});
      async.flushMicrotasks();
      expect(saver.isActive, isFalse);
    });
    fakeAsync((async) {
      up(async);
      // Postpone, as Home Assistant and the APIs send it.
      commands.execute('postponeScreensaver', const {});
      async.flushMicrotasks();
      expect(saver.isActive, isFalse);
    });
  });

  test('off, a touch ends it as before', () {
    fakeAsync((async) {
      up(async, lock: false);
      expect(saver.faceLocked.value, isFalse);
      saver.notifyActivity('touch');
      async.flushMicrotasks();
      expect(saver.isActive, isFalse);
    });
  });

  test('the face that turns Lockdown Mode off dismisses the screensaver at '
      'once', () {
    fakeAsync((async) {
      up(async, lock: false, motion: false);
      settings.set(defs.lockdownAllowScreensaver, true);
      settings.set(defs.lockdownEnabled, true);
      async.flushMicrotasks();
      expect(saver.isActive, isTrue);
      // Lockdown Mode holds the face.
      face(async, ana);
      expect(saver.isActive, isTrue);
      // Disable Lockdown Mode for turns it off on that face.
      async.elapse(const Duration(milliseconds: 300));
      settings.set(defs.lockdownEnabled, false);
      async.flushMicrotasks();
      expect(saver.isActive, isFalse);
    });
  });

  test('the person Lockdown Mode goes off for dismisses it even after the '
      'camera restart cleared the names', () {
    for (final (who, gone) in [('ana', true), ('leo', false)]) {
      fakeAsync((async) {
        up(async, lock: false, motion: false);
        settings.set(defs.lockdownAllowScreensaver, true);
        settings.set(defs.lockdownEnabled, true);
        async.flushMicrotasks();
        // As Disable Lockdown Mode for sends it, then the restart that
        // drops the names, then the switch: no new look in between.
        bus.publish(FaceLockdownChanged(locked: false, name: who, id: who));
        bus.publish(const FaceInViewChanged());
        async.flushMicrotasks();
        settings.set(defs.lockdownEnabled, false);
        async.flushMicrotasks();
        // Only Ana was chosen under Detect faces.
        expect(saver.isActive, !gone, reason: who);
      });
    }
  });

  test('a face long before Lockdown Mode goes off does not count', () {
    fakeAsync((async) {
      up(async, lock: false, motion: false);
      settings.set(defs.lockdownAllowScreensaver, true);
      settings.set(defs.lockdownEnabled, true);
      async.flushMicrotasks();
      face(async, ana);
      async.elapse(const Duration(seconds: 3));
      settings.set(defs.lockdownEnabled, false);
      async.flushMicrotasks();
      expect(saver.isActive, isTrue);
    });
  });

  /// A full screen Now Playing that a face leaves up: Dismiss on motion
  /// under Now Playing is off.
  void nowPlaying(FakeAsync async) {
    up(
      async,
      prefs: const {
        'ks.sendspin.fullscreen': true,
        'ks.sendspin.fullscreen_motion': false,
      },
    );
    bus.publish(const SendspinNowPlayingChanged(active: true, playing: true));
    async.flushMicrotasks();
    expect(saver.isActive, isTrue);
    expect(saver.faceLocked.value, isTrue);
  }

  test('a chosen person opens a Now Playing their face leaves up', () {
    fakeAsync((async) {
      nowPlaying(async);
      // Leo was not chosen: it stays locked.
      face(async, leo);
      expect(saver.isActive, isTrue);
      expect(saver.faceLocked.value, isTrue);
      // Ana's face does not close Now Playing, so it takes her touches.
      face(async, ana);
      expect(saver.isActive, isTrue);
      expect(saver.faceLocked.value, isFalse);
      // The close button, as one of the touches the lock ignored.
      saver.notifyActivity('close');
      async.flushMicrotasks();
      expect(saver.isActive, isFalse);
    });
  });

  test('it locks again once the chosen person has been gone a while', () {
    fakeAsync((async) {
      nowPlaying(async);
      face(async, ana);
      expect(saver.faceLocked.value, isFalse);
      // Out of view, such as behind the hand on the screen: still open.
      bus.publish(const FaceInViewChanged());
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 8));
      expect(saver.faceLocked.value, isFalse);
      // A touch on a control starts the count again.
      saver.markControlTouch();
      saver.notifyActivity('touch');
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 8));
      expect(saver.isActive, isTrue);
      expect(saver.faceLocked.value, isFalse);
      async.elapse(const Duration(seconds: 3));
      expect(saver.faceLocked.value, isTrue);
      // Someone else coming into view leaves it locked.
      bus.publish(leo);
      async.flushMicrotasks();
      expect(saver.faceLocked.value, isTrue);
      saver.notifyActivity('close');
      async.flushMicrotasks();
      expect(saver.isActive, isTrue);
    });
  });

  test('a chosen person coming back keeps it open', () {
    fakeAsync((async) {
      nowPlaying(async);
      face(async, ana);
      bus.publish(const FaceInViewChanged());
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 8));
      bus.publish(ana);
      async.flushMicrotasks();
      // In view, with no count running.
      async.elapse(const Duration(seconds: 30));
      expect(saver.isActive, isTrue);
      expect(saver.faceLocked.value, isFalse);
    });
  });

  test('only on Chosen people', () {
    fakeAsync((async) {
      up(async);
      settings.set(defs.screensaverFaceWho, 'anyone');
      async.flushMicrotasks();
      expect(saver.faceLocked.value, isFalse);
      saver.notifyActivity('touch');
      async.flushMicrotasks();
      expect(saver.isActive, isFalse);
    });
  });
}
