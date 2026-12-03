import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/led/led_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// LED Control's master Brightness (issue #1688): every group's brightness
/// is a percentage of it, and a change from Home Assistant shows no preview.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('kiosk_satellite/leds');

  late CommandRegistry commands;
  late SettingsManager settings;
  late LedManager leds;

  /// The last frame painted, empty once the lights were cleared and null
  /// before anything was sent.
  List<int>? painted;
  bool dark() => painted == null || painted!.isEmpty;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    painted = null;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      switch (call.method) {
        case 'describe':
          return {'name': 'Test ring', 'pixels': 4};
        case 'frame':
          painted = [
            for (final c in (call.arguments as Map)['colors'] as List) c as int,
          ];
        case 'clear':
          painted = const [];
      }
      return null;
    });
    final bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    leds = LedManager(
      bus,
      commands,
      log,
      settings,
      ValueNotifier(false),
      ValueNotifier('STOPPED'),
    );
    await leds.init();
  });

  tearDown(() async {
    await leds.dispose();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<String?> scene() async =>
      ((await commands.execute('ledStatus', const {})).data as Map)['scene']
          as String?;

  test('every group shines at a percentage of the master', () async {
    await settings.set(defs.ledIdleEnabled, true);
    await settle();
    // White at the Idle group's 10%.
    expect(painted, List.filled(4, 0x1A1A1A));

    await settings.set(defs.ledBrightness, 50, source: 'remote admin');
    await settle();
    // The lights were already showing something: they take the new level
    // with no preview.
    expect(await scene(), 'idle');
    expect(painted, List.filled(4, 0x0D0D0D));
  });

  test('dark lights preview the master with the idle look', () async {
    await settle();
    expect(dark(), isTrue);
    await settings.set(defs.ledBrightness, 40);
    await settle();
    expect(await scene(), 'preview_brightness');
    expect(painted, List.filled(4, 0x0A0A0A));
  });

  test('a change from Home Assistant shows no preview', () async {
    await settle();
    await settings.set(defs.ledBrightness, 40, source: 'esphome');
    await settings.set(defs.ledVoiceBrightness, 50, source: 'esphome');
    await settle();
    expect(await scene(), isNull);
    expect(dark(), isTrue);
  });
}
