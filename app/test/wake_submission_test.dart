import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/managers/wake_word/engine.dart';
import 'package:kiosk_satellite/managers/wake_word/pcm16.dart';
import 'package:kiosk_satellite/managers/wake_word/wake_diagnostics.dart';
import 'package:kiosk_satellite/managers/wake_word/wake_submission.dart';
import 'package:kiosk_satellite/managers/wake_word/wake_word_manager.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:kiosk_satellite/ui/wake_activations.dart';
import 'package:kiosk_satellite/ui/wake_program.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _sha = 'ab';

/// A KS-Wake runner with a canned clip: 3 seconds ending at sample 100000,
/// the word in its last second.
class _KsWake extends WakeWordEngine {
  bool _running = false;
  bool recording = false;
  DetectionCallback? onDetection;
  void Function(WakeWordModelRef, Map<String, Object?>)? nearMiss;

  @override
  Set<WakeWordEngineType> get supportedEngines => const {
    WakeWordEngineType.ksWake,
  };

  @override
  bool get running => _running;

  @override
  Future<void> start({
    required WakeWordConfig config,
    required DetectionCallback onDetection,
    StopDetectionCallback? onStopDetection,
    EngineFailureCallback? onFailure,
  }) async {
    this.onDetection = onDetection;
    _running = true;
  }

  @override
  Future<void> stop() async => _running = false;

  @override
  set recordAudio(bool enabled) => recording = enabled;

  @override
  Uint8List? recentAudio(Duration length) =>
      recording ? Uint8List(48000 * 2) : null;

  @override
  int get heardSamples => 100000;

  @override
  Future<String?> modelSha256(String id) async => _sha * 32;

  @override
  Map<String, Object?>? get lastDetection => const {
    'score': 0.91,
    'threshold': 0.65,
    'wordStartSample': 84000,
    'wordEndSample': 98400,
    'stage1Score': 2.5,
    'minSlotScore': -0.5,
  };

  @override
  set onNearMiss(
    void Function(WakeWordModelRef model, Map<String, Object?> detail)? sink,
  ) => nearMiss = sink;
}

