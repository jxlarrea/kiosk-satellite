import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/alarms/alarm_manager.dart';
import 'package:kiosk_satellite/managers/screensaver/screensaver_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Issue #1961: the schedule moves from Clock to a screensaver that draws
/// no alarm buttons while a sunrise or a ring shows on Clock. The real
/// screensaver and alarm managers share a bus here, so the alarm has to
/// hear about the new view and move to its own view by itself.
/// 2026-10-02 is a Friday.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SettingsManager settings;
  late ScreensaverManager saver;
  late AlarmManager alarms;
  late DateTime now;

  const clockThenImmich =
      '[{"at":"00:00","mode":"clock"},{"at":"06:50","mode":"immich"}]';

  Future<void> build(String time, {required bool sunrise}) async {
    SharedPreferences.setMockInitialValues({
      'ks.alarms.list': jsonEncode([
        {
          'id': 'a',
          'time': time,
          'days': [0, 1, 2, 3, 4, 5, 6],
          'label': '',
          'sunrise': sunrise,
          'on': true,
        },
      ]),
      'ks.screensaver.enabled': true,
      'ks.screensaver.mode': 'clock',
      'ks.screensaver.schedule_enabled': true,
      'ks.screensaver.schedule': clockThenImmich,
    });
    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    commands.register(
      Command(
        name: 'getBrightness',
        description: '',
        handler: (_) async => const CommandResult.ok(0.8),
      ),
    );
    for (final name in [
      'setBrightness',
      'screenOn',
      'keepScreenAwake',
      'unfreezeRendering',
      'bringToFront',
      'alarmBrightness',
      'setStopWordArmed',
    ]) {
      commands.register(
        Command(
          name: name,
          description: '',
          handler: (_) async => const CommandResult.ok(),
        ),
      );
    }
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    saver = ScreensaverManager(bus, commands, log, settings)..clock = () => now;
    await saver.init();
    alarms = AlarmManager(bus, commands, log, settings, clock: () => now)
      ..screensaverModeOverride = (() => saver.modeOverride.value);
    await alarms.init();
    await pumpEventQueue();
    addTearDown(() async {
      await alarms.dispose();
      await saver.dispose();
      await settings.dispose();
      await bus.dispose();
    });
  }

  /// The schedule's own tick runs every 20 seconds. An edit that leaves
  /// the entry in force alone applies it right away, as the tick would.
  Future<void> crossTheBoundary() async {
    now = DateTime(2026, 10, 2, 6, 50, 1);
    await settings.set(
      defs.screensaverSchedule,
      '[{"at":"00:00","mode":"clock"},{"at":"06:50","mode":"immich"},'
      '{"at":"23:00","mode":"clock"}]',
    );
    await pumpEventQueue();
  }

  test('a sunrise on Clock moves to the alarm own view at the boundary '
      'and rings there', () async {
    now = DateTime(2026, 10, 2, 6, 45);
    await build('07:00', sunrise: true);
    expect(alarms.status.value.phase, AlarmPhase.sunrise);
    expect(alarms.status.value.takeover, 'clock');
    expect(saver.isActive, isTrue);
    expect(saver.activeView.value, 'clock');
    expect(saver.alarmTakeover.value, 'sunrise');

    await crossTheBoundary();
    var s = alarms.status.value;
    expect(s.phase, AlarmPhase.sunrise);
    expect(s.takeover, isNull);
    expect(s.ownView, isTrue);
    expect(saver.alarmTakeover.value, isNull);
    expect(saver.isActive, isFalse);

    now = DateTime(2026, 10, 2, 7, 0, 1);
    await alarms.check();
    await pumpEventQueue();
    s = alarms.status.value;
    expect(s.phase, AlarmPhase.ringing);
    expect(s.ownView, isTrue);
    expect(saver.alarmTakeover.value, isNull);
    expect(saver.isActive, isFalse);
    await alarms.stop();
  });

  test('a ring on Clock moves to the alarm own view at the boundary', () async {
    now = DateTime(2026, 10, 2, 6, 49, 5);
    await build('06:49', sunrise: false);
    expect(alarms.status.value.phase, AlarmPhase.ringing);
    expect(alarms.status.value.takeover, 'clock');
    expect(saver.activeView.value, 'clock');
    expect(saver.alarmTakeover.value, 'ringing');

    await crossTheBoundary();
    final s = alarms.status.value;
    expect(s.phase, AlarmPhase.ringing);
    expect(s.takeover, isNull);
    expect(s.ownView, isTrue);
    expect(saver.alarmTakeover.value, isNull);
    expect(saver.isActive, isFalse);
    await alarms.stop();
  });

  test('a sunrise starting just before the boundary rings on the own view '
      'when the ring comes first', () async {
    // The ring lands before the schedule's tick has put Immich up: the
    // takeover the sunrise had is stale by then.
    now = DateTime(2026, 10, 2, 6, 45);
    await build('06:50', sunrise: true);
    expect(alarms.status.value.phase, AlarmPhase.sunrise);
    expect(alarms.status.value.takeover, 'clock');

    now = DateTime(2026, 10, 2, 6, 50, 1);
    await alarms.check();
    await pumpEventQueue();
    final s = alarms.status.value;
    expect(s.phase, AlarmPhase.ringing);
    expect(s.takeover, isNull);
    expect(s.ownView, isTrue);
    expect(saver.alarmTakeover.value, isNull);
    expect(saver.isActive, isFalse);
    await alarms.stop();
  });
}
