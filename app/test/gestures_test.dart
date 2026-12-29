import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/core/permissions.dart';
import 'package:kiosk_satellite/managers/gestures/gesture_mappings.dart';
import 'package:kiosk_satellite/managers/gestures/gestures_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/managers/voice/realtime/mcp_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'clap_synth.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('decodeGestureMappings', () {
    test('parses well-formed mappings', () {
      final mappings = decodeGestureMappings(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"tl",'
        '"taps":3},"action":{"type":"screen_off"}}]',
      );
      expect(mappings, hasLength(1));
      expect(mappings.single.id, 'g1');
      expect(mappings.single.triggerType, 'corner_taps');
      expect(mappings.single.actionType, 'screen_off');
    });

    test('drops malformed entries, keeps the valid ones', () {
      final mappings = decodeGestureMappings(
        '[{"id":"g1","trigger":{"type":"corner_hold","corner":"br",'
        '"holdMs":2000},"action":{"type":"menu"}},'
        '{"trigger":{"type":"corner_taps"},"action":{"type":"menu"}},'
        '{"id":"g3","action":{"type":"menu"}},'
        '{"id":"","trigger":{},"action":{}},'
        '"junk"]',
      );
      expect(mappings, hasLength(1));
      expect(mappings.single.id, 'g1');
    });

    test('garbage input is an empty list', () {
      expect(decodeGestureMappings('not json'), isEmpty);
      expect(decodeGestureMappings('{"id":"g1"}'), isEmpty);
      expect(decodeGestureMappings('[]'), isEmpty);
    });
  });

  group('nativeGestureTriggers', () {
    test('flattens id and trigger fields, skipping absent ones', () {
      final triggers = nativeGestureTriggers(
        decodeGestureMappings(
          '[{"id":"g1","trigger":{"type":"corner_taps","corner":"tl",'
          '"taps":3},"action":{"type":"menu"}},'
          '{"id":"g2","trigger":{"type":"finger_hold","fingers":2,'
          '"holdMs":1500},"action":{"type":"menu"}},'
          '{"id":"g3","trigger":{"type":"corner_sequence",'
          '"sequence":["tl","tr","bl"]},"action":{"type":"menu"}},'
          '{"id":"g4","trigger":{"type":"claps","claps":2},'
          '"action":{"type":"menu"}},'
          '{"id":"g5","trigger":{"type":"fingers","fingers":2},'
          '"action":{"type":"menu"}},'
          '{"id":"g6","trigger":{"type":"plugin","pluginId":"hello-world",'
          '"trigger":"hardwareKey"},"action":{"type":"menu"}}]',
        ),
      );
      // Claps, hands and plugin triggers are not touch: the native engine
      // never sees them.
      expect(triggers, [
        {'id': 'g1', 'type': 'corner_taps', 'corner': 'tl', 'taps': 3},
        {'id': 'g2', 'type': 'finger_hold', 'fingers': 2, 'holdMs': 1500},
        {
          'id': 'g3',
          'type': 'corner_sequence',
          'sequence': ['tl', 'tr', 'bl'],
        },
      ]);
    });
  });

  group('describe helpers', () {
    test('trigger labels', () {
      expect(
        describeGestureTrigger({
          'type': 'corner_taps',
          'corner': 'tl',
          'taps': 3,
        }),
        '3 taps in the top-left corner',
      );
      expect(
        describeGestureTrigger({
          'type': 'corner_hold',
          'corner': 'br',
          'holdMs': 1500,
        }),
        'Hold the bottom-right corner for 1.5s',
      );
      expect(
        describeGestureTrigger({
          'type': 'finger_taps',
          'fingers': 3,
          'taps': 2,
        }),
        '3-finger double tap',
      );
      expect(
        describeGestureTrigger({
          'type': 'corner_sequence',
          'sequence': ['tl', 'tr'],
        }),
        'Corner sequence: TL > TR',
      );
      expect(
        describeGestureTrigger({'type': 'fingers', 'fingers': 2}),
        'Show 2 fingers',
      );
      expect(
        describeGestureTrigger({
          'type': 'plugin',
          'pluginId': 'hello-world',
          'trigger': 'hardwareKey',
          'pluginName': 'Hello World',
          'title': 'Hardware key',
        }),
        'Hello World: Hardware key',
      );
      expect(
        describeGestureTrigger({
          'type': 'plugin',
          'pluginId': 'hello-world',
          'trigger': 'hardwareKey',
        }),
        'hello-world: hardwareKey',
      );
      expect(
        describeGestureTrigger({'type': 'fingers', 'fingers': 1}),
        'Show 1 finger',
      );
      expect(
        describeGestureTrigger({'type': 'fingers', 'fingers': 5}),
        'Show an open hand',
      );
      expect(
        describeGestureTrigger({
          'type': 'fingers',
          'fingers': 1,
          'looking': true,
        }),
        'Show 1 finger while looking',
      );
      expect(
        describeGestureTrigger({
          'type': 'fingers',
          'fingers': 4,
          'looking': true,
        }),
        'Show 4 fingers while looking',
      );
      expect(
        describeGestureTrigger({
          'type': 'fingers',
          'fingers': 5,
          'looking': true,
        }),
        'Show an open hand while looking',
      );
    });

    test('hasFingersTrigger and hasLookingFingersTrigger', () {
      final fingers = decodeGestureMappings(
        '[{"id":"f","trigger":{"type":"fingers","fingers":2},'
        '"action":{"type":"screensaver"}}]',
      );
      expect(hasFingersTrigger(fingers), isTrue);
      expect(hasLookingFingersTrigger(fingers), isFalse);
      expect(nativeGestureTriggers(fingers), isEmpty, reason: 'not a touch');

      final looking = decodeGestureMappings(
        '[{"id":"f","trigger":{"type":"fingers","fingers":4,"looking":true},'
        '"action":{"type":"screensaver"}}]',
      );
      expect(hasFingersTrigger(looking), isTrue);
      expect(hasLookingFingersTrigger(looking), isTrue);
    });

    test('action labels', () {
      expect(
        describeGestureAction({'type': 'navigate', 'path': 'lovelace/0'}),
        'Go to lovelace/0',
      );
      expect(
        describeGestureAction({
          'type': 'native_dashboard',
          'path': 'home',
          'view': 'laundry',
        }),
        'Go to home/laundry',
      );
      expect(
        describeGestureAction({'type': 'native_dashboard', 'path': 'home'}),
        'Go to home',
      );
      expect(
        describeGestureAction({
          'type': 'ha_service',
          'domain': 'light',
          'service': 'turn_on',
        }),
        'Call light.turn_on',
      );
      expect(
        describeGestureAction({
          'type': 'ha_script',
          'entityId': 'script.morning',
        }),
        'Run script.morning',
      );
      expect(
        describeGestureAction({
          'type': 'ha_automation',
          'entityId': 'automation.lights_off',
        }),
        'Trigger automation.lights_off',
      );
      expect(
        describeGestureAction({'type': 'screensaver'}),
        'Start the screensaver',
      );
      expect(
        describeGestureAction({'type': 'app_launcher'}),
        'Open the app launcher',
      );
      expect(
        describeGestureAction({'type': 'music_library'}),
        'Open Music Library',
      );
    });

    test('a plugin action reads the names the plugin has now', () {
      addTearDown(() => pluginActionNames = null);
      const saved = {
        'type': 'plugin_action',
        'pluginId': 'hello-world',
        'command': 'show',
      };
      expect(describeGestureAction(saved), 'hello-world: show');
      // An action picked before only the IDs were saved keeps its names
      // while nothing newer is known.
      expect(
        describeGestureAction({
          ...saved,
          'pluginName': 'Old Name',
          'title': 'Old title',
        }),
        'Old Name: Old title',
      );
      pluginActionNames = (pluginId, command) =>
          pluginId == 'hello-world' && command == 'show'
          ? (plugin: 'Hello World', title: 'Show window')
          : null;
      expect(describeGestureAction(saved), 'Hello World: Show window');
      expect(
        describeGestureAction({
          ...saved,
          'pluginName': 'Old Name',
          'title': 'Old title',
        }),
        'Hello World: Show window',
      );
      expect(
        describeGestureAction({...saved, 'command': 'gone'}),
        'hello-world: gone',
      );
    });
  });

  group('GesturesManager', () {
    late EventBus bus;
    late CommandRegistry commands;
    late SettingsManager settings;
    late GesturesManager gestures;
    late List<(String, Map<String, Object?>)> executed;
    late List<GestureActionCompleted> outcomes;

    /// [haFailure] makes the Home Assistant stubs fail with that error,
    /// or only the calls [haRefuses] picks. [deviceId] is the kiosk's
    /// device in Home Assistant.
    Future<void> build(
      String mappingsJson, {
      String? haFailure,
      bool Function(Map<String, Object?> params)? haRefuses,
      String? deviceId,
      String? deviceName,
      Duration Function()? handClock,
    }) async {
      SharedPreferences.setMockInitialValues({
        'ks.${defs.gestureMappings.key}': mappingsJson,
      });
      bus = EventBus();
      final log = Logger();
      commands = CommandRegistry(log);
      executed = [];
      outcomes = [];
      bus.on<GestureActionCompleted>().listen(outcomes.add);
      for (final name in [
        'haNavigate',
        'showLinkPage',
        'reload',
        'startScreensaver',
        'stopScreensaver',
        'screenOff',
        'showCameraView',
        'hideCameraView',
        'showAppLauncher',
        'openMusicLibrary',
        'showNowPlaying',
        'showMusicAssistant',
        'sendspinControl',
        'alarmStop',
        'alarmSnooze',
        'openAlarms',
        'openNativeDashboard',
        'intercomCall',
        'intercomOpen',
        'intercomAnswer',
        'intercomDecline',
        'launchApp',
        'openUri',
        'openSystemSettings',
        'haCallService',
        'haFireEvent',
        'runPluginCommand',
      ]) {
        commands.register(
          Command(
            name: name,
            description: 'test stub',
            handler: (p) async {
              executed.add((name, p));
              final ha = name == 'haCallService' || name == 'haFireEvent';
              if (ha &&
                  haFailure != null &&
                  (haRefuses == null || haRefuses(p))) {
                return CommandResult.fail(haFailure);
              }
              return const CommandResult.ok();
            },
          ),
        );
      }
      settings = SettingsManager(bus, commands, log);
      await settings.init();
      gestures = GesturesManager(
        bus,
        commands,
        log,
        settings,
        handClock: handClock,
      );
      if (deviceId != null) gestures.kioskDeviceId = () async => deviceId;
      if (deviceName != null) await settings.set(defs.deviceName, deviceName);
      await gestures.init();
    }

    Future<void> fire(String id) async {
      bus.publish(GestureDetected(id: id));
      await Future<void>.delayed(Duration.zero);
    }

    test('a quiet action reports only a failure', () async {
      await build(
        '[]',
        haFailure: 'refused',
        haRefuses: (p) => p['service'] == 'no',
      );
      Future<void> run(String service) async {
        await gestures.runGestureAction({
          'type': 'ha_service',
          'domain': 'light',
          'service': service,
          'entityId': 'light.porch',
          'quiet': true,
        });
        await Future<void>.delayed(Duration.zero);
      }

      await run('toggle');
      expect(outcomes, isEmpty, reason: 'the success stays quiet');
      await run('no');
      expect(outcomes.single.ok, isFalse, reason: 'a failure still says why');
      expect(executed.first.$2.containsKey('quiet'), isFalse);
    });

    test('plugin gestures route stable IDs and report completion', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"tl","taps":3},"action":{"type":"plugin_action","pluginId":"hello-world","command":"show","pluginName":"Hello World","title":"Show window"}}]',
      );
      await fire('g1');
      expect(executed.single.$1, 'runPluginCommand');
      expect(executed.single.$2, {'id': 'hello-world', 'command': 'show'});
      expect(outcomes.single.ok, isTrue);
      expect(gestureActionKindTitle(outcomes.single.action), 'Plugin action');
      expect(
        describeGestureAction(outcomes.single.action),
        'Hello World: Show window',
      );
      await gestures.dispose();
      await settings.dispose();
      await bus.dispose();
    });

    test('a detected gesture runs its mapped command', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"tl",'
        '"taps":3},"action":{"type":"navigate","path":"lovelace/0"}}]',
      );
      await fire('g1');
      expect(executed, hasLength(1));
      expect(executed.single.$1, 'haNavigate');
      expect(executed.single.$2, {'path': 'lovelace/0', 'linkPage': true});
    });

    test(
      'a native dashboard opens with nothing over it (issue #2101)',
      () async {
        await build('[]');
        const action = {
          'type': 'native_dashboard',
          'path': 'home',
          'view': 'laundry',
        };
        expect((await gestures.runPluginSettingAction(action)).ok, isTrue);
        expect(executed.map((e) => e.$1), [
          'stopScreensaver',
          'hideCameraView',
          'openNativeDashboard',
        ]);
        expect(executed.last.$2, {'path': 'home', 'view': 'laundry'});

        // The role check every native dashboard goes through still decides.
        executed.clear();
        gestures.roleAllowsAction = (a) => a['type'] != 'native_dashboard';
        expect((await gestures.runPluginSettingAction(action)).ok, isFalse);
        expect(executed, isEmpty);
      },
    );

    test('an unknown id runs nothing', () async {
      await build('[]');
      await fire('missing');
      expect(executed, isEmpty);
    });

    test('script and automation actions call the right services', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"finger_taps","fingers":3,"taps":1},'
        '"action":{"type":"ha_script","entityId":"script.morning"}},'
        '{"id":"g2","trigger":{"type":"corner_hold","corner":"bl",'
        '"holdMs":1500},"action":{"type":"ha_automation",'
        '"entityId":"automation.lights_off"}}]',
      );
      await fire('g1');
      await fire('g2');
      expect(executed[0].$1, 'haCallService');
      expect(executed[0].$2, {
        'domain': 'script',
        'service': 'turn_on',
        'entity_id': 'script.morning',
      });
      expect(executed[1].$2, {
        'domain': 'automation',
        'service': 'trigger',
        'entity_id': 'automation.lights_off',
      });
    });

    test('ha_service forwards entity and data only when present', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"tr",'
        '"taps":2},"action":{"type":"ha_service","domain":"light",'
        '"service":"turn_on","entityId":"light.kitchen",'
        '"data":{"brightness_pct":60}}},'
        '{"id":"g2","trigger":{"type":"corner_taps","corner":"bl",'
        '"taps":2},"action":{"type":"ha_service","domain":"scene",'
        '"service":"turn_on"}}]',
      );
      await fire('g1');
      await fire('g2');
      expect(executed[0].$1, 'haCallService');
      expect(executed[0].$2, {
        'domain': 'light',
        'service': 'turn_on',
        'entity_id': 'light.kitchen',
        'data': {'brightness_pct': 60},
      });
      expect(executed[1].$2, {'domain': 'scene', 'service': 'turn_on'});
    });

    test('the Home Assistant actions say which kiosk ran them (issue '
        '#1259)', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"tl",'
        '"taps":2},"action":{"type":"ha_script","entityId":"script.room"}},'
        '{"id":"g2","trigger":{"type":"corner_taps","corner":"tr",'
        '"taps":2},"action":{"type":"ha_automation",'
        '"entityId":"automation.room"}},'
        '{"id":"g3","trigger":{"type":"corner_taps","corner":"bl",'
        '"taps":2},"action":{"type":"ha_event","event":"ks_clap",'
        '"data":{"probe":"shared","ks_device_id":"made_up"}}},'
        '{"id":"g4","trigger":{"type":"corner_taps","corner":"br",'
        '"taps":2},"action":{"type":"ha_service","domain":"script",'
        '"service":"room","data":{"kiosk":"{ks_device_id}",'
        '"list":["{ks_device_name} at {ks_device_id}",3],'
        '"brightness_pct":60}}}]',
        deviceId: 'dev1',
        deviceName: ' Kitchen ',
      );
      expect(GesturesManager.deviceVariable, McpClient.scriptDeviceArgument);
      for (final id in ['g1', 'g2', 'g3', 'g4']) {
        await fire(id);
      }
      expect(executed[0].$2, {
        'domain': 'script',
        'service': 'turn_on',
        'entity_id': 'script.room',
        'data': {
          'variables': {'ks_device_id': 'dev1', 'ks_device_name': 'Kitchen'},
        },
      });
      expect(executed[1].$2, {
        'domain': 'automation',
        'service': 'trigger',
        'entity_id': 'automation.room',
        'data': {
          'variables': {'ks_device_id': 'dev1', 'ks_device_name': 'Kitchen'},
        },
      });
      expect(executed[2].$1, 'haFireEvent');
      expect(executed[2].$2, {
        'event': 'ks_clap',
        'data': {
          'probe': 'shared',
          'ks_device_id': 'dev1',
          'ks_device_name': 'Kitchen',
        },
      });
      expect(executed[3].$2, {
        'domain': 'script',
        'service': 'room',
        'data': {
          'kiosk': 'dev1',
          'list': ['Kitchen at dev1', 3],
          'brightness_pct': 60,
        },
      });
      expect(outcomes.every((o) => o.ok), isTrue);
    });

    test('without a device the name still goes, and an unknown '
        'placeholder fails', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"tl",'
        '"taps":2},"action":{"type":"ha_script","entityId":"script.room"}},'
        '{"id":"g2","trigger":{"type":"corner_taps","corner":"tr",'
        '"taps":2},"action":{"type":"ha_service","domain":"script",'
        '"service":"room","data":{"name":"{ks_device_name}",'
        '"kiosk":"{ks_device_id}"}}}]',
        deviceName: 'Kitchen',
      );
      await fire('g1');
      await fire('g2');
      expect(executed, hasLength(1));
      expect(executed.single.$2, {
        'domain': 'script',
        'service': 'turn_on',
        'entity_id': 'script.room',
        'data': {
          'variables': {'ks_device_name': 'Kitchen'},
        },
      });
      expect(outcomes[1].ok, isFalse);
      expect(outcomes[1].error, contains('{ks_device_id} is unknown'));
    });

    test('without a device the actions run as before, and a placeholder '
        'fails', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"tl",'
        '"taps":2},"action":{"type":"ha_event","event":"ks_clap",'
        '"data":{"probe":"shared"}}},'
        '{"id":"g2","trigger":{"type":"corner_taps","corner":"tr",'
        '"taps":2},"action":{"type":"ha_service","domain":"script",'
        '"service":"room","data":{"kiosk":"{ks_device_id}"}}}]',
      );
      await fire('g1');
      await fire('g2');
      expect(executed, hasLength(1));
      expect(executed.single.$1, 'haFireEvent');
      expect(executed.single.$2, {
        'event': 'ks_clap',
        'data': {'probe': 'shared'},
      });
      expect(outcomes, hasLength(2));
      expect(outcomes[1].ok, isFalse);
      expect(outcomes[1].error, contains('{ks_device_id} is unknown'));
    });

    test('a Home Assistant that refuses the variables runs the call '
        'without them', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"tl",'
        '"taps":2},"action":{"type":"ha_automation",'
        '"entityId":"automation.room"}}]',
        deviceId: 'dev1',
        haFailure:
            "automation.trigger failed: {code: invalid_format, message: "
            "extra keys not allowed @ data['variables']}",
        haRefuses: (p) => p.containsKey('data'),
      );
      await fire('g1');
      expect(executed, hasLength(2));
      expect(executed[1].$2, {
        'domain': 'automation',
        'service': 'trigger',
        'entity_id': 'automation.room',
      });
      expect(outcomes.single.ok, isTrue);
    });

    test('a Home Assistant action reports its outcome for a toast', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"tr",'
        '"taps":2},"action":{"type":"ha_service","domain":"light",'
        '"service":"turn_on","entityId":"light.kitchen"}},'
        '{"id":"g2","trigger":{"type":"corner_taps","corner":"bl",'
        '"taps":2},"action":{"type":"ha_event","event":"ks_gesture"}}]',
      );
      await fire('g1');
      await fire('g2');
      expect(outcomes, hasLength(2));
      expect(outcomes[0].ok, isTrue);
      expect(outcomes[0].error, isNull);
      expect(outcomes[0].action['type'], 'ha_service');
      expect(
        gestureActionKindTitle(outcomes[0].action),
        'Home Assistant Service',
      );
      expect(
        describeGestureActionOutcome(outcomes[0].action, ok: true),
        'Called light.turn_on',
      );
      expect(
        gestureActionKindTitle(outcomes[1].action),
        'Home Assistant Event',
      );
      expect(
        describeGestureActionOutcome(outcomes[1].action, ok: true),
        'Fired event ks_gesture',
      );
    });

    test('a failed Home Assistant action carries the error', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"finger_taps","fingers":3,"taps":1},'
        '"action":{"type":"ha_script","entityId":"script.morning"}},'
        '{"id":"g2","trigger":{"type":"corner_hold","corner":"bl",'
        '"holdMs":1500},"action":{"type":"ha_automation",'
        '"entityId":"automation.lights_off"}}]',
        haFailure: 'script.turn_on failed: Home Assistant not connected',
      );
      await fire('g1');
      await fire('g2');
      expect(outcomes, hasLength(2));
      expect(outcomes[0].ok, isFalse);
      expect(
        outcomes[0].error,
        'script.turn_on failed: Home Assistant not connected',
      );
      expect(
        gestureActionKindTitle(outcomes[0].action),
        'Home Assistant Script',
      );
      expect(
        describeGestureActionOutcome(outcomes[0].action, ok: false),
        'Could not run script.morning',
      );
      expect(
        gestureActionKindTitle(outcomes[1].action),
        'Home Assistant Automation',
      );
      expect(
        describeGestureActionOutcome(outcomes[1].action, ok: false),
        'Could not trigger automation.lights_off',
      );
    });

    test('actions that show something themselves report nothing', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"tl",'
        '"taps":3},"action":{"type":"navigate","path":"lovelace/0"}},'
        '{"id":"g2","trigger":{"type":"corner_taps","corner":"br",'
        '"taps":3},"action":{"type":"screensaver"}}]',
      );
      await fire('g1');
      await fire('g2');
      expect(executed, hasLength(2));
      expect(outcomes, isEmpty);
    });

    test('screensaver action starts the screensaver', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"br",'
        '"taps":3},"action":{"type":"screensaver"}}]',
      );
      await fire('g1');
      expect(executed.single.$1, 'startScreensaver');
    });

    test('sendspin_player leaves the show_player setting alone', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"finger_hold","fingers":2,'
        '"holdMs":1000},"action":{"type":"sendspin_player"}}]',
      );
      // The reveal goes through the card override (issue #257): a player
      // configured not to pop up on its own can still be summoned for the
      // session, without the setting changing underneath its owner.
      await settings.set(defs.sendspinShowPlayer, false);
      await fire('g1');
      expect(settings.get(defs.sendspinShowPlayer), isFalse);
    });

    test('sendspin_player publishes the reveal, which is what actually '
        'brings back a flung-away card', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"finger_hold","fingers":2,'
        '"holdMs":1000},"action":{"type":"sendspin_player"}}]',
      );
      // The card hidden by a fling (or the paused-hide timer) is the
      // override state, and only this event reaches the overlay that
      // owns it (and the manager's queue recovery behind it).
      var revealed = 0;
      bus.on<SendspinShowPlayerRequested>().listen((_) => revealed++);
      await fire('g1');
      await pumpEventQueue();
      expect(revealed, 1, reason: 'the overlay un-dismisses on this event');
    });

    test(
      'now_playing runs the full-screen command from a saved gesture',
      () async {
        await build(
          '[{"id":"g1","trigger":{"type":"finger_hold","fingers":2,'
          '"holdMs":1000},"action":{"type":"now_playing"}}]',
        );
        var floatingReveals = 0;
        final subscription = bus.on<SendspinShowPlayerRequested>().listen(
          (_) => floatingReveals++,
        );
        await fire('g1');
        expect(executed, hasLength(1));
        expect(executed.single.$1, 'showNowPlaying');
        expect(executed.single.$2, isEmpty);
        expect(floatingReveals, 0);
        expect(outcomes, isEmpty);
        await subscription.cancel();
      },
    );

    test(
      'music_assistant opens through the shared command with its menu hidden',
      () async {
        await build(
          '[{"id":"g1","trigger":{"type":"finger_hold","fingers":2,'
          '"holdMs":1000},"action":{"type":"music_assistant"}}]',
        );
        await settings.set(defs.sendspinMaShortcut, false);
        await fire('g1');
        expect(executed, hasLength(1));
        expect(executed.single.$1, 'showMusicAssistant');
        expect(executed.single.$2, isEmpty);
      },
    );

    test('refresh reloads the page', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"finger_taps","fingers":3,"taps":2},'
        '"action":{"type":"refresh"}}]',
      );
      await fire('g1');
      expect(executed, hasLength(1));
      expect(executed.single.$1, 'reload');
      expect(outcomes, isEmpty);
      expect(
        describeGestureAction(const {'type': 'refresh'}),
        'Refresh the dashboard',
      );
    });

    test('media_play_pause toggles the player through one command', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"claps","claps":2},'
        '"action":{"type":"media_play_pause"}}]',
      );
      await fire('g1');
      expect(executed, hasLength(1));
      expect(executed.single.$1, 'sendspinControl');
      expect(executed.single.$2, {'command': 'toggle'});
      expect(outcomes, isEmpty);
      expect(
        describeGestureAction(const {'type': 'media_play_pause'}),
        'Play or pause media',
      );
    });

    test('intercom_hangup asks the intercom to hang up', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"fingers","fingers":3},'
        '"action":{"type":"intercom_hangup"}}]',
      );
      var requests = 0;
      bus.on<IntercomHangupRequested>().listen((_) => requests++);
      await fire('g1');
      await pumpEventQueue();
      expect(requests, 1);
      expect(executed, isEmpty);
      expect(outcomes, isEmpty);
      expect(
        describeGestureAction(const {'type': 'intercom_hangup'}),
        'End the intercom call',
      );
    });

    test('intercom_answer and intercom_decline run the call buttons', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"claps","claps":2},'
        '"action":{"type":"intercom_answer"}},'
        '{"id":"g2","trigger":{"type":"fingers","fingers":5},'
        '"action":{"type":"intercom_decline"}}]',
      );
      await fire('g1');
      await fire('g2');
      expect(executed.map((e) => e.$1), ['intercomAnswer', 'intercomDecline']);
      expect(outcomes, isEmpty);
      expect(
        describeGestureAction(const {'type': 'intercom_answer'}),
        'Accept intercom call',
      );
      expect(
        describeGestureAction(const {'type': 'intercom_decline'}),
        'Decline intercom call',
      );
    });

    test('alarm_stop and alarm_snooze run the alarm commands', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"claps","claps":2},'
        '"action":{"type":"alarm_stop"}},'
        '{"id":"g2","trigger":{"type":"fingers","fingers":5},'
        '"action":{"type":"alarm_snooze"}}]',
      );
      await fire('g1');
      await fire('g2');
      expect(executed.map((e) => e.$1), ['alarmStop', 'alarmSnooze']);
      expect(executed.map((e) => e.$2), [
        {'source': 'gesture'},
        {'source': 'gesture'},
      ]);
      expect(outcomes, isEmpty);
      expect(
        describeGestureAction(const {'type': 'alarm_stop'}),
        'Stop the alarm',
      );
      expect(
        describeGestureAction(const {'type': 'alarm_snooze'}),
        'Snooze the alarm',
      );
    });

    test('camera_view show and hide pick the right command', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"tl",'
        '"taps":2},"action":{"type":"camera_view","mode":"show",'
        '"viewId":"v1","viewName":"Front"}},'
        '{"id":"g2","trigger":{"type":"corner_taps","corner":"tr",'
        '"taps":2},"action":{"type":"camera_view","mode":"hide"}}]',
      );
      await fire('g1');
      await fire('g2');
      expect(executed[0].$1, 'showCameraView');
      // toggle: performed again, the same gesture closes the view it opened.
      expect(executed[0].$2, {'viewId': 'v1', 'toggle': true});
      expect(executed[1].$1, 'hideCameraView');
    });

    test('screensaver_stop action stops the screensaver', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"claps","claps":2},'
        '"action":{"type":"screensaver_stop"}}]',
      );
      await fire('g1');
      expect(executed.single.$1, 'stopScreensaver');
    });

    test('over a screensaver only chosen people dismiss, only fingers for '
        'the chosen people run', () async {
      await build(
        '[{"id":"clap","trigger":{"type":"claps","claps":2},'
        '"action":{"type":"screensaver_stop"}},'
        '{"id":"five","trigger":{"type":"fingers","fingers":5},'
        '"action":{"type":"screensaver_stop"}}]',
      );
      for (final entry in {
        defs.groundControlEnabled: true,
        defs.cameraEnabled: true,
        defs.visionMatchEnabled: true,
        defs.screensaverDismissOnFace: true,
        defs.screensaverFaceLock: true,
      }.entries) {
        await settings.set(entry.key, entry.value);
      }
      await settings.set(defs.screensaverFaceWho, 'allowed');
      gestures.faceUnlocksScreensaverGesture = (ids) => ids.contains('ana');
      bus.publish(const ScreensaverStateChanged(active: true));
      await Future<void>.delayed(Duration.zero);
      await fire('clap');
      // Finger gesture with nobody allowed in view is skipped too.
      await fire('five');
      expect(executed, isEmpty);
      bus.publish(
        const FaceInViewChanged(
          id: 'ana',
          name: 'Ana',
          people: [(id: 'ana', name: 'Ana')],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      await fire('five');
      await fire('clap');
      expect([for (final e in executed) e.$1], ['stopScreensaver']);
      // With the screensaver gone, every gesture runs again.
      bus.publish(const ScreensaverStateChanged(active: false));
      await Future<void>.delayed(Duration.zero);
      await fire('clap');
      expect(executed, hasLength(2));
    });

    test('app_launcher opens the launcher overlay (issue #318)', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"br",'
        '"taps":3},"action":{"type":"app_launcher"}}]',
      );
      await fire('g1');
      // Open only, through the launcher's own command so its gates (master
      // switch, whitelist) apply; the drawer's Allowed Action does not.
      expect(executed.single.$1, 'showAppLauncher');
    });

    test('music_library opens the Music Library', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"br",'
        '"taps":3},"action":{"type":"music_library"}}]',
      );
      await fire('g1');
      expect(executed.single.$1, 'openMusicLibrary');
    });

    test('a finger count fires its mapping on one look and re-arms when the '
        'count changes or the hand goes', () async {
      await build(
        '[{"id":"two","trigger":{"type":"fingers","fingers":2},'
        '"action":{"type":"screensaver"}},'
        '{"id":"open","trigger":{"type":"fingers","fingers":5},'
        '"action":{"type":"screensaver_stop"}}]',
      );
      await settings.set(defs.handGestureHoldSeconds, 0);
      Future<void> show(int hands, int? fingers) async {
        bus.publish(PalmDetected(hands: hands, fingers: fingers));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
      }

      await show(1, 2);
      expect(executed.map((e) => e.$1), ['startScreensaver']);
      await show(1, 2);
      await show(1, 2);
      expect(
        executed,
        hasLength(1),
        reason: 'holding two fingers up does not repeat',
      );
      await show(1, 5);
      expect(executed.map((e) => e.$1).last, 'stopScreensaver');
      // Back to two: the two-finger mapping re-armed when the count changed.
      await show(1, 2);
      expect(executed, hasLength(3));
      // The hand goes and comes back: fires again.
      await show(0, null);
      await show(1, null);
      expect(executed, hasLength(3));
      await show(1, 2);
      expect(executed, hasLength(4));
    });

    test('role-based finger gesture gate runs a finger gesture only while '
        'an allowed role is active or recognized in view', () async {
      await build(
        '[{"id":"two","trigger":{"type":"fingers","fingers":2},'
        '"action":{"type":"screensaver"}}]',
      );
      for (final (def, value) in <(defs.SettingDef<bool>, bool)>[
        (defs.cameraEnabled, true),
        (defs.groundControlEnabled, true),
        (defs.visionMatchEnabled, true),
        (defs.visionMatchFaceDetection, true),
        (defs.visionMatchFaceRecognition, true),
      ]) {
        await settings.set(def, value);
      }
      await settings.set(defs.handGestureHoldSeconds, 0);
      var guestAllows = false;
      gestures.fingersAllowedForFaces = (ids) =>
          guestAllows || ids.contains('ana');
      Future<void> show(int hands, int? fingers) async {
        bus.publish(PalmDetected(hands: hands, fingers: fingers));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
      }

      Future<void> see(List<({String id, String name})> people) async {
        bus.publish(
          FaceInViewChanged(
            id: people.isEmpty ? null : people.first.id,
            name: people.isEmpty ? '' : people.first.name,
            people: people,
          ),
        );
        await Future<void>.delayed(Duration.zero);
      }

      // Nobody recognized while Guest forbids gestures: skipped.
      await show(1, 2);
      expect(executed, isEmpty);
      await show(0, null);
      // Someone whose role forbids gestures: skipped.
      await see([(id: 'leo', name: 'Leo')]);
      await show(1, 2);
      expect(executed, isEmpty);
      await show(0, null);
      // An allowed user whose role grants gestures in view: it runs.
      await see([(id: 'leo', name: 'Leo'), (id: 'ana', name: 'Ana')]);
      await show(1, 2);
      expect(executed.map((e) => e.$1), ['startScreensaver']);
      await show(0, null);
      // Guest role granting gestures: it runs with nobody recognized.
      await see([]);
      guestAllows = true;
      await show(1, 2);
      expect(executed, hasLength(2));
    });

    test(
      'the default one-second hold requires continued readings and fires once',
      () async {
        var now = Duration.zero;
        await build(
          '[{"id":"open","trigger":{"type":"fingers","fingers":5},'
          '"action":{"type":"screensaver_stop"}}]',
          handClock: () => now,
        );
        expect(settings.get(defs.handGestureHoldSeconds), 1);
        Future<void> show(int ms, {int hands = 1, int? fingers = 5}) async {
          now = Duration(milliseconds: ms);
          bus.publish(PalmDetected(hands: hands, fingers: fingers));
          await Future<void>.delayed(Duration.zero);
        }

        await show(0);
        await show(2000);
        expect(
          executed,
          isEmpty,
          reason: 'a stale first sighting cannot confirm',
        );
        await show(2500);
        expect(executed, isEmpty);
        await show(3000);
        await show(3500);
        expect(executed, hasLength(1));
        await show(3600, hands: 0, fingers: null);
        await show(4000);
        await show(4500);
        expect(executed, hasLength(1));
        await show(5000);
        expect(executed, hasLength(2));
        await settings.setFromJson(defs.handGestureHoldSeconds.key, 4);
        expect(settings.get(defs.handGestureHoldSeconds), 3);
        await settings.setFromJson(defs.handGestureHoldSeconds.key, -1);
        expect(settings.get(defs.handGestureHoldSeconds), 0);
        await settings.setFromJson(defs.handGestureHoldSeconds.key, 1.4);
        expect(settings.get(defs.handGestureHoldSeconds), 1.5);
        await gestures.dispose();
      },
    );

    test('settings and detection pauses cancel an unfinished hold', () async {
      var now = Duration.zero;
      const mapping =
          '[{"id":"open","trigger":{"type":"fingers","fingers":5},'
          '"action":{"type":"screensaver_stop"}}]';
      await build(mapping, handClock: () => now);
      await settings.set(defs.handGestureHoldSeconds, 1);
      Future<void> show(int ms) async {
        now = Duration(milliseconds: ms);
        bus.publish(const PalmDetected(hands: 1, fingers: 5));
        await Future<void>.delayed(Duration.zero);
      }

      final pauses = <Future<void> Function()>[
        () => settings.set(defs.gestureMappings, mapping),
        () => settings.set(defs.handGestureHoldSeconds, 1),
        () => settings.set(defs.cameraEnabled, false),
        () async {
          await settings.set(defs.lockdownEnabled, true);
          await show(now.inMilliseconds + 10);
          await settings.set(defs.lockdownEnabled, false);
        },
        () async {
          bus.publish(const ScreenStateChanged(on: false));
          bus.publish(const ScreenStateChanged(on: true));
        },
        () async {
          bus.publish(
            const WakeWordStateChanged(active: false, listening: false),
          );
          await show(now.inMilliseconds + 10);
          bus.publish(
            const WakeWordStateChanged(active: true, listening: true),
          );
        },
      ];
      for (var i = 0; i < pauses.length; i++) {
        final base = i * 3000;
        bus.publish(const PalmDetected(hands: 0, fingers: null));
        await show(base);
        await show(base + 500);
        await pauses[i]();
        await show(base + 750);
        await show(base + 1250);
        expect(executed, hasLength(i), reason: 'pause $i resets the hold');
        await show(base + 1750);
        expect(executed, hasLength(i + 1));
      }
      await settings.set(defs.handGestureHoldSeconds, 0);
      await show(20000);
      expect(
        executed,
        hasLength(pauses.length + 1),
        reason: 'Instant applies live',
      );
      await gestures.dispose();
    });

    test(
      'a finger gesture with looking only counts its hold while someone is '
      'looking at the kiosk, while other finger gestures run normally',
      () async {
        var now = Duration.zero;
        await build(
          '[{"id":"app","trigger":{"type":"fingers","fingers":4,"looking":true},'
          '"action":{"type":"app_launcher"}},'
          '{"id":"alarm","trigger":{"type":"fingers","fingers":5},'
          '"action":{"type":"alarm_stop"}}]',
          handClock: () => now,
        );
        await settings.set(defs.handGestureHoldSeconds, 1);
        Future<void> show(
          int ms, {
          int hands = 1,
          int? fingers = 4,
          bool looking = false,
        }) async {
          now = Duration(milliseconds: ms);
          bus.publish(
            PalmDetected(hands: hands, fingers: fingers, looking: looking),
          );
          await Future<void>.delayed(Duration.zero);
        }

        // Four fingers across the room for over a second while turned away:
        // holds zero progress and never fires.
        for (final ms in [0, 250, 500, 750, 1000, 1250]) {
          await show(ms, fingers: 4, looking: false);
        }
        expect(executed, isEmpty);

        // Glancing toward the kiosk after banking time turned away does not
        // fire immediately: a full 1 s hold while looking is required.
        await show(1500, fingers: 4, looking: true);
        await show(2000, fingers: 4, looking: true);
        expect(executed, isEmpty);
        await show(2500, fingers: 4, looking: true);
        expect(executed.map((e) => e.$1), ['showAppLauncher']);

        // Keeping the hand up while looking away and back does not re-fire
        // until the hand goes or changes count.
        await show(3000, fingers: 4, looking: false);
        await show(3500, fingers: 4, looking: true);
        await show(4500, fingers: 4, looking: true);
        expect(executed, hasLength(1));

        // Turning away mid-hold cancels the looking hold.
        await show(4600, hands: 0, fingers: null);
        await show(5000, fingers: 4, looking: true);
        await show(5500, fingers: 4, looking: true);
        await show(5750, fingers: 4, looking: false);
        await show(6250, fingers: 4, looking: true);
        await show(6750, fingers: 4, looking: true);
        expect(executed, hasLength(1));
        await show(7250, fingers: 4, looking: true);
        expect(executed, hasLength(2));

        // Open hand without looking still stops the alarm after its 1 s hold.
        await show(8000, fingers: 5, looking: false);
        await show(8500, fingers: 5, looking: false);
        await show(9000, fingers: 5, looking: false);
        expect(executed.map((e) => e.$1).last, 'alarmStop');
        await gestures.dispose();
      },
    );

    test('a hand shown during a voice interaction fires nothing; the hand '
        'gone still re-arms', () async {
      await build(
        '[{"id":"two","trigger":{"type":"fingers","fingers":2},'
        '"action":{"type":"screensaver"}}]',
      );
      await settings.set(defs.handGestureHoldSeconds, 0);
      Future<void> show(int hands, int? fingers) async {
        bus.publish(PalmDetected(hands: hands, fingers: fingers));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
      }

      await show(1, 2);
      expect(executed, hasLength(1));
      bus.publish(const WakeWordStateChanged(active: false, listening: false));
      await Future<void>.delayed(Duration.zero);
      // The motion side reports the tracked hand gone at the pause.
      await show(0, null);
      await show(1, 2);
      expect(executed, hasLength(1), reason: 'that hand was mid-conversation');
      bus.publish(const WakeWordStateChanged(active: true, listening: true));
      await Future<void>.delayed(Duration.zero);
      await show(1, 2);
      expect(executed, hasLength(2));
    });

    test('lockdown and kiosk Disable Gestures silence hands too', () async {
      await build(
        '[{"id":"two","trigger":{"type":"fingers","fingers":2},'
        '"action":{"type":"screensaver"}}]',
      );
      await settings.set(defs.handGestureHoldSeconds, 0);
      Future<void> show() async {
        bus.publish(const PalmDetected(hands: 1, fingers: 2));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
      }

      await settings.set(defs.lockdownEnabled, true);
      await show();
      expect(executed, isEmpty);
      await settings.set(defs.lockdownEnabled, false);
      gestures.fingerCameraArmed = () => false;
      gestures.fingersAllowedForFaces = (_) => false;
      await show();
      expect(executed, isEmpty);
      gestures.fingerCameraArmed = () => true;
      gestures.fingersAllowedForFaces = (_) => true;
      await show();
      expect(executed, hasLength(1));
    });

    group('plugin triggers (issue #888)', () {
      const mappings =
          '[{"id":"key","trigger":{"type":"plugin","pluginId":"hello-world",'
          '"trigger":"hardwareKey"},"action":{"type":"screensaver"}},'
          '{"id":"also","trigger":{"type":"plugin","pluginId":"hello-world",'
          '"trigger":"hardwareKey"},"action":{"type":"screensaver_stop"}},'
          '{"id":"other","trigger":{"type":"plugin","pluginId":"other-plugin",'
          '"trigger":"hardwareKey"},"action":{"type":"app_launcher"}}]';

      Future<void> trigger(String pluginId, String name) async {
        bus.publish(PluginTriggerFired(pluginId: pluginId, trigger: name));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
      }

      test('runs every mapping bound to that plugin and trigger', () async {
        await build(mappings);
        await trigger('hello-world', 'hardwareKey');
        expect(executed.map((e) => e.$1), [
          'startScreensaver',
          'stopScreensaver',
        ]);
        executed.clear();
        await trigger('hello-world', 'somethingElse');
        expect(executed, isEmpty, reason: 'another trigger of that plugin');
        await trigger('other-plugin', 'hardwareKey');
        expect(executed.map((e) => e.$1), ['showAppLauncher']);
      });

      test('lockdown and role gesture gate silence them', () async {
        await build(mappings);
        await settings.set(defs.lockdownEnabled, true);
        await trigger('other-plugin', 'hardwareKey');
        expect(executed, isEmpty);
        await settings.set(defs.lockdownEnabled, false);
        gestures.fingerCameraArmed = () => false;
        gestures.touchAndClapsAllowed = () => false;
        await trigger('other-plugin', 'hardwareKey');
        expect(executed, isEmpty);
        gestures.fingerCameraArmed = () => true;
        gestures.touchAndClapsAllowed = () => true;
        await trigger('other-plugin', 'hardwareKey');
        expect(executed, hasLength(1));
      });

      test('a voice interaction does not silence them', () async {
        await build(mappings);
        bus.publish(
          const WakeWordStateChanged(active: false, listening: false),
        );
        await Future<void>.delayed(Duration.zero);
        await trigger('other-plugin', 'hardwareKey');
        expect(executed, hasLength(1));
      });
    });

    group('plugin setting actions (issue #1165)', () {
      test(
        'Lockdown Mode refuses them and Disable Gestures does not',
        () async {
          await build('[]');
          const action = {'type': 'app_launcher'};
          await settings.set(defs.lockdownEnabled, true);
          final refused = await gestures.runPluginSettingAction(action);
          expect(refused.ok, isFalse);
          expect(refused.error, 'Lockdown Mode is on');
          expect(executed, isEmpty);
          await settings.set(defs.lockdownEnabled, false);
          await settings.set(defs.kioskEnabled, true);
          gestures.touchAndClapsAllowed = () => false;
          expect((await gestures.runPluginSettingAction(action)).ok, isTrue);
          expect(executed.map((e) => e.$1), ['showAppLauncher']);
        },
      );
    });

    test(
      'no gesture or plugin setting places a video call (issue #1350)',
      () async {
        await build(
          '[{"id":"g1","trigger":{"type":"claps","claps":3},'
          '"action":{"type":"intercom_video_call","kioskId":"kitchen"}}]',
        );
        commands.register(
          Command(
            name: 'intercomVideoCall',
            description: 'test stub',
            handler: (p) async {
              executed.add(('intercomVideoCall', p));
              return const CommandResult.ok();
            },
          ),
        );
        await fire('g1');
        final refused = await gestures.runPluginSettingAction(const {
          'type': 'intercom_video_call',
          'kioskId': 'kitchen',
        });
        expect(refused.ok, isFalse);
        expect(executed, isEmpty);
      },
    );

    group('plugin kiosk links (issue #1213)', () {
      test('run what a dashboard link runs', () async {
        await build('[]');
        final result = await commands.execute('pluginOpenKioskLink', {
          'url': 'ks://alarms',
        });
        expect(result.ok, isTrue);
        await commands.execute('pluginOpenKioskLink', {
          'url': 'ks://alarms/next',
        });
        expect(executed.map((e) => '${e.$1} ${e.$2}'), [
          'openAlarms {}',
          'openAlarms {alarm: next}',
        ]);
      });

      test('refuse Android Settings, calling a kiosk, unknown links and '
          'Lockdown Mode', () async {
        await build('[]');
        for (final url in [
          'ks://android-settings',
          'ks://intercom/kitchen',
          'ks://intercom/kitchen/video',
          'ks://nothing',
          'https://example.com',
        ]) {
          final result = await commands.execute('pluginOpenKioskLink', {
            'url': url,
          });
          expect(result.ok, isFalse, reason: url);
        }
        expect(
          (await commands.execute('pluginOpenKioskLink', {
            'url': 'ks://intercom',
          })).ok,
          isTrue,
        );
        expect(executed.map((e) => e.$1), ['intercomOpen']);
        executed.clear();
        await settings.set(defs.lockdownEnabled, true);
        final refused = await commands.execute('pluginOpenKioskLink', {
          'url': 'ks://alarms',
        });
        expect(refused.error, 'Lockdown Mode is on');
        expect(executed, isEmpty);
      });
    });

    test('hold_mode toggles the setting each time (issue #266)', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"claps","claps":3},'
        '"action":{"type":"hold_mode"}}]',
      );
      // The same gesture pins and, performed again, releases: the setting
      // IS the live state every other surface (HA switch, remote admin,
      // drawer notice) observes.
      await fire('g1');
      expect(settings.get(defs.haHoldMode), isTrue);
      await fire('g1');
      expect(settings.get(defs.haHoldMode), isFalse);
    });

    test('ha_kiosk toggles HA kiosk mode each time (issue #422)', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"tl","taps":3},'
        '"action":{"type":"ha_kiosk"}}]',
      );
      // The same gesture hides the header and sidebar and, performed
      // again, brings them back: the setting is the state the kiosk
      // screen, the drawer row and the HA switch all follow.
      await fire('g1');
      expect(settings.get(defs.haKioskMode), isTrue);
      await fire('g1');
      expect(settings.get(defs.haKioskMode), isFalse);
    });
  });

  group('clapTargets', () {
    test('collects clap counts and ignores everything else', () {
      final mappings = decodeGestureMappings(
        '[{"id":"g1","trigger":{"type":"claps","claps":2},'
        '"action":{"type":"screensaver"}},'
        '{"id":"g2","trigger":{"type":"claps","claps":4},'
        '"action":{"type":"screensaver"}},'
        '{"id":"g3","trigger":{"type":"corner_taps","corner":"tl","taps":3},'
        '"action":{"type":"screensaver"}}]',
      );
      expect(clapTargets(mappings), {2, 4});
      // Claps are acoustic: the native touch engine never sees them.
      expect(nativeGestureTriggers(mappings).map((t) => t['id']), ['g3']);
    });
  });

  group('clap gestures', () {
    const clapMapping =
        '[{"id":"c1","trigger":{"type":"claps","claps":2},'
        '"action":{"type":"navigate","path":"lovelace/0"}}]';

    late EventBus bus;
    late SettingsManager settings;
    late GesturesManager gestures;
    late List<(String, Map<String, Object?>)> executed;
    late StreamController<Uint8List> mic;
    late int permissionAsks;

    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    Future<void> build(
      String mappingsJson, {
      PermissionOutcome outcome = PermissionOutcome.granted,
    }) async {
      SharedPreferences.setMockInitialValues({
        'ks.${defs.gestureMappings.key}': mappingsJson,
      });
      bus = EventBus();
      final log = Logger();
      final commands = CommandRegistry(log);
      executed = [];
      commands.register(
        Command(
          name: 'haNavigate',
          description: 'test stub',
          handler: (p) async {
            executed.add(('haNavigate', p));
            return const CommandResult.ok();
          },
        ),
      );
      settings = SettingsManager(bus, commands, log);
      await settings.init();
      mic = StreamController<Uint8List>.broadcast();
      permissionAsks = 0;
      gestures = GesturesManager(
        bus,
        commands,
        log,
        settings,
        micStream: () => mic.stream,
        micPermission: () async {
          permissionAsks++;
          return outcome;
        },
      );
      await gestures.init();
      await settle();
    }

    /// Push a synthetic scene through the mic stream in 80 ms chunks.
    Future<void> hear(List<double> samples) async {
      final bytes = pcmOf(samples);
      const chunk = 2560;
      for (var i = 0; i < bytes.length; i += chunk) {
        mic.add(Uint8List.sublistView(bytes, i, min(i + chunk, bytes.length)));
      }
      await settle();
    }

    test('two claps run the mapped action', () async {
      await build(clapMapping);
      expect(mic.hasListener, isTrue, reason: 'a claps mapping opens the mic');
      await hear(clapScene(2, Random(20)));
      expect(executed.single.$1, 'haNavigate');
      expect(executed.single.$2, {'path': 'lovelace/0', 'linkPage': true});
    });

    test('no clap mappings never opens the mic', () async {
      await build(
        '[{"id":"g1","trigger":{"type":"corner_taps","corner":"tl",'
        '"taps":3},"action":{"type":"navigate","path":"lovelace/0"}}]',
      );
      expect(mic.hasListener, isFalse);
      expect(permissionAsks, 0);
    });

    test('claps during a voice turn are ignored', () async {
      await build(clapMapping);
      bus.publish(const WakeWordStateChanged(active: false, listening: false));
      await settle();
      await hear(clapScene(2, Random(21)));
      expect(executed, isEmpty, reason: 'that was someone talking to VS');
      bus.publish(const WakeWordStateChanged(active: true, listening: true));
      await settle();
      await hear(clapScene(2, Random(22)));
      expect(executed, hasLength(1));
    });

    test('muting the satellite closes the capture, unmuting reopens', () async {
      await build(clapMapping);
      bus.publish(
        const WakeWordStateChanged(active: true, listening: false, muted: true),
      );
      await settle();
      expect(mic.hasListener, isFalse, reason: 'muted means not listening');
      bus.publish(const WakeWordStateChanged(active: true, listening: true));
      await settle();
      expect(mic.hasListener, isTrue);
    });

    test('lockdown closes the capture', () async {
      await build(clapMapping);
      await settings.set(defs.lockdownEnabled, true);
      await settle();
      expect(mic.hasListener, isFalse);
      await settings.set(defs.lockdownEnabled, false);
      await settle();
      expect(mic.hasListener, isTrue);
    });

    test('role gesture gate covers claps too', () async {
      await build(clapMapping);
      gestures.touchAndClapsAllowed = () => false;
      await settings.set(defs.kioskEnabled, true);
      await settle();
      expect(mic.hasListener, isFalse);
    });

    test('a declined microphone stays closed and is not re-nagged', () async {
      await build(clapMapping, outcome: PermissionOutcome.declined);
      expect(mic.hasListener, isFalse);
      expect(permissionAsks, 1);
      // An unrelated wake state change must not re-prompt...
      bus.publish(const WakeWordStateChanged(active: true, listening: true));
      await settle();
      expect(permissionAsks, 1);
      // ...but editing the mappings is the user re-engaging: ask again.
      await settings.setFromJson(defs.gestureMappings.key, clapMapping);
      await settle();
      expect(permissionAsks, 2);
    });

    test('a capture error retries instead of going deaf', () async {
      await build(clapMapping);
      mic.addError(StateError('audioserver died'));
      await settle();
      expect(mic.hasListener, isFalse);
      // The retry timer is 30 s; call the sync directly by nudging a gate.
      await settings.setFromJson(defs.gestureMappings.key, clapMapping);
      await settle();
      expect(mic.hasListener, isTrue);
    });
  });
}
