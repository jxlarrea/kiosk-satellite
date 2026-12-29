import 'dart:async';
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
import 'package:kiosk_satellite/managers/voice/ha_socket.dart';
import 'package:kiosk_satellite/managers/voice/realtime/openai_realtime_backend.dart';
import 'package:kiosk_satellite/managers/voice/realtime/realtime_backend.dart';
import 'package:kiosk_satellite/managers/voice/realtime/realtime_player.dart';
import 'package:kiosk_satellite/managers/voice/realtime/realtime_speech.dart';
import 'package:kiosk_satellite/managers/voice/voice_manager.dart';
import 'package:kiosk_satellite/managers/wake_word/wake_word_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRealtimeBackend implements RealtimeBackend {
  final controller = StreamController<RealtimeEvent>.broadcast();
  final spoken = <String>[];
  RealtimeStart? started;
  bool closed = false;
  bool autoReady = true;

  @override
  RealtimeCapabilities get capabilities =>
      const RealtimeCapabilities(inputRate: 24000, outputRate: 24000);

  @override
  Stream<RealtimeEvent> get events => controller.stream;

  @override
  Future<void> start(RealtimeStart start) async {
    started = start;
    if (autoReady) {
      scheduleMicrotask(() {
        if (!closed) controller.add(const RealtimeReady());
      });
    }
  }

  @override
  void speak(String line) => spoken.add(line);

  @override
  void sendAudio(Uint8List pcm) {}
  @override
  void interrupted(String itemId, int playedMs) {}
  @override
  void userTurn({required bool keep}) {}
  @override
  void endTurn() {}
  @override
  void autoTurns() {}
  @override
  void speaker(String name) {}

  @override
  Future<void> close() async {
    closed = true;
  }
}

class _FakeRealtimePlayer implements RealtimePlayerPort {
  bool canOpen = true;
  bool started = false;
  bool flushed = false;
  bool stopped = false;
  int writtenFrames = 0;
  int playedFrames = 0;
  bool autoAdvance = true;

  @override
  Future<bool> start(int sampleRate) async {
    if (!canOpen) return false;
    started = true;
    return true;
  }

  @override
  void write(Uint8List pcm) {
    writtenFrames += pcm.length ~/ 2;
    if (autoAdvance) playedFrames = writtenFrames;
  }

  @override
  Future<int> flush() async {
    flushed = true;
    return playedFrames;
  }

  @override
  Future<int> played() async => playedFrames;

  @override
  Future<void> stop() async {
    stopped = true;
  }
}

class _FakeHaSocket extends HaSocket {
  _FakeHaSocket() : super(baseUrl: () => 'http://ha.test', token: () => 'tok');

  Map<String, Object?> Function(Map<String, Object?> message)? onRequest;
  Map<String, Object?> pipelinesResponse = {
    'preferred_pipeline': 'p1',
    'pipelines': [
      {
        'id': 'p1',
        'name': 'Primary Assist',
        'tts_engine': 'tts.piper',
        'tts_language': 'en-US',
        'tts_voice': 'en_US-lessac-medium',
      },
      {
        'id': 'p2',
        'name': 'Jarvis Assist',
        'tts_engine': 'tts.piper',
        'tts_language': 'en-GB',
        'tts_voice': 'en_GB-alan-medium',
      },
    ],
  };

  @override
  bool get connected => true;

  @override
  Future<Object?> request(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (onRequest != null) return onRequest!(message);
    switch (message['type']) {
      case 'assist_pipeline/pipeline/list':
        return pipelinesResponse;
      case 'config/entity_registry/list':
        return [
          {
            'platform': 'esphome',
            'unique_id': 'aa:bb:cc:dd:ee:ff-pipeline',
            'entity_id': 'select.kiosk_assistant',
          },
          {
            'platform': 'esphome',
            'unique_id': 'aa:bb:cc:dd:ee:ff-pipeline_2',
            'entity_id': 'select.kiosk_assistant_2',
          },
        ];
      case 'get_states':
        return [
          {
            'entity_id': 'select.kiosk_assistant',
            'state': 'Primary Assist',
            'attributes': {
              'options': ['preferred', 'Primary Assist', 'Jarvis Assist'],
            },
          },
          {
            'entity_id': 'select.kiosk_assistant_2',
            'state': 'Jarvis Assist',
            'attributes': {
              'options': ['preferred', 'Primary Assist', 'Jarvis Assist'],
            },
          },
        ];
      default:
        return const {};
    }
  }

