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

  /// The settings of the kiosk [start] made last.
  late SettingsManager started;

  Future<(GroundControlManager, List<GroundControlServiceChanged>)> start({
    ClientKey? key,
    String deviceName = '',
    String fleetId = '',
  }) async {
    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    final settings = SettingsManager(bus, commands, log);
    started = settings;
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
      expect((hello['features'] as Map)['wake_word_verifier'], isTrue);
      // Trust enrolled voices is off by default, and the kiosk follows
      // Ground Control's Strictness unless it sets its own.
      expect((hello['features'] as Map)['verifier_trusts_enrolled'], isFalse);
      expect(
        (hello['features'] as Map).containsKey('verifier_strictness'),
        isFalse,
      );
      expect((hello['features'] as Map)['verifier_waits'], isFalse);
      expect((hello['features'] as Map)['wake_word_aligner'], isTrue);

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

  test('asks Ground Control about a wake word before its session', () async {
    // Wait for wake word verification.
    final (gc, _) = await start(key: ClientKey('test', seed));
    await until(() => received.isNotEmpty);
    Future<Object?> ask(String id, {int timeoutMs = 300}) async {
      final r = await gc.commands.execute('groundControlVerifyWakeWord', {
        'id': id,
        'clip': Uint8List(64000),
        'tailMs': 300,
        'wakeWord': 'Okay Nabu',
        'engine': 'microWakeWord',
        'model': 'okay_nabu',
        'timeoutMs': timeoutMs,
      });
      expect(r.ok, isTrue);
      return (r.data as Map)['said'];
    }

    // Not connected yet: nothing to ask.
    expect(await ask('c0'), isNull);
    toKiosk.add(jsonEncode({'type': 'ticket', 'ticket': 't1'}));
    Map<String, Object?> people({bool? verify}) => {
      'type': 'people',
      'people': <Object>[],
      'install': 'docker',
      'wake_word_verifier': true,
      'wake_word_verify': ?verify,
    };
    // A Ground Control from before it doesn't say it answers.
    toKiosk.add(jsonEncode(people()));
    await until(() => gc.status == 'connected');
    expect(await ask('c1'), isNull);
    expect(received.where((m) => m['type'] == 'verify'), isEmpty);

    toKiosk.add(jsonEncode(people(verify: true)));
    await until(
      () => (gc.describe()['install'] as Map)['wakeWordVerify'] == true,
    );
    for (final said in [false, true]) {
      final id = 'c2$said';
      final answer = ask(id);
      await until(() => received.any((m) => m['id'] == id));
      final sent = received.firstWhere((m) => m['id'] == id);
      expect(sent['type'], 'verify');
      expect(base64Decode('${sent['clip']}'), hasLength(64000));
      expect(sent['tail_ms'], 300);
      expect(sent['wake_word'], 'Okay Nabu');
      expect(sent['wake_word_engine'], 'microWakeWord');
      expect(sent['trusts_enrolled'], isFalse);
      expect(sent.containsKey('strictness'), isFalse);
      expect(sent['policy'], 'anyone');
      toKiosk.add(jsonEncode({'type': 'verified', 'id': id, 'said': said}));
      expect(await answer, said);
    }
    // Nothing to judge it by, or no answer in time: the turn goes on.
    final unsure = ask('c3');
    await until(() => received.any((m) => m['id'] == 'c3'));
    toKiosk.add(jsonEncode({'type': 'verified', 'id': 'c3', 'said': null}));
    expect(await unsure, isNull);
    expect(await ask('c4', timeoutMs: 50), isNull);

    // A kiosk with Trust enrolled voices on and its own Strictness says so.
    await started.set(defs.voiceMatchVerifierTrustEnrolled, true);
    await started.set(defs.voiceMatchVerifierStrictness, 'fairly_strict');
    final own = ask('c5');
    await until(() => received.any((m) => m['id'] == 'c5'));
    final sent = received.firstWhere((m) => m['id'] == 'c5');
    expect(sent['trusts_enrolled'], isTrue);
    expect(sent['strictness'], 4);
    toKiosk.add(jsonEncode({'type': 'verified', 'id': 'c5', 'said': true}));
    expect(await own, isTrue);
    // The kiosk's features follow, for its page in Ground Control.
    await until(
      () => received.any(
        (m) =>
            m['features'] is Map &&
            (m['features'] as Map)['verifier_strictness'] == 4,
      ),
    );
  });

  test('goes by a name made from the device id without a name (#15)', () async {
    // Ground Control turns away a hello without a device id.
    final (gc, _) = await start(
      key: ClientKey('test', seed),
      fleetId: '9F3c0aD41E7b2A6c',
    );
    await until(() => received.isNotEmpty);
    expect(received.single['device_id'], 'kiosk-satellite-7b2a6c');
    expect(gc.deviceId, 'kiosk-satellite-7b2a6c');
  });

  test('goes by its device name when it has one', () async {
    await start(
      key: ClientKey('test', seed),
      deviceName: 'Kitchen Tablet',
      fleetId: '9f3c0ad41e7b2a6c',
    );
    await until(() => received.isNotEmpty);
    expect(received.single['device_id'], 'ks-kitchen-tablet');
  });

  test('the Ground Control id falls back in order', () {
    expect(defs.groundControlDeviceId('Hall', 'Kitchen', 'abc123def'), 'hall');
    expect(
      defs.groundControlDeviceId('', 'Kitchen', 'abc123def'),
      'ks-kitchen',
    );
    expect(
      defs.groundControlDeviceId('', '', 'abc123def'),
      'kiosk-satellite-123def',
    );
    expect(
      defs.groundControlDeviceId('', '\u{1F600}', 'abc'),
      'kiosk-satellite-abc',
    );
    expect(defs.groundControlDeviceId('', '', ''), '');
  });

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
