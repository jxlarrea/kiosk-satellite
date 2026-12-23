import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/person/person_sensor_manager.dart';
import 'package:kiosk_satellite/managers/screensaver/screensaver_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Portal presence source (discussion #353): Meta's own people
/// detector logs a heartbeat every 30 seconds while someone is in view,
/// and the manager tails it in place of the camera face leg. The log line
/// source is injected, so a test can push lines through it and watch what
/// comes out on the bus, and the clock is injected so the beat ages are
/// deterministic.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// What the native bridge answers: the Portal probe and the grant.
  var supported = true;
  String? hint;
  var granted = true;
  var effective = true;

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('kiosk_satellite/background'),
          (call) async => switch (call.method) {
            'personSensorSupport' => {'supported': supported, 'hint': ?hint},
            'readLogsState' => {'granted': granted, 'effective': effective},
            _ => null,
          },
        );
  });

  late EventBus bus;
  late CommandRegistry commands;
  late SettingsManager settings;
  late PersonSensorManager sensor;
  late StreamController<String> lines;
  // Some tests only read constants and build no sensor.
  var built = false;
  var attaches = 0;
  late DateTime clock;

  /// A beat line the way the Portal Go writes it, stamped [at].
  String beat(
    DateTime at, {
    String text =
        'PresenceManager: onNotifyPresence presence updated [APPLICATION]',
  }) =>
      '${(at.millisecondsSinceEpoch / 1000).toStringAsFixed(3)}  2658  3721 I $text';

  Future<void> build(
    Map<String, Object> initial, {
    bool broadcastLines = false,
  }) async {
    defs.deviceHiddenKeys.clear();
    SharedPreferences.setMockInitialValues(initial);
    bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    attaches = 0;
    clock = DateTime(2026, 8, 29, 20, 0, 0);
    lines = StreamController<String>.broadcast();
    sensor = PersonSensorManager(
      bus,
      commands,
      log,
      settings,
      lineSource: () {
        attaches++;
        return lines.stream;
      },
      now: () => clock,
    );
    built = true;
    await sensor.init();
  }

  Future<void> pump() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  const on = {'ks.screensaver.dismiss_on_person': true};

  setUp(() {
    supported = true;
    hint = null;
    granted = true;
    effective = true;
  });

  tearDown(() async {
    if (built) {
      await sensor.dispose();
      await lines.close();
    }
    built = false;
    defs.deviceHiddenKeys.clear();
  });

  test('idle until Dismiss on person is on', () async {
    await build({});
    await pump();
    expect(sensor.wanted, isFalse);
    expect(sensor.running, isFalse);
    expect(attaches, 0);

    await settings.set(defs.screensaverDismissOnPerson, true);
    await pump();
    expect(sensor.running, isTrue);
    expect(attaches, 1);

    await settings.set(defs.screensaverDismissOnPerson, false);
    await pump();
    expect(sensor.running, isFalse);
  });

  test(
    'the Person Sensor switch reads the sensor on its own (issue #734)',
    () async {
      await build({});
      await pump();
      await settings.set(defs.personSensorEnabled, true);
      await pump();
      expect(sensor.wanted, isTrue);
      expect(sensor.running, isTrue);
      lines.add(beat(clock));
      await pump();
      expect(sensor.present, isTrue);

      // Dismiss on person going off leaves the sensor to the other switch.
      await settings.set(defs.screensaverDismissOnPerson, true);
      await settings.set(defs.screensaverDismissOnPerson, false);
      await pump();
      expect(sensor.running, isTrue);

      await settings.set(defs.personSensorEnabled, false);
      await pump();
      expect(sensor.running, isFalse);
    },
  );

  group('the Person Sensor migration (issue #734)', () {
    test('a kiosk with Dismiss on person on keeps its Person entity', () async {
      await build(on);
      expect(settings.get(defs.personSensorEnabled), isTrue);
    });

    test('runs once: turning Dismiss on person on later leaves the switch '
        'alone', () async {
      await build({});
      expect(settings.get(defs.personSensorEnabled), isFalse);
      await settings.set(defs.screensaverDismissOnPerson, true);
      final log = Logger();
      final later = SettingsManager(bus, CommandRegistry(log), log);
      await later.init();
      expect(later.get(defs.personSensorEnabled), isFalse);
    });

    test('an explicit choice is never overwritten', () async {
      await build({...on, 'ks.person.sensor': false});
      expect(settings.get(defs.personSensorEnabled), isFalse);
    });
  });

  test(
    'a fresh beat is a person sighting, and presence holds for 50 s',
    () async {
      await build(on);
      await pump();
      final faces = <PersonDetected>[];
      final states = <bool>[];
      bus.on<PersonDetected>().listen(faces.add);
      bus.on<PersonSensorChanged>().listen((e) => states.add(e.present));

      lines.add(beat(clock));
      await pump();
      expect(faces, hasLength(1));
      // The arrival: what Dismiss on person acts on.
      expect(faces.single.held, isFalse);
      expect(sensor.present, isTrue);
      expect(states, [true]);
      expect(sensor.lastLine, contains('onNotifyPresence'));

      // The next beat 30 s on keeps it, and is a sighting of its own (the
      // postpone leg resets its clock on each).
      clock = clock.add(const Duration(seconds: 30));
      lines.add(
        beat(
          clock,
          text: 'aloha.CameraServiceController: Notify people presence',
        ),
      );
      await pump();
      expect(faces, hasLength(2));
      // Still there: held, for the postpone leg only (issue #369).
      expect(faces.last.held, isTrue);
      expect(states, [true]);
    },
  );

  test('presence clears once the newest beat is older than 50 s', () {
    fakeAsync((async) {
      build(on);
      async.flushMicrotasks();
      final states = <bool>[];
      bus.on<PersonSensorChanged>().listen((e) => states.add(e.present));
      lines.add(beat(clock));
      async.flushMicrotasks();
      expect(sensor.present, isTrue);

      // 40 s on, still within the window at the periodic check.
      clock = clock.add(const Duration(seconds: 40));
      async.elapse(const Duration(seconds: 10));
      expect(sensor.present, isTrue);

      // 60 s on, the room reads empty.
      clock = clock.add(const Duration(seconds: 20));
      async.elapse(const Duration(seconds: 10));
      expect(sensor.present, isFalse);
      expect(states, [true, false]);
    });
  });

  test('the backlog logcat dumps on attach does not count', () async {
    await build(on);
    await pump();
    final faces = <PersonDetected>[];
    bus.on<PersonDetected>().listen(faces.add);

    // Stamped a minute ago: the buffer's history, not someone here now.
    lines.add(beat(clock.subtract(const Duration(seconds: 60))));
    // Stamped in the future: a clock stepped back.
    lines.add(beat(clock.add(const Duration(seconds: 30))));
    await pump();
    expect(faces, isEmpty);
    expect(sensor.present, isFalse);
  });

  test('explicit negatives clear, lifecycle chatter is ignored', () async {
    await build(on);
    await pump();
    final faces = <PersonDetected>[];
    bus.on<PersonDetected>().listen(faces.add);

    lines.add(beat(clock));
    await pump();
    expect(sensor.present, isTrue);

    // Engine chatter under the same tags: neither a beat nor a clear.
    lines.add(beat(clock, text: 'PresenceManager: registerPresenceListener'));
    lines.add(
      beat(clock, text: 'PresenceManager: request presence engine start'),
    );
    await pump();
    expect(faces, hasLength(1));
    expect(sensor.present, isTrue);

    // An explicit negative clears at once, without waiting 50 s.
    lines.add(beat(clock, text: 'PresenceManager: pausing presence'));
    await pump();
    expect(sensor.present, isFalse);
    expect(faces, hasLength(1));

    // Lines without the word are not looked at.
    lines.add(beat(clock, text: 'PresenceManager: onCameraUnavailable [0]'));
    await pump();
    expect(sensor.present, isFalse);
  });

  for (final state in ['STANDBY', 'AMBIENT']) {
    for (final alreadyPresent in [false, true]) {
      test('Portal $state notification preserves presence=$alreadyPresent '
          '(issue #489)', () async {
        await build(on);
        await pump();
        final faces = <PersonDetected>[];
        final states = <bool>[];
        bus.on<PersonDetected>().listen(faces.add);
        bus.on<PersonSensorChanged>().listen((e) => states.add(e.present));

        if (alreadyPresent) {
          lines.add(beat(clock));
          await pump();
        }
        final lastBeat = sensor.lastBeat;
        final lastLine = sensor.lastLine;
        faces.clear();
        states.clear();
        clock = clock.add(const Duration(seconds: 1));

        lines.add(
          beat(
            clock,
            text:
                'PresenceManager: Global state notification changed to '
                '[$state] by [com.facebook.alohaservices.presence]',
          ),
        );
        await pump();
        expect(sensor.present, alreadyPresent);
        expect(sensor.lastBeat, lastBeat);
        expect(sensor.lastLine, lastLine);
        expect(faces, isEmpty);
        expect(states, isEmpty);
      });
    }
  }

  test('the framing director tracking a person counts as a beat, its '
      'reframe moves do not', () async {
    await build(on);
    await pump();
    final faces = <PersonDetected>[];
    bus.on<PersonDetected>().listen(faces.add);

    lines.add(
      beat(
        clock,
        text: 'aloha.TrackAndHoldAiDirector: Forcing hold reframe movement',
      ),
    );
    await pump();
    expect(faces, isEmpty);
    expect(sensor.present, isFalse);

    lines.add(
      beat(
        clock,
        text:
            'aloha.TrackAndHoldAiDirectorDefaultNudgeMovement: '
            'boundaryViolatedPct 0.097218 greater than 0',
      ),
    );
    await pump();
    expect(faces, hasLength(1));
    expect(sensor.present, isTrue);
  });

  test('while someone is in view a sighting goes out every hold tick, so '
      'Postpone on person holds the idle clock', () {
    fakeAsync((async) {
      build(on);
      async.flushMicrotasks();
      final faces = <PersonDetected>[];
      bus.on<PersonDetected>().listen(faces.add);
      lines.add(beat(clock));
      async.flushMicrotasks();
      expect(faces, hasLength(1));

      // Ten seconds on, still within the beat window: five hold ticks,
      // every one of them held (issue #369).
      clock = clock.add(const Duration(seconds: 10));
      async.elapse(const Duration(seconds: 10));
      expect(faces, hasLength(6));
      expect(faces.first.held, isFalse);
      expect(faces.skip(1).every((f) => f.held), isTrue);

      // Nobody for a minute: the ticks stop with the presence.
      clock = clock.add(const Duration(seconds: 60));
      async.elapse(const Duration(seconds: 10));
      expect(sensor.present, isFalse);
      final settled = faces.length;
      async.elapse(const Duration(seconds: 10));
      expect(faces, hasLength(settled));
    });
  });

  test('the director braking for three seconds ends the presence, so the '
      'next tracking line is an arrival again', () async {
    await build(on);
    await pump();
    final faces = <PersonDetected>[];
    bus.on<PersonDetected>().listen(faces.add);
    String director(String text) =>
        beat(clock, text: 'aloha.TrackAndHoldAiDirector: $text');

    lines.add(director('Forcing fast track movement'));
    await pump();
    expect(sensor.present, isTrue);
    expect(faces.single.held, isFalse);

    // Brake lines a second apart, each read at its own time: two seconds
    // of braking is not an exit.
    for (var i = 0; i < 3; i++) {
      lines.add(director('Forcing brake movement'));
      await pump();
      clock = clock.add(const Duration(seconds: 1));
    }
    expect(sensor.present, isTrue);

    // The line three seconds after the first one is.
    lines.add(director('Forcing brake movement'));
    await pump();
    expect(sensor.present, isFalse);

    // Back within the heartbeat window: an arrival, not a stay.
    clock = clock.add(const Duration(seconds: 5));
    lines.add(director('Forcing fast track movement'));
    await pump();
    expect(sensor.present, isTrue);
    expect(faces, hasLength(2));
    expect(faces.last.held, isFalse);

    // Hold and reframe lines say nothing either way.
    lines.add(director('Forcing hold reframe movement'));
    await pump();
    expect(faces, hasLength(2));
    expect(sensor.present, isTrue);
  });

  test('a missing grant leaves the tail off with the reason', () async {
    granted = false;
    effective = false;
    await build(on);
    await pump();
    expect(sensor.running, isFalse);
    expect(sensor.error, 'Log access not granted.');
    expect(attaches, 0);

    // Granted from adb but not in effect until the process restarts.
    granted = true;
    sensor.sync();
    await pump();
    expect(sensor.running, isFalse);
    expect(sensor.error, contains('restarts'));

    // In effect (a restart in real life): the row's sync attaches it.
    effective = true;
    sensor.sync();
    await pump();
    expect(sensor.running, isTrue);
    expect(sensor.error, isNull);
  });

  test('the tail re-attaches with backoff when it ends', () {
    fakeAsync((async) {
      build(on);
      async.flushMicrotasks();
      expect(attaches, 1);

      // The source ends (logd restarted): back in 5 s.
      final first = lines;
      lines = StreamController<String>.broadcast();
      first.close();
      async.flushMicrotasks();
      expect(sensor.running, isFalse);
      async.elapse(const Duration(seconds: 5));
      expect(attaches, 2);
      expect(sensor.running, isTrue);

      // Ends again at once: the delay doubles.
      final second = lines;
      lines = StreamController<String>.broadcast();
      second.close();
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 5));
      expect(attaches, 2);
      async.elapse(const Duration(seconds: 5));
      expect(attaches, 3);
    });
  });

  test('not a Portal: the page is hidden and the switches kept off', () async {
    supported = false;
    hint = 'Only on Meta Portal devices.';
    await build({...on, 'ks.screensaver.postpone_on_person': true});
    await pump();
    expect(sensor.knownUnsupported, isTrue);
    expect(
      defs.deviceHiddenKeys,
      containsAll([
        defs.personSensorEnabled.key,
        defs.screensaverDismissOnPerson.key,
        defs.screensaverDismissOnPersonScreenOffOnly.key,
        defs.screensaverPostponeOnPerson.key,
      ]),
    );
    expect(settings.get(defs.personSensorEnabled), isFalse);
    expect(settings.get(defs.screensaverDismissOnPerson), isFalse);
    expect(settings.get(defs.screensaverPostponeOnPerson), isFalse);
    expect(sensor.running, isFalse);
    expect(attaches, 0);

    // Written from the remote API or an import: written back to false.
    await settings.set(defs.screensaverDismissOnPerson, true);
    await pump();
    expect(settings.get(defs.screensaverDismissOnPerson), isFalse);
    await settings.set(defs.personSensorEnabled, true);
    await pump();
    expect(settings.get(defs.personSensorEnabled), isFalse);
  });

  test('status carries what the rows show', () async {
    await build(on);
    await pump();
    lines.add(beat(clock));
    await pump();
    final r = await commands.execute('getPersonSensor', const {});
    expect(r.ok, isTrue);
    final status = r.data as Map<String, Object?>;
    expect(status['enabled'], isTrue);
    expect(status['running'], isTrue);
    expect(status['present'], isTrue);
    expect(status['lastBeat'], clock.millisecondsSinceEpoch);
    expect((status['logAccess'] as Map)['effective'], isTrue);
    final support = await commands.execute('getPersonSensorSupport', const {});
    expect((support.data as Map)['supported'], isTrue);
  });

  group('the AI metrics frames (issue #2015)', () {
    /// A `FRAME_INFO_NAME` record the way Portal OS writes it with Enable
    /// AI logging on, stamped [at].
    String frame(
      DateTime at, {
      int people = 0,
      int poses = 0,
      String component = 'FRAME_INFO_NAME',
    }) {
      final ms = at.millisecondsSinceEpoch;
      final boxes = [
        for (var i = 1; i <= people; i++)
          '"$i":{"left":0.275,"top":0.477,"right":0.871,"bottom":0.987}',
      ].join(',');
      return beat(
        at,
        text:
            'aloha.AiMetricsLocalLogger: {"component":"$component",'
            '"epoch":$ms,"custom":{"num_poses":$poses,"num_people":$people,'
            '"num_poses_prev":0,"num_people_prev":0,"num_poses_kpts_5_less":0,'
            '"foreground_pixel_fraction":-1.0,'
            '"person_talking_probability":-1.0,"crop_top":0.0,'
            '"crop_left":0.0,"crop_height":1.0,"crop_width":1.0,'
            '"cameraman_mode":"GROUP","cameraman_follow_id":-1,'
            '"output_aspect_ratio":1.7777778,'
            '"num_engaged_people":${people.toDouble()},'
            '"bounding_boxes":{$boxes},"head_boxes":{},"num_keypoints":{}}}',
      );
    }

    /// Feeds one frame per second, the Portal's rate, and returns what
    /// [PersonSensorChanged] said along the way.
    Future<void> frames(List<int> counts, {int poses = 0}) async {
      for (final people in counts) {
        lines.add(frame(clock, people: people, poses: poses));
        await pump();
        clock = clock.add(const Duration(seconds: 1));
      }
    }

    test('logcat keeps only FRAME_INFO_NAME from the metrics log', () {
      final filter = RegExp(PersonSensorManager.messageFilter);
      expect(
        PersonSensorManager.logTags,
        contains('aloha.AiMetricsLocalLogger:I'),
      );
      expect(
        filter.hasMatch('{"component":"FRAME_INFO_NAME","epoch":1}'),
        isTrue,
      );
      expect(filter.hasMatch('{"component":"POSE","epoch":1}'), isFalse);
      expect(filter.hasMatch('{"component":"SCENE_PLAN","epoch":1}'), isFalse);
      // Every other tag's lines pass untouched.
      expect(filter.hasMatch('Notify people presence'), isTrue);
      expect(filter.hasMatch('Forcing brake movement'), isTrue);
      expect(filter.hasMatch(''), isTrue);
    });

    test('someone in a frame is an arrival at once, with a count', () async {
      await build(on);
      await pump();
      final faces = <PersonDetected>[];
      final changes = <PersonSensorChanged>[];
      bus.on<PersonDetected>().listen(faces.add);
      bus.on<PersonSensorChanged>().listen(changes.add);

      await frames([0]);
      expect(sensor.frames, isTrue);
      expect(sensor.present, isFalse);
      expect(sensor.people, 0);
      expect(faces, isEmpty);

      await frames([2]);
      expect(sensor.present, isTrue);
      expect(sensor.people, 2);
      expect(faces.single.held, isFalse);
      expect(
        [for (final c in changes) (c.present, c.people)],
        [(false, 0), (true, 2)],
      );

      // Every frame with someone in it holds the presence.
      await frames([2]);
      expect(faces, hasLength(2));
      expect(faces.last.held, isTrue);
    });

    test('num_poses and the other records say nothing', () async {
      await build(on);
      await pump();
      final faces = <PersonDetected>[];
      bus.on<PersonDetected>().listen(faces.add);

      // A dark room: poses on shadows, nobody counted.
      await frames([0, 0, 0], poses: 1);
      expect(sensor.present, isFalse);
      expect(sensor.people, 0);

      // POSE flickers on brief candidates; only FRAME_INFO_NAME counts.
      lines.add(frame(clock, people: 1, component: 'POSE'));
      lines.add(beat(clock, text: 'aloha.AiMetricsLocalLogger: not a record'));
      await pump();
      expect(sensor.present, isFalse);
      expect(faces, isEmpty);
    });

    test('three empty frames end the presence, one or two do not', () async {
      await build(on);
      await pump();
      final faces = <PersonDetected>[];
      bus.on<PersonDetected>().listen(faces.add);

      await frames([1, 0, 0]);
      expect(sensor.present, isTrue);
      expect(sensor.people, 1);
      await frames([1, 0, 0]);
      expect(sensor.present, isTrue);
      await frames([0]);
      expect(sensor.present, isFalse);
      expect(sensor.people, 0);

      // Back: an arrival again, which Dismiss on person acts on.
      await frames([1]);
      expect(sensor.present, isTrue);
      expect(faces.last.held, isFalse);
    });

    test(
      'a higher count shows at once, a lower one after three frames',
      () async {
        await build(on);
        await pump();
        await frames([1, 3]);
        expect(sensor.people, 3);
        await frames([1, 1]);
        expect(sensor.people, 3);
        await frames([1]);
        expect(sensor.people, 1);
      },
    );

    test(
      'the heartbeat and the director are ignored while frames lead',
      () async {
        await build(on);
        await pump();
        await frames([0]);
        lines.add(beat(clock));
        lines.add(
          beat(
            clock,
            text: 'aloha.TrackAndHoldAiDirector: Forcing fast track movement',
          ),
        );
        await pump();
        expect(sensor.present, isFalse);

        await frames([1]);
        for (var i = 0; i < 5; i++) {
          lines.add(
            beat(
              clock,
              text: 'aloha.TrackAndHoldAiDirector: Forcing brake movement',
            ),
          );
          await pump();
          clock = clock.add(const Duration(seconds: 1));
          lines.add(frame(clock, people: 1));
          await pump();
        }
        expect(sensor.present, isTrue);
      },
    );

    test('the backlog frames logcat dumps on attach do not count', () async {
      await build(on);
      await pump();
      lines.add(frame(clock.subtract(const Duration(seconds: 10)), people: 1));
      await pump();
      expect(sensor.frames, isFalse);
      expect(sensor.present, isFalse);
      expect(sensor.people, isNull);
    });

    test('frames that stop hand presence back to the heartbeat', () {
      fakeAsync((async) {
        build(on);
        async.flushMicrotasks();
        final changes = <PersonSensorChanged>[];
        bus.on<PersonSensorChanged>().listen(changes.add);

        lines.add(frame(clock, people: 1));
        async.flushMicrotasks();
        expect(sensor.present, isTrue);
        expect(sensor.people, 1);

        // Enable AI logging turned off: no more frames. After the stale
        // window the heartbeat is read again.
        clock = clock.add(const Duration(seconds: 6));
        expect(sensor.frames, isFalse);
        lines.add(beat(clock));
        async.flushMicrotasks();
        expect(sensor.present, isTrue);

        // The periodic check drops the count, which the heartbeat lacks.
        async.elapse(const Duration(seconds: 10));
        expect(sensor.people, isNull);
        expect(changes.last.present, isTrue);
        expect(changes.last.people, isNull);

        // From here the heartbeat window decides, as before.
        clock = clock.add(const Duration(seconds: 60));
        async.elapse(const Duration(seconds: 10));
        expect(sensor.present, isFalse);
      });
    });

    test('status carries the frames and the count', () async {
      await build(on);
      await pump();
      var status =
          (await commands.execute('getPersonSensor', const {})).data
              as Map<String, Object?>;
      expect(status['frames'], isFalse);
      expect(status.containsKey('people'), isFalse);

      await frames([2]);
      status =
          (await commands.execute('getPersonSensor', const {})).data
              as Map<String, Object?>;
      expect(status['present'], isTrue);
      expect(status['people'], 2);
    });

    test('turning the sensor off clears the count', () async {
      await build(on);
      await pump();
      final changes = <PersonSensorChanged>[];
      bus.on<PersonSensorChanged>().listen(changes.add);
      await frames([1]);
      // Both switches: the migration turned the Person Sensor on as well.
      await settings.set(defs.screensaverDismissOnPerson, false);
      await settings.set(defs.personSensorEnabled, false);
      await pump();
      expect(sensor.running, isFalse);
      expect(sensor.present, isFalse);
      expect(sensor.people, isNull);
      expect(changes.last.present, isFalse);
      expect(changes.last.people, isNull);
    });
  });

  group('the screensaver (issue #369)', () {
    late ScreensaverManager saver;

    Future<void> buildSaver(Map<String, Object> initial) async {
      await build(initial);
      saver = ScreensaverManager(bus, commands, Logger(), settings);
      await saver.init();
    }

    test('Portal screen-state notifications leave the screensaver active '
        'until a real arrival (issue #489)', () async {
      await buildSaver({
        'ks.screensaver.enabled': true,
        'ks.screensaver.dismiss_on_person': true,
        'ks.screensaver.postpone_on_person': false,
      });
      addTearDown(saver.dispose);
      await saver.start();
      await pumpEventQueue();
      expect(saver.isActive, isTrue);

      for (final state in ['STANDBY', 'AMBIENT']) {
        lines.add(
          beat(
            clock,
            text:
                'PresenceManager: Global state notification changed to '
                '[$state] by [com.facebook.alohaservices.presence]',
          ),
        );
        await pumpEventQueue();
        expect(saver.isActive, isTrue);
        expect(sensor.present, isFalse);
      }

      lines.add(
        beat(
          clock,
          text: 'aloha.CameraServiceController: Notify people presence',
        ),
      );
      await pumpEventQueue();
      expect(sensor.present, isTrue);
      expect(saver.isActive, isFalse);
    });

    test('Dismiss on, Postpone off: someone already there leaves a new '
        'screensaver up, someone arriving dismisses it', () async {
      await buildSaver({
        'ks.screensaver.enabled': true,
        'ks.screensaver.dismiss_on_person': true,
        'ks.screensaver.postpone_on_person': false,
      });
      await saver.start();
      await pumpEventQueue();
      expect(saver.isActive, isTrue);

      // The held repeats of a person who was in the room all along.
      bus.publish(const PersonDetected(held: true));
      await pumpEventQueue();
      expect(saver.isActive, isTrue);

      // The absent-to-present transition.
      bus.publish(const PersonDetected());
      await pumpEventQueue();
      expect(saver.isActive, isFalse);
    });

    test('Dismiss on, Postpone on: held presence keeps resetting the idle '
        'clock, so the screensaver never starts while someone stays', () {
      fakeAsync((async) {
        buildSaver({
          'ks.screensaver.enabled': true,
          'ks.screensaver.timeout_seconds': 10,
          'ks.screensaver.dismiss_on_person': true,
          'ks.screensaver.postpone_on_person': true,
        });
        async.flushMicrotasks();
        // A touch arms the idle clock.
        bus.publish(const ActivityDetected(source: 'touch'));
        async.flushMicrotasks();
        expect(saver.isActive, isFalse);

        // Held signals every 2 s for 30 s: three timeouts' worth.
        for (var i = 0; i < 15; i++) {
          async.elapse(const Duration(seconds: 2));
          bus.publish(const PersonDetected(held: true));
          async.flushMicrotasks();
        }
        expect(saver.isActive, isFalse);

        // Nobody: the clock runs out.
        async.elapse(const Duration(seconds: 11));
        expect(saver.isActive, isTrue);
      });
    });

    test('Postpone off: held presence does not hold the screensaver off', () {
      fakeAsync((async) {
        buildSaver({
          'ks.screensaver.enabled': true,
          'ks.screensaver.timeout_seconds': 10,
          'ks.screensaver.dismiss_on_person': true,
          'ks.screensaver.postpone_on_person': false,
        });
        async.flushMicrotasks();
        bus.publish(const ActivityDetected(source: 'touch'));
        async.flushMicrotasks();
        for (var i = 0; i < 6; i++) {
          async.elapse(const Duration(seconds: 2));
          bus.publish(const PersonDetected(held: true));
          async.flushMicrotasks();
        }
        // 12 s of a person staying: the screensaver started on time and,
        // the held signals being no arrival, it is still up.
        expect(saver.isActive, isTrue);
      });
    });
  });

  group("the Portal's own presence wake (issue #1092)", () {
    late ScreensaverManager saver;
    late List<String> screenCalls;

    const wakeKey = 'ks.screensaver.screen_off_wake_to_screensaver';
    const presenceWake =
        'PowerManagerService: Waking up from Dozing (uid=10058, '
        'reason=WAKE_REASON_APPLICATION, '
        'details=Full_Wakeup_PresenceManager)...';
    const powerButtonWake =
        'PowerManagerService: Waking up from Dozing (uid=1000, '
        'reason=WAKE_REASON_POWER_BUTTON, details=android.policy:POWER)...';

    /// A session that has powered the panel off, Dismiss on person off and
    /// [wake] picked, as in the report.
    void darkSession(FakeAsync async, {String wake = '["person"]'}) {
      build({
        'ks.screensaver.enabled': true,
        'ks.screensaver.timeout_seconds': 60,
        'ks.screensaver.screen_off_minutes': 1,
        wakeKey: wake,
      });
      async.flushMicrotasks();
      final calls = <String>[];
      screenCalls = calls;
      for (final name in ['screenOn', 'screenOff']) {
        commands.register(
          Command(
            name: name,
            description: 'Record screen power requests',
            handler: (_) async {
              calls.add(name);
              bus.publish(
                ScreenStateChanged(on: name == 'screenOn', source: 'app'),
              );
              return const CommandResult.ok();
            },
          ),
        );
      }
      saver = ScreensaverManager(bus, commands, Logger(), settings)
        ..systemWakeSource = sensor.wakeSource;
      saver.init();
      async.flushMicrotasks();
      async.elapse(const Duration(minutes: 2));
      expect(screenCalls, ['screenOff']);
      expect(saver.isActive, isTrue);
    }

    test('Person under Wake to screensaver runs the sensor on its own', () {
      fakeAsync((async) {
        darkSession(async);
        expect(sensor.wanted, isTrue);
        expect(sensor.running, isTrue);
        saver.dispose();
      });
    });

    test('the wake line before the screen-on keeps the screensaver', () {
      fakeAsync((async) {
        darkSession(async);
        lines.add(
          beat(
            clock,
            text: 'aloha.CameraServiceController: Notify people presence',
          ),
        );
        lines.add(beat(clock, text: presenceWake));
        async.flushMicrotasks();
        // The wake line names a wake lock, never a beat of its own.
        bus.publish(const ScreenStateChanged(on: true));
        async.flushMicrotasks();
        expect(saver.isActive, isTrue);
        expect(screenCalls, ['screenOff']);

        // A fresh countdown runs from the wake.
        async.elapse(const Duration(minutes: 1));
        expect(screenCalls, ['screenOff', 'screenOff']);
        expect(saver.isActive, isTrue);
        saver.dispose();
      });
    });

    test('the wake line after the screen-on keeps the screensaver', () {
      fakeAsync((async) {
        darkSession(async);
        bus.publish(const ScreenStateChanged(on: true));
        async.flushMicrotasks();
        expect(saver.isActive, isTrue);
        async.elapse(const Duration(milliseconds: 300));
        lines.add(beat(clock, text: presenceWake));
        async.flushMicrotasks();
        expect(saver.isActive, isTrue);
        async.elapse(PersonSensorManager.wakeLineWithin);
        expect(saver.isActive, isTrue);
        saver.dispose();
      });
    });

    test('the power button still opens the dashboard', () {
      fakeAsync((async) {
        darkSession(async);
        lines.add(beat(clock, text: powerButtonWake));
        async.flushMicrotasks();
        bus.publish(const ScreenStateChanged(on: true));
        async.flushMicrotasks();
        expect(saver.isActive, isFalse);
        saver.dispose();
      });
    });

    test('a wake line from before the panel went dark answers nothing', () {
      fakeAsync((async) {
        darkSession(async);
        lines.add(beat(clock, text: presenceWake));
        async.flushMicrotasks();
        bus.publish(const ScreenStateChanged(on: false));
        async.flushMicrotasks();
        bus.publish(const ScreenStateChanged(on: true));
        async.flushMicrotasks();
        expect(saver.isActive, isTrue);
        // No line for this wake: the dead-tail fallback opens the
        // dashboard.
        async.elapse(PersonSensorManager.wakeLineWithin);
        expect(saver.isActive, isFalse);
        saver.dispose();
      });
    });

    test('with Person not picked the presence wake opens the dashboard', () {
      fakeAsync((async) {
        darkSession(async, wake: '["motion"]');
        settings.set(defs.personSensorEnabled, true);
        async.flushMicrotasks();
        lines.add(beat(clock, text: presenceWake));
        async.flushMicrotasks();
        bus.publish(const ScreenStateChanged(on: true));
        async.flushMicrotasks();
        expect(saver.isActive, isFalse);
        saver.dispose();
      });
    });
  });
}
