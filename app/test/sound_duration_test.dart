import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/sound/sound_manager.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getTemporaryPath() async => path;
}

/// The soundDuration command against a server that is slow the ways Home
/// Assistant's TTS proxy is.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('kiosk_satellite/sound');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory temp;
  late HttpServer server;
  late CommandRegistry commands;
  late SoundManager sound;
  late PathProviderPlatform oldPaths;
  late Future<void> Function(HttpResponse response) serve;

  /// The size of the file each measurement got.
  final sizes = <int>[];

  setUpAll(() => HttpOverrides.global = null);

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('ks_sound_duration');
    oldPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(temp.path);
    sizes.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'duration') return true;
      sizes.add(await File((call.arguments as Map)['source']).length());
      return 4.0;
    });
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.bufferOutput = false;
      try {
        await serve(request.response);
        await request.response.close();
      } catch (_) {
        // The kiosk gave up on it.
      }
    });
    final log = Logger();
    commands = CommandRegistry(log);
    sound = SoundManager(EventBus(), commands, log);
    await sound.init();
  });

  tearDown(() async {
    await sound.dispose();
    await server.close(force: true);
    PathProviderPlatform.instance = oldPaths;
    messenger.setMockMethodCallHandler(channel, null);
    await temp.delete(recursive: true);
  });

  Future<CommandResult> measure({int timeoutMs = 10000}) =>
      commands.execute('soundDuration', {
        'url': 'http://127.0.0.1:${server.port}/api/tts_proxy/a.mp3',
        'timeoutMs': timeoutMs,
      });

  const pause = Duration(milliseconds: 400);
  List<int> audio(int length) => List.filled(length, 7);

  test('counts the wait of an engine that sends all of it late', () async {
    serve = (response) async {
      await Future<void>.delayed(pause);
      response.add(audio(20000));
    };
    final result = await measure();
    expect(result.ok, isTrue);
    expect((result.data as Map)['seconds'], 4.0);
    expect((result.data as Map)['audioAfterMs'], greaterThanOrEqualTo(395));
    expect(sizes, [20000]);
    // Nothing of it is left on the kiosk.
    expect(temp.listSync(), isEmpty);
  });

  test('a header ahead of the audio does not count as audio', () async {
    serve = (response) async {
      response.add(audio(44));
      await response.flush();
      await Future<void>.delayed(pause);
      response.add(audio(20000));
    };
    final result = await measure();
    expect((result.data as Map)['audioAfterMs'], greaterThanOrEqualTo(395));
    expect(sizes, [20044]);
  });

  test('a streamed answer counts to its first audio, not its last', () async {
    final clock = Stopwatch();
    serve = (response) async {
      clock.start();
      response.add(audio(5000));
      await response.flush();
      await Future<void>.delayed(pause * 3);
      response.add(audio(5000));
    };
    final result = await measure();
    expect(clock.elapsed, greaterThan(pause * 2));
    expect((result.data as Map)['audioAfterMs'], lessThan(1000));
    expect(sizes, [10000]);
  });

  test('a sound shorter than a header counts to its end', () async {
    serve = (response) async {
      await Future<void>.delayed(pause);
      response.add(audio(300));
    };
    final result = await measure();
    expect((result.data as Map)['audioAfterMs'], greaterThanOrEqualTo(395));
    expect(sizes, [300]);
  });

  test('fails when there is no audio, or none in time', () async {
    serve = (response) async => response.statusCode = 500;
    expect((await measure()).ok, isFalse);

    final hold = Completer<void>();
    serve = (response) => hold.future;
    expect((await measure(timeoutMs: 200)).ok, isFalse);
    hold.complete();
    expect(sizes, isEmpty);
    expect(temp.listSync(), isEmpty);
  });
}
