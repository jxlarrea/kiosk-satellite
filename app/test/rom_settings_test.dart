import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/core/rom_profile.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/echo_image_settings.dart';
import 'package:kiosk_satellite/managers/settings/rom_settings.dart';
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const romChannel = MethodChannel('kiosk_satellite/rom');

  late EventBus bus;
  late Logger log;
  late SettingsManager settings;
  RomSettings? romSettings;
  late Map<String, Object?> privacyReply;

  setUp(() {
    RomChannel.resetForTests();
    privacyReply = {
      'micMuted': false,
      'micHardwareLocked': false,
      'cameraBlocked': false,
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(romChannel, (call) async {
          switch (call.method) {
            case 'privacyState':
              return privacyReply;
            case 'profile':
              return null;
          }
          return null;
        });
  });

  tearDown(() async {
    await romSettings?.dispose();
    romSettings = null;
    RomChannel.resetForTests();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(romChannel, null);
    defs.deviceHiddenKeys.clear();
    defs.devicePinnedKeys.clear();
    EchoImageSettings.micGainBaseDb = 0;
  });

  Future<void> boot(
    Map<String, Object> prefs,
    RomProfileData profile,
  ) async {
    SharedPreferences.setMockInitialValues(prefs);
    bus = EventBus();
    log = Logger();
    settings = SettingsManager(bus, CommandRegistry(log), log);
    await settings.init();
    romSettings = RomSettings(
      settings,
      bus,
      log,
      profileReader: () async => profile,
    );
    await romSettings!.applyDefaults();
    await romSettings!.init();
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('blocks credential and security keys in defaults, pins and hidden', () {
    for (final blocked in [
      'ha.url',
      'ha.token',
      'remote.password',
      'remote.enabled',
      'kiosk.pin',
      'lockdown.pin',
      'sendspin.ma_url',
      'sendspin.ma_token',
      'immich.url',
      'immich.api_key',
      'ground_control.url',
      'ground_control.api_key',
      'update.source',
      'update.custom_url',
      'users.enabled',
      'tls.cert',
      'fleet.leader_url',
      'nonexistent.setting',
    ]) {
      expect(RomSettings.isAllowedKey(blocked), isFalse, reason: blocked);
    }
    expect(RomSettings.isAllowedKey(defs.esphomeRealMac.key), isTrue);
    expect(RomSettings.isAllowedKey(defs.homeLauncherEnabled.key), isTrue);
    expect(RomSettings.isAllowedKey(defs.micCaptureMode.key), isTrue);
  });

  test('applies allowed defaults once on a fresh install only', () async {
    const profile = RomProfileData(
      present: true,
      id: 'thinksmart',
      defaults: {
        'esphome.real_mac': true,
        'home.enabled': true,
        'audio.media_volume': 75,
        'remote.password': 'hacked',
        'ha.token': 'stolen',
      },
    );

    await boot({}, profile);
    expect(settings.get(defs.esphomeRealMac), isTrue);
    expect(settings.get(defs.homeLauncherEnabled), isTrue);
    expect(settings.get(defs.mediaVolume), 75);
    expect(settings.get(defs.remotePassword), isEmpty);
    expect(settings.get(defs.haToken), isEmpty);
    expect(
      settings.internal('${RomSettings.defaultsMarkerPrefix}thinksmart'),
      '1',
    );

    // When a user changes a default, a later restart keeps the user's choice.
    await settings.set(defs.homeLauncherEnabled, false);
    await romSettings!.dispose();
    settings = SettingsManager(bus, CommandRegistry(log), log);
    await settings.init();
    romSettings = RomSettings(
      settings,
      bus,
      log,
      profileReader: () async => profile,
    );
    await romSettings!.applyDefaults();
    expect(settings.get(defs.homeLauncherEnabled), isFalse);
  });

  test('does not apply defaults onto an existing installation', () async {
    const profile = RomProfileData(
      present: true,
      id: 'thinksmart',
      defaults: {'home.enabled': true},
    );
    await boot({'ks.ha.url': 'http://homeassistant.local:8123'}, profile);
    expect(settings.firstRun, isFalse);
    expect(settings.get(defs.homeLauncherEnabled), isFalse);
  });

  test('applies equalizer preset once when untouched and respects edits', () async {
    const profile = RomProfileData(
      present: true,
      id: 'wallpanel',
      equalizerPreset: {
        'audio.equalizer_enabled': true,
        'audio.equalizer_bass': 3,
        'audio.equalizer_treble': -2,
      },
    );

    await boot({}, profile);
    expect(settings.get(defs.equalizerEnabled), isTrue);
    expect(settings.get(defs.equalizerBand1), 3);
    expect(settings.get(defs.equalizerBand5), -2);

    // When a user flattens and turns off the equalizer, the next start leaves it off.
    await settings.set(defs.equalizerEnabled, false);
    await settings.set(defs.equalizerBand1, 0);
    await settings.set(defs.equalizerBand5, 0);
    await romSettings!.dispose();
    romSettings = RomSettings(
      settings,
      bus,
      log,
      profileReader: () async => profile,
    );
    await romSettings!.init();
    expect(settings.get(defs.equalizerEnabled), isFalse);
  });

  test('sets micBaseGainDb and resets user micGainDb to 0 once', () async {
    const profile = RomProfileData(
      present: true,
      id: 'thinksmart',
      hardware: RomHardwareInfo(micBaseGainDb: 14),
    );
    await boot({'ks.audio.mic_gain_db': 6}, profile);
    expect(EchoImageSettings.micGainBaseDb, 14);
    expect(settings.get(defs.micGainDb), 0);

    await settings.set(defs.micGainDb, 4);
    await romSettings!.dispose();
    romSettings = RomSettings(
      settings,
      bus,
      log,
      profileReader: () async => profile,
    );
    await romSettings!.init();
    expect(settings.get(defs.micGainDb), 4);
  });

  test('hides Battery Saver Mode and pins it off when hasBattery is false', () async {
    const profile = RomProfileData(
      present: true,
      id: 'mains-panel',
      hardware: RomHardwareInfo(hasBattery: false),
      hidden: ['audio.mic_capture_format', 'remote.password'],
      pinned: {'audio.mic_capture_mode': 'mic'},
    );

    await boot({'ks.battery_saver.enabled': true}, profile);
    expect(defs.deviceHiddenKeys, contains(defs.batterySaverEnabled.key));
    expect(defs.deviceHiddenKeys, contains(defs.micCaptureFormat.key));
    expect(defs.deviceHiddenKeys, isNot(contains(defs.remotePassword.key)));
    expect(defs.devicePinnedKeys, contains(defs.batterySaverEnabled.key));
    expect(defs.devicePinnedKeys, contains(defs.micCaptureMode.key));
    expect(settings.get(defs.batterySaverEnabled), isFalse);
    expect(settings.get(defs.micCaptureMode), 'mic');

    // Trying to change a pinned setting reverts it immediately.
    await settings.set(defs.micCaptureMode, 'voice_communication');
    await settings.set(defs.batterySaverEnabled, true);
    await settle();
    expect(settings.get(defs.micCaptureMode), 'mic');
    expect(settings.get(defs.batterySaverEnabled), isFalse);
  });

  test('locks voiceMute on while a hardware privacy switch is muted', () async {
    privacyReply = {
      'micMuted': true,
      'micHardwareLocked': true,
      'cameraBlocked': false,
    };
    const profile = RomProfileData(present: true, id: 'privacy-panel');

    await boot({}, profile);
    expect(settings.get(defs.voiceMute), isTrue);

    // Software unmute is reverted while the physical switch stays locked.
    await settings.set(defs.voiceMute, false);
    await settle();
    expect(settings.get(defs.voiceMute), isTrue);

    // Flipping the physical switch back to unmuted lets software unmute stick.
    RomChannel.privacy.value = const RomPrivacyInfo(
      micMuted: false,
      micHardwareLocked: false,
    );
    await settle();
    await settings.set(defs.voiceMute, false);
    await settle();
    expect(settings.get(defs.voiceMute), isFalse);
  });
}
