import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/btproxy/bt_proxy_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/managers/voice/voice_manager.dart';
import 'package:kiosk_satellite/managers/wake_word/wake_word_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The vs_pause_timer family of actions: a timer picked by its id goes to
/// the timer list's actions by that id on Home Assistant 2026.12 and later.
/// Before that it goes to the timer intents by its name, else by each way
/// its starting duration may have been split.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The fake Home Assistant below is a real local server.
  setUpAll(() => HttpOverrides.global = null);

  test('a named timer goes by its name alone', () {
    expect(VoiceManager.timerSlots('Pasta', 600), [
      {'name': 'Pasta'},
    ]);
  });

  test('an unnamed timer tries each split of its duration', () {
    expect(VoiceManager.timerSlots('', 600), [
      {'start_minutes': 10},
      {'start_seconds': 600},
    ]);
    expect(VoiceManager.timerSlots('', 90), [
      {'start_minutes': 1, 'start_seconds': 30},
      {'start_seconds': 90},
    ]);
    expect(VoiceManager.timerSlots('', 5400), [
      {'start_hours': 1, 'start_minutes': 30},
      {'start_minutes': 90},
      {'start_seconds': 5400},
    ]);
  });

  group('controlTimer', () {
    late HttpServer server;
    late Directory support;
    late BtProxyManager esphome;
    late VoiceManager voice;
    late SettingsManager settings;
    late CommandRegistry commands;
    late EventBus bus;
    final requests = <Map<String, Object?>>[];

    final calls = <Map<String, Object?>>[];
    var registryLookups = 0;

    /// What the fake Home Assistant answers an intent with: null for done,
    /// else the error it speaks.
    late String? Function(Map<String, Object?> data) answer;

    /// The entity registry: empty is Home Assistant before 2026.12, which
    /// has no timer list.
    late List<Map<String, Object?>> registry;

    /// What the fake Home Assistant answers a timer_list action with: null
    /// for done, else the error it refuses it with.
    late String? Function(Map<String, Object?> call) refuse;

    /// What a refused timer_list action is about, as Home Assistant names
    /// it.
    String? refusedFor;

    /// The timers the fake Home Assistant holds, as HassTimerStatus lists
    /// them. Null is a Home Assistant that fails the request.
    List<Map<String, Object?>>? haTimers;

    /// How many HassTimerStatus requests fail before one is answered.
    var statusFailures = 0;
    var statusRequests = 0;

    /// Whether the websocket takes connections.
    var socketUp = true;

    /// Serves Home Assistant's websocket: the entity registry and actions.
    Future<void> serveSocket(HttpRequest request) async {
      final ws = await WebSocketTransformer.upgrade(request);
      ws.add(jsonEncode({'type': 'auth_required'}));
      ws.listen((raw) {
        final msg = (jsonDecode(raw as String) as Map).cast<String, Object?>();
        if (msg['type'] == 'auth') {
          ws.add(jsonEncode({'type': 'auth_ok'}));
          return;
        }
        Object? result;
        String? error;
        switch (msg['type']) {
          case 'config/entity_registry/list':
            registryLookups++;
            result = registry;
          case 'config/entity_registry/get':
            result = {'device_id': 'dev1'};
          case 'call_service':
            calls.add(msg);
            error = refuse(msg);
        }
        ws.add(
          jsonEncode({
            'id': msg['id'],
            'type': 'result',
            'success': error == null,
            'result': result,
            if (error != null)
              'error': {
                'code': 'service_validation_error',
                'message': error,
                'translation_key': ?refusedFor,
              },
          }),
        );
      });
    }

    setUp(() async {
      requests.clear();
      calls.clear();
      registryLookups = 0;
      answer = (_) => null;
      registry = [];
      refuse = (_) => null;
      refusedFor = null;
      haTimers = null;
      statusFailures = 0;
      statusRequests = 0;
      socketUp = true;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        if (WebSocketTransformer.isUpgradeRequest(request)) {
          if (!socketUp) {
            request.response.statusCode = HttpStatus.serviceUnavailable;
            await request.response.close();
            return;
          }
          await serveSocket(request);
          return;
        }
        final body = jsonDecode(await utf8.decodeStream(request)) as Map;
        if (body['name'] == 'HassTimerStatus') {
          statusRequests++;
          final timers = haTimers;
          if (timers == null || statusFailures > 0) {
            statusFailures--;
            request.response.statusCode = HttpStatus.internalServerError;
            await request.response.close();
            return;
          }
          request.response
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'response_type': 'action_done',
                'speech': <String, Object?>{},
                'speech_slots': {'timers': timers},
              }),
            );
          await request.response.close();
          return;
        }
        requests.add(body.cast<String, Object?>());
        final error = answer((body['data'] as Map).cast<String, Object?>());
        request.response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'response_type': error == null ? 'action_done' : 'error',
              'speech': {
                'plain': {'speech': error ?? 'Done'},
              },
            }),
          );
        await request.response.close();
      });
      support = await Directory.systemTemp.createTemp('ks_timer_control');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => support.path,
          );
      // The ESPHome identity the timer list's unique id starts with.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('kiosk_satellite/bluetooth_proxy'),
            (call) async =>
                call.method == 'status' ? {'mac': 'AA:BB:CC:DD:EE:FF'} : null,
          );
      SharedPreferences.setMockInitialValues({});
      bus = EventBus();
      final log = Logger();
      commands = CommandRegistry(log);
      settings = SettingsManager(bus, commands, log);
      await settings.init();
      await settings.set(defs.haUrl, 'http://127.0.0.1:${server.port}');
      await settings.set(defs.haToken, 'token');
      esphome = BtProxyManager(bus, commands, log, settings);
      voice = VoiceManager(
        bus,
        commands,
        log,
        settings,
        esphome,
        WakeWordManager(bus, commands, log, settings),
      );
      await voice.init();
    });

    tearDown(() async {
      await voice.dispose();
      await server.close(force: true);
      for (final channel in const [
        'plugins.flutter.io/path_provider',
        'kiosk_satellite/bluetooth_proxy',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(channel), null);
      }
      await support.delete(recursive: true);
    });

    void start(
      String id, {
      String name = '',
      int total = 600,
      bool active = true,
    }) => esphome.onVoice!('timer', {
      'type': 0,
      'id': id,
      'name': name,
      'totalSeconds': total,
      'secondsLeft': total,
      'isActive': active,
    });

    test('finds a 90 second timer by the split it was asked with', () async {
      start('t1', total: 90);
      answer = (data) =>
          data['start_seconds'] == 90 && !data.containsKey('start_minutes')
          ? null
          : 'Timer not found';
      expect(await voice.controlTimer('t1', 'cancel'), isNull);
      expect(
        [for (final r in requests) r['data']],
        [
          {'start_minutes': 1, 'start_seconds': 30},
          {'start_seconds': 90},
        ],
      );
      expect(requests.last['name'], 'HassCancelTimer');
    });

    test('adds time to a named timer', () async {
      start('t1', name: 'pasta');
      expect(
        await voice.controlTimer('t1', 'add', minutes: 5, seconds: 0),
        isNull,
      );
      expect(requests.single['name'], 'HassIncreaseTimer');
      expect(requests.single['data'], {'name': 'pasta', 'minutes': 5});
    });

    test('a change needs a duration', () async {
      start('t1');
      expect(await voice.controlTimer('t1', 'remove'), isNotNull);
      expect(requests, isEmpty);
    });

    test('pausing a paused timer changes nothing', () async {
      start('t1', active: false);
      expect(await voice.controlTimer('t1', 'pause'), isNull);
      expect(requests, isEmpty);
    });

    test('an empty id picks the only timer and refuses several', () async {
      start('t1', name: 'pasta');
      expect(await voice.controlTimer('', 'pause'), isNull);
      expect(requests.single['data'], {'name': 'pasta'});
      start('t2', name: 'rice');
      expect(await voice.controlTimer('', 'pause'), contains('timer_id'));
      expect(requests, hasLength(1));
    });

    void finish(String id, {String name = ''}) => esphome.onVoice!('timer', {
      'type': 3,
      'id': id,
      'name': name,
      'totalSeconds': 600,
      'secondsLeft': 0,
      'isActive': false,
    });

    test('Enable timers off drops the timers and takes no new ones', () async {
      // Issue #1508. Until the ESPHome server restarts, Home Assistant
      // still sends events for the timers it holds.
      start('t1', name: 'pasta');
      start('t2', name: 'tea');
      finish('t2', name: 'tea');
      expect(voice.timerList(), hasLength(2));
      await settings.set(defs.timersEnabled, false);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(voice.timerList(), isEmpty);
      // The running one is cancelled in Home Assistant, which would keep
      // it. The finished one is gone from there already.
      expect([for (final r in requests) r['name']], ['HassCancelTimer']);
      expect(requests.single['data'], {'name': 'pasta'});
      requests.clear();
      start('t3', name: 'eggs');
      expect(voice.timerList(), isEmpty);
      final started = await commands.execute('voiceStartTimer', {'minutes': 5});
      expect(started.ok, isFalse);
      expect(requests, isEmpty);
    });

    test('cancelling a ringing timer silences it', () async {
      start('t1', name: 'pasta');
      finish('t1', name: 'pasta');
      expect(await voice.controlTimer('t1', 'cancel'), isNull);
      expect(voice.timerList(), isEmpty);
      expect(requests, isEmpty);
    });

    test('an empty id silences the only ringing timer', () async {
      start('t1');
      finish('t1');
      expect(await voice.controlTimer('', 'cancel'), isNull);
      expect(voice.timerList(), isEmpty);
    });

    test('silences one ringing timer and leaves the other', () async {
      start('t1', name: 'pasta');
      start('t2', name: 'rice');
      finish('t1', name: 'pasta');
      finish('t2', name: 'rice');
      expect(await voice.controlTimer('', 'cancel'), contains('timer_id'));
      expect(await voice.controlTimer('t1', 'cancel'), isNull);
      expect([for (final t in voice.timerList()) t['timer_id']], ['t2']);
    });

    test('a timer finished twice rings once', () async {
      // Home Assistant resends a timer that ended while the kiosk was away,
      // which the resync may have rung already.
      final finished = <String>[];
      final sub = bus.on<HaEventRequested>().listen((e) {
        if (e.data['event_type'] == 'finished') {
          finished.add('${e.data['timer_id']}');
        }
      });
      start('t1', name: 'pasta');
      finish('t1', name: 'pasta');
      finish('t1', name: 'pasta');
      await Future<void>.delayed(Duration.zero);
      expect(finished, ['t1']);
      expect(voice.timerList(), hasLength(1));
      expect(await voice.controlTimer('t1', 'cancel'), isNull);
      finish('t1', name: 'pasta');
      await Future<void>.delayed(Duration.zero);
      expect(finished, ['t1', 't1']);
      await sub.cancel();
    });

    test('a ringing timer only takes a cancel', () async {
      start('t1');
      finish('t1');
      expect(await voice.controlTimer('t1', 'pause'), isNotNull);
      expect(voice.timerList(), hasLength(1));
    });

    test('an empty id with no timer says so', () async {
      expect(await voice.controlTimer('', 'cancel'), contains('no timer'));
      expect(requests, isEmpty);
    });

    test('an unknown id is refused', () async {
      expect(await voice.controlTimer('nope', 'cancel'), isNotNull);
      expect(requests, isEmpty);
    });

    test('says when twins keep Home Assistant from telling', () async {
      start('t1');
      start('t2');
      answer = (_) => 'Multiple timers matched';
      expect(
        await voice.controlTimer('t1', 'cancel'),
        contains('same name or duration'),
      );
    });

    test('without a timer list the intents change the timer', () async {
      // Home Assistant before 2026.12.
      start('t1', name: 'pasta');
      expect(await voice.controlTimer('t1', 'pause'), isNull);
      expect(await voice.controlTimer('t1', 'add', minutes: 1), isNull);
      expect(calls, isEmpty);
      expect(
        [for (final r in requests) r['name']],
        ['HassPauseTimer', 'HassIncreaseTimer'],
      );
    });

    Map<String, Object?> timerList({String? disabledBy}) => {
      'entity_id': 'timer_list.kitchen_timers',
      'platform': 'esphome',
      'unique_id': 'AA:BB:CC:DD:EE:FF-timer_list',
      'disabled_by': disabledBy,
    };

    test('a timer list changes the timer by its id', () async {
      registry = [
        {
          'entity_id': 'select.kitchen_assistant',
          'platform': 'esphome',
          'unique_id': 'AA:BB:CC:DD:EE:FF-pipeline',
        },
        timerList(),
      ];
      // Twins the intents could not tell apart.
      start('t1');
      start('t2');
      expect(await voice.controlTimer('t2', 'pause'), isNull);
      expect(await voice.controlTimer('t1', 'remove', seconds: 90), isNull);
      expect(await voice.controlTimer('t1', 'cancel'), isNull);
      expect(requests, isEmpty);
      expect(registryLookups, 1);
      expect(
        [for (final c in calls) c['service']],
        ['pause_timer', 'subtract_time', 'cancel_timer'],
      );
      for (final c in calls) {
        expect(c['domain'], 'timer_list');
        expect(c['target'], {'entity_id': 'timer_list.kitchen_timers'});
      }
      expect(calls[0]['service_data'], {'timer_id': 't2'});
      expect(calls[1]['service_data'], {'timer_id': 't1', 'duration': 90});
    });

    test('maps resume and add to their timer list actions', () async {
      registry = [timerList()];
      start('t1', active: false);
      expect(await voice.controlTimer('t1', 'resume'), isNull);
      expect(
        await voice.controlTimer('t1', 'add', hours: 1, minutes: 2),
        isNull,
      );
      expect(
        [for (final c in calls) c['service']],
        ['unpause_timer', 'add_time'],
      );
      expect(calls[1]['service_data'], {'timer_id': 't1', 'duration': 3720});
    });

    test('a refused timer list action is not retried by name', () async {
      registry = [timerList()];
      refuse = (_) => 'Timer t1 not found';
      start('t1', name: 'pasta');
      expect(await voice.controlTimer('t1', 'cancel'), 'Timer t1 not found');
      expect(calls, hasLength(1));
      expect(requests, isEmpty);
    });

    Map<String, Object?> held(String id, {String deviceId = 'dev1'}) => {
      'id': id,
      'name': '',
      'device_id': deviceId,
      'start_hours': 0,
      'start_minutes': 10,
      'start_seconds': 0,
      'is_active': true,
      'total_seconds_left': 600,
    };

    test('cancelling a timer Home Assistant lost removes it', () async {
      // Issue #1927: a timer that was running when Home Assistant
      // restarted stayed on the kiosk and no change reached it.
      start('t1', total: 1800);
      start('t2');
      haTimers = [held('t2')];
      answer = (_) => 'Timer not found';
      expect(await voice.controlTimer('t1', 'cancel'), isNull);
      expect([for (final t in voice.timerList()) t['timer_id']], ['t2']);
    });

    test('another change to a lost timer removes it and says so', () async {
      start('t1');
      haTimers = [];
      answer = (_) => 'Timer not found';
      expect(
        await voice.controlTimer('t1', 'add', minutes: 1),
        contains('no longer has'),
      );
      expect(voice.timerList(), isEmpty);
    });

    test('a timer Home Assistant still holds stays when not found', () async {
      start('t1');
      haTimers = [held('t1')];
      answer = (_) => 'Timer not found';
      expect(await voice.controlTimer('t1', 'cancel'), 'Timer not found');
      expect(voice.timerList(), hasLength(1));
    });

    test('a lost timer stays while Home Assistant lists nothing', () async {
      // The list did not come, so nothing says the timer is gone.
      start('t1');
      answer = (_) => 'Timer not found';
      expect(await voice.controlTimer('t1', 'cancel'), 'Timer not found');
      expect(voice.timerList(), hasLength(1));
    });

    test('a timer its timer list lost goes on cancel', () async {
      registry = [timerList()];
      refuse = (_) => 'Unable to find timer with id: t1';
      refusedFor = 'timer_not_found';
      haTimers = [];
      start('t1');
      expect(await voice.controlTimer('t1', 'cancel'), isNull);
      expect(voice.timerList(), isEmpty);
      expect(requests, isEmpty);
    });

    group('resync', () {
      late List<Duration> retries;

      setUp(() async {
        retries = VoiceManager.timerResyncRetries;
        VoiceManager.timerResyncRetries = const [
          Duration(milliseconds: 30),
          Duration(milliseconds: 30),
        ];
        await settings.set(defs.voiceRuntime, 'native');
        await settings.set(defs.voiceEnabled, true);
        registry = [
          {
            'entity_id': 'assist_satellite.kitchen',
            'platform': 'esphome',
            'unique_id': 'AA:BB:CC:DD:EE:FF-assist_satellite',
          },
        ];
      });

      tearDown(() => VoiceManager.timerResyncRetries = retries);

      void take() => esphome.onVoice!('subscribed', {'subscribed': true});

      Future<void> settle() =>
          Future<void>.delayed(const Duration(milliseconds: 400));

      test('drops a timer Home Assistant lost in a restart', () async {
        start('t1', total: 1800);
        haTimers = [];
        take();
        await settle();
        expect(voice.timerList(), isEmpty);
        expect(statusRequests, 1);
      });

      test('runs again when Home Assistant does not answer yet', () async {
        // Issue #1927: one failed request left the timer for good.
        start('t1', total: 1800);
        haTimers = [];
        statusFailures = 2;
        take();
        await settle();
        expect(statusRequests, 3);
        expect(voice.timerList(), isEmpty);
      });

      test('stops after the last retry', () async {
        start('t1', total: 1800);
        take();
        await settle();
        expect(statusRequests, 3);
        expect(voice.timerList(), hasLength(1));
      });

      test('drops a lost timer without the device', () async {
        // The websocket lookups fail, so the device is not known.
        socketUp = false;
        start('t1', total: 1800);
        haTimers = [held('other', deviceId: 'dev2')];
        take();
        await settle();
        expect(voice.timerList(), isEmpty);
      });

      test('takes a timer started while the app was away', () async {
        haTimers = [held('t9'), held('other', deviceId: 'dev2')];
        take();
        await settle();
        expect([for (final t in voice.timerList()) t['timer_id']], ['t9']);
      });
    });

    test('a disabled timer list leaves it to the intents', () async {
      registry = [timerList(disabledBy: 'user')];
      start('t1', name: 'pasta');
      expect(await voice.controlTimer('t1', 'cancel'), isNull);
      expect(calls, isEmpty);
      expect(requests.single['name'], 'HassCancelTimer');
    });
  });
}
