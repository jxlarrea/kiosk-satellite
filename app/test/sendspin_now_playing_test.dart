import 'dart:convert';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:kiosk_satellite/l10n/generated/ui_strings.dart';
import 'package:kiosk_satellite/l10n/generated/ui_strings_en.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/screensaver/screensaver_manager.dart';
import 'package:kiosk_satellite/managers/sendspin/ma_remote_player.dart';
import 'package:kiosk_satellite/managers/sendspin/lyrics.dart';
import 'package:kiosk_satellite/managers/sendspin/music_assistant_api.dart';
import 'package:kiosk_satellite/managers/sendspin/sendspin_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/ui/sendspin_player_overlay.dart';
import 'package:kiosk_satellite/ui/lyrics_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PlayerMessages extends UiStringsEn {
  @override
  String get mediaPause => 'TEST pause';
  @override
  String get mediaNextTrack => 'TEST next track';
  @override
  String get mediaShowQueue => 'TEST show queue';
  @override
  String get mediaHideQueue => 'TEST hide queue';
  @override
  String get mediaNowPlaying => 'TEST playing heading';
  @override
  String get mediaUpNext => 'TEST queue heading';
  @override
  String get mediaChapters => 'TEST chapters';
  @override
  String mediaUnnamedChapter(String number) => 'TEST chapter $number';
}

class _PlayerDelegate extends LocalizationsDelegate<UiStrings> {
  const _PlayerDelegate();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<UiStrings> load(Locale locale) => SynchronousFuture(
    locale.languageCode == 'es' ? _PlayerMessages() : UiStringsEn(),
  );
  @override
  bool shouldReload(_PlayerDelegate old) => false;
}

/// A Music Assistant that answers the few commands the view needs: one
/// queue, one track, and a favorite flag the commands flip.
class _FakeApi extends MusicAssistantApi {
  _FakeApi() : super(baseUrl: 'ma.local', token: 't');

  static bool favorite = false;
  static final calls = <String>[];
  static final args = <Map<String, Object?>>[];

  @override
  Future<MusicAssistantResult> call(
    String command, {
    Map<String, Object?> args = const {},
    Duration timeout = const Duration(seconds: 15),
  }) async {
    calls.add(command);
    _FakeApi.args.add(args);
    final Object result = switch (command) {
      'player_queues/get_active_queue' => {
        'queue_id': 'q1',
        'current_index': 1,
        'items': 3,
        'current_item': {
          'queue_item_id': 'item-a',
          'media_item': {'uri': 'library://track/1', 'name': 'Song'},
        },
      },
      'music/item_by_uri' => {
        'favorite': favorite,
        'item_id': '1',
        'media_type': 'track',
        'provider': 'library',
      },
      'music/favorites/add_item' => favorite = true,
      'music/favorites/remove_item' => favorite = false,
      'player_queues/items' => [
        {
          'queue_item_id': 'item-0',
          'index': 0,
          'name': 'Z - Before',
          'duration': 90,
          'media_item': {
            'name': 'Before',
            'artists': [
              {'name': 'Z'},
            ],
          },
        },
        {
          'queue_item_id': 'item-a',
          'index': 0,
          'name': 'A - Song',
          'duration': 100,
          'media_item': {
            'name': 'Song',
            'artists': [
              {'name': 'A'},
            ],
          },
        },
        {
          'queue_item_id': 'item-b',
          'index': 0,
          'name': 'B - Next',
          'duration': 250,
          'media_item': {
            'name': 'Next',
            'artists': [
              {'name': 'B'},
            ],
          },
        },
      ],
      _ => const [],
    };
    return MusicAssistantResult.success(result, const {});
  }

  @override
  Future<String?> fetchLyrics({
    required String title,
    required String artist,
    String album = '',
  }) async => null;

  @override
  Future<Map<String, Object?>?> fetchActiveQueueTrack({
    required String playerId,
  }) async => null;
}

class _FakeRemote extends MaRemotePlayer {
  _FakeRemote({
    required super.baseUrl,
    required super.token,
    required super.playerId,
    required super.onSnapshot,
    required super.log,
    super.label,
  });

  /// Whether the source plays from a Music Assistant queue.
  bool queue = true;

  @override
  bool get hasQueue => queue;

  @override
  void start() {}

  @override
  Future<void> stop() async {}
}

