import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/btproxy/esp_entities.dart';
import 'package:kiosk_satellite/managers/notifications/notification_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/ui/notification_overlay.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Notifications pushed at the kiosk from Home Assistant (issue #269).
///
/// The two ends that have to agree: what the ESPHome `notification` action
/// sends (all arguments always present, defaults expressed as empty
/// strings and negative numbers, because the protocol has no optional
/// ones) and what the command does with them. Plus the stack: several
/// notifications share the screen, each with its own countdown.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late EventBus bus;
  late CommandRegistry commands;
  late SettingsManager settings;
  late NotificationManager notifications;
  late List<(String, Map<String, Object?>)> executed;
  late List<(Uri, Map<String, String>)> fetched;
  late List<HaEventRequested> fired;
  // What the network "has": a URL to its bytes; anything else fails.
  late Map<String, List<int>> pictures;
  // Set to hold every fetch until the test completes it.
  Completer<Uint8List>? pendingFetch;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    fetched = [];
    pictures = {};
    pendingFetch = null;
    bus = EventBus();
    fired = [];
    bus.on<HaEventRequested>().listen(fired.add);
    final log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    // The sounds folder, as a map: what is "there" and where it resolves.
    notifications = NotificationManager(
      bus,
      commands,
      log,
      settings,
      resolveSound: (name) async => switch (name) {
        'bell.mp3' => '/sounds/bell.mp3',
        'alarm.wav' => '/sounds/alarm.wav',
        _ => null,
      },
      fetchImage: (url, headers) async {
        fetched.add((url, headers));
        if (pendingFetch case final held?) return held.future;
        final bytes = pictures['$url'];
        if (bytes == null) throw StateError('HTTP 404');
        return Uint8List.fromList(bytes);
      },
    );
    await notifications.init();
    executed = [];
    // The chime is a command away, and there is no audio in a unit test.
    commands.register(
      Command(
        name: 'playChime',
        description: 'stub',
        handler: (p) async {
          executed.add(('playChime', p));
          return const CommandResult.ok();
        },
      ),
    );
  });

  tearDown(() async => notifications.dispose());

  Future<int> show(Map<String, Object?> params) async {
    final result = await commands.execute('showNotification', params);
    // The chime is not awaited by the command (audio must never hold up
    // the card); let its name lookups land before looking at it. Microtask
    // turns, not a timer: the widget tests below run under a fake clock.
    for (var i = 0; i < 10; i++) {
      await Future<void>.value();
    }
    return ((result.data! as Map)['id'] as num).toInt();
  }

  List<String> onScreen() => [
    for (final note in notifications.current.value) note.message,
  ];

  test('a notification shows and chimes', () async {
    await show({
      'message': 'Laundry is done',
      'title': 'Utility room',
      'duration': 5,
      'type': 'warning',
    });
    final shown = notifications.current.value.single;
    expect(shown.message, 'Laundry is done');
    expect(shown.title, 'Utility room');
    expect(shown.level, NotificationLevel.warning);
    // Chime on by default: nobody is watching the screen when it arrives.
    expect(executed.map((e) => e.$1), contains('playChime'));
  });

  test('a second notification joins the first, newest on top', () async {
    await show({'message': 'Washing machine finished', 'duration': 0});
    await show({'message': 'Front door opened', 'duration': 0});
    expect(onScreen(), ['Front door opened', 'Washing machine finished']);
  });

  test('the oldest makes way once the stack is full', () async {
    for (var i = 1; i <= NotificationManager.maxVisible + 2; i++) {
      await show({'message': 'Message $i', 'duration': 0});
    }
    expect(onScreen(), ['Message 6', 'Message 5', 'Message 4', 'Message 3']);
  });

  test('the same words twice are two notifications', () async {
    await show({'message': 'Motion in the hallway', 'duration': 0});
    await show({'message': 'Someone at the door', 'duration': 0});
    await show({'message': 'Motion in the hallway', 'duration': 0});
    // A caller saying it again means it happened again; nothing is
    // collapsed away.
    expect(onScreen(), [
      'Motion in the hallway',
      'Someone at the door',
      'Motion in the hallway',
    ]);
  });

  test('each notification keeps its own countdown', () async {
    await show({'message': 'Goes on its own', 'duration': 1});
    await show({'message': 'Stays put', 'duration': 0});
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect(onScreen(), ['Stays put']);
  });

  test('dismiss takes one card down, or the whole stack', () async {
    final first = await show({'message': 'First', 'duration': 0});
    await show({'message': 'Second', 'duration': 0});
    await commands.execute('dismissNotification', {'id': first});
    expect(onScreen(), ['Second']);
    await commands.execute('dismissNotification', const {});
    expect(notifications.current.value, isEmpty);
  });

  group('Home Assistant hears when a card goes (issue #1273)', () {
    // The bus delivers each event on a microtask of its own.
    Future<List<Map<String, Object?>>> events() async {
      for (var i = 0; i < 10; i++) {
        await Future<void>.value();
      }
      return [
        for (final e in fired)
          if (e.name == 'kiosk_satellite_notification') e.data,
      ];
    }

    test('a dismissal carries the card it took down', () async {
      final id = await show({
        'message': 'Mail is here',
        'title': 'Mailbox',
        'type': 'warning',
        'duration': 0,
      });
      expect(await events(), isEmpty);
      await commands.execute('dismissNotification', {'id': id});
      expect(await events(), [
        {
          'event_type': 'dismissed',
          'notification_id': id,
          'title': 'Mailbox',
          'message': 'Mail is here',
          'type': 'warning',
        },
      ]);
    });

    test('clearing the screen sends one event per card', () async {
      final first = await show({'message': 'First', 'duration': 0});
      final second = await show({'message': 'Second', 'duration': 0});
      await commands.execute('dismissNotification', {'id': 0});
      final sent = await events();
      expect(sent.map((e) => e['notification_id']), [second, first]);
      expect(sent.map((e) => e['event_type']), ['dismissed', 'dismissed']);
      expect(sent.first['title'], '');
    });

    test('a countdown ending is expired', () async {
      final id = await show({'message': 'Goes on its own', 'duration': 1});
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      final sent = await events();
      expect(sent.single['event_type'], 'expired');
      expect(sent.single['notification_id'], id);
    });

    test('a card pushed out by a full stack is replaced', () async {
      final oldest = await show({'message': 'Message 1', 'duration': 0});
      for (var i = 2; i <= NotificationManager.maxVisible + 1; i++) {
        await show({'message': 'Message $i', 'duration': 0});
      }
      final sent = await events();
      expect(sent.single['event_type'], 'replaced');
      expect(sent.single['notification_id'], oldest);
    });

    test('an id that is not showing sends nothing', () async {
      final id = await show({'message': 'Once', 'duration': 0});
      await commands.execute('dismissNotification', {'id': id});
      await commands.execute('dismissNotification', {'id': id});
      await commands.execute('dismissNotification', {'id': 999});
      expect(await events(), hasLength(1));
    });
  });

  test('duration 0 stays up until something dismisses it', () async {
    await show({
      'message': 'Water leak in the basement',
      'duration': 0,
      'type': 'error',
    });
    expect(notifications.current.value.single.level, NotificationLevel.error);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(notifications.current.value, hasLength(1));
    await commands.execute('dismissNotification', const {});
    expect(notifications.current.value, isEmpty);
  });

  test(
    'the action sentinels: empty title, negative duration, no chime',
    () async {
      await show({
        'message': 'Front door opened',
        'title': '',
        'duration': -1,
        'type': '',
        'chime': false,
      });
      final shown = notifications.current.value.single;
      expect(shown.title, isNull);
      expect(shown.level, NotificationLevel.info);
      expect(executed, isEmpty);
      // A negative duration means "the default", not "gone at once".
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(notifications.current.value, hasLength(1));
    },
  );

  test(
    'scale takes decimals, clamps, and reads 0 as the ordinary size',
    () async {
      await show({'message': 'Half again as big', 'scale': 1.5, 'duration': 0});
      expect(notifications.current.value.first.scale, 1.5);
      // The action cannot leave a number out, so 0 means "as usual".
      await show({'message': 'Ordinary', 'scale': 0, 'duration': 0});
      expect(notifications.current.value.first.scale, 1);
      await show({'message': 'Too big', 'scale': 12, 'duration': 0});
      expect(
        notifications.current.value.first.scale,
        NotificationManager.maxScale,
      );
      // Under one would be smaller than the design, not larger.
      await show({'message': 'Too small', 'scale': 0.2, 'duration': 0});
      expect(notifications.current.value.first.scale, 1);
      // REST and JS callers send strings.
      await show({'message': 'From REST', 'scale': '2.5', 'duration': 0});
      expect(notifications.current.value.first.scale, 2.5);
    },
  );

  test('an icon name is kept, prefix and case and all', () async {
    await show({
      'message': 'Laundry',
      'icon': 'mdi:washing-machine',
      'duration': 0,
    });
    expect(notifications.current.value.first.icon, 'washing-machine');
    // The action sends an empty string when the caller wants the icon
    // the type picks, and nonsense must not become a blank circle.
    await show({'message': 'No icon', 'icon': '', 'duration': 0});
    expect(notifications.current.value.first.icon, isNull);
    await show({'message': 'Bad icon', 'icon': 'not an icon!', 'duration': 0});
    expect(notifications.current.value.first.icon, isNull);
  });

  test('a call with nothing to say is refused', () async {
    final result = await commands.execute('showNotification', {
      'message': '',
      'title': '',
    });
    expect(result.ok, isFalse);
    expect(notifications.current.value, isEmpty);
  });

  test(
    'string arguments from the REST and JS callers are understood',
    () async {
      await show({
        'message': 'Alarm armed',
        'duration': '0',
        'type': 'SUCCESS',
        'chime': 'false',
      });
      expect(
        notifications.current.value.single.level,
        NotificationLevel.success,
      );
      expect(executed, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(notifications.current.value, hasLength(1));
    },
  );

  test(
    'the ESPHome action declares every argument the command reads',
    () async {
      final surface = EspEntitySurface(bus, commands, Logger(), settings);
      final services = surface.buildServices();
      final service = services.singleWhere((s) => s['name'] == 'notification');
      // It answers: the card's id rides back as the action's response.
      expect(service['supportsResponse'], isTrue);
      expect(
        [for (final arg in service['args']! as List) (arg as Map)['name']],
        // Order is API: the wire carries values positionally.
        [
          'message',
          'title',
          'duration',
          'type',
          'chime',
          'scale',
          'icon',
          'chime_file',
          'volume',
          'image',
        ],
      );
      // And the way back down (issue #321): by the id it answered, or all.
      final dismiss = services.singleWhere(
        (s) => s['name'] == 'notification_dismiss',
      );
      expect(
        [for (final arg in dismiss['args']! as List) (arg as Map)['name']],
        ['id'],
      );
      expect(dismiss['supportsResponse'], isNot(isTrue));
      // The intercom pair (issue #549): a call by the kiosk's name or
      // address, answered with the kiosk it rang, and the hangup.
      final call = services.singleWhere((s) => s['name'] == 'intercom_call');
      expect(call['supportsResponse'], isTrue);
      expect(
        [for (final arg in call['args']! as List) (arg as Map)['name']],
        ['kiosk'],
      );
      final hangup = services.singleWhere(
        (s) => s['name'] == 'intercom_hangup',
      );
      expect(hangup['args'], isEmpty);
      expect(hangup['supportsResponse'], isTrue);
      // Answer and decline for the call ringing here (issue #943).
      for (final name in ['intercom_answer', 'intercom_decline']) {
        final action = services.singleWhere((s) => s['name'] == name);
        expect(action['args'], isEmpty);
        expect(action['supportsResponse'], isTrue);
      }

      final response = await surface.handleService('notification', {
        'message': 'Dinner is ready',
        'title': '',
        'duration': 0,
        'type': 'success',
        'chime': true,
        'scale': 0,
        'icon': '',
        'chime_file': '',
        'volume': 0,
        'image': '',
      });
      final shown = notifications.current.value.single;
      expect(shown.message, 'Dinner is ready');
      expect(shown.title, isNull);
      expect(shown.level, NotificationLevel.success);
      expect(response, {'id': shown.id});
      // The dismiss action by the answered id: another id is a no-op,
      // this one takes the card down.
      await surface.handleService('notification_dismiss', {
        'id': shown.id + 100,
      });
      expect(notifications.current.value, hasLength(1));
      await surface.handleService('notification_dismiss', {'id': shown.id});
      expect(notifications.current.value, isEmpty);
      await surface.handleService('notification', {
        'message': 'One',
        'title': '',
        'duration': 0,
        'type': '',
        'chime': false,
        'scale': 0,
        'icon': '',
        'chime_file': '',
        'volume': 0,
        'image': '',
      });
      // 0 is the action's "all of them".
      await surface.handleService('notification_dismiss', {'id': 0});
      expect(notifications.current.value, isEmpty);
      // The button entity is the same blanket clear.
      await surface.handleService('notification', {
        'message': 'Two',
        'title': '',
        'duration': 0,
        'type': '',
        'chime': false,
        'scale': 0,
        'icon': '',
        'chime_file': '',
        'volume': 0,
        'image': '',
      });
      expect(
        (await surface.build()).any(
          (d) => d['objectId'] == 'notifications_dismiss_all',
        ),
        isTrue,
      );
      await surface.handleCommand('notifications_dismiss_all', null);
      expect(notifications.current.value, isEmpty);
      // The action's "as you were" values land on the Settings defaults.
      final chime = executed.single.$2;
      expect(chime['source'], '');
      expect(chime['fallback'], isNull);
      expect(chime['volume'], closeTo(0.7, 1e-9));
    },
  );

  test('an image URL is fetched and joins the card once it lands', () async {
    pictures['https://cam.local/door.jpg'] = [1, 2, 3, 4];
    final id = await show({
      'message': 'Someone at the door',
      'image': 'https://cam.local/door.jpg',
    });
    final shown = notifications.current.value.single;
    expect(shown.id, id);
    expect(shown.image, [1, 2, 3, 4]);
    // Another host gets no token of the kiosk's.
    expect(fetched.single.$2, isEmpty);
  });

  test('a picture that cannot be fetched leaves the card as it is', () async {
    await show({'message': 'Gate opened', 'image': 'https://cam.local/x.jpg'});
    final shown = notifications.current.value.single;
    expect(shown.message, 'Gate opened');
    expect(shown.image, isNull);
    // And something that is not a URL at all is not even tried.
    await show({'message': 'Bell', 'image': 'door.jpg'});
    expect(fetched, hasLength(1));
    expect(notifications.current.value, hasLength(2));
  });

  test(
    'a path is on the Home Assistant server, with the kiosk token',
    () async {
      await settings.set(defs.haUrl, 'https://ha.local:8123/');
      await settings.set(defs.haToken, 'secret');
      pictures['https://ha.local:8123/api/camera_proxy/camera.door'] = [9];
      await show({
        'message': 'Doorbell',
        'image': '/api/camera_proxy/camera.door',
      });
      expect(notifications.current.value.single.image, [9]);
      expect(fetched.single.$2, {'Authorization': 'Bearer secret'});
      // The same server named in full gets the token too; a different
      // port on the same host is a different server.
      pictures['https://ha.local:8123/local/door.jpg'] = [8];
      await show({
        'message': 'Snapshot',
        'image': 'https://ha.local:8123/local/door.jpg',
      });
      expect(fetched.last.$2, {'Authorization': 'Bearer secret'});
      await show({'message': 'Other', 'image': 'https://ha.local:9000/a.jpg'});
      expect(fetched.last.$2, isEmpty);
    },
  );

  test('a picture arriving for a card already gone is dropped', () async {
    final done = pendingFetch = Completer<Uint8List>();
    final id = await show({
      'message': 'Late',
      'duration': 0,
      'image': 'https://cam.local/late.jpg',
    });
    notifications.dismiss(id: id);
    done.complete(Uint8List.fromList([1]));
    for (var i = 0; i < 10; i++) {
      await Future<void>.value();
    }
    expect(notifications.current.value, isEmpty);
  });

  testWidgets('the overlay draws the picture under the words', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(body: NotificationOverlay(notifications: notifications)),
      ),
    );
    pictures['https://cam.local/door.jpg'] = [1, 2, 3];
    // Pinned cards: a countdown would be a timer left over under the
    // widget test's fake clock.
    await show({'message': 'Someone at the door', 'duration': 0});
    await tester.pump();
    expect(find.byType(Image), findsNothing);
    await show({
      'message': 'Someone at the door',
      'duration': 0,
      'image': 'https://cam.local/door.jpg',
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(Image), findsOneWidget);
  });

  test('the sound setting takes the name of an audio file only', () async {
    expect(validateNotificationSound(''), isNull);
    expect(validateNotificationSound('bell.mp3'), isNull);
    // Case and the odd Ogg spelling are fine; a movie is not, nor a path:
    // the sounds folder is the only place looked in.
    expect(validateNotificationSound('BELL.OGG'), isNull);
    expect(validateNotificationSound('bell.oga'), isNull);
    expect(validateNotificationSound('clip.mp4'), isNotNull);
    expect(validateNotificationSound('bell.opus'), isNotNull);
    expect(validateNotificationSound('noext'), isNotNull);
    expect(validateNotificationSound('/sdcard/Music/bell.mp3'), isNotNull);
    expect(validateNotificationSound('../bell.mp3'), isNotNull);
    // And the store enforces it: a wrong name is refused, not kept, which
    // is what holds the remote upload and a settings import to the list.
    expect(
      await settings.setFromJson(notificationsChimeFile.key, 'clip.mp4'),
      isFalse,
    );
    expect(settings.get(notificationsChimeFile), '');
    expect(
      await settings.setFromJson(notificationsChimeFile.key, 'bell.flac'),
      isTrue,
    );
  });

  test('the chime plays the Settings sound at the Settings volume', () async {
    await settings.set(notificationsChimeFile, 'bell.mp3');
    await settings.set(notificationsVolume, 0.4);
    await show({'message': 'Laundry', 'duration': 0});
    final chime = executed.single.$2;
    // The name became the file's path in the sounds folder.
    expect(chime['source'], '/sounds/bell.mp3');
    // Nothing of the caller's to fall back from.
    expect(chime['fallback'], isNull);
    expect(chime['volume'], closeTo(0.4, 1e-9));
    // On the media stream, under the master volume, unless asked.
    expect(chime.containsKey('alarmStream'), isFalse);
  });

  test('Ignore master volume plays the chime on the alarm stream', () async {
    await settings.set(notificationsAlarmStream, true);
    await settings.set(notificationsVolume, 0.4);
    await show({'message': 'Doorbell', 'duration': 0});
    expect(executed.single.$2['alarmStream'], isTrue);
    expect(executed.single.$2['volume'], closeTo(0.4, 1e-9));
    // The action's own volume still picks the loudness of one notification.
    executed.clear();
    await show({'message': 'Laundry', 'duration': 0, 'volume': 0.2});
    expect(executed.single.$2['alarmStream'], isTrue);
    expect(executed.single.$2['volume'], closeTo(0.2, 1e-9));
    // Off again: back under the master volume.
    await settings.set(notificationsAlarmStream, false);
    executed.clear();
    await show({'message': 'Dryer', 'duration': 0});
    expect(executed.single.$2.containsKey('alarmStream'), isFalse);
  });

  test(
    'a name with no file behind it falls through to the next sound',
    () async {
      await settings.set(notificationsChimeFile, 'bell.mp3');
      // The call's sound is gone: the Settings one plays, alone.
      await show({'message': 'Leak', 'duration': 0, 'chime_file': 'gone.mp3'});
      var chime = executed.removeLast().$2;
      expect(chime['source'], '/sounds/bell.mp3');
      expect(chime['fallback'], isNull);
      // Both gone: nothing named, and SoundManager plays the bundled chime.
      await settings.set(notificationsChimeFile, 'also-gone.mp3');
      await show({'message': 'Leak', 'duration': 0, 'chime_file': 'gone.mp3'});
      chime = executed.removeLast().$2;
      expect(chime['source'], '');
      expect(chime['fallback'], isNull);
    },
  );

  test(
    'a call names its own sound and volume, the Settings ones behind it',
    () async {
      await settings.set(notificationsChimeFile, 'bell.mp3');
      await show({
        'message': 'Leak',
        'duration': 0,
        'chime_file': 'alarm.wav',
        'volume': 1,
      });
      var chime = executed.removeLast().$2;
      expect(chime['source'], '/sounds/alarm.wav');
      expect(chime['fallback'], '/sounds/bell.mp3');
      expect(chime['volume'], 1.0);
      // Out of range is clamped, not refused; REST callers send strings.
      await show({'message': 'Loud', 'duration': 0, 'volume': '3'});
      chime = executed.removeLast().$2;
      expect(chime['volume'], 1.0);
      // 0 and below mean the setting (the action cannot leave it out); a
      // silent notification is what chime:false is for.
      await show({'message': 'Quiet', 'duration': 0, 'volume': -1});
      chime = executed.removeLast().$2;
      expect(chime['volume'], closeTo(0.7, 1e-9));
      await show({'message': 'Silent', 'duration': 0, 'chime': false});
      expect(executed, isEmpty);
    },
  );

  testWidgets('the overlay stacks at the top and dismisses card by card', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Stack(
            children: [
              const SizedBox.expand(),
              NotificationOverlay(notifications: notifications),
            ],
          ),
        ),
      ),
    );
    await show({
      'message': 'Washing machine finished',
      'title': 'Utility room',
      'duration': 0,
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Washing machine finished'), findsOneWidget);
    expect(find.text('Utility room'), findsOneWidget);

    // Read from across a room: bigger than the app's own toast (14.5/13).
    final title = tester.widget<Text>(find.text('Utility room'));
    final message = tester.widget<Text>(find.text('Washing machine finished'));
    expect(title.style!.fontSize, greaterThanOrEqualTo(22));
    expect(message.style!.fontSize, greaterThanOrEqualTo(18));

    // Top of the screen, not the bottom where the toast lives.
    final box = tester.getRect(find.byType(NotificationOverlay));
    final first = tester.getRect(find.text('Utility room'));
    expect(first.top, lessThan(box.height / 2));

    await show({'message': 'Front door opened', 'duration': 0});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Front door opened'), findsOneWidget);
    // Both on screen, the newest above the one it joined.
    expect(
      tester.getRect(find.text('Front door opened')).top,
      lessThan(tester.getRect(find.text('Utility room')).top),
    );

    // A scaled card draws everything larger, type included.
    await show({
      'message': 'Read me from the kitchen',
      'title': 'Big',
      'duration': 0,
      'scale': 2.5,
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final big = tester.widget<Text>(find.text('Big'));
    expect(big.style!.fontSize, 24 * 2.5);
    expect(
      tester.getSize(find.text('Read me from the kitchen')).height,
      greaterThan(tester.getSize(find.text('Washing machine finished')).height),
    );
    await tester.tap(find.text('Read me from the kitchen'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // A tap takes down that card and leaves the other standing.
    await tester.tap(find.text('Front door opened'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Front door opened'), findsNothing);
    expect(find.text('Washing machine finished'), findsOneWidget);
    expect(onScreen(), ['Washing machine finished']);
    // A tap is what Home Assistant could not see before (issue #1273).
    expect(
      [
        for (final e in fired)
          if (e.name == 'kiosk_satellite_notification') e.data['event_type'],
      ],
      ['tapped', 'tapped'],
    );
  });

  testWidgets('the card reads Markdown in the message and the title', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Stack(
            children: [
              const SizedBox.expand(),
              NotificationOverlay(notifications: notifications),
            ],
          ),
        ),
      ),
    );
    await show({
      'title': 'Battery ***low***',
      'message':
          'Level: **15%**\n'
          '- Charger: `unplugged`\n'
          '- Time left: ~~2h~~ 1h',
      'duration': 0,
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // The markup is gone from what is drawn, and the raw text is kept
    // for the log and the API.
    expect(find.text('Battery low'), findsOneWidget);
    expect(find.text('Level: 15%'), findsOneWidget);
    expect(find.text('Charger: unplugged'), findsOneWidget);
    expect(find.text('Time left: 2h 1h'), findsOneWidget);
    expect(find.textContaining('**'), findsNothing);
    expect(onScreen().single, contains('**15%**'));

    // Each run carries its style over the card's own.
    TextSpan spanOf(String text) =>
        tester.widget<Text>(find.text(text)).textSpan! as TextSpan;
    List<TextSpan> runs(String text) => spanOf(text).children!.cast<TextSpan>();
    final level = runs('Level: 15%');
    expect(level.map((s) => s.text), ['Level: ', '15%']);
    expect(level[0].style?.fontWeight, isNull);
    expect(level[1].style!.fontWeight, FontWeight.w700);
    // Past the title's own semibold, or it would not show.
    expect(runs('Battery low')[1].style!.fontWeight, FontWeight.w800);
    expect(runs('Battery low')[1].style!.fontStyle, FontStyle.italic);
    expect(runs('Charger: unplugged')[1].style!.fontFamily, 'monospace');
    expect(
      runs('Time left: 2h 1h')[1].style!.decoration,
      TextDecoration.lineThrough,
    );
    // The card's type sizes still apply under the spans.
    expect(
      tester.widget<Text>(find.text('Level: 15%')).style!.fontSize,
      greaterThanOrEqualTo(18),
    );
    // Bullets hang in their own gutter, one under the other.
    expect(find.text('\u2022'), findsNWidgets(2));
    expect(
      tester.getRect(find.text('Charger: unplugged')).top,
      lessThan(tester.getRect(find.text('Time left: 2h 1h')).top),
    );
    expect(
      tester.getRect(find.text('Charger: unplugged')).left,
      tester.getRect(find.text('Time left: 2h 1h')).left,
    );
    expect(
      tester.getRect(find.text('Charger: unplugged')).left,
      greaterThan(tester.getRect(find.text('Level: 15%')).left),
    );
  });

  testWidgets(
    'a notification whose countdown ran out before its first frame goes away',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: Stack(
              children: [
                const SizedBox.expand(),
                NotificationOverlay(notifications: notifications),
              ],
            ),
          ),
        ),
      );
      // Screen off: the card arrives and its countdown ends with no frame
      // drawn in between (issue #322). Nobody saw it, so nothing may be
      // left of it when the screen comes back.
      await show({'message': 'Pushed at 3 AM', 'duration': 0});
      notifications.dismiss(id: 1);
      expect(onScreen(), isEmpty);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Pushed at 3 AM'), findsNothing);

      // And a card the manager forgot while the overlay was mid-animation
      // still answers a tap rather than sitting there for good.
      await show({'message': 'Front door opened', 'duration': 0});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      notifications.dismiss(id: 2);
      await tester.pump();
      await tester.tap(find.text('Front door opened'), warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Front door opened'), findsNothing);
    },
  );

  group('ESPHome open_popup and close_popup (issue #2089)', () {
    late List<(String, Map<String, Object?>)> calls;
    late CommandResult answer;

    setUp(() {
      calls = [];
      answer = const CommandResult.ok();
      for (final name in [
        'stopScreensaver',
        'screenOn',
        'hideCameraView',
        'hideOverlayPage',
        'openNativePopup',
        'closeNativePopup',
      ]) {
        commands.register(
          Command(
            name: name,
            description: 'stub',
            handler: (p) async {
              calls.add((name, p));
              return name == 'openNativePopup'
                  ? answer
                  : const CommandResult.ok();
            },
          ),
        );
      }
    });

    test('both actions are listed and answer', () {
      final surface = EspEntitySurface(bus, commands, Logger(), settings);
      final services = surface.buildServices();
      final open = services.singleWhere((s) => s['name'] == 'open_popup');
      expect(open['supportsResponse'], isTrue);
      expect(open['args'], [
        {'name': 'popup', 'type': 'string'},
      ]);
      final close = services.singleWhere((s) => s['name'] == 'close_popup');
      expect(close['supportsResponse'], isTrue);
      expect(close['args'], isEmpty);
    });

    test('open_popup wakes the kiosk and clears what would cover it', () async {
      final surface = EspEntitySurface(bus, commands, Logger(), settings);
      expect(
        await surface.handleService('open_popup', {'popup': 'home#entrance'}),
        isEmpty,
      );
      expect(calls.map((c) => c.$1), [
        'stopScreensaver',
        'screenOn',
        'hideCameraView',
        'hideOverlayPage',
        'openNativePopup',
      ]);
      expect(calls.last.$2, {'popup': 'home#entrance'});
    });

    test('a popup that does not open is an error', () async {
      answer = const CommandResult.fail('no dashboard home');
      final surface = EspEntitySurface(bus, commands, Logger(), settings);
      await expectLater(
        surface.handleService('open_popup', {'popup': 'home#entrance'}),
        throwsStateError,
      );
    });

    test('close_popup closes it', () async {
      final surface = EspEntitySurface(bus, commands, Logger(), settings);
      expect(await surface.handleService('close_popup', const {}), isEmpty);
      expect(calls.single.$1, 'closeNativePopup');
    });
  });

  group('ESPHome open_url and close_url', () {
    late List<(String, Map<String, Object?>)> calls;

    setUp(() {
      calls = [];
      for (final name in ['stopScreensaver', 'screenOn', 'showLinkPage']) {
        commands.register(
          Command(
            name: name,
            description: 'stub',
            handler: (p) async {
              calls.add((name, p));
              return const CommandResult.ok();
            },
          ),
        );
      }
      commands.register(
        Command(
          name: 'hideOverlayPage',
          description: 'stub',
          handler: (p) async {
            calls.add(('hideOverlayPage', p));
            return const CommandResult.ok();
          },
        ),
      );
    });

    test('both actions are listed and answer', () {
      final surface = EspEntitySurface(bus, commands, Logger(), settings);
      final services = surface.buildServices();
      final open = services.singleWhere((s) => s['name'] == 'open_url');
      expect(open['supportsResponse'], isTrue);
      expect(open['args'], [
        {'name': 'url', 'type': 'string'},
        {'name': 'hold_mode', 'type': 'bool'},
      ]);
      final close = services.singleWhere((s) => s['name'] == 'close_url');
      expect(close['supportsResponse'], isTrue);
      expect(close['args'], isEmpty);
    });

    test('open_url wakes the kiosk and shows the link page', () async {
      final surface = EspEntitySurface(bus, commands, Logger(), settings);
      expect(
        await surface.handleService('open_url', {
          'url': ' https://example.com/recipe ',
        }),
        isEmpty,
      );
      expect(calls.map((c) => c.$1), [
        'stopScreensaver',
        'screenOn',
        'showLinkPage',
      ]);
      expect(calls.last.$2, {
        'url': 'https://example.com/recipe',
        'hold': false,
      });
    });

    test('open_url passes hold_mode through to the link page', () async {
      final surface = EspEntitySurface(bus, commands, Logger(), settings);
      await surface.handleService('open_url', {
        'url': 'https://example.com/recipe',
        'hold_mode': true,
      });
      expect(calls.last.$2, {
        'url': 'https://example.com/recipe',
        'hold': true,
      });
    });

    test('open_url refuses anything but a web address', () async {
      final surface = EspEntitySurface(bus, commands, Logger(), settings);
      for (final url in ['', '   ', 'example.com', 'ftp://x/y', 'http://']) {
        await expectLater(
          surface.handleService('open_url', {'url': url}),
          throwsA(isA<StateError>()),
          reason: url,
        );
      }
      expect(calls, isEmpty);
    });

    test('close_url drops the overlay', () async {
      final surface = EspEntitySurface(bus, commands, Logger(), settings);
      expect(await surface.handleService('close_url', const {}), isEmpty);
      expect(calls.map((c) => c.$1), ['hideOverlayPage']);
    });
  });

  group('ESPHome shizuku_command', () {
    late List<Map<String, Object?>> calls;
    late CommandResult answer;

    setUp(() {
      calls = [];
      answer = const CommandResult.ok({
        'exit_code': 0,
        'stdout': 'uid=2000(shell)\n',
        'stderr': '',
        'timed_out': false,
        'truncated': false,
      });
      commands.register(
        Command(
          name: 'runShizukuCommand',
          description: 'stub',
          handler: (p) async {
            calls.add(p);
            return answer;
          },
        ),
      );
    });

    test('is listed with a command and a timeout', () {
      final surface = EspEntitySurface(bus, commands, Logger(), settings);
      final action = surface.buildServices().singleWhere(
        (s) => s['name'] == 'shizuku_command',
      );
      expect(action['supportsResponse'], isTrue);
      expect(action['args'], [
        {'name': 'command', 'type': 'string'},
        {'name': 'timeout', 'type': 'int'},
      ]);
    });

    test('answers with the command output', () async {
      final surface = EspEntitySurface(bus, commands, Logger(), settings);
      final response = await surface.handleService('shizuku_command', {
        'command': 'id',
        'timeout': 5,
      });
      expect(calls.single, {'command': 'id', 'timeout': 5});
      expect(response?['exit_code'], 0);
      expect(response?['stdout'], 'uid=2000(shell)\n');
    });

    test('a Shizuku that cannot run the command is an error', () async {
      answer = const CommandResult.fail(
        'Shizuku is not installed on this device',
      );
      final surface = EspEntitySurface(bus, commands, Logger(), settings);
      await expectLater(
        surface.handleService('shizuku_command', {
          'command': 'id',
          'timeout': 0,
        }),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Shizuku is not installed on this device',
          ),
        ),
      );
    });

    test('long output is cut to fit one ESPHome frame', () {
      final fitted = fitCommandResponse({
        'exit_code': 0,
        'stdout': '"\u0001é' * 12000,
        'stderr': 'x' * 32768,
        'timed_out': false,
        'truncated': false,
      });
      expect(utf8.encode(jsonEncode(fitted)).length, lessThanOrEqualTo(48000));
      expect((fitted['stderr'] as String).length, 4096);
      expect((fitted['stdout'] as String), isNotEmpty);
      expect(fitted['truncated'], isTrue);
      final small = {'exit_code': 1, 'stdout': 'ok', 'stderr': 'no'};
      expect(fitCommandResponse(small), small);
    });
  });
}