  @override
  Future<void> close() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RealtimeSpeechRunner', () {
    test('speaks verbatim without persona instructions and drains playback', () async {
      final base = const RealtimeConfig(
        provider: RealtimeProvider.gemini,
        apiKey: 'secret',
        voice: 'Aoede',
        instructions: 'Talk like a pirate',
        reasoning: 'high',
        search: true,
        proactive: true,
        semanticVad: true,
      );
      final stripped = realtimeAnnouncementConfig(base);
      expect(stripped.voice, 'Aoede');
      expect(stripped.instructions, realtimeAnnouncementInstructions);
      expect(stripped.reasoning, '');
      expect(stripped.search, false);
      expect(stripped.proactive, false);
      expect(stripped.semanticVad, false);

      final backend = _FakeRealtimeBackend();
      final player = _FakeRealtimePlayer()..autoAdvance = false;
      var speakingCount = 0;
      final runner = RealtimeSpeechRunner(
        backendFactory: () => backend,
        player: player,
        text: '  Reminder: take out the recycling.  ',
        language: 'en',
        onSpeaking: () => speakingCount++,
        pollInterval: const Duration(milliseconds: 10),
      );

      final future = runner.run();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(backend.spoken, ['Reminder: take out the recycling.']);

      // Send 16000 bytes (8000 samples > 7200 sample 300 ms prebuffer at 24 kHz).
      backend.controller.add(RealtimeAudio('item_1', Uint8List(16000)));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(speakingCount, 1);
      expect(player.writtenFrames, 8000);

      backend.controller.add(const RealtimeResponseDone());
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(backend.closed, true);

      player.playedFrames = 8000;
      final result = await future;
      expect(result.outcome, RealtimeSpeechOutcome.done);
      expect(player.stopped, true);
    });

    test('supports cancellation while connecting and mid-playback', () async {
      final backend = _FakeRealtimeBackend()..autoReady = false;
      final player = _FakeRealtimePlayer();
      final runner = RealtimeSpeechRunner(
        backendFactory: () => backend,
        player: player,
        text: 'Cancel me',
      );
      final future = runner.run();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await runner.cancel();
      final result = await future;
      expect(result.outcome, RealtimeSpeechOutcome.canceled);
      expect(player.flushed, true);
      expect(player.stopped, true);
      expect(backend.closed, true);
    });