/// The Now Playing group: the full-screen view's media controls and the
/// launch-on-play switch. With the transport up a tap is a button press
/// and the close button is the way out; launch on play brings the view up
/// the moment playback starts instead of at the idle timeout.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('definitions', () {
    test('the rows form the Now Playing page under Media Player', () {
      final rows = defs.allSettings
          .where((d) => d.subpage == 'Now Playing')
          .toList();
      expect(rows.map((d) => d.category).toSet(), {'Sendspin'});
      expect(rows.map((d) => d.section).toSet().toList(), [
        'User Interface',
        'Screensaver',
      ]);
      final ui = rows.where((d) => d.section == 'User Interface').toList();
      final screensaver = rows
          .where((d) => d.section == 'Screensaver')
          .toList();
      expect(rows, [...ui, ...screensaver]);
      expect(
        ui,
        containsAll([
          defs.sendspinFullscreenOnPlay,
          defs.sendspinFullscreenControls,
          defs.sendspinFullscreenVolume,
          defs.sendspinFullscreenLayout,
          defs.sendspinFullscreenDoubleTap,
          defs.sendspinFullscreenCloseButton,
          defs.sendspinFullscreenMotion,
          defs.sendspinFullscreenReturn,
          defs.sendspinFullscreenReturnView,
          defs.sendspinFullscreenShortcut,
          defs.sendspinSpeakerPill,
          defs.sendspinQueueArt,
        ]),
      );
      expect(screensaver, [
        defs.sendspinFullscreen,
        defs.sendspinFullscreenSplit,
        defs.sendspinFullscreenPhotoFill,
        defs.sendspinFullscreenOverrideBrightness,
        defs.sendspinFullscreenSplitHideArt,
        defs.sendspinFullscreenSplitHideLyrics,
      ]);
      expect(defs.sendspinFullscreenSplit.defaultValue, isFalse);
      // Issue #1662: both off by default, under Show alongside screensaver.
      for (final def in [
        defs.sendspinFullscreenSplitHideArt,
        defs.sendspinFullscreenSplitHideLyrics,
      ]) {
        expect(def.defaultValue, isFalse);
        expect(def.dependsOn, defs.sendspinFullscreenSplit.key);
      }
      expect(defs.sendspinFullscreenLayout.defaultValue, 'vertical');
      // The view opens from Compass, the drawer and the commands with only
      // the player on, so its rows follow the player. Only the launch on
      // play belongs to "Now Playing" instead of the screensaver.
      expect(
        defs.sendspinFullscreenSplit.dependsOn,
        defs.sendspinPlayerActive.key,
      );
      expect(defs.sendspinFullscreenOverrideBrightness.defaultValue, isFalse);
      expect(
        defs.sendspinFullscreenOverrideBrightness.dependsOn,
        defs.sendspinFullscreenSplit.key,
      );
      expect(defs.sendspinFullscreenPhotoFill.defaultValue, 'always');
      expect(defs.sendspinFullscreenPhotoFill.options, [
        'default',
        'off',
        'smart',
        'always',
      ]);
      expect(
        defs.sendspinFullscreenPhotoFill.dependsOn,
        defs.sendspinFullscreenSplit.key,
      );
      expect(defs.sendspinQueueArt.defaultValue, isTrue);
      expect(defs.sendspinQueueArt.subpage, 'Now Playing');
      expect(defs.sendspinSpeakerPill.subpage, 'Now Playing');
      expect(defs.sendspinSpeakerPill.dependsOn, 'sendspin.player_active');
      for (final def in [
        defs.sendspinLyricsEnabled,
        defs.sendspinLyricsSource,
        defs.sendspinLyricsFallback,
        defs.sendspinLyricsHideRadio,
        defs.sendspinLyricsOffset,
      ]) {
        expect(def.subpage, 'Lyrics');
      }
      expect(defs.sendspinLyricsEnabled.defaultValue, isTrue);
      expect(defs.sendspinLyricsSource.defaultValue, 'lrclib');
      expect(defs.sendspinLyricsFallback.defaultValue, isTrue);
      expect(defs.sendspinLyricsHideRadio.defaultValue, isTrue);
      expect(defs.sendspinLyricsHideRadio.dependsOn, 'sendspin.lyrics_enabled');
      expect(defs.sendspinLyricsFallback.dependsOn, 'sendspin.lyrics_source');
      expect(defs.sendspinLyricsFallback.dependsOnValue, 'lrclib');
      expect(defs.sendspinLyricsOffset.dependsOn, 'sendspin.lyrics_enabled');
      expect(defs.sendspinFullscreenDoubleTap.defaultValue, isFalse);
      expect(
        defs.sendspinFullscreenDoubleTap.dependsOn,
        'sendspin.fullscreen_controls',
      );
      expect(defs.sendspinFullscreenCloseButton.defaultValue, isFalse);
      expect(
        defs.sendspinFullscreenCloseButton.dependsOn,
        'sendspin.fullscreen_double_tap',
      );
      // The view's own buttons flip lyrics and the queue and the choice
      // sticks: neither draws a settings row any more.
      expect(defs.sendspinFullscreenQueue.hidden, isTrue);
      expect(defs.sendspinLyrics.hidden, isTrue);
      expect(defs.sendspinFullscreenQueue.defaultValue, isFalse);
      expect(defs.sendspinFullscreenShortcut.defaultValue, isFalse);
      expect(
        defs.sendspinFullscreenShortcut.dependsOn,
        'sendspin.player_active',
      );
    });

    test('controls and launch on play default on', () {
      expect(defs.sendspinFullscreenControls.defaultValue, isTrue);
      expect(defs.sendspinFullscreenOnPlay.defaultValue, isTrue);
      expect(
        defs.sendspinFullscreenControls.dependsOn,
        'sendspin.player_active',
      );
      expect(defs.sendspinFullscreenOnPlay.dependsOn, 'sendspin.fullscreen');
    });

    test('no Now Playing row hangs off the screensaver takeover but one', () {
      final behind = [
        for (final def in defs.allSettings)
          if (def.dependsOn == defs.sendspinFullscreen.key) def.key,
      ];
      expect(behind, [defs.sendspinFullscreenOnPlay.key]);
    });
  });

  group('screensaver manager', () {
    late EventBus bus;
    late ScreensaverManager saver;

    Future<void> build(Map<String, Object> extra) async {
      SharedPreferences.setMockInitialValues({
        'ks.screensaver.mode': 'clock',
        'ks.sendspin.fullscreen': true,
        ...extra,
      });
      bus = EventBus();
      final log = Logger();
      final commands = CommandRegistry(log);
      final settings = SettingsManager(bus, commands, log);
      await settings.init();
      saver = ScreensaverManager(bus, commands, log, settings);
      await saver.init();
    }

    Future<void> showNowPlaying() async {
      bus.publish(const SendspinNowPlayingChanged(active: true, playing: true));
      await pumpEventQueue();
      await saver.start();
      await pumpEventQueue();
      expect(saver.isActive, isTrue);
    }

    test(
      'a session opened for Now Playing shows it with the takeover off',
      () async {
        // The view opens from Compass, the drawer and the commands without
        // "Now Playing" instead of the screensaver, which only decides what
        // an idle screensaver shows.
        await build({'ks.sendspin.fullscreen': false});
        final shown = <bool>[];
        bus.on<FullscreenViewChanged>().listen((e) {
          if (e.view == 'nowPlaying') shown.add(e.shown);
        });
        bus.publish(
          const SendspinNowPlayingChanged(active: true, playing: true),
        );
        await pumpEventQueue();
        await saver.start();
        await pumpEventQueue();
        expect(saver.isActive, isTrue);
        expect(saver.nowPlayingShown, isFalse);
        await saver.stop();
        await pumpEventQueue();
        await saver.start(forNowPlaying: true, byHand: true);
        await pumpEventQueue();
        expect(saver.nowPlayingShown, isTrue);
        expect(shown, [true]);
        await saver.stop();
        await pumpEventQueue();
        expect(shown, [true, false]);
      },
    );

    test('with controls up a touch does not dismiss', () async {
      await build({});
      await showNowPlaying();
      saver.notifyActivity('touch');
      saver.notifyActivity('touch_page');
      saver.notifyActivity('key');
      await pumpEventQueue();
      expect(saver.isActive, isTrue);
    });

    test('the close button and every other source still dismiss', () async {
      await build({});
      await showNowPlaying();
      saver.notifyActivity('close');
      await pumpEventQueue();
      expect(saver.isActive, isFalse);

      await showNowPlaying();
      saver.notifyActivity('screen on');
      await pumpEventQueue();
      expect(saver.isActive, isFalse);
    });

    test('double tap to dismiss: two taps close it, one does not', () async {
      await build({'ks.sendspin.fullscreen_double_tap': true});
      var now = DateTime(2026, 9, 2, 1);
      saver.clock = () => now;
      await showNowPlaying();
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.isActive, isTrue);
      now = now.add(const Duration(milliseconds: 300));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.isActive, isFalse);
    });

    test('double tap to dismiss: a slow tap is one tap, not two', () async {
      // One finger reports twice, the kiosk screen's Listener as it lands
      // and the view's gesture detector as it lifts; held past the
      // debounce, the lift used to pass for the second tap.
      await build({'ks.sendspin.fullscreen_double_tap': true});
      var now = DateTime(2026, 9, 2, 1);
      saver.clock = () => now;
      await showNowPlaying();
      saver.notifyActivity('touch');
      now = now.add(const Duration(milliseconds: 250));
      saver.notifyActivity('tap');
      await pumpEventQueue();
      expect(saver.isActive, isTrue);
      // A second finger inside the window still closes it.
      now = now.add(const Duration(milliseconds: 100));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.isActive, isFalse);
    });

    test('double tap to dismiss leaves the controls alone', () async {
      // A quick double press on Next: the view's control listener marks
      // each touch before the kiosk screen reports it.
      await build({'ks.sendspin.fullscreen_double_tap': true});
      var now = DateTime(2026, 9, 2, 1);
      saver.clock = () => now;
      await showNowPlaying();
      saver.markControlTouch();
      saver.notifyActivity('touch');
      now = now.add(const Duration(milliseconds: 300));
      saver.markControlTouch();
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.isActive, isTrue);
      // The key and page sources stay out of the chain either way.
      saver.notifyActivity('key');
      saver.notifyActivity('touch_page');
      await pumpEventQueue();
      expect(saver.isActive, isTrue);
    });

    test('without controls a touch dismisses as before', () async {
      await build({'ks.sendspin.fullscreen_controls': false});
      await showNowPlaying();
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.isActive, isFalse);
    });

    // As the view Compass rests on, Now Playing would only open again
    // (issue #1452).
    test('as the Compass center a tap and a key leave it up', () async {
      await build({'ks.sendspin.fullscreen_controls': false});
      saver.compassCenterIsNowPlaying = () => true;
      await showNowPlaying();
      expect(saver.nowPlayingIsCenter, isTrue);
      saver.notifyActivity('touch');
      saver.notifyActivity('tap');
      saver.notifyActivity('key');
      await pumpEventQueue();
      expect(saver.isActive, isTrue);
      // Everything that is not a hand on the view still closes it.
      saver.notifyActivity('screen on');
      await pumpEventQueue();
      expect(saver.isActive, isFalse);
    });

    test('as the Compass center motion leaves it up', () async {
      await build({
        'ks.sendspin.fullscreen_motion': true,
        'ks.screensaver.dismiss_on_motion': true,
      });
      var center = true;
      saver.compassCenterIsNowPlaying = () => center;
      await showNowPlaying();
      for (final source in ['motion', 'face', 'person', 'proximity']) {
        saver.notifyActivity(source);
      }
      await pumpEventQueue();
      expect(saver.isActive, isTrue);
      // On a side of the layout motion closes it, as the switch says.
      center = false;
      saver.notifyActivity('motion');
      await pumpEventQueue();
      expect(saver.isActive, isFalse);
    });

    test('as the Compass center a double tap leaves it up', () async {
      await build({'ks.sendspin.fullscreen_double_tap': true});
      saver.compassCenterIsNowPlaying = () => true;
      var now = DateTime(2026, 9, 2, 1);
      saver.clock = () => now;
      await showNowPlaying();
      saver.notifyActivity('touch');
      now = now.add(const Duration(milliseconds: 300));
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.isActive, isTrue);
    });

    test('on a side of the layout a tap closes it', () async {
      await build({'ks.sendspin.fullscreen_controls': false});
      var center = true;
      saver.compassCenterIsNowPlaying = () => center;
      await showNowPlaying();
      center = false;
      expect(saver.nowPlayingIsCenter, isFalse);
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.isActive, isFalse);
    });

    test('the screensaver over a Now Playing center keeps its tap', () async {
      // Music stopped: the slot shows the clock, which is not the center
      // view and closes on a tap.
      await build({});
      saver.compassCenterIsNowPlaying = () => true;
      // The screensaver first, then the music: a session that music
      // opened would end with it.
      await saver.start();
      bus.publish(const SendspinNowPlayingChanged(active: true, playing: true));
      await pumpEventQueue();
      expect(saver.nowPlayingIsCenter, isTrue);
      bus.publish(const SendspinNowPlayingChanged(active: false));
      await pumpEventQueue();
      expect(saver.isActive, isTrue);
      expect(saver.nowPlayingIsCenter, isFalse);
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.isActive, isFalse);
    });

    test('a key wakes a Now Playing center whose panel is off', () async {
      await build({'ks.sendspin.fullscreen_controls': false});
      saver.compassCenterIsNowPlaying = () => true;
      await showNowPlaying();
      bus.publish(const ScreenStateChanged(on: false, source: 'app'));
      await pumpEventQueue();
      expect(saver.nowPlayingIsCenter, isFalse);
      saver.notifyActivity('key');
      await pumpEventQueue();
      expect(saver.isActive, isFalse);
    });

    test('the regular screensaver keeps its touch dismissal', () async {
      // Music stopped mid-session: the slot shows the clock again and a
      // tap must take it down, controls setting or not.
      await build({});
      await showNowPlaying();
      bus.publish(const SendspinNowPlayingChanged(active: false));
      await pumpEventQueue();
      saver.notifyActivity('touch');
      await pumpEventQueue();
      expect(saver.isActive, isFalse);
    });

    test('launch on play starts the session when playback starts', () async {
      await build({});
      expect(saver.isActive, isFalse);
      bus.publish(const SendspinNowPlayingChanged(active: true, playing: true));
      await pumpEventQueue();
      expect(saver.isActive, isTrue);
      expect(saver.activeView.value, 'clock');
    });

    test('music an alarm plays never launches Now Playing', () async {
      // The followed player is lent to the alarm: the music is the
      // alarm's, and the alarm stays on screen.
      await build({
        'ks.sendspin.handoff':
            '{"owners":["alarm"],"original":{"source":"","player":"",'
            '"name":""},"player":"ma:kitchen"}',
      });
      bus.publish(const SendspinNowPlayingChanged(active: true, playing: true));
      await pumpEventQueue();
      expect(saver.isActive, isFalse);
    });

    test('switched off, playback waits for the idle timeout', () async {
      await build({'ks.sendspin.fullscreen_on_play': false});
      bus.publish(const SendspinNowPlayingChanged(active: true, playing: true));
      await pumpEventQueue();
      expect(saver.isActive, isFalse);
    });

    test(
      'a schedule can prevent Now Playing from launching on playback',
      () async {
        await build({
          'ks.screensaver.schedule_enabled': true,
          'ks.screensaver.schedule':
              '[{"at":"00:00","mode":"clock","now_playing":false}]',
        });
        bus.publish(
          const SendspinNowPlayingChanged(active: true, playing: true),
        );
        await pumpEventQueue();
        expect(saver.isActive, isFalse);
        await saver.dispose();
      },
    );

    test('launch on play needs the Now Playing view itself', () async {
      await build({
        'ks.sendspin.fullscreen': false,
        'ks.sendspin.fullscreen_on_play': true,
      });
      bus.publish(const SendspinNowPlayingChanged(active: true, playing: true));
      await pumpEventQueue();
      expect(saver.isActive, isFalse);
    });

    test('playback stopping never launches anything', () async {
      await build({'ks.sendspin.fullscreen_on_play': true});
      bus.publish(const SendspinNowPlayingChanged(active: false));
      await pumpEventQueue();
      expect(saver.isActive, isFalse);
    });

    test('the remote snapshot carries the queue shuffle state', () {
      final snap = queueTrackSnapshot({
        'shuffle_enabled': true,
        'current_item': {'name': 'Song', 'duration': 100},
      });
      expect(snap?['shuffle'], isTrue);
    });

    test(
      'a paused track appearing under the controls does not launch',
      () async {
        // The hold publishes active without playing: the view has
        // something to show, but nothing started.
        await build({'ks.sendspin.fullscreen_on_play': true});
        bus.publish(const SendspinNowPlayingChanged(active: true));
        await pumpEventQueue();
        expect(saver.isActive, isFalse);
      },
    );
  });

  group('paused hold', () {
    // A pause under the controls keeps the view (paused, with its play
    // button) as long as the floating card keeps its paused look; a track
    // going away, the controls going off or the hold running out gives
    // the regular screensaver back. Driven through the remote follower,
    // whose snapshots land on the same path as the local player's.
    const channel = MethodChannel('kiosk_satellite/sendspin');
    late EventBus bus;
    late SettingsManager settings;
    late SendspinManager sendspin;
    late CommandRegistry commands;
    late List<SendspinNowPlayingChanged> events;
    _FakeRemote? fake;

    Future<void> build({Map<String, Object> extra = const {}}) async {
      SharedPreferences.setMockInitialValues({
        'ks.sendspin.ma_url': 'ma.local',
        'ks.sendspin.ma_token': 'token',
        'ks.sendspin.player': 'ma:p1',
        'ks.sendspin.player_source': 'ma',
        'ks.sendspin.player_name': 'Kitchen',
        'ks.sendspin.fullscreen': true,
        ...extra,
      });
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      bus = EventBus();
      final log = Logger();
      commands = CommandRegistry(log);
      settings = SettingsManager(bus, commands, log);
      await settings.init();
      sendspin = SendspinManager(bus, commands, log, settings);
      sendspin.apiFactory = ({required baseUrl, required token}) => _FakeApi();
      sendspin.remoteFactory =
          ({
            required baseUrl,
            required token,
            required playerId,
            required onSnapshot,
            required log,
            String label = 'remote player',
            bool showInputs = false,
            bool showBluetooth = true,
          }) => fake = _FakeRemote(
            baseUrl: baseUrl,
            token: token,
            playerId: playerId,
            onSnapshot: onSnapshot,
            log: log,
            label: label,
          );
      events = [];
      bus.on<SendspinNowPlayingChanged>().listen(events.add);
      await sendspin.init();
      await Future<void>.delayed(Duration.zero);
      addTearDown(sendspin.dispose);
    }

    test('picking where Now Playing lands keeps the music going', () async {
      // Issue #899: the two rows are read at the screensaver's edges, so
      // changing them must not restart the player under the music.
      await build(
        extra: {
          'ks.sendspin.player': '',
          'ks.sendspin.player_source': '',
          'ks.sendspin.enabled': true,
          'ks.sendspin.client_id': 'abc123',
        },
      );
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            return null;
          });
      await settings.set(defs.sendspinFullscreenReturn, 'custom');
      await settings.set(defs.sendspinFullscreenReturnView, 'lovelace/radio');
      // Past the one second restart debounce.
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(calls, isNot(contains('stop')));
      expect(calls, isNot(contains('start')));
    });

    test(
      'lending this device to an alarm keeps the player connected',
      () async {
        // Issue #1580: the lend is kept in sendspin.handoff, and saving it
        // restarted the client, so Music Assistant dropped the alarm's play
        // while the player reconnected.
        await build(
          extra: {
            'ks.sendspin.player': '',
            'ks.sendspin.player_source': '',
            'ks.sendspin.enabled': true,
            'ks.sendspin.client_id': 'abc123',
          },
        );
        final calls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call.method);
              return null;
            });
        final lent = await commands.execute('mediaBorrow', const {
          'owner': 'alarm',
          'player': '',
          'name': 'Mi Clock',
        });
        expect(lent.ok, isTrue);
        expect(settings.get(defs.sendspinHandoff), isNotEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        expect(calls, isNot(contains('stop')));
        expect(calls, isNot(contains('start')));
        await commands.execute('mediaReturn', const {'owner': 'alarm'});
        expect(settings.get(defs.sendspinHandoff), isEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        expect(calls, isNot(contains('stop')));
        expect(calls, isNot(contains('start')));
      },
    );

    test(
      'the local player watches its queue for shuffle set elsewhere',
      () async {
        // Local mode with a server configured: the follower class is
        // pointed at this device's own player as a watcher.
        await build(
          extra: {
            'ks.sendspin.player': '',
            'ks.sendspin.player_source': '',
            'ks.sendspin.enabled': true,
            'ks.sendspin.client_id': 'abc123',
          },
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(fake, isNotNull);
        expect(fake!.playerId, 'abc123');
        expect(fake!.label, 'queue watcher');
        fake!.onSnapshot({'title': 'Song', 'playing': true, 'shuffle': true});
        final status = await commands.execute('sendspinStatus', const {});
        expect((status.data as Map)['shuffle'], isTrue);
        // The watcher never puts a card up: that is the local stream's job.
        expect(sendspin.nowPlaying.value, isNull);
      },
    );

    test(
      'the status carries a followed player\'s track, not the idle local one',
      () async {
        // Remote mode: the local client has no track; the followed player's
        // snapshot is what the surfaces show, so it is what the status says.
        await build();
        expect(fake, isNotNull);
        fake!.onSnapshot({
          'title': 'Song',
          'artist': 'Band',
          'album': 'Record',
          'artworkUrl': 'http://art/1.jpg',
          'playing': true,
          'supportedCommands': ['play', 'pause', 'next'],
        });
        final status =
            (await commands.execute('sendspinStatus', const {})).data as Map;
        expect(status['remotePlayer'], 'Kitchen');
        expect(status['title'], 'Song');
        expect(status['artist'], 'Band');
        expect(status['album'], 'Record');
        expect(status['artworkUrl'], 'http://art/1.jpg');
        expect(status['playing'], isTrue);
        expect(status['playbackState'], 'playing');
        expect(status['supportedCommands'], ['play', 'pause', 'next']);
        fake!.onSnapshot({'title': 'Song', 'playing': false});
        final paused =
            (await commands.execute('sendspinStatus', const {})).data as Map;
        expect(paused['playbackState'], 'paused');
        // Nothing followed: the fields stay the local client's.
        fake!.onSnapshot(null);
        final gone =
            (await commands.execute('sendspinStatus', const {})).data as Map;
        expect(gone['title'], isNull);
        expect(gone.containsKey('playbackState'), isFalse);
      },
    );

    test(
      'the artwork command serves the shown cover through the device',
      () async {
        await build();
        final asked = <String>[];
        sendspin.artworkFetcher = (url) async {
          asked.add(url);
          return Uint8List.fromList([0xFF, 0xD8, 0xFF, 0x00]);
        };
        // No track: nothing to fetch.
        final none = await commands.execute('sendspinArtwork', const {});
        expect(none.ok, isFalse);
        fake!.onSnapshot({
          'title': 'Song',
          'playing': true,
          'artworkUrl': 'https://ma.local:8095/imageproxy/a?size=512',
        });
        final first = await commands.execute('sendspinArtwork', const {});
        expect(first.ok, isTrue);
        expect(
          (first.data as Map)['url'],
          'https://ma.local:8095/imageproxy/a?size=512',
        );
        expect(base64Decode('${(first.data as Map)['data']}'), [
          0xFF,
          0xD8,
          0xFF,
          0x00,
        ]);
        // The same cover again comes from the cache, not a second fetch.
        await commands.execute('sendspinArtwork', const {});
        expect(asked, hasLength(1));
        // A fetch that fails is a refusal, and nothing stale is served.
        sendspin.artworkFetcher = (_) async => null;
        fake!.onSnapshot({
          'title': 'Next',
          'playing': true,
          'artworkUrl': 'https://ma.local/b',
        });
        final failed = await commands.execute('sendspinArtwork', const {});
        expect(failed.ok, isFalse);
      },
    );

    test(
      'the local stream\'s cover goes to the native media session once',
      () async {
        await build(
          extra: {
            'ks.sendspin.player': '',
            'ks.sendspin.player_source': '',
            'ks.sendspin.enabled': true,
          },
        );
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final native = <MethodCall>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          native.add(call);
          return true;
        });
        final asked = <String>[];
        sendspin.artworkFetcher = (url) async {
          asked.add(url);
          return Uint8List.fromList([1, 2, 3]);
        };
        const codec = StandardMethodCodec();
        Future<void> fromNative(String method, Map<String, Object?> args) =>
            messenger.handlePlatformMessage(
              channel.name,
              codec.encodeMethodCall(MethodCall(method, args)),
              (_) {},
            );
        Iterable<MethodCall> pushes() =>
            native.where((c) => c.method == 'setArtwork');
        await fromNative('metadataChanged', {
          'title': 'Song',
          'artworkUrl': 'https://ma.local/a',
        });
        // A server that sends no cover frames: the URL after one wait.
        await Future<void>.delayed(const Duration(milliseconds: 2100));
        expect(pushes(), hasLength(1));
        final args = pushes().single.arguments as Map;
        expect(args['url'], 'https://ma.local/a');
        expect(args['bytes'], [1, 2, 3]);
        // Progress updates and the same cover again push nothing.
        await fromNative('metadataChanged', {'positionMs': 5000});
        await fromNative('metadataChanged', {
          'title': 'Song',
          'artworkUrl': 'https://ma.local/a',
        });
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(pushes(), hasLength(1));
        expect(asked, ['https://ma.local/a']);
        // A new track's cover is pushed in turn.
        await fromNative('metadataChanged', {
          'title': 'Next',
          'artworkUrl': 'https://ma.local/b',
        });
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(pushes(), hasLength(2));
        expect((pushes().last.arguments as Map)['url'], 'https://ma.local/b');
      },
    );

    test('the server\'s cover frame comes before the URL', () async {
      await build(
        extra: {
          'ks.sendspin.player': '',
          'ks.sendspin.player_source': '',
          'ks.sendspin.enabled': true,
        },
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final native = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        native.add(call);
        if (call.method == 'artworkFrame') {
          final seq = (call.arguments as Map)['seq'] as int;
          return Uint8List.fromList([seq, seq]);
        }
        return true;
      });
      final asked = <String>[];
      sendspin.artworkFetcher = (url) async {
        if (url.startsWith(SendspinManager.artworkFrameScheme)) {
          return sendspin.fetchArtwork(url);
        }
        asked.add(url);
        return Uint8List.fromList([7]);
      };
      const codec = StandardMethodCodec();
      Future<void> fromNative(String method, Map<String, Object?> args) =>
          messenger.handlePlatformMessage(
            channel.name,
            codec.encodeMethodCall(MethodCall(method, args)),
            (_) {},
          );
      Iterable<MethodCall> pulls() =>
          native.where((c) => c.method == 'artworkFrame');
      String? shown() => sendspin.nowPlaying.value?['artworkUrl'] as String?;
      Matcher frame(int seq) =>
          matches(RegExp('^sendspin-artwork:[0-9a-z]+-$seq\$'));
      await fromNative('playingChanged', {'playing': true});
      // Music Assistant sends the frame just before the track.
      await fromNative('artworkChanged', {'seq': 1});
      await fromNative('metadataChanged', {
        'title': 'A',
        'artworkUrl': 'https://cdn/a.jpg',
      });
      expect(shown(), frame(1));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(pulls(), hasLength(1));
      final push = native.lastWhere((c) => c.method == 'setArtwork');
      expect((push.arguments as Map)['url'], 'https://cdn/a.jpg');
      expect((push.arguments as Map)['bytes'], [1, 1]);
      // The engine re-sends the whole track with each update.
      await fromNative('metadataChanged', {
        'title': 'A',
        'artworkUrl': 'https://cdn/a.jpg',
      });
      expect(shown(), frame(1));
      // The next track's frame waits for its metadata.
      await fromNative('artworkChanged', {'seq': 2});
      expect(shown(), frame(1));
      await fromNative('metadataChanged', {
        'title': 'B',
        'artworkUrl': 'https://cdn/b.jpg',
      });
      expect(shown(), frame(2));
      // A progress update can bring the URL first: the cover before stays
      // until the frame lands.
      await fromNative('metadataChanged', {
        'title': 'C',
        'artworkUrl': 'https://cdn/c.jpg',
      });
      expect(shown(), frame(2));
      await fromNative('artworkChanged', {'seq': 3});
      expect(shown(), frame(3));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(asked, isEmpty);
      // No frame at all: the URL after a short wait.
      await fromNative('metadataChanged', {
        'title': 'D',
        'artworkUrl': 'https://cdn/d.jpg',
      });
      expect(shown(), frame(3));
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      expect(shown(), 'https://cdn/d.jpg');
      expect(asked, ['https://cdn/d.jpg']);
      // A frame after the URL loaded leaves it be.
      await fromNative('artworkChanged', {'seq': 4});
      expect(shown(), 'https://cdn/d.jpg');
      expect(pulls(), hasLength(3));
    });

    test('a frame gone before it is read gives way (#1393)', () async {
      await build(
        extra: {
          'ks.sendspin.player': '',
          'ks.sendspin.player_source': '',
          'ks.sendspin.enabled': true,
        },
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      // The native side keeps only its newest frame.
      var held = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'artworkFrame') {
          final seq = (call.arguments as Map)['seq'] as int;
          return seq == held ? Uint8List.fromList([seq]) : null;
        }
        return true;
      });
      final asked = <String>[];
      sendspin.artworkFetcher = (url) async {
        if (url.startsWith(SendspinManager.artworkFrameScheme)) {
          return sendspin.fetchArtwork(url);
        }
        asked.add(url);
        return Uint8List.fromList([7]);
      };
      const codec = StandardMethodCodec();
      Future<void> fromNative(String method, Map<String, Object?> args) =>
          messenger.handlePlatformMessage(
            channel.name,
            codec.encodeMethodCall(MethodCall(method, args)),
            (_) {},
          );
      String? shown() => sendspin.nowPlaying.value?['artworkUrl'] as String?;
      Matcher frame(int seq) =>
          matches(RegExp('^sendspin-artwork:[0-9a-z]+-$seq\$'));
      await fromNative('playingChanged', {'playing': true});
      // The server sends the cover twice and the second lands before the
      // first is read: the second is shown.
      held = 2;
      await fromNative('metadataChanged', {
        'title': 'A',
        'artworkUrl': 'https://cdn/a.jpg',
      });
      final first = fromNative('artworkChanged', {'seq': 1});
      final second = fromNative('artworkChanged', {'seq': 2});
      await first;
      await second;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(shown(), frame(2));
      expect(asked, isEmpty);
      // A frame the native side no longer holds at all: the URL.
      held = 0;
      await fromNative('artworkChanged', {'seq': 3});
      await fromNative('metadataChanged', {
        'title': 'B',
        'artworkUrl': 'https://cdn/b.jpg',
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(shown(), 'https://cdn/b.jpg');
      expect(asked, ['https://cdn/b.jpg']);
    });

    test('a server that sends no frames gets the URL after one wait', () async {
      await build(
        extra: {
          'ks.sendspin.player': '',
          'ks.sendspin.player_source': '',
          'ks.sendspin.enabled': true,
        },
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final native = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        native.add(call);
        return true;
      });
      sendspin.artworkFetcher = (url) async => Uint8List.fromList([1]);
      const codec = StandardMethodCodec();
      Future<void> fromNative(String method, Map<String, Object?> args) =>
          messenger.handlePlatformMessage(
            channel.name,
            codec.encodeMethodCall(MethodCall(method, args)),
            (_) {},
          );
      await fromNative('playingChanged', {'playing': true});
      // The first track waits for a frame that never comes.
      await fromNative('metadataChanged', {
        'title': 'A',
        'artworkUrl': 'https://ma.local/a',
      });
      expect(sendspin.nowPlaying.value?['artworkUrl'], isNull);
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      expect(sendspin.nowPlaying.value?['artworkUrl'], 'https://ma.local/a');
      // After that the server's URLs load at once.
      await fromNative('metadataChanged', {
        'title': 'B',
        'artworkUrl': 'https://ma.local/b',
      });
      expect(sendspin.nowPlaying.value?['artworkUrl'], 'https://ma.local/b');
      expect(native.where((c) => c.method == 'artworkFrame'), isEmpty);
    });

    test('a track with no album or cover clears the one before\'s', () async {
      await build(
        extra: {
          'ks.sendspin.player': '',
          'ks.sendspin.player_source': '',
          'ks.sendspin.enabled': true,
        },
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async => true);
      sendspin.artworkFetcher = (url) async => Uint8List.fromList([1]);
      const codec = StandardMethodCodec();
      Future<void> fromNative(String method, Map<String, Object?> args) =>
          messenger.handlePlatformMessage(
            channel.name,
            codec.encodeMethodCall(MethodCall(method, args)),
            (_) {},
          );
      await fromNative('playingChanged', {'playing': true});
      // The engine sends the whole track, empty where it has nothing.
      await fromNative('metadataChanged', {
        'title': 'Apocalypse',
        'artist': 'Cigarettes After Sex',
        'album': 'Cigarettes After Sex',
        'artworkUrl': 'https://ma.local/a',
      });
      // A server that sends no cover frames: the URL after one wait.
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      expect(sendspin.nowPlaying.value?['artworkUrl'], 'https://ma.local/a');
      // A local file from Home Assistant's media: tags, no album or cover.
      await fromNative('metadataChanged', {
        'title': 'Crab Rave',
        'artist': 'Noisestorm',
        'album': '',
        'artworkUrl': '',
      });
      expect(sendspin.nowPlaying.value?['title'], 'Crab Rave');
      expect(sendspin.nowPlaying.value?['artist'], 'Noisestorm');
      expect(sendspin.nowPlaying.value?['album'], isNull);
      expect(sendspin.nowPlaying.value?['artworkUrl'], isNull);
      // A progress update or a message with no title keeps the track.
      await fromNative('metadataChanged', {
        'title': 'Apocalypse',
        'artist': 'Cigarettes After Sex',
        'album': 'Cigarettes After Sex',
        'artworkUrl': 'https://ma.local/a',
      });
      await fromNative('metadataChanged', {'positionMs': 5000});
      await fromNative('metadataChanged', {
        'title': '',
        'artist': '',
        'album': '',
        'artworkUrl': '',
      });
      expect(sendspin.nowPlaying.value?['title'], 'Apocalypse');
      expect(sendspin.nowPlaying.value?['album'], 'Cigarettes After Sex');
      expect(sendspin.nowPlaying.value?['artworkUrl'], 'https://ma.local/a');
    });

    test('the watcher re-bases a position the engine ran away with', () async {
      await build(
        extra: {
          'ks.sendspin.player': '',
          'ks.sendspin.player_source': '',
          'ks.sendspin.enabled': true,
          'ks.sendspin.client_id': 'abc123',
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      // The engine says 150s into the song and playing.
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final native = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        native.add(call);
        return true;
      });
      const codec = StandardMethodCodec();
      Future<void> fromNative(String method, Map<String, Object?> args) =>
          messenger.handlePlatformMessage(
            channel.name,
            codec.encodeMethodCall(MethodCall(method, args)),
            (_) {},
          );
      await fromNative('metadataChanged', {
        'title': 'Song',
        'positionMs': 150000,
        'durationMs': 180000,
      });
      await fromNative('playingChanged', {'playing': true});
      expect(sendspin.nowPlaying.value?['positionMs'], 150000);
      // The server's queue time says 99s: the screen and the engine
      // take it.
      final now = DateTime.now().millisecondsSinceEpoch;
      // A queue dict's stamp-extrapolated time is not trusted...
      fake!.onSnapshot({
        'title': 'Song',
        'playing': true,
        'positionMs': 99000,
        'receivedAt': now,
      });
      await Future<void>.delayed(Duration.zero);
      expect(sendspin.nowPlaying.value?['positionMs'], 150000);
      // ...a time the server just measured is.
      fake!.onSnapshot({
        'title': 'Song',
        'playing': true,
        'positionMs': 99000,
        'receivedAt': now,
        'timeFresh': true,
      });
      await Future<void>.delayed(Duration.zero);
      final shown = sendspin.nowPlaying.value?['positionMs'] as int;
      expect(shown, inInclusiveRange(99000, 99500));
      final rebase = native.where((c) => c.method == 'rebasePosition');
      expect(rebase, hasLength(1));
      // A second word from the server that agrees changes nothing.
      fake!.onSnapshot({
        'title': 'Song',
        'playing': true,
        'positionMs': 99000,
        'receivedAt': now,
        'timeFresh': true,
      });
      await Future<void>.delayed(Duration.zero);
      expect(native.where((c) => c.method == 'rebasePosition'), hasLength(1));
      // The engine's next position push is set aside: its extrapolation
      // is what drifted, and the server's time stands.
      await fromNative('metadataChanged', {'positionMs': 200000});
      final held = sendspin.nowPlaying.value?['positionMs'] as int;
      expect(held, inInclusiveRange(99000, 99500));
      // Another track's time is not this track's.
      fake!.onSnapshot({
        'title': 'Other',
        'playing': true,
        'positionMs': 5000,
        'receivedAt': now,
        'timeFresh': true,
      });
      await Future<void>.delayed(Duration.zero);
      expect(native.where((c) => c.method == 'rebasePosition'), hasLength(1));
    });

    test('the local controls follow what the playing source can do', () async {
      // Music Assistant advertises every command to a Sendspin
      // controller, a source with no controls (its AirPlay Receiver)
      // included. The watcher says what the source can do.
      await build(
        extra: {
          'ks.sendspin.player': '',
          'ks.sendspin.player_source': '',
          'ks.sendspin.enabled': true,
          'ks.sendspin.client_id': 'abc123',
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final native = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        native.add(call);
        return call.method == 'getStatus' ? null : true;
      });
      const codec = StandardMethodCodec();
      Future<void> fromNative(String method, Map<String, Object?> args) =>
          messenger.handlePlatformMessage(
            channel.name,
            codec.encodeMethodCall(MethodCall(method, args)),
            (_) {},
          );
      const all = [
        'play',
        'pause',
        'stop',
        'next',
        'previous',
        'volume',
        'mute',
        'repeat_off',
        'repeat_one',
        'repeat_all',
        'shuffle',
        'unshuffle',
        'switch',
        'seek',
        'seek_relative',
      ];
      await fromNative('controllerChanged', {
        'supportedCommands': all,
        'shuffle': false,
        'repeat': 'off',
      });
      await fromNative('metadataChanged', {'title': 'Song'});
      await fromNative('playingChanged', {'playing': true});
      List<Object?> shown() =>
          sendspin.nowPlaying.value!['supportedCommands'] as List<Object?>;
      Future<List<Object?>> status() async {
        final res = await commands.execute('sendspinStatus', const {});
        return (res.data as Map)['supportedCommands'] as List<Object?>;
      }

      List<Object?>? lastWithheld() {
        final calls = native.where((c) => c.method == 'withholdCommands');
        return calls.isEmpty
            ? null
            : (calls.last.arguments as Map)['commands'] as List<Object?>;
      }

      // A Music Assistant queue: everything stays.
      fake!.onSnapshot({
        'title': 'Song',
        'playing': true,
        'supportedCommands': MaRemotePlayer.commands,
      });
      await Future<void>.delayed(Duration.zero);
      expect(shown(), all);
      expect(await status(), all);
      expect(lastWithheld(), isNull);

      // A source with no controls: stop and volume, and the rest the
      // controller has that are not transport.
      fake!.queue = false;
      fake!.onSnapshot({
        'title': 'Song',
        'playing': true,
        'supportedCommands': ['stop', 'volume'],
      });
      await Future<void>.delayed(Duration.zero);
      const bare = ['stop', 'volume', 'mute', 'switch'];
      expect(shown(), bare);
      expect(await status(), bare);
      expect(
        lastWithheld(),
        unorderedEquals([
          'play',
          'pause',
          'next',
          'previous',
          'seek',
          'seek_relative',
          'repeat_off',
          'repeat_one',
          'repeat_all',
          'shuffle',
          'unshuffle',
        ]),
      );
      // The engine's next word on the controller keeps the cut.
      await fromNative('controllerChanged', {
        'supportedCommands': all,
        'shuffle': false,
        'repeat': 'off',
      });
      expect(shown(), bare);

      // A source with transport of its own and a seek bar: Music
      // Assistant's controller seeks, repeats and shuffles a queue only.
      fake!.onSnapshot({
        'title': 'Song',
        'playing': true,
        'supportedCommands': [
          'stop',
          'play',
          'pause',
          'next',
          'previous',
          'seek',
          'volume',
        ],
      });
      await Future<void>.delayed(Duration.zero);
      const transport = [
        'play',
        'pause',
        'stop',
        'next',
        'previous',
        'volume',
        'mute',
        'switch',
      ];
      expect(shown(), transport);
      expect(await status(), transport);

      // Back on the queue, everything comes back.
      fake!.queue = true;
      fake!.onSnapshot({
        'title': 'Song',
        'playing': true,
        'supportedCommands': MaRemotePlayer.commands,
      });
      await Future<void>.delayed(Duration.zero);
      expect(shown(), all);
      expect(await status(), all);
      expect(lastWithheld(), isEmpty);

      // No word from the watcher leaves the server's list alone.
      fake!.queue = false;
      fake!.onSnapshot({
        'title': 'Song',
        'playing': true,
        'supportedCommands': ['stop'],
      });
      await Future<void>.delayed(Duration.zero);
      fake!.onSnapshot(null);
      await Future<void>.delayed(Duration.zero);
      expect(shown(), all);
      expect(lastWithheld(), isEmpty);
    });

    test(
      'a previous lets the engine restart the bar after a re-base',
      () async {
        await build(
          extra: {
            'ks.sendspin.player': '',
            'ks.sendspin.player_source': '',
            'ks.sendspin.enabled': true,
            'ks.sendspin.client_id': 'abc123',
          },
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final native = <MethodCall>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          native.add(call);
          return true;
        });
        const codec = StandardMethodCodec();
        Future<void> fromNative(String method, Map<String, Object?> args) =>
            messenger.handlePlatformMessage(
              channel.name,
              codec.encodeMethodCall(MethodCall(method, args)),
              (_) {},
            );
        await fromNative('metadataChanged', {
          'title': 'Song',
          'positionMs': 150000,
          'durationMs': 180000,
        });
        await fromNative('playingChanged', {'playing': true});
        final now = DateTime.now().millisecondsSinceEpoch;
        fake!.onSnapshot({
          'title': 'Song',
          'playing': true,
          'positionMs': 99000,
          'receivedAt': now,
          'timeFresh': true,
        });
        await Future<void>.delayed(Duration.zero);
        expect(native.where((c) => c.method == 'rebasePosition'), hasLength(1));
        // Issue #915: Music Assistant restarts the track with no progress
        // report, and the engine puts its own position back to 0.
        expect(await sendspin.control('previous'), isTrue);
        await fromNative('metadataChanged', {'positionMs': 0});
        final restarted = sendspin.nowPlaying.value?['positionMs'] as int;
        expect(restarted, inInclusiveRange(0, 500));
        // The queue can still report the old place for a moment.
        fake!.onSnapshot({
          'title': 'Song',
          'playing': true,
          'positionMs': 101000,
          'receivedAt': DateTime.now().millisecondsSinceEpoch,
          'timeFresh': true,
        });
        await Future<void>.delayed(Duration.zero);
        expect(native.where((c) => c.method == 'rebasePosition'), hasLength(1));
        final held = sendspin.nowPlaying.value?['positionMs'] as int;
        expect(held, inInclusiveRange(0, 500));
      },
    );

    test('a resume runs the paused position on from the music start', () async {
      await build(
        extra: {
          'ks.sendspin.player': '',
          'ks.sendspin.player_source': '',
          'ks.sendspin.enabled': true,
          'ks.sendspin.client_id': 'abc123',
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async => true);
      const codec = StandardMethodCodec();
      Future<void> fromNative(String method, Map<String, Object?> args) =>
          messenger.handlePlatformMessage(
            channel.name,
            codec.encodeMethodCall(MethodCall(method, args)),
            (_) {},
          );
      await fromNative('metadataChanged', {
        'title': 'Song',
        'positionMs': 30000,
        'durationMs': 180000,
      });
      await fromNative('playingChanged', {'playing': true});
      await fromNative('playingChanged', {'playing': false});
      // Paused at 30 s.
      await fromNative('metadataChanged', {'positionMs': 30000});
      final pausedAt = sendspin.nowPlaying.value?['receivedAt'] as int?;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await fromNative('playingChanged', {'playing': true});
      final now = sendspin.nowPlaying.value!;
      expect(now['positionMs'], 30000);
      // Stamped at the start of playback, not at the paused report, so
      // the bar does not jump by the time it stood still.
      expect(now['receivedAt'] as int, greaterThan(pausedAt! + 250));
    });

    test(
      'local chapter metadata follows the audible book and clears on a song',
      () async {
        await build(
          extra: {
            'ks.sendspin.player': '',
            'ks.sendspin.player_source': '',
            'ks.sendspin.enabled': true,
            'ks.sendspin.client_id': 'abc123',
          },
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        Future<void> native(String method, Map<String, Object?> args) =>
            messenger.handlePlatformMessage(
              channel.name,
              const StandardMethodCodec().encodeMethodCall(
                MethodCall(method, args),
              ),
              (_) {},
            );
        fake!.onSnapshot({
          'title': 'Book',
          'mediaType': 'audiobook',
          'mediaUri': 'library://audiobook/1',
          'chapters': [
            {'name': 'Opening', 'start': 0, 'end': 120},
          ],
        });
        await native('metadataChanged', {
          'title': 'Book',
          'durationMs': 120000,
        });
        await native('playingChanged', {'playing': true});
        expect(sendspin.nowPlaying.value?['mediaType'], 'audiobook');
        expect(sendspin.nowPlaying.value?['chapters'], hasLength(1));
        await native('metadataChanged', {'positionMs': 5000});
        expect(sendspin.nowPlaying.value?['chapters'], hasLength(1));
        await native('metadataChanged', {
          'title': 'Song',
          'durationMs': 200000,
        });
        expect(sendspin.nowPlaying.value?['chapters'], isNull);
        expect(sendspin.nowPlaying.value?['mediaType'], isNull);
      },
    );

    test(
      'local audio quality follows the audible track and clears on a song',
      () async {
        await build(
          extra: {
            'ks.sendspin.player': '',
            'ks.sendspin.player_source': '',
            'ks.sendspin.enabled': true,
            'ks.sendspin.client_id': 'abc123',
          },
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        Future<void> native(String method, Map<String, Object?> args) =>
            messenger.handlePlatformMessage(
              channel.name,
              const StandardMethodCodec().encodeMethodCall(
                MethodCall(method, args),
              ),
              (_) {},
            );
        const quality = {
          'codec': 'FLAC',
          'sampleRate': 96000,
          'bitDepth': 24,
          'lossless': true,
        };
        fake!.onSnapshot({'title': 'Song A', 'audioQuality': quality});
        await native('metadataChanged', {
          'title': 'Song A',
          'durationMs': 200000,
        });
        await native('playingChanged', {'playing': true});
        expect(sendspin.nowPlaying.value?['audioQuality'], quality);
        await native('metadataChanged', {'positionMs': 5000});
        expect(sendspin.nowPlaying.value?['audioQuality'], quality);
        await native('metadataChanged', {
          'title': 'Song B',
          'durationMs': 180000,
        });
        expect(sendspin.nowPlaying.value?['audioQuality'], isNull);
      },
    );

    test('a radio station on the local player shows no duration', () async {
      // The engine's progress for a station counts from tuning in and
      // the duration Music Assistant sends is the recognized song's.
      // The queue knows the item is a station: no duration, no bar.
      await build(
        extra: {
          'ks.sendspin.player': '',
          'ks.sendspin.player_source': '',
          'ks.sendspin.enabled': true,
          'ks.sendspin.client_id': 'abc123',
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      Future<void> native(String method, Map<String, Object?> args) =>
          messenger.handlePlatformMessage(
            channel.name,
            const StandardMethodCodec().encodeMethodCall(
              MethodCall(method, args),
            ),
            (_) {},
          );
      fake!.onSnapshot({
        'title': "Life's Been Good",
        'mediaType': 'radio',
        'mediaUri': 'library://radio/28',
      });
      await native('metadataChanged', {
        'title': "Life's Been Good",
        'durationMs': 279000,
        'positionMs': 1500000,
      });
      await native('playingChanged', {'playing': true});
      expect(sendspin.nowPlaying.value?['title'], "Life's Been Good");
      expect(sendspin.nowPlaying.value?['mediaType'], 'radio');
      expect(sendspin.nowPlaying.value?.containsKey('durationMs'), isFalse);
      expect(sendspin.lyricsAvailable, isFalse);
      // The song changes before the queue says so: still the station.
      await native('metadataChanged', {'title': 'Teardrop'});
      expect(sendspin.nowPlaying.value?['mediaType'], isNull);
      expect(sendspin.lyricsAvailable, isFalse);
      // The next track is a track again, duration and all.
      fake!.onSnapshot({
        'title': 'Angel',
        'mediaType': 'track',
        'mediaUri': 'library://track/1',
      });
      await native('metadataChanged', {'title': 'Angel', 'durationMs': 379000});
      expect(sendspin.nowPlaying.value?['durationMs'], 379000);
      expect(sendspin.lyricsAvailable, isTrue);
    });

    test('pausing after a seek keeps the absolute queue position', () async {
      await build(
        extra: {
          'ks.sendspin.player': '',
          'ks.sendspin.player_source': '',
          'ks.sendspin.enabled': true,
          'ks.sendspin.client_id': 'abc123',
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      fakeAsync((clock) {
        void native(String method, Map<String, Object?> args) {
          messenger.handlePlatformMessage(
            channel.name,
            const StandardMethodCodec().encodeMethodCall(
              MethodCall(method, args),
            ),
            (_) {},
          );
          clock.flushMicrotasks();
        }

        native('stateChanged', {'connected': true});
        native('metadataChanged', {
          'title': 'Book',
          'positionMs': 60000,
          'durationMs': 3000000,
        });
        native('playingChanged', {'playing': true});
        native('playingChanged', {'playing': false});
        fake!.onSnapshot({
          'title': 'Book',
          'playing': false,
          'positionMs': 1320000,
          'receivedAt': DateTime.now().millisecondsSinceEpoch - 10000,
          'timeFresh': true,
        });
        clock.flushMicrotasks();
        expect(sendspin.nowPlaying.value?['positionMs'], 1320000);
        clock.elapse(const Duration(seconds: 25));
        native('metadataChanged', {'positionMs': 65000});
        expect(sendspin.nowPlaying.value?['positionMs'], 1320000);
        expect(sendspin.nowPlaying.value?['playing'], isFalse);
        // The paused correction belongs only to that item.
        native('metadataChanged', {'title': 'Next', 'positionMs': 1000});
        expect(sendspin.nowPlaying.value?['positionMs'], 1000);
        clock.elapse(const Duration(seconds: 3));
      });
    });

    /// The view on screen: a screensaver session up with a playing track,
    /// reported by the screensaver as Now Playing on screen.
    Future<void> showView() async {
      bus.publish(const ScreensaverStateChanged(active: true));
      bus.publish(const FullscreenViewChanged(view: 'nowPlaying', shown: true));
      await pumpEventQueue();
      fake!.onSnapshot({'title': 'Song', 'playing': true});
      expect(sendspin.fullscreenActive.value, isTrue);
    }

    test('a pause under the controls keeps the view', () async {
      await build();
      await showView();
      fake!.onSnapshot({'title': 'Song', 'playing': false});
      await pumpEventQueue();
      expect(sendspin.fullscreenActive.value, isTrue);
      expect(events.last.active, isTrue);
      expect(events.last.playing, isFalse);
      // The track going away ends it.
      fake!.onSnapshot(null);
      await pumpEventQueue();
      expect(sendspin.fullscreenActive.value, isFalse);
    });

    test('a pause holds a view opened with the takeover off', () async {
      // Opened from Compass or the drawer: pausing on its own controls
      // must not close it.
      await build(extra: {'ks.sendspin.fullscreen': false});
      await showView();
      fake!.onSnapshot({'title': 'Song', 'playing': false});
      await pumpEventQueue();
      expect(sendspin.fullscreenActive.value, isTrue);
    });

    test(
      'a queue cleared in Music Assistant drops the stopped track',
      () async {
        // Local mode with the watcher up: the stream's end read as a pause
        // and the card stayed; the server's empty queue says otherwise.
        await build(
          extra: {
            'ks.sendspin.player': '',
            'ks.sendspin.player_source': '',
            'ks.sendspin.enabled': true,
            'ks.sendspin.client_id': 'abc123',
          },
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async => true);
        const codec = StandardMethodCodec();
        Future<void> fromNative(String method, Map<String, Object?> args) =>
            messenger.handlePlatformMessage(
              channel.name,
              codec.encodeMethodCall(MethodCall(method, args)),
              (_) {},
            );
        await fromNative('stateChanged', {'connected': true});
        await fromNative('metadataChanged', {'title': 'Song'});
        await fromNative('playingChanged', {'playing': true});
        expect(sendspin.nowPlaying.value?['playing'], isTrue);
        // A connection blip is not a cleared queue.
        fake!.onSnapshot(null);
        expect(sendspin.nowPlaying.value, isNotNull);
        // The stream ends and the server says the queue is empty. The
        // track goes once that has held for the grace time.
        SendspinManager.clearedGraceTime = const Duration(milliseconds: 60);
        addTearDown(
          () => SendspinManager.clearedGraceTime = const Duration(seconds: 2),
        );
        await fromNative('playingChanged', {'playing': false});
        fake!.queueEmpty = true;
        fake!.onSnapshot(null);
        expect(sendspin.nowPlaying.value, isNotNull);
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(sendspin.nowPlaying.value, isNull);
        expect(sendspin.fullscreenActive.value, isFalse);
        // The next native event does not conjure the old track back.
        await fromNative('volumeChanged', {'volume': 40});
        expect(sendspin.nowPlaying.value, isNull);
      },
    );

    test('a player idle for a moment keeps its track (#1393)', () async {
      // A stream starting or a source changing reads as an empty queue
      // for a moment. The track stays when playback or a queue follows.
      await build(
        extra: {
          'ks.sendspin.player': '',
          'ks.sendspin.player_source': '',
          'ks.sendspin.enabled': true,
          'ks.sendspin.client_id': 'abc123',
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async => true);
      const codec = StandardMethodCodec();
      Future<void> fromNative(String method, Map<String, Object?> args) =>
          messenger.handlePlatformMessage(
            channel.name,
            codec.encodeMethodCall(MethodCall(method, args)),
            (_) {},
          );
      SendspinManager.clearedGraceTime = const Duration(milliseconds: 60);
      addTearDown(
        () => SendspinManager.clearedGraceTime = const Duration(seconds: 2),
      );
      await fromNative('stateChanged', {'connected': true});
      await fromNative('metadataChanged', {'title': 'Song'});
      await fromNative('playingChanged', {'playing': true});
      // Playback comes back inside the grace time.
      await fromNative('playingChanged', {'playing': false});
      fake!.queueEmpty = true;
      fake!.onSnapshot(null);
      await fromNative('playingChanged', {'playing': true});
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(sendspin.nowPlaying.value?['title'], 'Song');
      // The server finds the queue again inside the grace time.
      await fromNative('playingChanged', {'playing': false});
      fake!.onSnapshot(null);
      fake!.queueEmpty = false;
      fake!.onSnapshot({'title': 'Song', 'playing': false});
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(sendspin.nowPlaying.value?['title'], 'Song');
    });

    test('the menu entry brings a paused track up held', () async {
      // Paused with the dashboard up, then the kiosk menu's Now Playing:
      // the view must open on the paused track, not on the clock.
      await build();
      fake!.onSnapshot({'title': 'Song', 'playing': true});
      fake!.onSnapshot({'title': 'Song', 'playing': false});
      await pumpEventQueue();
      expect(sendspin.fullscreenActive.value, isFalse);
      final started = <String>[];
      commands.register(
        Command(
          name: 'startScreensaver',
          description: 'test',
          handler: (_) async {
            started.add('start');
            return const CommandResult.ok();
          },
        ),
      );
      await sendspin.showFullscreen();
      expect(sendspin.fullscreenActive.value, isTrue);
      expect(started, ['start']);
    });

    test('a pause while the view is not on screen arms nothing', () async {
      // Paused from the phone with the dashboard up: the next idle
      // timeout must bring the regular screensaver, not a paused view.
      await build();
      fake!.onSnapshot({'title': 'Song', 'playing': true});
      fake!.onSnapshot({'title': 'Song', 'playing': false});
      await pumpEventQueue();
      expect(sendspin.fullscreenActive.value, isFalse);
    });

    test('dismissing the view ends a held pause', () async {
      await build();
      await showView();
      fake!.onSnapshot({'title': 'Song', 'playing': false});
      await pumpEventQueue();
      expect(sendspin.fullscreenActive.value, isTrue);
      bus.publish(const ScreensaverStateChanged(active: false));
      await pumpEventQueue();
      expect(sendspin.fullscreenActive.value, isFalse);
      expect(events.last.active, isFalse);
    });

    test('without the controls a pause gives the screensaver back', () async {
      await build(extra: {'ks.sendspin.fullscreen_controls': false});
      await showView();
      fake!.onSnapshot({'title': 'Song', 'playing': false});
      await pumpEventQueue();
      expect(sendspin.fullscreenActive.value, isFalse);
    });

    test('switching the controls off drops a held pause', () async {
      await build();
      await showView();
      fake!.onSnapshot({'title': 'Song', 'playing': false});
      await settings.set(defs.sendspinFullscreenControls, false);
      await pumpEventQueue();
      expect(sendspin.fullscreenActive.value, isFalse);
    });

    test(
      'a track appearing paused is not held: nothing was paused here',
      () async {
        await build();
        fake!.onSnapshot({'title': 'Song', 'playing': false});
        await pumpEventQueue();
        expect(sendspin.fullscreenActive.value, isFalse);
      },
    );

    test('the hold runs out with the card\'s paused timeout', () {
      fakeAsync((async) {
        build(extra: {'ks.sendspin.paused_hide_minutes': 1});
        async.flushMicrotasks();
        bus.publish(const ScreensaverStateChanged(active: true));
        bus.publish(
          const FullscreenViewChanged(view: 'nowPlaying', shown: true),
        );
        async.flushMicrotasks();
        fake!.onSnapshot({'title': 'Song', 'playing': true});
        fake!.onSnapshot({'title': 'Song', 'playing': false});
        async.flushMicrotasks();
        expect(sendspin.fullscreenActive.value, isTrue);
        async.elapse(const Duration(seconds: 61));
        expect(sendspin.fullscreenActive.value, isFalse);
        expect(events.last.active, isFalse);
        // Finish asynchronous player cleanup in the fake clock's zone.
        sendspin.dispose();
        async.flushMicrotasks();
      });
    });
  });

  group('view', () {
    const channel = MethodChannel('kiosk_satellite/sendspin');
    late AppContainer container;
    late List<MethodCall> calls;

    Future<void> pump(
      WidgetTester tester, {
      Map<String, Object> settings = const {},
      Size size = const Size(1280, 800),
      List<String>? supported,
      bool alongsideScreensaver = false,
      ValueListenable<Locale>? language,
    }) async {
      SharedPreferences.setMockInitialValues({
        'ks.sendspin.fullscreen': true,
        ...settings,
      });
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      calls = [];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      container = AppContainer();
      await container.settings.init();
      _FakeApi.calls.clear();
      _FakeApi.args.clear();
      container.sendspin.apiFactory = ({required baseUrl, required token}) =>
          _FakeApi();
      // The manager's own listeners (the track-change lookups) come
      // with init; nothing native starts, the player is off.
      await container.sendspin.init();
      addTearDown(container.sendspin.dispose);
      container.sendspin.nowPlaying.value = {
        'title': 'Song',
        'artist': 'Artist',
        'durationMs': 200000,
        'positionMs': 30000,
        'receivedAt': DateTime.now().millisecondsSinceEpoch,
        'playing': true,
        'supportedCommands': ?supported,
      };
      Widget view(Locale? locale) => MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('es')],
        localizationsDelegates: const [
          _PlayerDelegate(),
          ...appLocalizationsDelegates,
        ],
        home: Scaffold(
          body: SendspinFullscreenView(
            container: container,
            sharedSide: alongsideScreensaver ? 'right' : null,
          ),
        ),
      );
      await tester.pumpWidget(
        language == null
            ? view(null)
            : ValueListenableBuilder<Locale>(
                valueListenable: language,
                builder: (_, locale, _) => view(locale),
              ),
      );
      await tester.pump();
    }

    testWidgets('size and layout settings keep native playback running', (
      tester,
    ) async {
      await pump(tester, settings: {'ks.sendspin.enabled': true});
      await tester.pump(const Duration(seconds: 2));
      expect(calls.where((call) => call.method == 'start'), hasLength(1));
      calls.clear();
      final now = container.sendspin.nowPlaying.value;
      for (final entry in {
        'sendspin.fullscreen_text_scale': 150,
        'sendspin.fullscreen_button_scale': 200,
        'sendspin.fullscreen_layout': 'art_only',
        'sendspin.fullscreen_split': false,
        'sendspin.fullscreen_photo_fill': 'off',
        'sendspin.fullscreen_override_brightness': true,
      }.entries) {
        await container.settings.setFromJson(entry.key, entry.value);
        await tester.pump(const Duration(seconds: 2));
        await tester.pump();
        expect(
          calls.where(
            (call) => call.method == 'start' || call.method == 'stop',
          ),
          isEmpty,
          reason: entry.key,
        );
        expect(container.sendspin.nowPlaying.value, same(now));
      }
    });

    testWidgets('controls on: transport, bar, times and the close button', (
      tester,
    ) async {
      await pump(tester);
      expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
      expect(find.byIcon(Icons.pause_circle_filled_rounded), findsOneWidget);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget);
      expect(find.text('3:20'), findsOneWidget);
      expect(find.byIcon(Icons.close), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the buttons send the group transport commands', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byIcon(Icons.pause_circle_filled_rounded));
      await tester.tap(find.byIcon(Icons.skip_next_rounded));
      await tester.pump();
      expect(calls.map((c) => c.arguments['command']).toList(), [
        'pause',
        'next',
      ]);
    });

    testWidgets('a source that skips one way shows the other disabled', (
      tester,
    ) async {
      // A Sonos station that takes next but not previous (#1745).
      await pump(tester, supported: ['play', 'pause', 'next', 'seek']);
      IconButton button(IconData icon) => tester.widget<IconButton>(
        find.ancestor(of: find.byIcon(icon), matching: find.byType(IconButton)),
      );
      expect(button(Icons.skip_previous_rounded).onPressed, isNull);
      expect(button(Icons.skip_next_rounded).onPressed, isNotNull);
      await tester.tap(find.byIcon(Icons.skip_previous_rounded));
      await tester.pump();
      expect(calls.where((c) => c.arguments['command'] == 'previous'), isEmpty);
    });

    testWidgets('a source with no skips shows play alone', (tester) async {
      await pump(tester, supported: ['play', 'pause', 'seek']);
      expect(find.byIcon(Icons.skip_previous_rounded), findsNothing);
      expect(find.byIcon(Icons.skip_next_rounded), findsNothing);
      expect(find.byIcon(Icons.pause_circle_filled_rounded), findsOneWidget);
    });

    testWidgets('dragging the bar seeks with the position in ms', (
      tester,
    ) async {
      await pump(tester);
      final slider = find.byType(Slider);
      final box = tester.getRect(slider);
      // From the current thumb to three quarters along the bar.
      await tester.tapAt(Offset(box.left + box.width * 0.75, box.center.dy));
      await tester.pump();
      final seek = calls.singleWhere((c) => c.arguments['command'] == 'seek');
      final ms = seek.arguments['value'] as int;
      expect(ms, inInclusiveRange(140000, 160000));
      // Whole seconds: Music Assistant drops the fraction.
      expect(ms % 1000, 0);
      // The bar shows the target before the server reports back.
      expect(find.textContaining(RegExp(r'^2:[2-3]\d$')), findsOneWidget);
    });

    testWidgets('a server without seek gets a bar with no thumb', (
      tester,
    ) async {
      await pump(tester, supported: ['play', 'pause', 'next', 'previous']);
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.onChanged, isNull);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
    });

    testWidgets('the shuffle toggle sends shuffle, then unshuffle', (
      tester,
    ) async {
      await pump(tester);
      Color? shuffleColor() => tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byIcon(Icons.shuffle_rounded),
              matching: find.byType(IconButton),
            ),
          )
          .color;
      expect(shuffleColor(), Colors.white38);
      await tester.tap(find.byIcon(Icons.shuffle_rounded));
      await tester.pump();
      expect(calls.last.arguments['command'], 'shuffle');
      // Lit at once, on the press, ahead of the server's word.
      expect(shuffleColor(), Colors.white);
      // The server reports it on; the next press turns it off.
      container.sendspin.nowPlaying.value = {
        ...container.sendspin.nowPlaying.value!,
        'shuffle': true,
      };
      await tester.pump();
      await tester.tap(find.byIcon(Icons.shuffle_rounded));
      await tester.pump();
      expect(calls.last.arguments['command'], 'unshuffle');
    });

    testWidgets('the lyrics toggle flips the setting', (tester) async {
      await pump(tester);
      expect(find.byIcon(Icons.lyrics_outlined), findsOneWidget);
      await tester.tap(find.byIcon(Icons.lyrics_outlined));
      await tester.pump();
      expect(container.settings.get(defs.sendspinLyrics), isTrue);
      expect(find.byIcon(Icons.lyrics_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.lyrics_rounded));
      await tester.pump();
      expect(container.settings.get(defs.sendspinLyrics), isFalse);
    });

    // A server, a token and the player identity the local player minted
    // at its first start: what the queue lookups are keyed on.
    const ma = {
      'ks.sendspin.ma_url': 'https://ma.local:8095',
      'ks.sendspin.ma_token': 'token',
      'ks.sendspin.client_id': 'abc123',
    };

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('a radio station has no lyrics until they are allowed', (
      tester,
    ) async {
      await pump(tester, settings: ma);
      late _FakeRemote fake;
      container.sendspin.remoteFactory =
          ({
            required baseUrl,
            required token,
            required playerId,
            required onSnapshot,
            required log,
            String label = 'remote player',
            bool showInputs = false,
            bool showBluetooth = true,
          }) => fake = _FakeRemote(
            baseUrl: baseUrl,
            token: token,
            playerId: playerId,
            onSnapshot: onSnapshot,
            log: log,
            label: label,
          );
      await container.settings.set(defs.sendspinPlayerSource, 'ma');
      await container.settings.set(defs.sendspinPlayer, 'ma:p1');
      await settle(tester);
      void play(String title, {bool radio = false}) => fake.onSnapshot({
        'title': title,
        'artist': 'Artist',
        'positionMs': 1500000,
        'receivedAt': DateTime.now().millisecondsSinceEpoch,
        'playing': true,
        if (radio) 'mediaType': 'radio',
      });
      play('Track');
      await settle(tester);
      expect(find.byIcon(Icons.lyrics_outlined), findsOneWidget);
      expect(lyricPosition(container).inSeconds, inInclusiveRange(1500, 1505));

      play('On air', radio: true);
      await settle(tester);
      expect(find.byIcon(Icons.lyrics_outlined), findsNothing);

      // Allowed, the song counts from its title and not from tuning in.
      await container.settings.set(defs.sendspinLyricsHideRadio, false);
      await settle(tester);
      expect(find.byIcon(Icons.lyrics_outlined), findsOneWidget);
      expect(lyricPosition(container).inSeconds, lessThan(5));
      // Nothing playing stops the queue poll.
      fake.onSnapshot(null);
      await settle(tester);
      await container.settings.set(defs.sendspinPlayer, '');
      await tester.pump(const Duration(seconds: 2));
    });

    // Album art only keeps its controls hidden until a touch, which the
    // kiosk screen reports on every pointer down.
    Future<void> reveal(WidgetTester tester) async {
      container.bus.publish(const ActivityDetected(source: 'touch'));
      // The bus delivers on a microtask, after the first frame.
      await tester.pump();
      await tester.pump();
    }

    void showBook({int position = 125000, bool playing = false}) {
      container.sendspin.nowPlaying.value = {
        'title': 'Book',
        'mediaUri': 'library://audiobook/1',
        'mediaType': 'audiobook',
        'durationMs': 300000,
        'positionMs': position,
        'playing': playing,
        'receivedAt': DateTime.now().millisecondsSinceEpoch,
        'chapters': [
          {'name': 'Opening', 'start': 0, 'end': 120},
          {'name': 'The Journey', 'start': 120, 'end': 240},
          {'name': 'Ending', 'start': 240},
        ],
      };
    }

    testWidgets(
      'language changes preserve playback, queue names and chapter metadata',
      (tester) async {
        final language = ValueNotifier(const Locale('es'));
        addTearDown(language.dispose);
        await pump(tester, settings: ma, language: language);
        await settle(tester);
        expect(find.byTooltip('TEST pause'), findsOneWidget);
        await tester.tap(find.byTooltip('TEST show queue'));
        await settle(tester);
        expect(find.text('TEST PLAYING HEADING'), findsOneWidget);
        expect(find.text('TEST QUEUE HEADING'), findsOneWidget);
        expect(find.text('Next'), findsOneWidget);
        final before = container.sendspin.nowPlaying.value;
        calls.clear();
        language.value = const Locale('en');
        await settle(tester);
        expect(find.text('NOW PLAYING'), findsOneWidget);
        expect(find.byTooltip('Pause'), findsOneWidget);
        expect(container.sendspin.nowPlaying.value, same(before));
        expect(
          calls.where((c) => c.method == 'start' || c.method == 'stop'),
          isEmpty,
        );
        language.value = const Locale('es');
        await settle(tester);
        expect(find.byTooltip('TEST hide queue'), findsOneWidget);
        container.sendspin.nowPlaying.value = {
          ...before!,
          'mediaType': 'audiobook',
          'title': 'Book',
          'durationMs': 120000,
          'positionMs': 0,
          'playing': false,
          'chapters': [
            {'name': '', 'start': 0, 'end': 60},
            {'name': 'Chapter 2', 'start': 60, 'end': 120},
          ],
        };
        await settle(tester);
        expect(find.text('TEST CHAPTERS'), findsOneWidget);
        expect(find.text('TEST chapter 1'), findsWidgets);
        expect(find.text('Chapter 2'), findsOneWidget);
        language.value = const Locale('en');
        await settle(tester);
        expect(find.text('Chapter 1'), findsWidgets);
        expect(find.text('TEST chapter 1'), findsNothing);
        expect(find.text('Chapter 2'), findsOneWidget);
        await tester.pump(const Duration(seconds: 3));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'chapter progress seeks in absolute book time and falls back for songs',
      (tester) async {
        await pump(tester);
        showBook();
        await tester.pump();
        var slider = tester.widget<Slider>(find.byType(Slider));
        expect(slider.max, 120000);
        expect(slider.value, 5000);
        expect(find.text('The Journey'), findsOneWidget);
        slider.onChangeStart!(5000);
        slider.onChanged!(30000);
        await tester.pump();
        slider = tester.widget<Slider>(find.byType(Slider));
        slider.onChangeEnd!(30000);
        await tester.pump();
        expect(calls.last.arguments, {'command': 'seek', 'value': 150000});
        expect(tester.widget<Slider>(find.byType(Slider)).value, 30000);
        container.sendspin.nowPlaying.value = {
          'title': 'Song',
          'durationMs': 200000,
          'positionMs': 10000,
          'playing': false,
        };
        await tester.pump();
        slider = tester.widget<Slider>(find.byType(Slider));
        expect(slider.max, 200000);
        expect(slider.value, 10000);
        expect(find.text('The Journey'), findsNothing);
      },
    );

    testWidgets(
      'a drag stays in its chapter when playback crosses a boundary',
      (tester) async {
        await pump(tester);
        showBook(position: 119000);
        await tester.pump();
        var slider = tester.widget<Slider>(find.byType(Slider));
        slider.onChangeStart!(119000);
        slider.onChanged!(30000);
        showBook(position: 121000);
        await tester.pump();
        expect(find.text('Opening'), findsOneWidget);
        slider = tester.widget<Slider>(find.byType(Slider));
        slider.onChangeEnd!(30000);
        await tester.pump();
        expect(calls.last.arguments, {'command': 'seek', 'value': 30000});
      },
    );

    testWidgets(
      'chapter rows seek and update the active chapter without a queue change',
      (tester) async {
        await pump(
          tester,
          settings: {...ma, 'ks.sendspin.fullscreen_queue': true},
        );
        showBook();
        await settle(tester);
        expect(find.text('CHAPTERS'), findsOneWidget);
        final list = find.byType(ListView);
        FontWeight? weight(String title) => tester
            .widget<Text>(find.descendant(of: list, matching: find.text(title)))
            .style
            ?.fontWeight;
        expect(weight('The Journey'), FontWeight.w700);
        await tester.tap(
          find.descendant(of: list, matching: find.text('Ending')),
        );
        await tester.pump();
        expect(calls.last.arguments, {'command': 'seek', 'value': 240000});
        expect(_FakeApi.calls, isNot(contains('player_queues/play_index')));
        showBook(position: 240000);
        await settle(tester);
        expect(weight('Ending'), FontWeight.w700);
        expect(weight('The Journey'), FontWeight.w500);
        expect(tester.widget<Slider>(find.byType(Slider)).max, 60000);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 2));
      },
    );

    testWidgets(
      'chapter controls fit a narrow panel and disable unavailable seeking',
      (tester) async {
        await pump(
          tester,
          settings: {...ma, 'ks.sendspin.fullscreen_queue': true},
          size: const Size(280, 480),
          alongsideScreensaver: true,
        );
        showBook();
        container.sendspin.nowPlaying.value = {
          ...container.sendspin.nowPlaying.value!,
          'supportedCommands': ['play', 'pause'],
        };
        await settle(tester);
        expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
        final ending = find.descendant(
          of: find.byType(ListView),
          matching: find.text('Ending'),
        );
        expect(
          tester
              .widget<InkWell>(
                find.ancestor(of: ending, matching: find.byType(InkWell)).first,
              )
              .onTap,
          isNull,
        );
        expect(
          calls.where((call) => call.arguments['command'] == 'seek'),
          isEmpty,
        );
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 2));
      },
    );

    for (final layout in ['vertical', 'horizontal', 'art_only']) {
      for (final shared in [false, true]) {
        testWidgets('queue text scales layout=$layout shared=$shared', (
          tester,
        ) async {
          await pump(
            tester,
            alongsideScreensaver: shared,
            settings: {...ma, 'ks.sendspin.fullscreen_layout': layout},
          );
          await reveal(tester);
          await tester.tap(find.byIcon(Icons.queue_music_rounded));
          await settle(tester);
          final queue = find.byType(ListView);
          final title = find.descendant(of: queue, matching: find.text('Song'));
          final artist = find.descendant(of: queue, matching: find.text('A'));
          final duration = find.descendant(
            of: queue,
            matching: find.text('1:40'),
          );
          final initial = [
            for (final text in [title, artist, duration])
              tester.getRect(text).height,
          ];
          await container.settings.set(defs.sendspinFullscreenTextScale, 200);
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          for (final (i, text) in [title, artist, duration].indexed) {
            expect(tester.getRect(text).height, closeTo(initial[i] * 2, 1));
          }
          await container.settings.set(defs.sendspinFullscreenButtonScale, 150);
          await settle(tester);
          expect(tester.getRect(title).height, closeTo(initial.first * 2, 1));
          expect(tester.takeException(), isNull);
          await tester.pump(const Duration(seconds: 2));
        });
      }
    }

    for (final (layout, size) in [
      for (final layout in ['horizontal'])
        for (final size in [
          const Size(1280, 800),
          const Size(800, 480),
          const Size(360, 800),
        ])
          (layout, size),
    ]) {
      testWidgets('secondary controls have separate touch targets '
          'layout=$layout at $size', (tester) async {
        await pump(
          tester,
          size: size,
          settings: {...ma, 'ks.sendspin.fullscreen_layout': layout},
        );
        final row = find.byKey(
          const ValueKey('now-playing-secondary-controls'),
        );
        for (final scale in [100, 200]) {
          await container.settings.set(
            defs.sendspinFullscreenButtonScale,
            scale,
          );
          await settle(tester);
          final buttons = find.descendant(
            of: row,
            matching: find.byType(IconButton),
          );
          expect(buttons, findsNWidgets(6));
          for (var i = 1; i < buttons.evaluate().length; i++) {
            expect(
              tester.getRect(buttons.at(i)).left -
                  tester.getRect(buttons.at(i - 1)).right,
              greaterThan(0),
            );
          }
          expect(tester.takeException(), isNull);
        }
        await reveal(tester);
        await tester.tap(find.byIcon(Icons.queue_music_rounded));
        await settle(tester);
        expect(find.byType(ListView), findsOneWidget);
        await tester.pump(const Duration(seconds: 2));
      });
    }

    for (final layout in ['vertical', 'horizontal', 'art_only']) {
      for (final size in [
        const Size(1280, 800),
        const Size(960, 480),
        const Size(480, 320),
        const Size(360, 800),
      ]) {
        testWidgets('scales fit layout=$layout at $size', (tester) async {
          await pump(
            tester,
            size: size,
            settings: {...ma, 'ks.sendspin.fullscreen_layout': layout},
          );
          container.sendspin.nowPlaying.value = {
            ...container.sendspin.nowPlaying.value!,
            'title': 'A long track title that wraps onto two lines',
            'artist': 'A long artist name',
            'album': 'Album name',
          };
          for (final textScale in [50, 100, 150, 200]) {
            for (final buttonScale in [50, 100, 150, 200]) {
              await container.settings.set(
                defs.sendspinFullscreenTextScale,
                textScale,
              );
              await container.settings.set(
                defs.sendspinFullscreenButtonScale,
                buttonScale,
              );
              await settle(tester);
              for (final icon in [
                Icons.skip_previous_rounded,
                Icons.pause_circle_filled_rounded,
                Icons.skip_next_rounded,
              ]) {
                final rect = tester.getRect(find.byIcon(icon));
                expect(rect.left, greaterThanOrEqualTo(0));
                expect(rect.top, greaterThanOrEqualTo(0));
                expect(rect.right, lessThanOrEqualTo(size.width));
                expect(rect.bottom, lessThanOrEqualTo(size.height));
              }
              expect(
                tester.takeException(),
                isNull,
                reason: 'text=$textScale buttons=$buttonScale',
              );
            }
          }
          await reveal(tester);
          await tester.tap(find.byIcon(Icons.skip_next_rounded));
          await tester.pump();
          expect(calls.last.arguments['command'], 'next');
          await container.settings.set(defs.sendspinLyrics, true);
          await settle(tester);
          container.sendspin.lyrics.value = const [
            LyricLine(Duration.zero, 'First lyric with enough words to wrap'),
            LyricLine(Duration(seconds: 60), 'Second lyric'),
          ];
          await settle(tester);
          expect(tester.takeException(), isNull);
          await reveal(tester);
          await tester.tap(find.byIcon(Icons.queue_music_rounded));
          await settle(tester);
          expect(tester.takeException(), isNull);
          await tester.pump(const Duration(seconds: 2));
        });
      }

      testWidgets('text and buttons scale independently layout=$layout', (
        tester,
      ) async {
        await pump(tester, settings: {'ks.sendspin.fullscreen_layout': layout});
        final title = find.text('Song');
        final play = find.byIcon(Icons.pause_circle_filled_rounded);
        final initialTitle = tester.getRect(title).size;
        final initialPlay = tester.getRect(play).size;
        await container.settings.set(defs.sendspinFullscreenTextScale, 150);
        await settle(tester);
        expect(
          tester.getRect(title).size.height,
          closeTo(initialTitle.height * 1.5, 1),
        );
        expect(tester.getRect(play).size, initialPlay);
        final scaledTitle = tester.getRect(title).size;
        await container.settings.set(defs.sendspinFullscreenButtonScale, 150);
        await settle(tester);
        expect(
          tester.getRect(play).size.height,
          closeTo(initialPlay.height * 1.5, 1),
        );
        expect(tester.getRect(title).size, scaledTitle);
        await container.settings.set(defs.sendspinLyrics, true);
        await settle(tester);
        container.sendspin.lyrics.value = const [
          LyricLine(Duration.zero, 'First lyric'),
        ];
        await settle(tester);
        final lyrics = tester.widget<LyricsView>(find.byType(LyricsView));
        expect(lyrics.fontSize, 26 * 1.5);
        await container.settings.set(defs.sendspinFullscreenTextScale, 200);
        await settle(tester);
        expect(
          tester.widget<LyricsView>(find.byType(LyricsView)).fontSize,
          26 * 2,
        );
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 2));
      });
    }

    for (final size in [
      const Size(1280, 800),
      const Size(800, 480),
      const Size(480, 320),
      const Size(360, 800),
    ]) {
      testWidgets(
        'horizontal layout moves details and transport for panels at $size',
        (tester) async {
          await pump(
            tester,
            size: size,
            settings: {...ma, 'ks.sendspin.fullscreen_layout': 'horizontal'},
          );
          container.sendspin.nowPlaying.value = {
            ...container.sendspin.nowPlaying.value!,
            'album': 'Album name',
          };
          await settle(tester);
          final left = tester.getRect(
            find.byKey(const ValueKey('horizontal-artwork-half')),
          );
          final right = tester.getRect(
            find.byKey(const ValueKey('horizontal-controls-half')),
          );
          final details = find.byKey(
            const ValueKey('horizontal-track-details'),
          );
          final play = find.byIcon(Icons.pause_circle_filled_rounded);
          expect(left.width, size.width / 2);
          expect(right.width, size.width / 2);
          expect(left.right, right.left);
          expect(
            tester.getRect(details).left,
            greaterThanOrEqualTo(right.left),
          );
          expect(find.text('Album name'), findsOneWidget);
          final plainPlay = tester.getCenter(play);
          expect(plainPlay.dx, greaterThan(right.left));
          expect(plainPlay.dy, greaterThan(tester.getRect(details).bottom));
          expect(tester.takeException(), isNull);

          await tester.tap(find.byIcon(Icons.queue_music_rounded));
          await settle(tester);
          expect(tester.getRect(details).right, lessThanOrEqualTo(left.right));
          expect(
            tester.getRect(details).top,
            greaterThanOrEqualTo(
              tester
                  .getRect(find.byKey(const ValueKey('horizontal-cover')))
                  .bottom,
            ),
          );
          expect(tester.getCenter(play).dy, greaterThan(plainPlay.dy));
          expect(
            tester.getRect(find.byType(ListView)).left,
            greaterThanOrEqualTo(right.left),
          );
          expect(tester.takeException(), isNull);
          await tester.tap(find.byIcon(Icons.skip_next_rounded));
          await tester.pump();
          expect(calls.last.arguments['command'], 'next');

          await tester.tap(find.byIcon(Icons.queue_music_rounded));
          await settle(tester);
          expect(
            tester.getRect(details).left,
            greaterThanOrEqualTo(right.left),
          );
          await container.settings.set(defs.sendspinLyrics, true);
          await settle(tester);
          container.sendspin.lyrics.value = const [
            LyricLine(Duration.zero, 'First lyric'),
            LyricLine(Duration(seconds: 60), 'Second lyric'),
          ];
          await settle(tester);
          expect(tester.getRect(details).right, lessThanOrEqualTo(left.right));
          expect(
            tester.getRect(find.byType(LyricsView)).left,
            greaterThanOrEqualTo(right.left),
          );
          expect(tester.getCenter(play).dy, greaterThan(plainPlay.dy));
          expect(tester.takeException(), isNull);
          await tester.pump(const Duration(seconds: 2));
        },
      );
    }

    testWidgets(
      'layout mode switches live and is ignored alongside a screensaver',
      (tester) async {
        await pump(tester);
        final horizontal = find.byKey(
          const ValueKey('horizontal-artwork-half'),
        );
        final artOnly = find.byKey(const ValueKey('art-only-cover'));
        expect(horizontal, findsNothing);
        expect(artOnly, findsNothing);
        await container.settings.set(
          defs.sendspinFullscreenLayout,
          'horizontal',
        );
        await settle(tester);
        expect(horizontal, findsOneWidget);
        expect(artOnly, findsNothing);
        await container.settings.set(defs.sendspinFullscreenLayout, 'art_only');
        await settle(tester);
        expect(horizontal, findsNothing);
        expect(artOnly, findsOneWidget);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SendspinFullscreenView(
                container: container,
                sharedSide: 'right',
              ),
            ),
          ),
        );
        await settle(tester);
        expect(horizontal, findsNothing);
        expect(artOnly, findsNothing);
        expect(
          container.settings.get(defs.sendspinFullscreenLayout),
          'art_only',
        );
        await tester.pump(const Duration(seconds: 2));
      },
    );

    for (final size in [
      const Size(1280, 800),
      const Size(800, 1280),
      const Size(800, 480),
      const Size(360, 800),
    ]) {
      testWidgets('album art only shows the cover alone, brings details and '
          'controls up on a touch and steps aside for panels at $size', (
        tester,
      ) async {
        await pump(
          tester,
          size: size,
          settings: {...ma, 'ks.sendspin.fullscreen_layout': 'art_only'},
        );
        container.sendspin.nowPlaying.value = {
          ...container.sendspin.nowPlaying.value!,
          'album': 'Album name',
        };
        await settle(tester);
        final cover = find.byKey(const ValueKey('art-only-cover'));
        final visibility = find.byKey(
          const ValueKey('art-only-controls-visibility'),
        );
        final details = find.byKey(const ValueKey('art-only-track-details'));
        final play = find.byIcon(Icons.pause_circle_filled_rounded);
        final close = find.byIcon(Icons.close);
        final coverRect = tester.getRect(cover);
        expect(coverRect.width, coverRect.height);
        expect(coverRect.center.dx, closeTo(size.width / 2, 0.1));
        expect(coverRect.center.dy, closeTo(size.height / 2, 0.1));
        // The cover takes the whole of its short side less the padding.
        expect(coverRect.width, greaterThan(size.shortestSide - 100));

        // Hidden: nothing to press, and a tap on the hidden next button
        // does not skip.
        expect(tester.widget<AnimatedOpacity>(visibility).opacity, 0);
        expect(play.hitTestable(), findsNothing);
        expect(close.hitTestable(), findsNothing);
        await tester.tap(
          find.byIcon(Icons.skip_next_rounded),
          warnIfMissed: false,
        );
        await tester.pump();
        expect(calls.where((c) => c.arguments?['command'] == 'next'), isEmpty);

        await reveal(tester);
        expect(tester.widget<AnimatedOpacity>(visibility).opacity, 1);
        expect(play.hitTestable(), findsOneWidget);
        expect(close.hitTestable(), findsOneWidget);
        final detailsRect = tester.getRect(details);
        final playRect = tester.getRect(play);
        for (final rect in [detailsRect, playRect]) {
          expect(rect.left, greaterThanOrEqualTo(coverRect.left));
          expect(rect.right, lessThanOrEqualTo(coverRect.right));
          expect(rect.bottom, lessThanOrEqualTo(size.height));
        }
        expect(detailsRect.bottom, lessThanOrEqualTo(playRect.top));
        // The transport docks to the bottom of the screen: the padding
        // plus half the inset, no more.
        final block = tester.getRect(
          find.byKey(const ValueKey('art-only-track-controls')),
        );
        expect(size.height - block.bottom, lessThanOrEqualTo(24 + 16));
        expect(find.text('Album name'), findsOneWidget);
        final title = tester.widget<Text>(
          find.descendant(of: details, matching: find.text('Song')),
        );
        expect(title.style?.shadows, isNotEmpty);
        expect(tester.widget<Icon>(play).shadows, isNotEmpty);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byIcon(Icons.skip_next_rounded));
        await tester.pump();
        expect(calls.last.arguments['command'], 'next');

        // Gone again a few seconds after the last touch.
        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.widget<AnimatedOpacity>(visibility).opacity, 0);
        expect(play.hitTestable(), findsNothing);

        await reveal(tester);
        await tester.tap(find.byIcon(Icons.queue_music_rounded));
        await settle(tester);
        expect(cover, findsNothing);
        expect(find.byType(ListView), findsOneWidget);
        // The vertical layout keeps its controls and close button up.
        await tester.pump(const Duration(seconds: 6));
        expect(play.hitTestable(), findsOneWidget);
        expect(close.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byIcon(Icons.queue_music_rounded));
        await settle(tester);
        expect(cover, findsOneWidget);
        await container.settings.set(defs.sendspinLyrics, true);
        await settle(tester);
        container.sendspin.lyrics.value = const [
          LyricLine(Duration.zero, 'First lyric'),
          LyricLine(Duration(seconds: 60), 'Second lyric'),
        ];
        await settle(tester);
        expect(cover, findsNothing);
        expect(find.byType(LyricsView), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 6));
      });
    }

    testWidgets('a stored Horizontal mode switch becomes its layout', (
      tester,
    ) async {
      for (final (stored, layout) in [
        (true, 'horizontal'),
        (false, 'vertical'),
      ]) {
        await pump(
          tester,
          settings: {'ks.sendspin.fullscreen_horizontal': stored},
        );
        expect(container.settings.get(defs.sendspinFullscreenLayout), layout);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.get('ks.sendspin.fullscreen_horizontal'), isNull);
        expect(
          await container.settings.setFromJson(
            'sendspin.fullscreen_horizontal',
            !stored,
          ),
          isTrue,
        );
        expect(
          container.settings.get(defs.sendspinFullscreenLayout),
          stored ? 'vertical' : 'horizontal',
        );
        await tester.pump(const Duration(seconds: 2));
      }
    });

    testWidgets('without a Music Assistant server the heart and queue '
        'stay out', (tester) async {
      await pump(tester);
      expect(find.byIcon(Icons.favorite_border_rounded), findsNothing);
      expect(find.byIcon(Icons.queue_music_rounded), findsNothing);
      // The transport is still centered: blanks stand in for them.
      expect(find.byIcon(Icons.shuffle_rounded), findsOneWidget);
    });

    testWidgets('the heart reads the favorite and flips it', (tester) async {
      _FakeApi.favorite = false;
      await pump(tester, settings: ma);
      await settle(tester);
      expect(_FakeApi.calls, contains('music/item_by_uri'));
      Color? heartColor(IconData icon) => tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byIcon(icon),
              matching: find.byType(IconButton),
            ),
          )
          .color;
      expect(heartColor(Icons.favorite_border_rounded), Colors.white38);
      await tester.tap(find.byIcon(Icons.favorite_border_rounded));
      await settle(tester);
      expect(_FakeApi.calls, contains('music/favorites/add_item'));
      expect(heartColor(Icons.favorite_rounded), Colors.white);
      await tester.tap(find.byIcon(Icons.favorite_rounded));
      await settle(tester);
      expect(_FakeApi.calls, contains('music/favorites/remove_item'));
      expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
    });

    testWidgets('the repeat toggle cycles off, all, one', (tester) async {
      await pump(tester, settings: ma);
      await settle(tester);
      Color? repeatColor(IconData icon) => tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byIcon(icon),
              matching: find.byType(IconButton),
            ),
          )
          .color;
      expect(repeatColor(Icons.repeat_rounded), Colors.white38);
      await tester.tap(find.byIcon(Icons.repeat_rounded));
      await tester.pump();
      expect(repeatColor(Icons.repeat_rounded), Colors.white);
      await tester.tap(find.byIcon(Icons.repeat_rounded));
      await tester.pump();
      expect(find.byIcon(Icons.repeat_one_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.repeat_one_rounded));
      await tester.pump();
      expect(repeatColor(Icons.repeat_rounded), Colors.white38);
      await settle(tester);
    });

    // Plugins read how the view is drawn through navigation.view (issue
    // #1893): the layout, what fills the panel and the transport.
    testWidgets('reports how it is drawn', (tester) async {
      await pump(tester, settings: ma);
      await settle(tester);
      NowPlayingLayout? drawn() => container.sendspin.fullscreenLayout.value;
      expect(
        drawn(),
        const NowPlayingLayout(layout: 'vertical', controls: true),
      );
      const words = [
        LyricLine(Duration.zero, 'First lyric'),
        LyricLine(Duration(seconds: 60), 'Second lyric'),
      ];
      // The words go in once the lookup that Show lyrics starts is done.
      await container.settings.set(defs.sendspinLyrics, true);
      await settle(tester);
      container.sendspin.lyrics.value = words;
      await settle(tester);
      expect(drawn()?.panel, 'lyrics');
      // The queue takes the lyrics' place while it is open.
      await tester.tap(find.byIcon(Icons.queue_music_rounded));
      await settle(tester);
      expect(drawn()?.panel, 'queue');
      // The queue turned Show lyrics off, so closing it leaves no panel.
      await tester.tap(find.byIcon(Icons.queue_music_rounded));
      await settle(tester);
      expect(drawn()?.panel, isNull);
      // Show lyrics on, but a track without any leaves no panel.
      await container.settings.set(defs.sendspinLyrics, true);
      await settle(tester);
      container.sendspin.lyrics.value = const [];
      await settle(tester);
      expect(drawn()?.panel, isNull);

      await container.settings.set(defs.sendspinFullscreenLayout, 'horizontal');
      await settle(tester);
      expect(drawn()?.layout, 'horizontal');
      await container.settings.set(defs.sendspinFullscreenLayout, 'art_only');
      await settle(tester);
      expect(drawn()?.layout, 'art_only');
      // A panel moves Art only to the vertical layout.
      container.sendspin.lyrics.value = words;
      await settle(tester);
      expect(
        drawn(),
        const NowPlayingLayout(
          layout: 'vertical',
          panel: 'lyrics',
          controls: true,
        ),
      );
      // The report goes with the view.
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(drawn(), isNull);
    });

    testWidgets('a shared player reports its side and the vertical layout', (
      tester,
    ) async {
      await pump(
        tester,
        settings: {...ma, 'ks.sendspin.fullscreen_layout': 'horizontal'},
        size: const Size(280, 480),
        alongsideScreensaver: true,
      );
      await settle(tester);
      expect(
        container.sendspin.fullscreenLayout.value,
        const NowPlayingLayout(
          layout: 'vertical',
          side: 'right',
          controls: true,
        ),
      );
    });

    testWidgets('a narrow shared panel keeps transport and queue usable', (
      tester,
    ) async {
      await pump(
        tester,
        settings: ma,
        size: const Size(280, 480),
        alongsideScreensaver: true,
      );
      await settle(tester);
      await tester.tap(find.byIcon(Icons.pause_circle_filled_rounded));
      await tester.tap(find.byIcon(Icons.skip_next_rounded));
      await tester.pump();
      expect(calls.map((c) => c.arguments['command']), ['pause', 'next']);
      await tester.tap(find.byIcon(Icons.queue_music_rounded));
      await settle(tester);
      expect(find.text('Next'), findsOneWidget);
      expect(find.byIcon(Icons.pause_circle_filled_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.queue_music_rounded));
      await settle(tester);
      expect(find.text('Next'), findsNothing);
      expect(find.text('Song'), findsOneWidget);
    });

    testWidgets('the queue button opens the panel and persists it', (
      tester,
    ) async {
      await pump(tester, settings: {...ma, 'ks.sendspin.lyrics': true});
      await settle(tester);
      await tester.tap(find.byIcon(Icons.queue_music_rounded));
      await settle(tester);
      expect(container.settings.get(defs.sendspinFullscreenQueue), isTrue);
      // One slot: the queue took the lyrics down with it.
      expect(container.settings.get(defs.sendspinLyrics), isFalse);
      expect(find.text('Next'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
      expect(find.text('4:10'), findsOneWidget);
      // The playing row is the lit one: Music Assistant's own per-item
      // index is always zero, so the identity is the item id.
      // The rows, not the cover's own title, which says 'Song' too.
      FontWeight? weight(String text) => tester
          .widget<Text>(
            find.descendant(
              of: find.byType(ListView),
              matching: find.text(text),
            ),
          )
          .style
          ?.fontWeight;
      expect(weight('Song'), FontWeight.w700);
      expect(weight('Next'), FontWeight.w500);
      // Laid out like Music Assistant's queue: the played item faded
      // above a Now Playing heading, the playing row, then Up next with
      // the server's count and the rest.
      expect(find.text('NOW PLAYING'), findsOneWidget);
      expect(find.text('UP NEXT'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
      Color? titleColor(String text) => tester
          .widget<Text>(
            find.descendant(
              of: find.byType(ListView),
              matching: find.text(text),
            ),
          )
          .style
          ?.color;
      expect(titleColor('Before'), Colors.white38);
      expect(titleColor('Song'), Colors.white);
      expect(titleColor('Next'), Colors.white70);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      // A row jumps the queue there, by item id, and spins until the
      // server has switched.
      await tester.tap(
        find.descendant(of: find.byType(ListView), matching: find.text('Next')),
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await settle(tester);
      final play = _FakeApi.calls.indexOf('player_queues/play_index');
      expect(play, isNonNegative);
      expect(_FakeApi.args[play]['index'], 'item-b');
      // The server re-listing the queue is not the end of the wait: the
      // audio on this device is.
      container.sendspin.queueItems.value = [
        for (final it in container.sendspin.queueItems.value)
          {...it, 'current': it['id'] == 'item-b'},
      ];
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      container.sendspin.nowPlaying.value = {
        ...container.sendspin.nowPlaying.value!,
        'title': 'Next',
      };
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      // The new title also starts a favorite lookup whose retry waits
      // two seconds for the server's queue to catch up; let it run out
      // before the tree goes away.
      await tester.pump(const Duration(seconds: 3));
      // The lyrics button hands the slot back.
      await tester.tap(find.byIcon(Icons.lyrics_outlined));
      await settle(tester);
      expect(container.settings.get(defs.sendspinFullscreenQueue), isFalse);
      expect(container.settings.get(defs.sendspinLyrics), isTrue);
      expect(find.byType(ListView), findsNothing);
    });

    testWidgets('a persisted queue setting opens the panel at once', (
      tester,
    ) async {
      await pump(
        tester,
        settings: {...ma, 'ks.sendspin.fullscreen_queue': true},
      );
      await settle(tester);
      expect(find.text('Next'), findsOneWidget);
    });

    testWidgets('a followed player keeps the lyrics toggle and wears a chip', (
      tester,
    ) async {
      await pump(
        tester,
        settings: {
          'ks.sendspin.player': 'ma:p1',
          'ks.sendspin.player_source': 'ma',
          'ks.sendspin.player_name': 'Kitchen',
        },
      );
      // A Music Assistant player's position is polled closely enough to
      // sing along with, so the toggle stays.
      expect(find.byIcon(Icons.lyrics_outlined), findsOneWidget);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
      // Whose music it is, in the chip opposite the close button.
      expect(find.text('Kitchen'), findsOneWidget);
      expect(find.byIcon(Icons.speaker_outlined), findsOneWidget);
    });

    testWidgets('the volume toggle swaps the seek bar for a volume slider', (
      tester,
    ) async {
      await pump(tester, settings: {'ks.audio.media_volume': 40});
      // Closed: the seek bar and its times, the toggle dimmed.
      expect(find.byIcon(Icons.volume_up_outlined), findsOneWidget);
      expect(find.text('40%'), findsNothing);
      await tester.tap(find.byIcon(Icons.volume_up_outlined));
      await tester.pump();
      // Open: the level beside the slider with its own speaker glyph, and
      // the toggle lit with the same one.
      expect(find.text('40%'), findsOneWidget);
      expect(find.byIcon(Icons.volume_up_rounded), findsNWidgets(2));
      // Dragging sets the device's media volume.
      await tester.drag(find.byType(Slider).first, const Offset(200, 0));
      await tester.pump();
      expect(container.settings.get(defs.mediaVolume), greaterThan(40));
      // The speaker beside the slider mutes: the media volume drops to
      // zero and the glyph crosses out, and a second press puts the level
      // back.
      final level = container.settings.get(defs.mediaVolume);
      await tester.tap(find.byIcon(Icons.volume_up_rounded).first);
      await tester.pump();
      expect(container.settings.get(defs.mediaVolume), 0);
      expect(container.sendspin.muted, isTrue);
      expect(find.byIcon(Icons.volume_off_rounded), findsNWidgets(2));
      await tester.tap(find.byIcon(Icons.volume_off_rounded).first);
      await tester.pump();
      expect(container.settings.get(defs.mediaVolume), level);
      expect(container.sendspin.muted, isFalse);
      // A second tap on the toggle closes it again.
      await tester.tap(find.byIcon(Icons.volume_up_rounded).last);
      await tester.pump();
      expect(find.byIcon(Icons.volume_up_outlined), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      // The held level's timer runs out before the tree goes.
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('Show volume control off leaves only the level a key shows', (
      tester,
    ) async {
      await pump(tester, settings: {'ks.audio.media_volume': 40});
      expect(find.byIcon(Icons.volume_up_outlined), findsOneWidget);
      // Turned off while the view is up, as from the remote admin.
      await container.settings.set(defs.sendspinFullscreenVolume, false);
      await settle(tester);
      expect(find.byIcon(Icons.volume_up_outlined), findsNothing);
      // The transport keeps its place without it.
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
      // A hardware key shows the level. A drag or a tap there does nothing.
      container.sendspin.volumeNudge.value++;
      await tester.pump();
      expect(find.text('40%'), findsOneWidget);
      await tester.drag(
        find.byType(Slider).first,
        const Offset(200, 0),
        warnIfMissed: false,
      );
      await tester.tap(
        find.byIcon(Icons.volume_up_rounded),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(container.settings.get(defs.mediaVolume), 40);
      expect(container.sendspin.muted, isFalse);
      expect(find.text('40%'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('40%'), findsNothing);
      await container.settings.set(defs.sendspinFullscreenVolume, true);
      await settle(tester);
      expect(find.byIcon(Icons.volume_up_outlined), findsOneWidget);
    });

    // The volume slider takes the seek bar's place without moving it
    // (issue #1212): its level line once kept an empty placeholder, which
    // rounds a pixel apart from the times at some sizes.
    for (final layout in ['vertical', 'horizontal']) {
      testWidgets('the volume slider lands on the seek bar layout=$layout', (
        tester,
      ) async {
        for (final (text, buttons) in [(100, 100), (125, 150), (115, 50)]) {
          await pump(
            tester,
            size: const Size(1024, 600),
            settings: {
              'ks.audio.media_volume': 40,
              'ks.sendspin.fullscreen_layout': layout,
              'ks.sendspin.fullscreen_text_scale': text,
              'ks.sendspin.fullscreen_button_scale': buttons,
            },
          );
          final seek = tester.getRect(find.byType(Slider));
          await tester.tap(find.byIcon(Icons.volume_up_outlined));
          await tester.pump();
          expect(
            tester.getRect(find.byType(Slider).first).center.dy,
            seek.center.dy,
            reason: 'text=$text buttons=$buttons',
          );
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 5));
        }
      });
    }

    testWidgets('double tap to dismiss takes the close button away', (
      tester,
    ) async {
      await pump(tester, settings: {'ks.sendspin.fullscreen_double_tap': true});
      expect(find.byIcon(Icons.close), findsNothing);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
    });

    testWidgets('always show close button keeps it beside the double tap', (
      tester,
    ) async {
      await pump(
        tester,
        settings: {
          'ks.sendspin.fullscreen_double_tap': true,
          'ks.sendspin.fullscreen_close_button': true,
        },
      );
      expect(find.byIcon(Icons.close), findsOneWidget);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
    });

    testWidgets('controls off: the plain view, no close button', (
      tester,
    ) async {
      await pump(tester, settings: {'ks.sendspin.fullscreen_controls': false});
      expect(find.byType(Slider), findsNothing);
      expect(find.byIcon(Icons.pause_circle_filled_rounded), findsNothing);
      expect(find.byIcon(Icons.close), findsNothing);
    });

    testWidgets('the close button dismisses through the manager', (
      tester,
    ) async {
      await pump(tester);
      final dismissed = <String>[];
      container.bus.on<ScreensaverStateChanged>().listen((e) {
        if (!e.active) dismissed.add('stopped');
      });
      container.bus.publish(
        const SendspinNowPlayingChanged(active: true, playing: true),
      );
      await container.screensaver.start();
      await tester.pump();
      expect(container.screensaver.isActive, isTrue);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(container.screensaver.isActive, isFalse);
    });

    testWidgets('fits the Echo Show with the At a Glance row too', (
      tester,
    ) async {
      await pump(
        tester,
        size: const Size(960, 480),
        settings: {'ks.screensaver.glance_now_playing': true},
      );
      expect(find.byType(Slider), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('fits a portrait phone', (tester) async {
      await pump(tester, size: const Size(480, 960));
      expect(find.byType(Slider), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a portrait screen with no panel gives the cover the width', (
      tester,
    ) async {
      for (final size in const [Size(480, 960), Size(800, 1280)]) {
        await pump(tester, size: size);
        final cover = tester.getSize(find.byIcon(Icons.music_note));
        // Wider than the 52% of the short side a landscape screen gets.
        expect(cover.width, greaterThan(size.width * 0.52 * 0.45));
        expect(find.byType(Slider), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });
}
