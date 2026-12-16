import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/update/update_manager.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The release check's schedule (#1967): Check for updates picks the wait
/// between checks and Check on app start decides whether a start checks on
/// its own. The last check is kept across restarts, so a long wait holds on
/// a kiosk that restarts often.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory cache;
  late UpdateManager update;
  late DateTime clock;
  late int requests;
  late bool online;
  late String offered;
  late Duration interval;
  late bool onStart;
  String? stored;

  String release(String tag) => jsonEncode([
    {
      'tag_name': 'v$tag',
      'html_url':
          'https://github.com/jxlarrea/kiosk-satellite/releases/tag/v$tag',
      'body': 'Notes for $tag',
      'prerelease': false,
      'draft': false,
      'assets': [
        {
          'name': 'kiosk-satellite-$tag.apk',
          'browser_download_url': 'https://example.invalid/$tag.apk',
          'size': 10,
        },
      ],
    },
  ]);

  /// A manager as the app builds one after a start, reading [stored].
  Future<UpdateManager> start() async {
    final log = Logger();
    final manager =
        UpdateManager(
            EventBus(),
            CommandRegistry(log),
            log,
            checkInterval: () => interval,
            checkOnStart: () => onStart,
          )
          ..now = (() => clock)
          ..readState = (() async => stored)
          ..writeState = ((state) async => stored = state)
          ..clientFactory = () => MockClient((request) async {
            requests++;
            if (!online) throw const SocketException('offline');
            return http.Response(release(offered), 200);
          });
    await manager.init();
    return manager;
  }

  /// Lets the write queued by a check land in [stored].
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  setUp(() async {
    cache = await Directory.systemTemp.createTemp('ks_update_schedule_test');
    messenger.setMockMethodCallHandler(
      pathProvider,
      (call) async =>
          call.method == 'getTemporaryDirectory' ? cache.path : null,
    );
    PackageInfo.setMockInitialValues(
      appName: 'Kiosk Satellite',
      packageName: 'me.jxl.kiosk_satellite',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    clock = DateTime(2026, 12, 16, 9);
    requests = 0;
    online = true;
    offered = '1.0.0';
    interval = const Duration(hours: 12);
    onStart = true;
    stored = null;
    update = await start();
  });

  tearDown(() async {
    await update.dispose();
    messenger.setMockMethodCallHandler(pathProvider, null);
    if (await cache.exists()) await cache.delete(recursive: true);
  });

  /// Ends the running app and starts it again [later], as a restart does.
  Future<void> restart(Duration later) async {
    await settle();
    await update.dispose();
    clock = clock.add(later);
    update = await start();
  }

  group('settings', () {
    test('both rows sit under Kiosk Satellite Updates and ride fleet sync', () {
      for (final def in [defs.updateCheckInterval, defs.updateCheckOnStart]) {
        expect(def.category, 'Device');
        expect(def.subpage, 'Updates');
        expect(def.section, 'Kiosk Satellite Updates');
        expect(def.perDevice, isFalse);
        expect(defs.allSettings, contains(def));
      }
      final keys = defs.allSettings.map((d) => d.key).toList();
      expect(
        keys.indexOf(defs.updateCheckInterval.key),
        keys.indexOf(defs.updateSourceUrl.key) + 1,
      );
      expect(
        keys.indexOf(defs.updateCheckOnStart.key),
        keys.indexOf(defs.updateCheckInterval.key) + 1,
      );
    });

    test('the defaults are what the app did before: 12 hours and a check '
        'at start', () {
      expect(defs.updateCheckInterval.defaultValue, '12');
      expect(defs.updateCheckOnStart.defaultValue, isTrue);
      expect(defs.updateCheckInterval.options, ['12', '24', '72', '168']);
      expect(defs.updateCheckInterval.optionLabels, {
        '12': 'Every 12 hours',
        '24': 'Every 24 hours',
        '72': 'Every 3 days',
        '168': 'Once a week',
      });
    });

    test('each option is its wait and anything else is 12 hours', () {
      expect(defs.updateCheckIntervalOf('12'), const Duration(hours: 12));
      expect(defs.updateCheckIntervalOf('24'), const Duration(hours: 24));
      expect(defs.updateCheckIntervalOf('72'), const Duration(days: 3));
      expect(defs.updateCheckIntervalOf('168'), const Duration(days: 7));
      expect(defs.updateCheckIntervalOf(''), const Duration(hours: 12));
      expect(defs.updateCheckIntervalOf('1'), const Duration(hours: 12));
    });
  });

  group('schedule', () {
    test('checks when the wait is over and not before', () async {
      await update.startCheck();
      expect(requests, 1);
      clock = clock.add(const Duration(hours: 11, minutes: 59));
      await update.scheduledCheck();
      expect(requests, 1);
      clock = clock.add(const Duration(minutes: 1));
      await update.scheduledCheck();
      expect(requests, 2);
    });

    test('once a week waits seven days', () async {
      interval = const Duration(days: 7);
      await update.startCheck();
      clock = clock.add(const Duration(days: 6, hours: 23));
      await update.scheduledCheck();
      expect(requests, 1);
      clock = clock.add(const Duration(hours: 1));
      await update.scheduledCheck();
      expect(requests, 2);
    });

    test(
      'a shorter schedule picked later counts from the last check',
      () async {
        interval = const Duration(days: 7);
        await update.startCheck();
        clock = clock.add(const Duration(hours: 30));
        await update.scheduledCheck();
        expect(requests, 1);
        interval = const Duration(hours: 24);
        await update.scheduledCheck();
        expect(requests, 2);
      },
    );

    test('a manual check restarts the wait', () async {
      await update.startCheck();
      clock = clock.add(const Duration(hours: 10));
      expect(await update.check(), isTrue);
      clock = clock.add(const Duration(hours: 10));
      await update.scheduledCheck();
      expect(requests, 2);
      clock = clock.add(const Duration(hours: 2));
      await update.scheduledCheck();
      expect(requests, 3);
    });

    test('a check with no answer is tried again 12 hours later', () async {
      interval = const Duration(days: 7);
      online = false;
      await update.startCheck();
      expect(requests, 1);
      online = true;
      clock = clock.add(const Duration(hours: 11));
      await update.scheduledCheck();
      expect(requests, 1);
      clock = clock.add(const Duration(hours: 1));
      await update.scheduledCheck();
      expect(requests, 2);
      // Answered: the week starts here.
      clock = clock.add(const Duration(days: 6));
      await update.scheduledCheck();
      expect(requests, 2);
    });

    test('a clock set back since the last check does not stall it', () async {
      await update.startCheck();
      clock = clock.subtract(const Duration(days: 400));
      expect(update.checkDue, isTrue);
    });
  });

  group('app start', () {
    test('checks at every start while Check on app start is on', () async {
      interval = const Duration(days: 7);
      await update.startCheck();
      await restart(const Duration(hours: 1));
      await update.startCheck();
      expect(requests, 2);
    });

    test('with it off a start inside the wait does not check', () async {
      interval = const Duration(days: 7);
      await update.startCheck();
      onStart = false;
      await restart(const Duration(days: 1));
      await update.startCheck();
      await update.scheduledCheck();
      expect(requests, 1);
    });

    test('with it off the wait carries on across restarts', () async {
      interval = const Duration(days: 7);
      onStart = false;
      await update.startCheck();
      expect(requests, 1, reason: 'no check on record yet');
      for (var day = 1; day <= 6; day++) {
        await restart(const Duration(days: 1));
        await update.startCheck();
        expect(requests, 1, reason: 'day $day');
      }
      await restart(const Duration(days: 1));
      await update.startCheck();
      expect(requests, 2);
    });

    test('the release found before a restart is back on the notice', () async {
      offered = '1.1.0';
      await update.startCheck();
      expect(update.available.value?.version, '1.1.0');
      onStart = false;
      await restart(const Duration(hours: 1));
      expect(requests, 1);
      final info = update.available.value;
      expect(info?.version, '1.1.0');
      expect(info?.notes, 'Notes for 1.1.0');
      expect(info?.apkUrl, 'https://example.invalid/1.1.0.apk');
      expect(info?.apkSize, 10);
    });

    test('a release the app now runs is not brought back', () async {
      offered = '1.1.0';
      await update.startCheck();
      await settle();
      await update.dispose();
      PackageInfo.setMockInitialValues(
        appName: 'Kiosk Satellite',
        packageName: 'me.jxl.kiosk_satellite',
        version: '1.1.0',
        buildNumber: '2',
        buildSignature: '',
      );
      onStart = false;
      update = await start();
      expect(update.available.value, isNull);
    });

    test('an unreadable record checks at start', () async {
      onStart = false;
      await update.dispose();
      stored = 'not json';
      update = await start();
      expect(update.available.value, isNull);
      await update.startCheck();
      expect(requests, 1);
    });
  });

  test('keeps the time of the check and what it found', () async {
    offered = '1.1.0';
    await update.startCheck();
    await settle();
    final state = jsonDecode(stored!) as Map<String, dynamic>;
    expect(state['checkedAt'], clock.millisecondsSinceEpoch);
    expect((state['available'] as Map)['version'], '1.1.0');

    offered = '1.0.0';
    clock = clock.add(const Duration(hours: 12));
    await update.scheduledCheck();
    await settle();
    final next = jsonDecode(stored!) as Map<String, dynamic>;
    expect(next['checkedAt'], clock.millisecondsSinceEpoch);
    expect(next['available'], isNull);
  });
}
