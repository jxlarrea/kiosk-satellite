import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/kiosk/kiosk_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/managers/users/user_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Kiosk Mode and Lockdown Mode > Ground Control Vision Match: Skip PIN when
/// an admin is recognized, Disable Lockdown Mode for allowed users and Turn
/// Lockdown Mode back on.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const faceRecognition = {
    'ks.camera.enabled': true,
    'ks.ground_control.enabled': true,
    'ks.vision_match.enabled': true,
    'ks.vision_match.face_detection': true,
    'ks.vision_match.face_recognition': true,
  };
  final seededUsers = jsonEncode([
    {
      'id': 'u_ana',
      'name': 'Ana',
      'roleId': 'admin',
      'groundControlId': 'ana',
    },
    {
      'id': 'u_maya',
      'name': 'Maya',
      'roleId': 'household',
      'groundControlId': 'maya',
    },
    {
      'id': 'u_leo',
      'name': 'Leo',
      'roleId': 'restricted',
      'groundControlId': 'leo',
    },
  ]);

  late EventBus bus;
  late SettingsManager settings;
  late UserManager users;
  late KioskManager kiosk;

  /// Builds the managers inside [async], so the bus listeners' timers run
  /// on fake time.
  void build(FakeAsync async, Map<String, Object> extra) {
    SharedPreferences.setMockInitialValues({...faceRecognition, ...extra});
    bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    commands.register(
      Command(
        name: 'bringToFront',
        description: 'test stub',
        handler: (_) async => const CommandResult.ok(true),
      ),
    );
    settings = SettingsManager(bus, commands, log);
    settings.init();
    async.flushMicrotasks();
    users = UserManager(bus, commands, log, settings);
    users.init();
    async.flushMicrotasks();
    kiosk = KioskManager(bus, commands, log, settings)..users = users;
    kiosk.init();
    async.flushMicrotasks();
  }

  void see(FakeAsync async, List<({String id, String name})> people) {
    bus.publish(
      FaceInViewChanged(
        id: people.isEmpty ? null : people.first.id,
        name: people.isEmpty ? '' : people.first.name,
        people: people,
      ),
    );
    async.flushMicrotasks();
  }

  const ana = (id: 'ana', name: 'Ana');
  const maya = (id: 'maya', name: 'Maya');
  const leo = (id: 'leo', name: 'Leo');

  group('Skip PIN when an admin is recognized', () {
    test('off by default, never skips it', () {
      fakeAsync((async) {
        build(async, {
          'ks.kiosk.enabled': true,
          'ks.users.directory': seededUsers,
        });
        see(async, [ana]);
        expect(kiosk.faceSkipsPin(lockdown: false), isFalse);
      });
    });

    test('skips PIN only for a recognized Admin user allowed on this kiosk', () {
      fakeAsync((async) {
        build(async, {
          'ks.kiosk.enabled': true,
          'ks.kiosk.face_skip_pin': true,
          'ks.users.directory': seededUsers,
        });
        final skipped = <FacePinSkipped>[];
        bus.on<FacePinSkipped>().listen(skipped.add);
        expect(kiosk.faceSkipsPin(lockdown: false), isFalse);
        // Household and Restricted roles do not skip Kiosk Mode PIN.
        see(async, [maya]);
        expect(kiosk.faceSkipsPin(lockdown: false), isFalse);
        see(async, [leo]);
        expect(kiosk.faceSkipsPin(lockdown: false), isFalse);
        // Admin skips it.
        see(async, [leo, ana]);
        expect(kiosk.faceSkipsPin(lockdown: false), isTrue);
        async.flushMicrotasks();
        expect(skipped.single.name, 'Ana');
        expect(skipped.single.lockdown, isFalse);
        // Lockdown Mode has its own setting.
        expect(kiosk.faceSkipsPin(lockdown: true), isFalse);
      });
    });

    test('migrates legacy people string and allows any enrolled face when no users are configured', () {
      fakeAsync((async) {
        build(async, {'ks.lockdown.face_disable': 'people'});
        expect(settings.get(defs.lockdownFaceDisable), isTrue);
        see(async, [leo]);
        expect(kiosk.faceSkipsPin(lockdown: true), isTrue);
      });
    });

    test('without Face Recognition the setting is hidden and does nothing', () {
      fakeAsync((async) {
        build(async, {
          'ks.kiosk.enabled': true,
          'ks.vision_match.face_recognition': false,
          'ks.kiosk.face_skip_pin': true,
          'ks.users.directory': seededUsers,
        });
        see(async, [ana]);
        expect(kiosk.faceSkipsPin(lockdown: false), isFalse);
      });
    });
  });

  group('Disable Lockdown Mode for allowed users', () {
    Map<String, Object> allowedConfig({bool relock = false}) => {
      'ks.lockdown.face_disable': true,
      'ks.users.directory': seededUsers,
      if (relock) 'ks.lockdown.face_relock': true,
    };

    test('turns Lockdown Mode off when an allowed user with unlock permission arrives', () {
      fakeAsync((async) {
        build(async, {...allowedConfig(), 'ks.lockdown.enabled': true});
        final changes = <FaceLockdownChanged>[];
        bus.on<FaceLockdownChanged>().listen(changes.add);
        // Restricted user (unlockLockdown: false) leaves Lockdown Mode on.
        see(async, [leo]);
        expect(settings.get(defs.lockdownEnabled), isTrue);
        // Household user (unlockLockdown: true) unlocks Lockdown Mode.
        see(async, [leo, maya]);
        expect(settings.get(defs.lockdownEnabled), isFalse);
        expect(changes.single.locked, isFalse);
        expect(changes.single.name, 'Maya');
        // Without Turn Lockdown Mode back on it stays off after Maya leaves.
        see(async, []);
        async.elapse(const Duration(seconds: 30));
        expect(settings.get(defs.lockdownEnabled), isFalse);
      });
    });

    test('off by default, leaves Lockdown Mode on', () {
      fakeAsync((async) {
        build(async, {
          'ks.lockdown.enabled': true,
          'ks.users.directory': seededUsers,
        });
        see(async, [ana]);
        expect(settings.get(defs.lockdownEnabled), isTrue);
        expect(kiosk.faceSkipsPin(lockdown: true), isFalse);
      });
    });

    test('Turn Lockdown Mode back on locks 10 s after no allowed unlock user is in view', () {
      fakeAsync((async) {
        build(async, allowedConfig(relock: true));
        see(async, []);
        async.elapse(const Duration(seconds: 9));
        expect(settings.get(defs.lockdownEnabled), isFalse);
        async.elapse(const Duration(seconds: 2));
        expect(settings.get(defs.lockdownEnabled), isTrue);
        // Restricted user keeps it locked.
        see(async, [leo]);
        expect(settings.get(defs.lockdownEnabled), isTrue);
        // Admin unlocks it.
        see(async, [leo, ana]);
        expect(settings.get(defs.lockdownEnabled), isFalse);
        // Ana leaves while Leo stays: locked again 10 s later.
        see(async, [leo]);
        async.elapse(const Duration(seconds: 5));
        expect(settings.get(defs.lockdownEnabled), isFalse);
        async.elapse(const Duration(seconds: 6));
        expect(settings.get(defs.lockdownEnabled), isTrue);
      });
    });

    test('a lock from Home Assistant holds while an allowed user stays', () {
      fakeAsync((async) {
        build(async, allowedConfig(relock: true));
        see(async, [ana]);
        settings.set(defs.lockdownEnabled, true);
        async.flushMicrotasks();
        see(async, [ana]);
        async.elapse(const Duration(seconds: 30));
        expect(settings.get(defs.lockdownEnabled), isTrue);
        // The exit gesture skips the PIN for her meanwhile.
        expect(kiosk.faceSkipsPin(lockdown: true), isTrue);
      });
    });

    test('Turn Lockdown Mode back on is off by default', () {
      expect(defs.lockdownFaceRelock.defaultValue, isFalse);
    });
  });
}
