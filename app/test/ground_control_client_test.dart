import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/ground_control/client_key.dart';
import 'package:kiosk_satellite/managers/ground_control/ground_control_manager.dart';
import 'package:kiosk_satellite/managers/ground_control/ground_control_socket.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The control connection proves it is Kiosk Satellite: it signs Ground
/// Control's challenge, waits for approval and hands the ticket to the
/// voice turns. A fake Ground Control checks the signature as the real one
/// does (ground_control/clients.py).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final seed = List<int>.generate(32, (i) => i);
  late HttpServer server;
  late List<Map<String, Object?>> received;
  late WebSocket toKiosk;
  late StreamSubscription<dynamic> fromKiosk;
  late SimplePublicKey public;

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('kiosk_satellite/ground_control'),
          (_) async => null,
        );
    SharedPreferences.setMockInitialValues({});
    public = await (await Ed25519().newKeyPairFromSeed(
      seed,
    )).extractPublicKey();
    received = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      toKiosk = await WebSocketTransformer.upgrade(req);
      toKiosk.add(jsonEncode({'type': 'challenge', 'nonce': 'n0nce'}));
      fromKiosk = toKiosk.listen(
        (m) => received.add((jsonDecode(m as String) as Map).cast()),
      );
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  Future<(GroundControlManager, List<GroundControlServiceChanged>)> start({
    ClientKey? key,
    String deviceName = '',
    String fleetId = '',
  }) async {
    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    final settings = SettingsManager(bus, commands, log);
    await settings.init();
    await settings.set(defs.voiceEnabled, true);
    await settings.set(defs.voiceMatchEnabled, true);
    await settings.set(defs.groundControlEnabled, true);
    await settings.set(defs.deviceName, deviceName);
    await settings.set(defs.fleetId, fleetId);
    await settings.set(
      defs.groundControlAddress,
      'http://127.0.0.1:${server.port}',
    );
    final published = <GroundControlServiceChanged>[];
    bus.on<GroundControlServiceChanged>().listen(published.add);
    final gc = GroundControlManager(
      bus,
      commands,
      log,
      settings,
      clientKey: () async => key,
    );
    addTearDown(gc.dispose);
    await gc.init();
    return (gc, published);
  }

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(done(), isTrue);
  }

  test(
    'signs the challenge and waits for approval before the ticket',
    () async {
      final (gc, published) = await start(key: ClientKey('test', seed));
      await until(() => received.isNotEmpty);
      final hello = received.single;
      expect(hello['type'], 'hello');
      final proof = (hello['proof'] as Map).cast<String, Object?>();
      expect(proof['key'], 'test');
      final ok = await Ed25519().verify(
        utf8.encode('${ClientKey.protocol}\nn0nce\n${hello['device_id']}'),
        signature: Signature(
          base64Decode('${proof['sig']}'),
          publicKey: public,
        ),
      );
      expect(ok, isTrue);
      expect((hello['features'] as Map)['trimming'], isTrue);
      expect((hello['features'] as Map)['isolation'], isTrue);
      expect((hello['features'] as Map)['wake_word_aligner'], isTrue);
      // An older Ground Control with a Wake Word Verifier is told no.
      expect((hello['features'] as Map)['wake_word_verifier'], isFalse);
      for (final key in [
        'verifier_trusts_enrolled',
        'verifier_strictness',
        'verifier_waits',
      ]) {
        expect((hello['features'] as Map).containsKey(key), isFalse);
      }

      toKiosk.add(jsonEncode({'type': 'pending'}));
      await until(() => gc.status == 'pending');
      expect(published.where((e) => e.baseUrl != null), isEmpty);

      toKiosk.add(jsonEncode({'type': 'ticket', 'ticket': 't1'}));
      toKiosk.add(
        jsonEncode({
          'type': 'people',
          'people': <Object>[],
          'install': 'docker',
          'arch': 'amd64',
          'cuda': '12.9',
          'on_gpu': true,
          'gpu': 'cuda',
        }),
      );
      await until(() => gc.status == 'connected');
      expect(gc.describe()['install'], {
        'install': 'docker',
        'arch': 'amd64',
        'cuda': '12.9',
        'onGpu': true,
        'gpu': 'cuda',
      });
      expect(published.last.ticket, 't1');
      expect(published.last.baseUrl, 'http://127.0.0.1:${server.port}');

      // A Ground Control that doesn't say leaves nothing from the last one.
      toKiosk.add(jsonEncode({'type': 'people', 'people': <Object>[]}));
      await until(() => (gc.describe()['install'] as Map).isEmpty);

      // Declined later: the voice turns stop using it.
      toKiosk.add(jsonEncode({'type': 'declined'}));
      await until(() => gc.status == 'declined');
      expect(published.last.baseUrl, isNull);
      expect(gc.ticket, isNull);
    },
  );

  test('replaces the ticket after a silent disconnect (#1872)', () async {
    // Speed up the ping, pong deadline and first retry on the real socket.
    final (gc, published) = await runZoned(
      () => start(key: ClientKey('test', seed)),
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          if (duration == groundControlPingInterval ||
              duration == const Duration(seconds: 2)) {
            duration = const Duration(milliseconds: 150);
          }
          return parent.createTimer(zone, duration, callback);
        },
      ),
    );
    void approve(String ticket) {
      toKiosk.add(jsonEncode({'type': 'ticket', 'ticket': ticket}));
      toKiosk.add(jsonEncode({'type': 'people', 'people': []}));
    }

    await until(() => received.isNotEmpty);
    approve('first');
    await until(() => published.isNotEmpty);
    expect(published.single.ticket, 'first');

    // Stop answering pings without sending a close frame or closing TCP.
    final stalled = fromKiosk..pause();
    addTearDown(stalled.resume);
    await until(() => published.length >= 2);
    expect(published[1].baseUrl, isNull);
    expect(gc.ticket, isNull);
    await until(() => received.where((m) => m['type'] == 'hello').length == 2);
    approve('second');
    await until(() => published.last.ticket == 'second');
    expect(gc.status, 'connected');
  });

  /// Runs with the five minutes after a refused token cut short.
  Future<(GroundControlManager, List<GroundControlServiceChanged>)>
  startImpatient() => runZoned(
    () => start(key: ClientKey('test', seed)),
    zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, duration, callback) =>
          parent.createTimer(
            zone,
            duration == const Duration(minutes: 5)
                ? const Duration(milliseconds: 50)
                : duration,
            callback,
          ),
    ),
  );

  Future<void> refuse() async {
    toKiosk.add(jsonEncode({'type': 'error', 'code': 'unauthorized'}));
    await toKiosk.close(4401, 'unauthorized');
  }

  test('connects again once Home Assistant takes the token', () async {
    final (gc, _) = await startImpatient();
    final answers = ['unreachable: down', 'HTTP 502', null];
    var asked = 0;
    gc.checkHomeAssistant = () async => answers[asked++];
    await until(() => received.isNotEmpty);
    await refuse();
    await until(() => gc.status == 'refused');
    await until(() => received.length == 2);
    expect(asked, 3);
    toKiosk.add(jsonEncode({'type': 'people', 'people': <Object>[]}));
    await until(() => gc.status == 'connected');
  });

  test('waits for Home Assistant while Ground Control has no answer', () async {
    // Ground Control could not ask about the token: the first retry is soon.
    final (gc, published) = await start(key: ClientKey('test', seed));
    var asked = 0;
    gc.checkHomeAssistant = () async {
      asked++;
      return null;
    };
    await until(() => received.isNotEmpty);
    toKiosk.add(
      jsonEncode({'type': 'error', 'code': 'home_assistant_unreachable'}),
    );
    await toKiosk.close(4503, 'home_assistant_unreachable');
    await until(() => gc.status == 'waiting_ha');
    expect(published.where((e) => e.baseUrl != null), isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    await until(() => received.length == 2);
    expect(asked, 0);
    toKiosk.add(jsonEncode({'type': 'people', 'people': <Object>[]}));
    await until(() => gc.status == 'connected');
  });

  test('stops at a token Home Assistant refuses', () async {
    final (gc, _) = await startImpatient();
    var asked = 0;
    gc.checkHomeAssistant = () async {
      asked++;
      return 'invalid token';
    };
    await until(() => received.isNotEmpty);
    await refuse();
    await until(() => asked == 1);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(asked, 1);
    expect(received, hasLength(1));
    expect(gc.status, 'refused');
  });

  test(
    'uses the full fleet id when no device name is set (#15, #52)',
    () async {
      // Ground Control turns away a hello without a device id.
      final (gc, _) = await start(
        key: ClientKey('test', seed),
        fleetId: '9F3c0aD41E7b2A6c',
      );
      await until(() => received.isNotEmpty);
      expect(received.single['device_id'], '9f3c0ad41e7b2a6c');
      expect(received.single['legacy_ids'], ['kiosk-satellite-7b2a6c']);
      expect(gc.deviceId, '9f3c0ad41e7b2a6c');
    },
  );

  test('keeps the fleet id as device_id across renames (#52)', () async {
    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    final settings = SettingsManager(bus, commands, log);
    await settings.init();
    await settings.set(defs.voiceEnabled, true);
    await settings.set(defs.voiceMatchEnabled, true);
    await settings.set(defs.groundControlEnabled, true);
    await settings.set(defs.deviceName, 'Kitchen Tablet');
    await settings.set(defs.fleetId, '9f3c0ad41e7b2a6c');
    await settings.set(
      defs.groundControlAddress,
      'http://127.0.0.1:${server.port}',
    );
    final gc = GroundControlManager(
      bus,
      commands,
      log,
      settings,
      clientKey: () async => ClientKey('test', seed),
    );
    addTearDown(gc.dispose);
    await gc.init();

    await until(() => received.isNotEmpty);
    expect(received.single['device_id'], '9f3c0ad41e7b2a6c');
    expect(received.single['name'], 'Kitchen Tablet');
    expect(received.single['legacy_ids'], [
      'ks-kitchen-tablet',
      'kiosk-satellite-7b2a6c',
    ]);
    expect(gc.deviceId, '9f3c0ad41e7b2a6c');

    await settings.set(defs.deviceName, 'New Kitchen 8');
    await settings.set(defs.deviceHostname, 'ks-new-kitchen-8');
    await until(() => received.where((m) => m['type'] == 'hello').length == 2);
    final afterRename = received.lastWhere((m) => m['type'] == 'hello');
    expect(afterRename['device_id'], '9f3c0ad41e7b2a6c');
    expect(afterRename['name'], 'New Kitchen 8');
  });

  test(
    'the Ground Control id prefers the fleet id and falls back to hostname',
    () {
      expect(
        defs.groundControlDeviceId('Hall', 'Kitchen', 'abc123def'),
        'abc123def',
      );
      expect(
        defs.groundControlDeviceId('', 'Kitchen', 'abc123def'),
        'abc123def',
      );
      expect(defs.groundControlDeviceId('', '', 'abc123def'), 'abc123def');
      expect(defs.groundControlDeviceId('', '\u{1F600}', 'abc'), 'abc');
      expect(defs.groundControlDeviceId('Hall', 'Kitchen', ''), 'hall');
      expect(defs.groundControlDeviceId('', 'Kitchen', ''), 'ks-kitchen');
      expect(defs.groundControlDeviceId('', '', ''), '');
      expect(
        defs.groundControlLegacyDeviceIds('Hall', 'Kitchen', 'abc123def'),
        ['hall', 'kiosk-satellite-123def'],
      );
      expect(defs.groundControlLegacyDeviceIds('', 'Kitchen', 'abc123def'), [
        'ks-kitchen',
        'kiosk-satellite-123def',
      ]);
      expect(defs.groundControlLegacyDeviceIds('', 'Kitchen', ''), isEmpty);
    },
  );

  test('signs exactly what Ground Control checks', () async {
    // The signature ground_control/clients.py makes with the same seed.
    final proof = await ClientKey('test', seed).proof('n0nce', 'k1');
    expect(
      proof['sig'],
      'jQPzt3mFi0Q0MgUPoBnnkoyEk5bahS/CWcMp81v9pTkc3WLWARQmOK1WU5Ru2Bf5GHpAB29bakImehGA/z9oAg==',
    );
  });

  test('a build without the key says so', () async {
    final (gc, _) = await start();
    await until(() => received.isNotEmpty);
    expect(received.single.containsKey('proof'), isFalse);
    toKiosk.add(jsonEncode({'type': 'error', 'code': 'not_kiosk_satellite'}));
    await until(() => gc.status == 'unsigned');
  });
}
