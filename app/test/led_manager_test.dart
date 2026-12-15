import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/led/led_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/managers/voice_timers/voice_timer_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// LED Control's master Brightness (issue #1688): every group's brightness
/// is a percentage of it, and a change from Home Assistant shows no preview.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('kiosk_satellite/leds');

  late EventBus bus;
  late Logger log;
  late CommandRegistry commands;
  late SettingsManager settings;
  late LedManager leds;

  /// The last frame painted, empty once the lights were cleared and null
  /// before anything was sent.
  List<int>? painted;
  bool dark() => painted == null || painted!.isEmpty;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    painted = null;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      switch (call.method) {
        case 'describe':
          return {'name': 'Test ring', 'pixels': 4};
        case 'frame':
          painted = [
            for (final c in (call.arguments as Map)['colors'] as List) c as int,
          ];
        case 'clear':
          painted = const [];
      }
      return null;
    });
    bus = EventBus();
    log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    leds = LedManager(
      bus,
      commands,
      log,
      settings,
      ValueNotifier(false),
      ValueNotifier('STOPPED'),
    );
    await leds.init();
  });

  tearDown(() async {
    await leds.dispose();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<String?> scene() async =>
      ((await commands.execute('ledStatus', const {})).data as Map)['scene']
          as String?;

  test('every group shines at a percentage of the master', () async {
    await settings.set(defs.ledIdleEnabled, true);
    await settle();
    // White at the Idle group's 10%.
    expect(painted, List.filled(4, 0x1A1A1A));

    await settings.set(defs.ledBrightness, 50, source: 'remote admin');
    await settle();
    // The lights were already showing something: they take the new level
    // with no preview.
    expect(await scene(), 'idle');
    expect(painted, List.filled(4, 0x0D0D0D));
  });

  test('dark lights preview the master with the idle look', () async {
    await settle();
    expect(dark(), isTrue);
    await settings.set(defs.ledBrightness, 40);
    await settle();
    expect(await scene(), 'preview_brightness');
    expect(painted, List.filled(4, 0x0A0A0A));
  });

  test('a change from Home Assistant shows no preview', () async {
    await settle();
    await settings.set(defs.ledBrightness, 40, source: 'esphome');
    await settings.set(defs.ledVoiceBrightness, 50, source: 'esphome');
    await settle();
    expect(await scene(), isNull);
    expect(dark(), isTrue);
  });

  group('timers on the lights (issue #1946)', () {
    late VoiceTimerManager timers;

    setUp(() async {
      timers = VoiceTimerManager(bus, commands, log, settings: settings);
      await timers.init();
    });

    tearDown(() => timers.dispose());

    VoiceTimer running(String id, {required int left, required int length}) =>
        VoiceTimer(
          id: id,
          name: '',
          totalSeconds: left,
          startedAt: DateTime.now().millisecondsSinceEpoch,
          active: true,
          duration: length,
        );

    test('a shared timer counts down like one of the kiosk\'s own', () async {
      await settings.set(defs.ledTimersCountdown, true, source: 'esphome');
      timers.setShared(
        'kitchen',
        name: 'Kitchen',
        timers: [running('a', left: 30, length: 60)],
        alerts: const [],
      );
      await settle();
      expect(await scene(), 'timer_countdown');
      // Half of the hour glass left: two of the four lights.
      expect(painted!.where((c) => c != 0).length, 2);

      timers.setShared('kitchen', name: 'Kitchen', timers: [], alerts: []);
      await settle();
      expect(await scene(), isNull);
      expect(dark(), isTrue);
    });

    test(
      'the countdown is the soonest timer, whichever kiosk owns it',
      () async {
        await settings.set(defs.ledTimersCountdown, true, source: 'esphome');
        await commands.execute('setVoiceTimers', {
          'entityId': 'assist_satellite.test',
          'timers': [
            {
              'id': 'own',
              'name': '',
              'totalSeconds': 60,
              'startedAt': DateTime.now().millisecondsSinceEpoch,
              'isActive': true,
              'duration': 60,
            },
          ],
        });
        await settle();
        expect(painted!.where((c) => c != 0).length, 4);

        timers.setShared(
          'kitchen',
          name: 'Kitchen',
          timers: [running('a', left: 10, length: 40)],
          alerts: const [],
        );
        await settle();
        expect(painted!.where((c) => c != 0).length, 1);
      },
    );

    test('a paused shared timer shows no countdown', () async {
      await settings.set(defs.ledTimersCountdown, true, source: 'esphome');
      timers.setShared(
        'kitchen',
        name: 'Kitchen',
        timers: [
          const VoiceTimer(
            id: 'a',
            name: '',
            totalSeconds: 30,
            startedAt: 0,
            active: false,
            duration: 60,
          ),
        ],
        alerts: const [],
      );
      await settle();
      expect(await scene(), isNull);
    });

    test(
      'a shared timer ringing lights the ring until it is dismissed',
      () async {
        const done = VoiceTimer(
          id: 'a',
          name: '',
          totalSeconds: 0,
          startedAt: 0,
          active: false,
        );
        timers.setShared(
          'kitchen',
          name: 'Kitchen',
          timers: const [],
          alerts: const [done],
          muted: true,
        );
        await settle();
        expect(await scene(), 'timer_ringing');

        // Dismissed on the kiosk that owns it.
        timers.setShared('kitchen', name: 'Kitchen', timers: [], alerts: []);
        await settle();
        expect(await scene(), isNull);
      },
    );

    test('Enable timers off keeps shared timers off the lights', () async {
      await settings.set(defs.ledTimersCountdown, true, source: 'esphome');
      await settings.set(defs.timersEnabled, false);
      timers.setShared(
        'kitchen',
        name: 'Kitchen',
        timers: [running('a', left: 30, length: 60)],
        alerts: const [],
      );
      await settle();
      expect(await scene(), isNull);
    });
  });
}
