import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/audio/mic_hub.dart';
import 'package:kiosk_satellite/managers/battery_saver/battery_saver_state.dart';
import 'package:kiosk_satellite/managers/plugins/plugin_microphone.dart';
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final hub = MicHub.instance;
  late StreamController<Uint8List>? native;
  late int opens;
  late bool granted;
  late bool initialMuted;
  late EventBus bus;
  late SettingsManager settings;
  late PluginMicrophone microphone;
  late List<Map<String, Object?>> closed;
  late List<bool> pausedSent;

  Future<void> pump() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<void> build({bool permission = true, bool muted = false}) async {
    native = null;
    opens = 0;
    granted = permission;
    initialMuted = muted;
    await hub.setBrowserCapturing(false);
    hub.opener = () {
      opens++;
      final c = StreamController<Uint8List>(onCancel: () => native = null);
      native = c;
      return c.stream;
    };
    SharedPreferences.setMockInitialValues(const {});
    bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    commands.register(
      Command(
        name: 'getWakeWordState',
        description: 'stub',
        handler: (_) async => CommandResult.ok({'muted': initialMuted}),
      ),
    );
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    closed = [];
    pausedSent = [];
    microphone = PluginMicrophone(
      bus: bus,
      commands: commands,
      settings: settings,
      log: log,
      hub: hub,
      permitted: () async => granted,
    )
      ..notifyClosed = closed.add
      ..notifyPaused = (args) => pausedSent.add(args['paused'] as bool);
    await microphone.init();
    await pump();
  }

  tearDown(() async {
    await microphone.dispose();
    await hub.setBrowserCapturing(false);
    await pump();
  });

  Map<String, Object?> claim(
    int number, {
    String id = 'tone-detector',
    String session = 's1',
    bool passive = false,
    bool hasMicrophone = true,
  }) => {
    'id': id,
    'session': session,
    'claim': number,
    'passive': passive,
    'hasMicrophone': hasMicrophone,
  };

  test('active claims share one MicHub hold and release when the last closes', () async {
    await build();
    expect(pausedSent, [false]);
    expect(hub.capturing, isFalse);

    expect(await microphone.open(claim(1, id: 'plugin-a')), isNull);
    await pump();
    expect(hub.capturing, isTrue);
    expect(opens, 1);

    // A second plugin listens alongside the first without reopening capture.
    expect(await microphone.open(claim(2, id: 'plugin-b')), isNull);
    await pump();
    expect(hub.capturing, isTrue);
    expect(opens, 1);

    // Replacing a plugin's own claim keeps the shared capture open.
    expect(await microphone.open(claim(3, id: 'plugin-a')), isNull);
    await pump();
    expect(hub.capturing, isTrue);
    expect(opens, 1);

    // Stale close numbers are ignored.
    microphone.close({'id': 'plugin-a', 'session': 's1', 'claim': 1});
    await pump();
    expect(hub.capturing, isTrue);

    microphone.close({'id': 'plugin-a', 'session': 's1', 'claim': 3});
    await pump();
    expect(hub.capturing, isTrue, reason: 'plugin-b still holds the microphone');

    microphone.close({'id': 'plugin-b', 'session': 's1', 'claim': 2});
    await pump();
    expect(hub.capturing, isFalse);
    expect(closed, isEmpty);
  });

  test('passive claims never open the microphone or ask for permission', () async {
    await build(permission: false);
    expect(await microphone.open(claim(1, passive: true)), isNull);
    await pump();
    expect(hub.capturing, isFalse);
    expect(opens, 0);

    // Switching the same plugin to an active claim checks permission.
    expect(await microphone.open(claim(2, passive: false)), 'permission');
    await pump();
    expect(hub.capturing, isFalse);
  });

  test('missing hardware and denied permission refuse the claim', () async {
    await build(permission: true);
    expect(
      await microphone.open(claim(1, hasMicrophone: false)),
      'no_microphone',
    );
    expect(hub.capturing, isFalse);

    await build(permission: false);
    expect(await microphone.open(claim(2)), 'permission');
    expect(hub.capturing, isFalse);
  });

  test(
    'wake mute, browser getUserMedia and battery saver pause and resume capture',
    () async {
      await build(muted: true);
      expect(pausedSent, [true]);
      expect(await microphone.open(claim(1)), isNull);
      await pump();
      expect(hub.capturing, isFalse, reason: 'muted satellite keeps mic closed');

      // Unmuting opens capture automatically.
      bus.publish(
        const WakeWordStateChanged(active: true, listening: false, muted: false),
      );
      await pump();
      expect(pausedSent.last, isFalse);
      expect(hub.capturing, isTrue);
      expect(opens, 1);

      // Browser getUserMedia pauses plugin delivery and yields the mic.
      await hub.setBrowserCapturing(true);
      await pump();
      expect(pausedSent.last, isTrue);
      expect(hub.capturing, isFalse);

      await hub.setBrowserCapturing(false);
      await pump();
      expect(pausedSent.last, isFalse);
      expect(hub.capturing, isTrue);
      expect(opens, 2);

      // Battery saver pausing background audio drops the hold too.
      const saved = BatterySaverState(
        enabled: true,
        audioLock: true,
        screenOn: false,
      );
      settings.batterySaverState = saved;
      bus.publish(const BatterySaverChanged(saved));
      await pump();
      expect(pausedSent.last, isTrue);
      expect(hub.capturing, isFalse);

      settings.batterySaverState = BatterySaverState.inactive;
      bus.publish(const BatterySaverChanged(BatterySaverState.inactive));
      await pump();
      expect(pausedSent.last, isFalse);
      expect(hub.capturing, isTrue);
      expect(opens, 3);
    },
  );

  test('capture errors end active claims and leave passive claims open', () async {
    await build();
    expect(await microphone.open(claim(1, id: 'active', passive: false)), isNull);
    expect(await microphone.open(claim(2, id: 'passive', passive: true)), isNull);
    await pump();
    expect(hub.capturing, isTrue);

    native!.addError(
      PlatformException(code: 'init', message: 'AudioRecord init failed'),
    );
    await pump();
    expect(closed, [
      {
        'id': 'active',
        'session': 's1',
        'claim': 1,
        'reason': 'microphone_failed',
      },
    ]);
    expect(hub.capturing, isFalse);

    // Permission revocation maps to the SDK permission reason.
    expect(await microphone.open(claim(3, id: 'active', passive: false)), isNull);
    await pump();
    native!.addError(
      PlatformException(code: 'permission', message: 'RECORD_AUDIO not granted'),
    );
    await pump();
    expect(closed.last['reason'], 'permission');
    expect(closed.last['claim'], 3);
  });
}
