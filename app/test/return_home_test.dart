import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/home_assistant/home_assistant_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_time.dart';

/// Return to the dashboard (issue #83, #1994): mutual exclusion with view
/// rotation and honoring the configured timeout whether the screensaver
/// is up or not. A stub evalJs command stands in for the browser and
/// navigation asserts on the pushState code it receives.
const _unit = Duration(milliseconds: 4);

Future<void> _idle() => Future<void>.delayed(const Duration(milliseconds: 110));
Future<void> _moment() =>
    Future<void>.delayed(const Duration(milliseconds: 12));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late EventBus bus;
  late SettingsManager settings;
  late HomeAssistantManager ha;
  late List<String> evalCalls;

  Future<void> build(Map<String, Object> initial) async {
    SharedPreferences.setMockInitialValues({
      'ks.ha.url': 'http://ha.test:8123',
      'ks.ha.token': 'token',
      'ks.browser.start_url': 'http://ha.test:8123/lovelace/home',
      'ks.ha.return_home_seconds': 10,
      ...initial,
    });
    bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    evalCalls = [];
    commands.register(
      Command(
        name: 'evalJs',
        description: 'stub',
        handler: (p) async {
          evalCalls.add('${p['code']}');
          return const CommandResult.ok('navigated');
        },
      ),
    );
    ha = HomeAssistantManager(
      bus,
      commands,
      log,
      settings,
      returnHomeUnit: _unit,
    );
    await ha.init();
    addTearDown(ha.dispose);
  }

  fakeTimeTest('enabling rotation forces the return switch off', () async {
    await build({'ks.ha.return_home_enabled': true});
    await settings.set(defs.haRotationEnabled, true);
    await pumpEventQueue();
    expect(settings.get(defs.haReturnHomeEnabled), isFalse);
  });

  fakeTimeTest(
    'screensaver waits for the return timeout behind the cover',
    () async {
      await build({'ks.ha.return_home_enabled': true});
      bus.publish(const ScreensaverStateChanged(active: true));
      await _moment();
      expect(evalCalls, isEmpty);
      await _idle();
      expect(evalCalls, hasLength(1));
      expect(evalCalls.single, contains('lovelace/home'));
      expect(evalCalls.single, contains('pushState'));
    },
  );

  fakeTimeTest(
    'dismissing the screensaver on motion before the timeout keeps the last '
    'view and finishes the remaining countdown',
    () async {
      await build({
        'ks.ha.return_home_enabled': true,
        'ks.ha.return_home_seconds': 25,
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));
      bus.publish(const ScreensaverStateChanged(active: true));
      await Future<void>.delayed(const Duration(milliseconds: 25));
      bus.publish(const ScreensaverStateChanged(active: false));
      await pumpEventQueue();
      expect(evalCalls, isEmpty);
      // ~45 ms left on the original 100 ms countdown: finishes well before
      // a restarted 100 ms countdown would.
      await Future<void>.delayed(const Duration(milliseconds: 65));
      expect(evalCalls, hasLength(1));
      expect(evalCalls.single, contains('lovelace/home'));
    },
  );

  fakeTimeTest(
    'rotation on means no return, even under the screensaver',
    () async {
      await build({
        'ks.ha.return_home_enabled': true,
        'ks.ha.rotation_enabled': true,
      });
      // Both flags stored true (a state the UI cannot produce): the runtime
      // gate alone must block the return.
      bus.publish(const ScreensaverStateChanged(active: true));
      await _idle();
      expect(evalCalls, isEmpty);
    },
  );

  fakeTimeTest(
    'the feature off means no navigation on screensaver start or stop',
    () async {
      await build({});
      bus.publish(const ScreensaverStateChanged(active: true));
      await _idle();
      bus.publish(const ScreensaverStateChanged(active: false));
      await _moment();
      expect(evalCalls, isEmpty);
    },
  );

  fakeTimeTest(
    'a bare-origin or native dashboard start URL has no HA view to return to',
    () async {
      await build({
        'ks.ha.return_home_enabled': true,
        'ks.browser.start_url': 'http://ha.test:8123',
      });
      bus.publish(const ScreensaverStateChanged(active: true));
      await _idle();
      expect(evalCalls, isEmpty);

      await settings.set(defs.startUrl, 'ks://dashboard/wall');
      expect(ha.homeViewPath(), isNull);
    },
  );
}