const _nabu = WakeWordModelRef(
  id: 'okay_nabu',
  wakeWord: 'Okay Nabu',
  manifestUrl: '',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late EventBus bus;
  late CommandRegistry commands;
  late SettingsManager settings;
  late WakeWordManager wakeWord;
  late _KsWake engine;
  late List<Map<String, Object?>> sent;
  late Future<http.Response> Function() answer;

  Future<void> start() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/permissions/methods'),
          (call) async => switch (call.method) {
            'checkPermissionStatus' => 1,
            'requestPermissions' => {call.arguments.first: 1},
            _ => null,
          },
        );
    bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    engine = _KsWake();
    sent = [];
    answer = () async => http.Response('{"ok":true}', 200);
    wakeWord = WakeWordManager(
      bus,
      commands,
      log,
      settings,
      engines: {WakeWordEngineType.ksWake: engine},
      diagnostics: WakeWordDiagnostics(
        directory: () async => Directory('${tmp.path}/diag'),
      ),
      submitter: WakeSubmitter(
        clientFactory: () => MockClient((request) {
          expect('${request.url}', WakeSubmitter.defaultEndpoint);
          sent.add((jsonDecode(request.body) as Map).cast<String, Object?>());
          return answer();
        }),
      ),
    );
    await wakeWord.init();
    void fake(String name, [Object? data]) => commands.register(
      Command(
        name: name,
        description: '',
        handler: (_) async => CommandResult.ok(data),
      ),
    );
    fake('screenOn');
    fake('ensureHaConnected');
    fake('getVolume', 40);
    fake('getEchoCancellerState', {'engine': 'gtcrn', 'why': 'detected'});
    fake('getDeviceInfo', {
      'name': "Jo's kitchen",
      'ip': '192.168.1.20',
      'deviceId': 'a1b2c3',
      'manufacturer': 'Lenovo',
      'model': 'Lenovo TB-X606F',
      'device': 'X606F',
      'osVersion': '10',
      'sdkInt': 29,
      'abis': ['arm64-v8a', 'armeabi-v7a'],
      'ramTotal': 3900000000,
      'appVersion': '2027.1.2',
      'buildNumber': 430,
    });
    await commands.execute('setWakeWordConfig', const {
      'engine': 'ksWake',
      'models': [
        {'id': 'okay_nabu', 'wakeWord': 'Okay Nabu', 'manifestUrl': ''},
      ],
    });
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('wake_submit_');
    await start();
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/permissions/methods'),
          null,
        );
    await wakeWord.dispose();
    await bus.dispose();
    await tmp.delete(recursive: true);
  });

  /// Saves one activation. The save runs file IO on the real event loop.
  Future<WakeActivation> detect() async {
    await settings.set(defs.wakeWordDiagnostics, true);
    final before = wakeWord.diagnostics.activations.length;
    for (var i = 0; i < 100 && !engine.recording; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await engine.onDetection!(_nabu);
    for (
      var i = 0;
      i < 200 && wakeWord.diagnostics.activations.length == before;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return wakeWord.diagnostics.activations.first;
  }

  Future<CommandResult> submit(String id) =>
      commands.execute('submitWakeWordRecording', {'id': id});

  Future<CommandResult> program(Object? joined) =>
      commands.execute('setWakeWordProgram', {'joined': joined});

  test('nothing is sent outside the program', () async {
    final changes = <String>[];
    final sub = bus.on<RemoteStatusChanged>().listen(
      (e) => changes.add(e.topic),
    );
    final a = await detect();
    expect((await submit(a.id)).error, 'terms_required');
    expect((await program('yes')).ok, isFalse);
    expect(sent, isEmpty);
    changes.clear();
    expect((await program(true)).ok, isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(changes, contains('wakeword-activations'));
    expect((await submit(a.id)).ok, isTrue);
    expect(sent, hasLength(1));
    // The recording goes out once.
    expect((await submit(a.id)).ok, isTrue);
    expect(sent, hasLength(1));
    Future<Map<Object?, Object?>> list() async =>
        (await commands.execute('getWakeWordActivations', const {})).data
            as Map;
    final data = await list();
    expect(data['inProgram'], isTrue);
    final row = (data['activations'] as List).single as Map;
    expect(row['submitted'], isTrue);
    expect(row['canSubmit'], isTrue);
    expect(row['word'], [2000 / 3000, 2900 / 3000]);
    expect(row.containsKey('context'), isFalse);

    // Leaving stops submissions, also after a restart.
    expect((await program(false)).ok, isTrue);
    expect((await list())['inProgram'], isFalse);
    final b = await detect();
    expect((await submit(b.id)).error, 'terms_required');
    expect(settings.internal('wake_submission_terms'), isEmpty);
    await sub.cancel();
  });

  test('accepting the first terms is not joining', () async {
    await settings.setInternal('wake_submission_terms', '1');
    expect(wakeWord.inProgram.value, isFalse);
    await program(true);
    expect(
      settings.internal('wake_submission_terms'),
      '${WakeSubmitter.termsVersion}',
    );
  });

  test('joining turns on diagnostics and leaving keeps them on', () async {
    await settings.set(defs.wakeWordDiagnostics, false);
    await program(true);
    expect(settings.get(defs.wakeWordDiagnostics), isTrue);
    await program(false);
    expect(settings.get(defs.wakeWordDiagnostics), isTrue);
    // Turned off by hand, it stays off for a kiosk that only leaves.
    await program(true);
    await settings.set(defs.wakeWordDiagnostics, false);
    await program(false);
    expect(settings.get(defs.wakeWordDiagnostics), isFalse);
  });

  test('the levels of a clip follow its loudness', () {
    final pcm = ByteData(3200);
    for (var i = 800; i < 1600; i++) {
      pcm.setInt16(i * 2, i.isEven ? 10000 : -10000, Endian.little);
    }
    final levels = pcm16Outline(pcm16Wav(pcm.buffer.asUint8List()), 4);
    expect(levels, [0, 0, 1, 1]);
    expect(pcm16Outline(Uint8List(0), 4), [0, 0, 0, 0]);
  });

  test('a report holds the recording, its details and no names', () async {
    await program(true);
    final a = await detect();
    await submit(a.id);
    final r = sent.single;
    final dump = Platform.environment['KS_SUBMISSION_DUMP'];
    if (dump != null) File(dump).writeAsStringSync(jsonEncode(r));
    expect(r['engine'], 'ks_wake');
    expect(r['kind'], 'activation');
    expect(r['wake_word'], 'Okay Nabu');
    expect(r['terms'], WakeSubmitter.termsVersion);
    expect(r['kiosk_id'], matches(RegExp(r'^[0-9a-f]{16}$')));
    expect(r['recorded_on'], matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    expect(r['model'], containsPair('sha256', _sha * 32));
    final detection = r['detection'] as Map;
    expect(detection['score'], 0.91);
    // The clip is samples 52000 to 100000.
    expect(detection['word_start_ms'], 2000);
    expect(detection['word_end_ms'], 2900);
    final audio = r['audio'] as Map;
    expect(audio['echo_canceller'], 'ks_aec');
    expect(audio['volume'], 40);
    expect(audio['mic_type'], 'automatic');
    final device = r['device'] as Map;
    expect(device['model'], 'Lenovo TB-X606F');
    expect(device['abi'], 'arm64-v8a');
    expect(base64Decode(r['audio_wav'] as String).length, 44 + 96000);
    final text = jsonEncode(r);
    for (final private in ["Jo's kitchen", '192.168.1.20', 'a1b2c3']) {
      expect(text, isNot(contains(private)));
    }
  });

  test('a kiosk keeps its id, which no exported configuration has', () async {
    await program(true);
    final first = await detect();
    await submit(first.id);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final second = await detect();
    expect(second.id, isNot(first.id));
    await submit(second.id);
    expect(sent, hasLength(2));
    expect(sent[1]['kiosk_id'], sent[0]['kiosk_id']);
    expect(
      jsonEncode(settings.export()),
      isNot(contains('${sent[0]['kiosk_id']}')),
    );
    expect(WakeSubmitter.newKioskId(), isNot(WakeSubmitter.newKioskId()));
  });

  test('a failure says why and the recording can go out again', () async {
    await program(true);
    final a = await detect();
    for (final (reply, code) in <(Future<http.Response> Function(), String)>[
      (() async => throw const SocketException('down'), 'unreachable'),
      (() async => throw http.ClientException('reset'), 'unreachable'),
      (() async => http.Response('', 502), 'unreachable'),
      (() async => http.Response('', 429), 'too_many'),
      (() async => http.Response('', 503), 'too_many'),
      (() async => http.Response('', 400), 'refused'),
    ]) {
      answer = reply;
      expect((await submit(a.id)).error, code);
      expect(wakeWord.diagnostics.activations.single.submitted, isFalse);
    }
    answer = () async => http.Response('{}', 200);
    expect((await submit(a.id)).ok, isTrue);
    expect((await submit('nope')).error, 'recording_gone');
  });

  test('another engine\'s recording is refused', () async {
    await settings.set(defs.wakeWordDiagnostics, true);
    await wakeWord.diagnostics.record(
      wakeWord: 'Okay Nabu',
      engine: 'microWakeWord',
      pcm: Uint8List(3200),
      detection: const {'score': 0.9, 'threshold': 0.6},
    );
    final a = wakeWord.diagnostics.activations.single;
    expect(a.canSubmit, isFalse);
    await program(true);
    expect((await submit(a.id)).error, 'not_ks_wake');
    expect(sent, isEmpty);
  });

  Widget app(Widget child) => MaterialApp(
    theme: buildTheme(Brightness.light),
    locale: const Locale('en'),
    supportedLocales: const [Locale('en')],
    localizationsDelegates: appLocalizationsDelegates,
    home: Scaffold(body: child),
  );

  testWidgets('the banner and its dialogs fit every screen', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final size in const [
      Size(1280, 800),
      Size(960, 480),
      Size(360, 640),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(app(const WakeProgramTermsDialog()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'terms at $size');
      expect(find.text('Accept and join').hitTestable(), findsOneWidget);
      for (final joined in [false, true]) {
        await tester.runAsync(() => wakeWord.setInProgram(joined));
        for (final diagnosticsOn in [true, false]) {
          // The pane beside the settings rail, or the whole phone.
          final pane = size.width >= 720 ? size.width * .6 : size.width;
          await tester.pumpWidget(
            app(
              Align(
                alignment: Alignment.topRight,
                child: SizedBox(
                  width: pane - 40,
                  child: WakeProgramBanner(
                    wakeWord: wakeWord,
                    diagnosticsOn: diagnosticsOn,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'banner at $size');
          expect(
            find.text(joined ? 'Leave' : 'Join').hitTestable(),
            findsOneWidget,
          );
          expect(
            find.textContaining('Turn on wake word diagnostics'),
            joined && !diagnosticsOn ? findsOneWidget : findsNothing,
          );
        }
      }
    }
  });

  testWidgets('join, submit, leave', (tester) async {
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await detect();
      await wakeWord.diagnostics.record(
        wakeWord: 'Alexa',
        engine: 'microWakeWord',
        pcm: Uint8List(3200),
        nearMiss: true,
      );
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1000);
    await tester.pumpWidget(
      app(
        ListView(
          children: [
            WakeProgramBanner(wakeWord: wakeWord, diagnosticsOn: true),
            WakeDiagnosticsLists(container: _Container(wakeWord)),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final button = find.ancestor(
      of: find.byTooltip('Submit to improve KS-Wake'),
      matching: find.byType(IconButton),
    );
    expect(button, findsNothing);

    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('remain the property of the author'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(wakeWord.inProgram.value, isFalse);
    expect(button, findsNothing);

    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accept and join'));
    await tester.pumpAndSettle();
    expect(wakeWord.inProgram.value, isTrue);
    expect(find.text('Joined'), findsOneWidget);
    expect(button, findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byTooltip('Only KS-Wake recordings can be submitted.'),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
    );

    // The instructions, not the terms, every time.
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Do not submit correct detections'), findsOneWidget);
    expect(find.textContaining('remain the property'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Submit'));
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await Future<void>.delayed(const Duration(milliseconds: 5));
        if (find.byTooltip('Submitted').evaluate().isNotEmpty) break;
      }
    });
    await tester.pump(const Duration(milliseconds: 300));
    expect(sent, hasLength(1));
    expect(find.byTooltip('Submitted'), findsOneWidget);
    expect(find.text('Recording submitted'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(find.text('Join'), findsOneWidget);
    expect(find.byTooltip('Submitted'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _Container implements AppContainer {
  _Container(this.wakeWord);

  @override
  final WakeWordManager wakeWord;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
