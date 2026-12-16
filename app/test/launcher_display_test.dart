import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/kiosk/kiosk_manager.dart';
import 'package:kiosk_satellite/managers/launcher/app_launcher_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Open apps in this display and Display per app (issue #1942): the App
/// Launcher's list of displays, the row that only shows with a second one,
/// the display saved by name, the display of each app and what launchApp
/// hands the platform.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('kiosk_satellite/background');
  const lockChannel = MethodChannel('kiosk_satellite/kiosk_lock');

  const builtIn = {
    'key': '',
    'name': 'Built-in Screen',
    'id': 0,
    'width': 2560,
    'height': 1600,
    'default': true,
  };
  const hdmi = {
    'key': 'HDMI Screen',
    'name': 'HDMI Screen',
    'id': 12,
    'width': 1920,
    'height': 1080,
    'default': false,
  };

  late EventBus bus;
  late CommandRegistry commands;
  late SettingsManager settings;
  AppLauncherManager? launcher;
  late List<Map<String, Object>> connected;
  late List<MethodCall> calls;

  Future<void> build(
    Map<String, Object> initial, {
    List<Map<String, Object>> displays = const [builtIn],
  }) async {
    SharedPreferences.setMockInitialValues(initial);
    defs.deviceHiddenKeys.remove(defs.launcherDisplay.key);
    connected = [...displays];
    calls = [];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call);
      return switch (call.method) {
        'listDisplays' => connected,
        'launchApp' => true,
        _ => null,
      };
    });
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      lockChannel,
      (call) async => call.method == 'unpin' ? false : null,
    );
    bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    launcher = AppLauncherManager(bus, commands, log, settings);
    await launcher!.init();
  }

  tearDown(() async {
    // Not every test builds one.
    await launcher?.dispose();
    launcher = null;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(lockChannel, null);
    defs.deviceHiddenKeys.remove(defs.launcherDisplay.key);
  });

  /// The platform's push for a display plugged in or unplugged.
  Future<void> displaysChanged() async {
    await binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('displaysChanged')),
      (_) {},
    );
    await pumpEventQueue();
  }

  Map<String, Object?> described() =>
      settings.describe(keys: {defs.launcherDisplay.key}).single;

  group('the row', () {
    test('is left out with one display', () async {
      await build({});
      expect(launcher!.severalDisplays, false);
      expect(defs.deviceHiddenKeys, contains(defs.launcherDisplay.key));
      expect(described()['hidden'], true);
      expect(settings.optionsFor(defs.launcherDisplay), ['']);
    });

    test('lists the displays by Android\'s names with a second one', () async {
      await build({}, displays: [builtIn, hdmi]);
      expect(defs.deviceHiddenKeys, isNot(contains(defs.launcherDisplay.key)));
      final row = described();
      expect(row.containsKey('hidden'), false);
      expect(row['options'], ['', 'HDMI Screen']);
      expect(row['optionLabels'], {
        '': 'Built-in Screen',
        'HDMI Screen': 'HDMI Screen',
      });
      expect(row.containsKey('notice'), false);
    });

    test(
      'is left out with one display even while a display is saved',
      () async {
        await build({'ks.launcher.display': 'HDMI Screen'});
        expect(defs.deviceHiddenKeys, contains(defs.launcherDisplay.key));
        expect(described()['hidden'], true);
      },
    );

    test(
      'says a saved display is not connected among the ones that are',
      () async {
        await build(
          {'ks.launcher.display': 'Keypad'},
          displays: [builtIn, hdmi],
        );
        expect(
          defs.deviceHiddenKeys,
          isNot(contains(defs.launcherDisplay.key)),
        );
        expect(settings.launcherDisplayMissing, true);
        final row = described();
        expect(row['options'], ['', 'HDMI Screen', 'Keypad']);
        expect(row['notice'], defs.launcherDisplayMissingNotice);
      },
    );

    test('sits under Wait during media and calls', () {
      final keys = [for (final def in defs.allSettings) def.key];
      expect(
        keys.indexOf(defs.launcherDisplay.key),
        keys.indexOf(defs.launcherAutoReturnMedia.key) + 1,
      );
    });

    test('follows a display plugged in and unplugged', () async {
      await build({});
      final changed = <String>[];
      final sub = bus.on<SettingOptionsChanged>().listen(
        (e) => changed.add(e.key),
      );
      connected = [builtIn, hdmi];
      await displaysChanged();
      expect(defs.deviceHiddenKeys, isNot(contains(defs.launcherDisplay.key)));
      expect(settings.optionsFor(defs.launcherDisplay), ['', 'HDMI Screen']);
      expect(changed, [defs.launcherDisplay.key]);

      connected = [builtIn];
      await displaysChanged();
      expect(defs.deviceHiddenKeys, contains(defs.launcherDisplay.key));
      expect(changed, hasLength(2));
      await sub.cancel();
    });

    test('takes a display by name whether or not it is connected', () async {
      await build({}, displays: [builtIn, hdmi]);
      expect(
        await settings.setFromJson(defs.launcherDisplay.key, 'HDMI Screen'),
        true,
      );
      expect(settings.launcherDisplayMissing, false);
      expect(
        await settings.setFromJson(defs.launcherDisplay.key, 'Keypad'),
        true,
      );
      expect(settings.launcherDisplayMissing, true);
    });

    test('is the device\'s own in a fleet, as its apps are', () {
      expect(defs.fleetDefaultExcluded, contains(defs.launcherDisplay.key));
      // A profile still on the list from before the setting moves to the
      // list that added it, which is that list plus the setting.
      final formers = defs.fleetFormerDefaultExcluded;
      final joinedAt = formers.indexWhere(
        (former) => former.contains(defs.launcherDisplay.key),
      );
      expect(joinedAt, greaterThan(0));
      expect(formers[joinedAt].difference(formers[joinedAt - 1]), {
        defs.launcherDisplay.key,
      });
    });
  });

  group('the display of each app', () {
    const apps =
        '[{"package":"com.a","label":"Alpha"},{"package":"com.b","label":"Beta"}]';

    test('decodes packages to displays and drops anything else', () {
      expect(decodeLauncherAppDisplays('{"com.a":"","com.b":"HDMI Screen"}'), {
        'com.a': '',
        'com.b': 'HDMI Screen',
      });
      expect(decodeLauncherAppDisplays('{"com.a":3,"":"x"}'), isEmpty);
      expect(decodeLauncherAppDisplays('[]'), isEmpty);
      expect(decodeLauncherAppDisplays('not json'), isEmpty);
    });

    test(
      'is saved per app, with Default taking the app off the list',
      () async {
        await build({'ks.launcher.apps': apps}, displays: [builtIn, hdmi]);
        await launcher!.setAppDisplay('com.a', 'HDMI Screen');
        await launcher!.setAppDisplay('com.b', '');
        expect(launcher!.appDisplays, {'com.a': 'HDMI Screen', 'com.b': ''});
        await launcher!.setAppDisplay('com.a', null);
        expect(launcher!.appDisplays, {'com.b': ''});
      },
    );

    test('goes with an app taken off the launcher', () async {
      await build(
        {
          'ks.launcher.apps': apps,
          'ks.launcher.app_displays': '{"com.a":"HDMI Screen","com.b":""}',
        },
        displays: [builtIn, hdmi],
      );
      await settings.setFromJson(
        defs.launcherApps.key,
        '[{"package":"com.b","label":"Beta"}]',
      );
      await pumpEventQueue();
      expect(launcher!.appDisplays, {'com.b': ''});
    });

    test('is not a row of its own and travels with the display in a fleet', () {
      expect(defs.launcherAppDisplays.hidden, true);
      expect(
        defs.fleetFollowsKey[defs.launcherAppDisplays.key],
        defs.launcherDisplay.key,
      );
    });
  });

  test('the displays command lists what the platform reports', () async {
    await build({}, displays: [builtIn, hdmi]);
    final result = await commands.execute('displays', const {});
    expect(result.ok, true);
    expect(result.data, [builtIn, hdmi]);
  });

  test('a malformed display list is dropped', () {
    expect(decodeLauncherDisplays(null), isEmpty);
    expect(decodeLauncherDisplays('x'), isEmpty);
    expect(
      decodeLauncherDisplays([
        {'name': 'No key'},
        hdmi,
      ]).single.key,
      'HDMI Screen',
    );
  });

  group('launchApp', () {
    late KioskManager kiosk;

    Future<void> withKiosk(Map<String, Object> initial) async {
      await build(initial, displays: [builtIn, hdmi]);
      kiosk = KioskManager(bus, commands, Logger(), settings);
      await kiosk.init();
      calls.clear();
    }

    tearDown(() => kiosk.dispose());

    Object? sentDisplay() =>
        (calls.lastWhere((c) => c.method == 'launchApp').arguments
            as Map)['display'];

    test('opens on the saved display while the launcher is on', () async {
      await withKiosk({
        'ks.launcher.enabled': true,
        'ks.launcher.display': 'HDMI Screen',
      });
      final result = await commands.execute('launchApp', {'package': 'com.a'});
      expect(result.ok, true);
      expect(sentDisplay(), 'HDMI Screen');
    });

    test('leaves the display out with nothing saved', () async {
      await withKiosk({'ks.launcher.enabled': true});
      await commands.execute('launchApp', {'package': 'com.a'});
      expect(sentDisplay(), isNull);
    });

    test('ignores the saved display while the launcher is off', () async {
      await withKiosk({'ks.launcher.display': 'HDMI Screen'});
      await commands.execute('launchApp', {'package': 'com.a'});
      expect(sentDisplay(), isNull);
    });

    test(
      'a display named in the command wins, the launcher on or off',
      () async {
        await withKiosk({'ks.launcher.display': 'HDMI Screen'});
        await commands.execute('launchApp', {
          'package': 'com.a',
          'display': 'Keypad',
        });
        expect(sentDisplay(), 'Keypad');
      },
    );

    test('an empty display in the command is the kiosk\'s own', () async {
      await withKiosk({
        'ks.launcher.enabled': true,
        'ks.launcher.display': 'HDMI Screen',
      });
      await commands.execute('launchApp', {'package': 'com.a', 'display': ''});
      expect(sentDisplay(), isNull);
    });

    test('an app opens on the display picked for it', () async {
      await withKiosk({
        'ks.launcher.enabled': true,
        'ks.launcher.display': 'HDMI Screen',
        'ks.launcher.app_displays': '{"com.a":"","com.b":"Keypad"}',
      });
      // The kiosk's own display, picked over the setting.
      await commands.execute('launchApp', {'package': 'com.a'});
      expect(sentDisplay(), isNull);
      await commands.execute('launchApp', {'package': 'com.b'});
      expect(sentDisplay(), 'Keypad');
      // An app with no pick follows the setting.
      await commands.execute('launchApp', {'package': 'com.c'});
      expect(sentDisplay(), 'HDMI Screen');
      // A display named in the command wins over the app's.
      await commands.execute('launchApp', {
        'package': 'com.b',
        'display': 'HDMI Screen',
      });
      expect(sentDisplay(), 'HDMI Screen');
    });

    test('an app\'s display is ignored while the launcher is off', () async {
      await withKiosk({'ks.launcher.app_displays': '{"com.a":"HDMI Screen"}'});
      await commands.execute('launchApp', {'package': 'com.a'});
      expect(sentDisplay(), isNull);
    });

    test('the launch is announced by its package alone', () async {
      await withKiosk({
        'ks.launcher.enabled': true,
        'ks.launcher.display': 'HDMI Screen',
      });
      final launched = <String>[];
      final sub = bus.on<AppLaunched>().listen((e) => launched.add(e.package));
      await commands.execute('launchApp', {'package': 'com.a'});
      await pumpEventQueue();
      expect(launched, ['com.a']);
      await sub.cancel();
    });
  });
}
