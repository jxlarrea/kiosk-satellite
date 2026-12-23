import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/alarms/alarm_manager.dart';
import 'package:kiosk_satellite/managers/alarms/alarm_model.dart';
import 'package:kiosk_satellite/managers/music_library/library_model.dart';
import 'package:kiosk_satellite/managers/music_library/music_pick.dart';
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An alarm with music from the library rings with it through the music
/// commands, falls back to its tone when the music cannot play and stops
/// the music on Snooze and Stop. 2026-10-02 is a Friday.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('kiosk_satellite/alarms');

  late SettingsManager settings;
  late AlarmManager alarms;
  var built = false;
  late List<String> native;
  late List<(String, Map<String, Object?>)> music;
  late List<String> trace;
  late DateTime now;
  var musicPlays = true;
  Completer<void>? hold;

  const pick = MusicPick(
    source: 'ma',
    item: LibraryItem(
      id: 'library://playlist/7',
      kind: LibraryKind.playlist,
      title: 'Sunday Morning',
      raw: {'item_id': '7'},
    ),
    shuffle: true,
    speaker: 'ma:kitchen',
    speakerName: 'Kitchen',
  );

  Future<void> build({
    Object? with_ = pick,
    bool ease = false,
    bool? keepMusic,
    bool keepMusicDefault = false,
    MusicPick? fallback,
  }) async {
    SharedPreferences.setMockInitialValues({
      if (fallback != null) 'ks.alarms.music': jsonEncode(fallback.toJson()),
      if (keepMusicDefault) 'ks.alarms.keep_music': true,
      'ks.alarms.list': jsonEncode([
        {
          'id': 'a',
          'time': '07:00',
          'days': [0, 1, 2, 3, 4, 5, 6],
          'on': true,
          'tone': 'builtin',
          'ease': ease,
          'music': ?(with_ is MusicPick ? with_.toJson() : with_),
          'keepMusic': ?keepMusic,
        },
      ]),
    });
    native = [];
    music = [];
    trace = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          native.add(call.method);
          return call.method == 'ring' ? true : null;
        });
    final bus = EventBus();
    bus.on<VoiceInteractionChanged>().listen((e) {
      if (e.reason == 'alarm') trace.add('hold:${e.active}');
    });
    final log = Logger();
    final commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    for (final name in [
      'bringToFront',
      'screenOn',
      'stopScreensaver',
      'alarmBrightness',
      'setStopWordArmed',
      'alarmTakeover',
      'holdScreensaver',
    ]) {
      commands.register(
        Command(
          name: name,
          description: 'stub',
          handler: (_) async => const CommandResult.ok(),
        ),
      );
    }
    for (final name in ['musicPickStart', 'musicPickStop']) {
      commands.register(
        Command(
          name: name,
          description: 'stub',
          handler: (p) async {
            music.add((name, p));
            trace.add(name);
            final wait = hold;
            if (name == 'musicPickStart' && wait != null) {
              hold = null;
              await wait.future;
            }
            return name == 'musicPickStart' && !musicPlays
                ? const CommandResult.fail('the speaker did not start playing')
                : const CommandResult.ok();
          },
        ),
      );
    }
    alarms = AlarmManager(bus, commands, log, settings, clock: () => now);
    built = true;
    await alarms.init();
    await pumpEventQueue();
  }

  /// Waits for the tone, whose sound is read from a real file first.
  Future<void> rings() async {
    final clock = Stopwatch()..start();
    while (!native.contains('ring') && clock.elapsed.inSeconds < 10) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(native, contains('ring'));
  }

  tearDown(() async {
    if (built) await alarms.dispose();
    built = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    musicPlays = true;
  });

  test('the pick survives the alarm list round trip', () {
    final alarm = Alarm.fromJson({
      'id': 'a',
      'time': '07:00',
      'music': pick.toJson(),
    })!;
    expect(alarm.music, pick);
    expect(alarm.music!.item!.raw, {'item_id': '7'});
    expect(Alarm.fromJson(alarm.toJson())!.music, pick);
    expect(Alarm.fromJson({'id': 'a', 'time': '07:00'})!.music, isNull);
    expect(
      Alarm.fromJson({
        'id': 'a',
        'time': '07:00',
        'music': {'source': 'spotify'},
      })!.music,
      isNull,
    );
  });

  test('it rings with the music on its speaker, not the tone', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build();
    expect(alarms.status.value.phase, AlarmPhase.ringing);
    final start = music.single;
    expect(start.$1, 'musicPickStart');
    expect(start.$2['owner'], 'alarm');
    expect(start.$2['repeat'], isTrue);
    expect(start.$2['volume'], 70);
    expect(start.$2['easeMs'], 0);
    expect((start.$2['pick'] as Map)['speaker'], 'ma:kitchen');
    expect(native, isNot(contains('ring')));
  });

  test('the music eases in when the alarm does', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build(ease: true);
    expect(music.single.$2['easeMs'], 30000);
  });

  test('the tone rings when the music cannot play', () async {
    musicPlays = false;
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build();
    expect(music.map((m) => m.$1), ['musicPickStart']);
    await rings();
    // Stop has no music left to stop.
    await alarms.stop();
    expect(music.map((m) => m.$1), ['musicPickStart']);
  });

  test('snooze and stop stop the music', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build();
    await alarms.snooze();
    expect(music.last.$1, 'musicPickStop');
    expect(music.last.$2['owner'], 'alarm');
    now = DateTime(2026, 10, 2, 7, 10, 6);
    await alarms.check();
    await pumpEventQueue();
    expect(music.where((m) => m.$1 == 'musicPickStart'), hasLength(2));
    await alarms.stop();
    expect(music.last.$1, 'musicPickStop');
  });

  test('switched on just after its time, it waits for the next', () async {
    now = DateTime(2026, 10, 2, 6, 0);
    await build();
    await alarms.setEnabled('a', false);
    now = DateTime(2026, 10, 2, 7, 2);
    await alarms.check();
    expect(await alarms.setEnabled('a', true), isTrue);
    await alarms.check();
    await pumpEventQueue();
    expect(alarms.status.value.phase, AlarmPhase.idle);
    expect(music, isEmpty);
    expect(alarms.status.value.next?.at, DateTime(2026, 10, 3, 7));
  });

  test('a stale start leaves the newer ring its music', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    // The first ring's start finishes only after a snooze and a second
    // ring: the snooze stops music, the late start never stops the second
    // ring's.
    final first = Completer<void>();
    hold = first;
    await build();
    await alarms.snooze();
    int stops() => music.where((m) => m.$1 == 'musicPickStop').length;
    expect(stops(), 1);
    now = DateTime(2026, 10, 2, 7, 10, 6);
    await alarms.check();
    await pumpEventQueue();
    expect(alarms.status.value.phase, AlarmPhase.ringing);
    expect(music.where((m) => m.$1 == 'musicPickStart'), hasLength(2));
    first.complete();
    await pumpEventQueue();
    expect(stops(), 1);
    expect(alarms.status.value.phase, AlarmPhase.ringing);
  });

  test('an alarm without its own music rings the default', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build(with_: null, fallback: pick.copyWith(speaker: 'ma:office'));
    expect(music.single.$1, 'musicPickStart');
    expect((music.single.$2['pick'] as Map)['speaker'], 'ma:office');
    expect(native, isNot(contains('ring')));
  });

  test('None rings the tone over the default', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build(with_: 'none', fallback: pick);
    expect(music, isEmpty);
    await rings();
  });

  test('None and the default survive the list round trip', () {
    final none = Alarm.fromJson({'id': 'a', 'time': '07:00', 'music': 'none'})!;
    expect(none.noMusic, isTrue);
    expect(none.toJson()['music'], 'none');
    expect(none.musicWith(pick), isNull);
    final follows = Alarm.fromJson({'id': 'a', 'time': '07:00'})!;
    expect(follows.toJson().containsKey('music'), isFalse);
    expect(follows.musicWith(pick), pick);
    final own = follows.copyWith(music: () => pick);
    expect(own.musicWith(null), pick);
  });

  test('an alarm without music rings its tone as before', () async {
    now = DateTime(2026, 10, 2, 7, 0, 5);
    await build(with_: null);
    expect(music, isEmpty);
    await rings();
  });

  test('a random pick and Shuffle only where it means something', () {
    const random = MusicPick(source: 'ma', random: RandomPick.tracks);
    expect(random.isRandom, isTrue);
    expect(random.canShuffle, isFalse);
    expect(MusicPick.fromJson(random.toJson()), random);
    const albums = MusicPick(
      source: 'sonos',
      random: RandomPick.albums,
      shuffle: true,
    );
    expect(albums.canShuffle, isTrue);
    expect(MusicPick.fromJson(albums.toJson())!.shuffle, isTrue);
    final track = MusicPick(
      source: 'ma',
      item: const LibraryItem(id: 't', kind: LibraryKind.track, title: 'T'),
      shuffle: true,
    );
    expect(track.toJson()['shuffle'], isFalse);
  });

  test('keepMusic survives the alarm list round trip', () {
    final follows = Alarm.fromJson({'id': 'a', 'time': '07:00'})!;
    expect(follows.keepMusic, isNull);
    expect(follows.toJson().containsKey('keepMusic'), isFalse);
    final kept = Alarm.fromJson({
      'id': 'a',
      'time': '07:00',
      'keepMusic': true,
    })!;
    expect(kept.keepMusic, isTrue);
    expect(kept.toJson()['keepMusic'], isTrue);
    final stopped = kept.copyWith(keepMusic: () => false);
    expect(stopped.keepMusic, isFalse);
    expect(Alarm.fromJson(stopped.toJson())!.keepMusic, isFalse);
  });

  test(
    'Stop leaves the music playing when Keep music playing after Stop is on',
    () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build(keepMusicDefault: true);
      trace.clear();
      await alarms.stop();
      expect(alarms.status.value.phase, AlarmPhase.idle);
      expect(music.last.$1, 'musicPickStop');
      expect(music.last.$2, {'owner': 'alarm', 'keepPlaying': true});
      // Release the alarm hold before handing the player back so Sendspin
      // does not briefly duck the playing music.
      expect(trace, ['hold:false', 'musicPickStop']);
    },
  );

  test(
    'per-alarm keepMusic overrides the default in both directions',
    () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build(keepMusic: true, keepMusicDefault: false);
      await alarms.stop();
      expect(music.last.$2, {'owner': 'alarm', 'keepPlaying': true});

      await alarms.dispose();
      built = false;
      await build(keepMusic: false, keepMusicDefault: true);
      await alarms.stop();
      expect(music.last.$2, {'owner': 'alarm'});
    },
  );

  test(
    'Snooze and Silence after still stop the music when keepMusic is on',
    () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build(keepMusic: true);
      await alarms.snooze();
      expect(music.last.$1, 'musicPickStop');
      expect(music.last.$2, {'owner': 'alarm'});

      now = DateTime(2026, 10, 2, 7, 10, 6);
      await alarms.check();
      await pumpEventQueue();
      expect(alarms.status.value.phase, AlarmPhase.ringing);

      // Silence after (default 10 minutes) stops the music.
      now = DateTime(2026, 10, 2, 7, 20, 6);
      await alarms.check();
      await pumpEventQueue();
      expect(alarms.status.value.phase, AlarmPhase.idle);
      expect(music.last.$1, 'musicPickStop');
      expect(music.last.$2, {'owner': 'alarm'});
    },
  );

  test(
    'deleting or turning off a ringing alarm still stops the music',
    () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      await build(keepMusic: true);
      await alarms.setEnabled('a', false);
      expect(music.last.$2, {'owner': 'alarm'});

      await alarms.dispose();
      built = false;
      await build(keepMusic: true);
      await alarms.delete('a');
      expect(music.last.$2, {'owner': 'alarm'});
    },
  );

  test(
    'a late musicPickStart return after a keep-playing Stop does not stop it',
    () async {
      now = DateTime(2026, 10, 2, 7, 0, 5);
      final starting = Completer<void>();
      hold = starting;
      await build(keepMusic: true);
      await alarms.stop();
      expect(music.last.$1, 'musicPickStop');
      expect(music.last.$2, {'owner': 'alarm', 'keepPlaying': true});
      starting.complete();
      await pumpEventQueue();
      expect(music.where((m) => m.$1 == 'musicPickStop'), hasLength(1));
    },
  );
}