    test('reports sanitized errors on empty audio or closed socket', () async {
      final emptyBackend = _FakeRealtimeBackend();
      final emptyFuture = RealtimeSpeechRunner(
        backendFactory: () => emptyBackend,
        player: _FakeRealtimePlayer(),
        text: 'Nothing comes back',
      ).run();
      await Future<void>.delayed(const Duration(milliseconds: 15));
      emptyBackend.controller.add(const RealtimeResponseDone());
      final emptyRes = await emptyFuture;
      expect(emptyRes.outcome, RealtimeSpeechOutcome.error);
      expect(emptyRes.error, 'The assistant returned no audio');

      final closedBackend = _FakeRealtimeBackend();
      final closedFuture = RealtimeSpeechRunner(
        backendFactory: () => closedBackend,
        player: _FakeRealtimePlayer(),
        text: 'Drops early',
      ).run();
      await Future<void>.delayed(const Duration(milliseconds: 15));
      closedBackend.controller.add(
        const RealtimeClosed(error: 'wss://secret-token@host failed'),
      );
      final closedRes = await closedFuture;
      expect(closedRes.outcome, RealtimeSpeechOutcome.error);
      expect(closedRes.error, 'The assistant connection failed');
    });
  });

  group('VoiceManager plugin speech and profile (issue #2189)', () {
    late Directory support;
    late EventBus bus;
    late CommandRegistry commands;
    late SettingsManager settings;
    late VoiceManager voice;
    late _FakeHaSocket haSocket;
    late List<PluginSpeechChanged> speechEvents;
    late List<VoiceInteractionChanged> holds;
    late List<String> stoppedSounds;
    int playSeq = 0;

    setUp(() async {
      final base = Directory('/mnt/dev/scratchpad-gemini/kiosk-satellite');
      if (!base.existsSync()) base.createSync(recursive: true);
      support = await base.createTemp('ks_plugin_speech_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => support.path,
          );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('kiosk_satellite/bluetooth_proxy'),
            (call) async => call.method == 'identityMac'
                ? 'AA:BB:CC:DD:EE:FF'
                : null,
          );
      SharedPreferences.setMockInitialValues({});
      bus = EventBus();
      final log = Logger();
      commands = CommandRegistry(log);
      speechEvents = [];
      holds = [];
      stoppedSounds = [];
      playSeq = 0;
      bus.on<PluginSpeechChanged>().listen(speechEvents.add);
      bus.on<VoiceInteractionChanged>().listen(holds.add);
      commands
        ..register(
          Command(
            name: 'playSound',
            description: 'mock playSound',
            handler: (p) async =>
                CommandResult.ok({'id': 'snd_${++playSeq}'}),
          ),
        )
        ..register(
          Command(
            name: 'stopSound',
            description: 'mock stopSound',
            handler: (p) async {
              stoppedSounds.add('${p['id']}');
              return const CommandResult.ok();
            },
          ),
        )
        ..register(
          Command(
            name: 'playVoiceChime',
            description: 'mock chime',
            handler: (p) async =>
                CommandResult.ok({'id': 'chime_${++playSeq}', 'duration': 0.1}),
          ),
        );

      settings = SettingsManager(bus, commands, log);
      await settings.init();
      await settings.set(defs.voiceEnabled, true);
      await settings.set(defs.haUrl, 'http://ha.test');
      await settings.set(defs.haToken, 'secret-ha-token');

      haSocket = _FakeHaSocket();
      voice = VoiceManager(
        bus,
        commands,
        log,
        settings,
        BtProxyManager(bus, commands, log, settings),
        WakeWordManager(bus, commands, log, settings),
        haSocket: haSocket,
      );
      await voice.init();
    });

    tearDown(() async {
      await voice.dispose();
      await bus.dispose();
      for (final ch in [
        'plugins.flutter.io/path_provider',
        'kiosk_satellite/bluetooth_proxy',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(ch), null);
      }
      if (support.existsSync()) await support.delete(recursive: true);
    });

    test('speaks through the configured realtime assistant and ducks music without waking the display', () async {
      const gemini = RealtimeProvider.gemini;
      await settings.set(defs.voiceRealtimeGeminiApiKey, 'key');
      await settings.set(defs.voiceRealtimeGeminiVoice, 'Kore');
      await settings.set(
        defs.voiceRealtimeGeminiValidated,
        voice.realtimeSignature(gemini),
      );
      await settings.set(defs.voiceEngine1, 'gemini');

      RealtimeConfig? usedConfig;
      final backend = _FakeRealtimeBackend();
      final player = _FakeRealtimePlayer()..autoAdvance = false;
      voice.pluginSpeechBackendOverride = (cfg) {
        usedConfig = cfg;
        return backend;
      };
      voice.pluginSpeechPlayerOverride = () => player;

      final started = await voice.speakPlugin(
        owner: 'jarvis:s1',
        text: 'Organic waste tomorrow',
        assistant: 1,
      );
      expect(started.ok, true);
      expect(started.data, {'id': 'speech_1', 'assistant': 1});

      // Concurrent speak while one is running fails with voice is busy.
      final second = await voice.speakPlugin(
        owner: 'other:s2',
        text: 'Wait your turn',
      );
      expect(second.ok, false);
      expect(second.error, 'voice is busy');

      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(usedConfig?.voice, 'Kore');
      expect(backend.spoken, ['Organic waste tomorrow']);
      expect(
        holds.any(
          (h) =>
              h.active &&
              h.reason == VoiceInteractionChanged.pluginSpeechReason,
        ),
        true,
      );

      backend.controller.add(RealtimeAudio('a1', Uint8List(16000)));
      await Future<void>.delayed(const Duration(milliseconds: 15));
      expect(speechEvents.map((e) => e.state), ['speaking']);

      player.playedFrames = 8000;
      backend.controller.add(const RealtimeResponseDone());
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(speechEvents.map((e) => e.state), ['speaking', 'done']);
      expect(
        holds.last.active == false &&
            holds.last.reason == VoiceInteractionChanged.pluginSpeechReason,
        true,
      );
    });

    test('resolves Assistant 2 Assist pipeline TTS and supports cancellation', () async {
      await settings.set(defs.voiceHaPipeline2, 'Jarvis Assist');
      String? capturedEngine;
      String? capturedLanguage;
      String? capturedVoice;
      voice.pluginHaSpeakUrlOverride = ({
        required base,
        required token,
        required engine,
        required message,
        language = '',
        voice = '',
      }) async {
        capturedEngine = engine;
        capturedLanguage = language;
        capturedVoice = voice;
        return 'http://ha.test/api/tts_proxy/clip.mp3';
      };

      final started = await voice.speakPlugin(
        owner: 'jarvis:s1',
        text: 'Step two ready',
        assistant: 2,
      );
      expect(started.ok, true);
      expect(started.data, {'id': 'speech_1', 'assistant': 2});

      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(capturedEngine, 'tts.piper');
      expect(capturedLanguage, 'en-GB');
      expect(capturedVoice, 'en_GB-alan-medium');
      expect(speechEvents.map((e) => e.state), ['speaking']);

      // Another plugin cannot cancel jarvis:s1's speech.
      expect(voice.cancelPluginSpeech('other:s2', id: 'speech_1'), false);
      expect(voice.cancelPluginSpeech('jarvis:s1', id: 'speech_1'), true);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(stoppedSounds, ['snd_1']);
      expect(speechEvents.map((e) => e.state), ['speaking', 'canceled']);
    });

    test('refuses speech when off, during an alarm ring or in a call, and cancels if one starts', () async {
      bus.publish(const AlarmStateChanged({'phase': 'ringing'}));
      await Future<void>.delayed(Duration.zero);
      final duringAlarm = await voice.speakPlugin(
        owner: 'jarvis:s1',
        text: 'Blocked',
      );
      expect(duringAlarm.ok, false);
      expect(duringAlarm.error, 'an alarm is ringing');
      bus.publish(const AlarmStateChanged({'phase': 'idle'}));

      bus.publish(const IntercomStateChanged({'state': 'in_call'}));
      await Future<void>.delayed(Duration.zero);
      final duringCall = await voice.speakPlugin(
        owner: 'jarvis:s1',
        text: 'Blocked',
      );
      expect(duringCall.ok, false);
      expect(duringCall.error, 'in a call');
      bus.publish(const IntercomStateChanged({'state': 'idle'}));
      await Future<void>.delayed(Duration.zero);

      voice.pluginHaSpeakUrlOverride = ({
        required base,
        required token,
        required engine,
        required message,
        language = '',
        voice = '',
      }) async => 'http://ha.test/api/tts_proxy/clip.mp3';

      final running = await voice.speakPlugin(
        owner: 'jarvis:s1',
        text: 'Interrupted by incoming call',
      );
      expect(running.ok, true);
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(speechEvents.single.state, 'speaking');

      bus.publish(const IntercomStateChanged({'state': 'ringing'}));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(speechEvents.last.state, 'canceled');
    });
  });
}
