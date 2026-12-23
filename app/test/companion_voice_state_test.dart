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
import 'package:kiosk_satellite/managers/voice/assist_view.dart';
import 'package:kiosk_satellite/managers/voice/voice_manager.dart';
import 'package:kiosk_satellite/managers/wake_word/wake_word_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The state of the turn a companion screen shows, which plugins follow
/// (issue #2112). The kiosk's own state stays idle.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory support;
  late EventBus bus;
  late CommandRegistry commands;
  late SettingsManager settings;
  late VoiceManager voice;

  setUp(() async {
    support = await Directory.systemTemp.createTemp('ks_companion_state');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => support.path,
        );
    SharedPreferences.setMockInitialValues({});
    bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    voice = VoiceManager(
      bus,
      commands,
      log,
      settings,
      BtProxyManager(bus, commands, log, settings),
      WakeWordManager(bus, commands, log, settings),
    );
    await voice.init();
  });

  tearDown(() async {
    await voice.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await support.delete(recursive: true);
  });

  test('follows the turn on screen, and only there', () async {
    final own = <String>[];
    final sub = bus.on<VoiceSatelliteStateChanged>().listen(
      (e) => own.add(e.state),
    );
    addTearDown(sub.cancel);
    expect(voice.companionState, null);
    await settings.set(defs.voiceEnabled, true);
    expect(voice.companionState, null);
    await settings.set(defs.voiceCompanionMode, true);
    expect(voice.companionState, 'idle');

    for (final (phase, state) in [
      (AssistPhase.listening, 'listening'),
      (AssistPhase.thinking, 'processing'),
      (AssistPhase.speaking, 'responding'),
      (AssistPhase.announcement, 'responding'),
    ]) {
      voice.showCompanion(AssistView(phase: phase));
      expect(voice.companionState, state);
    }
    // The answer left on screen after its turn is over.
    voice.showCompanion(
      const AssistView(phase: AssistPhase.speaking, lingering: true),
    );
    expect(voice.companionState, 'idle');
    voice.showCompanion(AssistView.hidden);
    expect(voice.companionState, 'idle');

    // The sensor, the lights and the broadcasts heard none of it.
    await Future<void>.delayed(Duration.zero);
    expect(own, isEmpty);
    expect(voice.describe()['state'], 'idle');
  });

  test('a preview on a companion screen is no turn', () async {
    await settings.set(defs.voiceEnabled, true);
    await settings.set(defs.voiceCompanionMode, true);
    // The switch to a companion screen ends what is on screen.
    await Future<void>.delayed(Duration.zero);
    final result = await commands.execute('voicePreview', {'seconds': 1});
    expect(result.ok, true);
    expect(voice.view.value.visible, true);
    expect(voice.companionState, 'idle');
  });
}
