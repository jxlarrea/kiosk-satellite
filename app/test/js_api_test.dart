import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/audio/mic_hub.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/js_api/js_api_manager.dart';

/// The window.kioskSatellite bridge. Assistant loudness belongs to the app
/// (issue #294): Voice Satellite scales every sound it delegates by its own
/// HA media_player entity volume, which stacked under the Assistant volume
/// fader turned "everything at 100%" into near-silence. The bridge drops the
/// page's volume opinion so delegated sounds play at the Assistant volume
/// alone; the remote API keeps the explicit parameter.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CommandRegistry commands;
  late JsApiManager api;
  late Map<String, Object?> seen;

  Future<void> build() async {
    final log = Logger();
    commands = CommandRegistry(log);
    api = JsApiManager(EventBus(), commands, log, '1.0.0');
    await api.init();
    seen = {};
    for (final name in [
      'playSound',
      'setSoundVolume',
      'setBrightness',
      'bringToFront',
    ]) {
      commands.register(
        Command(
          name: name,
          description: 'test stub',
          handler: (p) async {
            seen = Map.of(p);
            return const CommandResult.ok(true);
          },
        ),
      );
    }
  }

  test(
    'browser microphone holds survive another track stopping and clear on navigation',
    () async {
      await build();
      final hub = MicHub.instance;
      await api.handleCall([
        'browserMicrophone',
        {'id': 'one', 'active': true},
      ]);
      await api.handleCall([
        'browserMicrophone',
        {'id': 'two', 'active': true},
      ]);
      await api.handleCall([
        'browserMicrophone',
        {'id': 'one', 'active': false},
      ]);
      expect(hub.browserCapturing.value, true);
      api.onPageStarted();
      expect(hub.browserCapturing.value, false);
      await api.dispose();
    },
  );

  test('a page lists and changes native timers', () async {
    await build();
    final timers = {
      'timers': [
        {'timer_id': 't1', 'name': 'pasta', 'is_active': true},
      ],
    };
    var refuse = false;
    commands
      ..register(
        Command(
          name: 'voiceTimers',
          description: 'test stub',
          handler: (_) async => CommandResult.ok(timers),
        ),
      )
      ..register(
        Command(
          name: 'voiceTimerControl',
          description: 'test stub',
          handler: (p) async {
            seen = Map.of(p);
            return refuse
                ? const CommandResult.fail('no timer')
                : const CommandResult.ok();
          },
        ),
      );
    expect(await api.handleCall(['getVoiceTimers']), timers);
    final change = {
      'timer_id': 't1',
      'action': 'add',
      'hours': 0,
      'minutes': 5,
      'seconds': 0,
    };
    expect(await api.handleCall(['controlVoiceTimer', change]), true);
    expect(seen, change);
    refuse = true;
    expect(await api.handleCall(['controlVoiceTimer', change]), false);
  });

  test(
    'a page lists, changes and starts every timer the kiosk shows',
    () async {
      await build();
      final status = {
        'canStart': true,
        'now': 1,
        'timers': [
          {'id': 'shared:bedroom/t1', 'name': 'Laundry', 'origin': 'Bedroom'},
        ],
      };
      var refuse = false;
      final calls = <String, Map<String, Object?>>{};
      Command stub(String name, [Object? data]) => Command(
        name: name,
        description: 'test stub',
        handler: (p) async {
          calls[name] = Map.of(p);
          return refuse
              ? const CommandResult.fail('no')
              : CommandResult.ok(data);
        },
      );
      commands
        ..register(stub('timersStatus', status))
        ..register(stub('timerControl'))
        ..register(stub('timerStart'));
      expect(await api.handleCall(['getTimers']), status);
      final change = {
        'id': 'shared:bedroom/t1',
        'action': 'set',
        'seconds': 90,
      };
      expect(await api.handleCall(['controlTimer', change]), true);
      expect(calls['timerControl'], change);
      final start = {'seconds': 300, 'name': 'Tea'};
      expect(await api.handleCall(['startTimer', start]), true);
      expect(calls['timerStart'], start);
      refuse = true;
      expect(await api.handleCall(['controlTimer', change]), false);
      expect(await api.handleCall(['startTimer', start]), false);
    },
  );

  test('a page playSound loses its volume opinion, keeps the rest', () async {
    await build();
    await api.handleCall([
      'playSound',
      {'url': 'http://x/done.mp3', 'volume': 0.028, 'cache': true},
    ]);
    expect(seen, isNot(contains('volume')));
    expect(seen['url'], 'http://x/done.mp3');
    expect(seen['cache'], true);
  });

  test('a page setSoundVolume loses its volume opinion too', () async {
    await build();
    await api.handleCall([
      'setSoundVolume',
      {'id': 'snd1', 'volume': 0.028},
    ]);
    expect(seen, isNot(contains('volume')));
    expect(seen['id'], 'snd1');
  });

  test('page foreground requests identify a voice interaction', () async {
    await build();
    await api.handleCall(['bringToFront']);
    expect(seen, {'voiceInteraction': true});
  });

  test('other methods pass their params through untouched', () async {
    await build();
    await api.handleCall([
      'setBrightness',
      {'level': 0.5},
    ]);
    expect(seen['level'], 0.5);
  });

  test(
    'the command itself still honors an explicit volume (remote API)',
    () async {
      await build();
      await commands.execute('playSound', {'url': 'http://x', 'volume': 0.5});
      expect(seen['volume'], 0.5);
    },
  );

  test(
    'getActiveUser is origin-gated to Home Assistant and custom page top frames',
    () async {
      final log = Logger();
      commands = CommandRegistry(log);
      api = JsApiManager(EventBus(), commands, log, '1.0.0')
        ..faceRecognitionOrigins = () => const {
          'https://ha.local:8123',
          'https://panel.local',
        };
      await api.init();
      const snap = {
        'id': 'u_xavier',
        'name': 'Xavier',
        'isGuest': false,
        'role': {'id': 'admin', 'name': 'Admin'},
      };
      commands.register(
        Command(
          name: 'getActiveUser',
          description: 'test stub',
          handler: (_) async => const CommandResult.ok(snap),
        ),
      );

      // Untrusted external origin gets null.
      expect(
        await api.handleCall(
          ['getActiveUser'],
          origin: 'https://example.com',
        ),
        isNull,
      );
      // Iframe inside Home Assistant (origin: null) gets null.
      expect(await api.handleCall(['getActiveUser']), isNull);
      // Home Assistant top frame and custom page top frame receive the snapshot.
      expect(
        await api.handleCall(
          ['getActiveUser'],
          origin: 'https://ha.local:8123',
        ),
        snap,
      );
      expect(
        await api.handleCall(
          ['getActiveUser'],
          origin: 'https://panel.local',
        ),
        snap,
      );
      await api.dispose();
    },
  );
}
