import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/managers/sendspin/lyrics.dart';
import 'package:kiosk_satellite/managers/sendspin/music_assistant_api.dart';
import 'package:kiosk_satellite/managers/sendspin/remote_player.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/lyrics_view.dart';
import 'package:kiosk_satellite/ui/photo_frames.dart';
import 'package:kiosk_satellite/ui/screensaver_view.dart';
import 'package:kiosk_satellite/ui/sendspin_player_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _GroupApi extends MusicAssistantApi {
  _GroupApi() : super(baseUrl: 'http://ma.local', token: 'test');

  @override
  Future<RemoteGroup?> fetchGroup(
    String playerId, {
    String ownName = '',
  }) async => RemoteGroup(
    selfId: playerId,
    leaderId: playerId,
    leaderName: ownName,
    members: [
      for (var i = 0; i < 20; i++)
        GroupMember(id: '$i', name: 'Speaker $i', inGroup: false),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppContainer c;
  late List<double> brightness;
  final saver = find.byKey(const ValueKey('screensaver-pane'));
  final player = find.byKey(const ValueKey('now-playing-pane'));
  final play = find.byIcon(Icons.pause_circle_filled_rounded);

  Future<void> boot(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    bool split = true,
    String mode = 'clock',
    bool controls = true,
    Map<String, Object> prefs = const {},
    DateTime Function()? scheduleClock,
    Widget? under,
    bool mount = true,
  }) async {
    SharedPreferences.setMockInitialValues({
      'ks.screensaver.mode': mode,
      'ks.sendspin.fullscreen': true,
      'ks.sendspin.fullscreen_split': split,
      'ks.sendspin.fullscreen_controls': controls,
      'ks.sendspin.local_player_name':
          'A very long speaker name for the kitchen display',
      ...prefs,
    });
    c = AppContainer();
    await c.settings.init();
    brightness = [];
    c.commands.register(
      Command(
        name: 'getBrightness',
        description: 'test brightness',
        handler: (_) async => const CommandResult.ok(0.8),
      ),
    );
    c.commands.register(
      Command(
        name: 'setBrightness',
        description: 'test brightness',
        handler: (params) async {
          brightness.add((params['level'] as num).toDouble());
          return const CommandResult.ok();
        },
      ),
    );
    c.screensaver.clock = scheduleClock ?? tester.binding.clock.now;
    await c.screensaver.init();
    c.sendspin.artworkFetcher = (_) async => base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4AWMAAQAABQABDQottAAAAABJRU5ErkJggg==',
    );
    c.sendspin.nowPlaying.value = {
      'title': 'A long song title that needs to fit inside the player panel',
      'artist': 'Artist',
      'album': 'Album',
      'artworkUrl': 'cover',
      'playing': true,
      'durationMs': 200000,
      'positionMs': 30000,
      'volume': 50,
    };
    c.sendspin.fullscreenActive.value = true;
    c.bus.publish(const SendspinNowPlayingChanged(active: true, playing: true));
    await tester.pump();
    await c.screensaver.start();
    if (!mount) {
      // No view: the layout's report is made by hand.
      c.screensaver.setNowPlayingShared(true);
      await tester.pump();
      return;
    }
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Listener(
            onPointerDown: (_) =>
                c.bus.publish(const ActivityDetected(source: 'touch')),
            child: Stack(
              children: [
                ?under,
                ScreensaverOverlay(container: c),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  for (final split in [false, true]) {
    for (final layout in ['vertical', 'horizontal', 'art_only']) {
      testWidgets(
        'speaker pill floats without shifting content: split $split, layout $layout',
        (tester) async {
          await boot(
            tester,
            split: split,
            prefs: {'ks.sendspin.fullscreen_layout': layout},
          );
          final visibility = find.byKey(
            const ValueKey('speaker-pill-visibility'),
          );
          final title = find.text(
            'A long song title that needs to fit inside the player panel',
          );
          final originalTitle = tester.getRect(title);
          final originalPlay = tester.getRect(play);
          expect(tester.widget<AnimatedOpacity>(visibility).opacity, 0);
          expect(
            find.byIcon(Icons.speaker_outlined).hitTestable(),
            findsNothing,
          );

          final view = tester.getRect(find.byType(SendspinFullscreenView));
          await tester.tapAt(view.topLeft + const Offset(8, 80));
          await tester.pump();
          expect(tester.widget<AnimatedOpacity>(visibility).opacity, 1);
          expect(
            find.byIcon(Icons.speaker_outlined).hitTestable(),
            findsOneWidget,
          );
          expect(tester.getRect(title), originalTitle);
          expect(tester.getRect(play), originalPlay);

          await tester.pump(const Duration(seconds: 5));
          expect(tester.widget<AnimatedOpacity>(visibility).opacity, 0);
          await tester.pump(const Duration(milliseconds: 300));
          expect(
            find.byIcon(Icons.speaker_outlined).hitTestable(),
            findsNothing,
          );
          expect(tester.getRect(title), originalTitle);
          expect(tester.getRect(play), originalPlay);

          await c.settings.set(defs.sendspinSpeakerPill, false);
          await tester.pump();
          expect(visibility, findsNothing);
          expect(tester.getRect(title), originalTitle);
          expect(tester.getRect(play), originalPlay);
          await tester.pumpWidget(const SizedBox());
          await c.screensaver.dispose();
        },
      );
    }
  }

  for (final split in [false, true]) {
    for (final layout in ['vertical', 'horizontal', 'art_only']) {
      testWidgets(
        'audio quality pills sit along the bottom edge: split $split, layout $layout',
        (tester) async {
          await boot(
            tester,
            split: split,
            prefs: {
              'ks.sendspin.fullscreen_layout': layout,
              'ks.sendspin.audio_quality': true,
            },
          );
          final pills = find.byKey(const ValueKey('audio-quality-pills'));
          expect(pills, findsNothing);
          c.sendspin.nowPlaying.value = {
            ...?c.sendspin.nowPlaying.value,
            'audioQuality': const {
              'codec': 'FLAC',
              'sampleRate': 96000,
              'bitDepth': 24,
              'lossless': true,
              'source': 'Qobuz',
            },
          };
          await tester.pump();
          expect(pills, findsOneWidget);
          expect(find.text('Hi-Res'), findsOneWidget);
          expect(find.text('Qobuz'), findsOneWidget);
          final pane = tester.getRect(player);
          final rect = tester.getRect(pills);
          expect(rect.bottom, pane.bottom);
          expect(rect.left, greaterThanOrEqualTo(pane.left));
          expect(rect.right, lessThanOrEqualTo(pane.right));
          // Below the transport, never over it.
          if (play.evaluate().isNotEmpty) {
            expect(tester.getRect(play).bottom, lessThan(rect.top));
          }
          expect(tester.takeException(), isNull);

          await c.settings.set(defs.sendspinAudioQuality, false);
          await tester.pump();
          await tester.pump();
          expect(pills, findsNothing);
          await tester.pumpWidget(const SizedBox());
          await c.screensaver.dispose();
        },
      );
    }
  }

  testWidgets('speaker pill restarts its timer on touch and key activity', (
    tester,
  ) async {
    await boot(tester);
    final visibility = find.byKey(const ValueKey('speaker-pill-visibility'));
    final fade = find.descendant(
      of: visibility,
      matching: find.byType(FadeTransition),
    );
    c.bus.publish(const ActivityDetected(source: 'touch'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    c.bus.publish(const ActivityDetected(source: 'key'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 150));
    expect(
      tester.widget<FadeTransition>(fade).opacity.value,
      closeTo(0.5, 0.01),
    );
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.widget<FadeTransition>(fade).opacity.value, 0);

    // Metadata updates must leave the pill hidden.
    c.sendspin.nowPlaying.value = {
      ...c.sendspin.nowPlaying.value!,
      'title': 'Next',
    };
    await tester.pump();
    expect(tester.widget<AnimatedOpacity>(visibility).opacity, 0);
    c.bus.publish(const ActivityDetected(source: 'touch'));
    await tester.pump();
    expect(tester.widget<AnimatedOpacity>(visibility).opacity, 1);
    // Dispose while the timer is active.
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  testWidgets('speaker pill grows with Text scale but never shrinks', (
    tester,
  ) async {
    await boot(tester);
    final icon = find.byIcon(Icons.speaker_outlined);
    expect(tester.getSize(icon).width, closeTo(20, 0.01));
    await c.settings.set(defs.sendspinFullscreenTextScale, 150);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getSize(icon).width, closeTo(30, 0.01));
    await c.settings.set(defs.sendspinFullscreenTextScale, 50);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getSize(icon).width, closeTo(20, 0.01));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  testWidgets('shared controls start at full size and honor Button scale', (
    tester,
  ) async {
    await boot(tester);
    final pane = tester.getRect(player);
    expect(tester.getRect(play).width, closeTo(68, 0.01));
    expect(
      tester.getRect(find.byIcon(Icons.skip_next_rounded)).width,
      closeTo(44, 0.01),
    );
    await c.settings.set(defs.sendspinFullscreenButtonScale, 150);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(play).width, closeTo(102, 0.01));
    expect(pane.contains(tester.getRect(play).topLeft), isTrue);
    expect(pane.contains(tester.getRect(play).bottomRight), isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  for (final size in [
    const Size(960, 480),
    const Size(800, 1280),
    const Size(360, 800),
  ]) {
    testWidgets('independent scales fit the shared player at $size', (
      tester,
    ) async {
      await boot(tester, size: size);
      final bounds = tester.getRect(player);
      final saverBounds = tester.getRect(saver);
      for (final textScale in [50, 100, 150, 200]) {
        for (final buttonScale in [50, 100, 150, 200]) {
          await c.settings.set(defs.sendspinFullscreenTextScale, textScale);
          await c.settings.set(defs.sendspinFullscreenButtonScale, buttonScale);
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          for (final icon in [
            Icons.skip_previous_rounded,
            Icons.pause_circle_filled_rounded,
            Icons.skip_next_rounded,
          ]) {
            final rect = tester.getRect(find.byIcon(icon));
            expect(bounds.contains(rect.topLeft), isTrue);
            expect(bounds.contains(rect.bottomRight), isTrue);
          }
          expect(tester.getRect(saver), saverBounds);
          expect(
            tester.takeException(),
            isNull,
            reason: 'text=$textScale buttons=$buttonScale',
          );
        }
      }
      await c.settings.set(defs.sendspinLyrics, true);
      c.sendspin.lyrics.value = const [
        LyricLine(Duration.zero, 'A lyric that wraps on narrow screens'),
      ];
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(LyricsView), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await c.screensaver.dispose();
    });
  }

  for (final size in [
    const Size(1280, 800),
    const Size(800, 480),
    const Size(1024, 600),
    const Size(1920, 1080),
    const Size(800, 1280),
    const Size(360, 800),
  ]) {
    testWidgets('both panels and controls fit at $size', (tester) async {
      await boot(tester, size: size);
      final saverRect = tester.getRect(saver);
      final playerRect = tester.getRect(player);
      expect(saverRect.overlaps(playerRect), isFalse);
      if (size.width > size.height) {
        expect(saverRect.right, playerRect.left);
        expect(saverRect.width, greaterThan(playerRect.width));
      } else {
        expect(saverRect.bottom, playerRect.top);
        expect(saverRect.width, size.width);
      }
      expect(
        MediaQuery.sizeOf(tester.element(find.byType(SendspinFullscreenView))),
        playerRect.size,
      );
      for (final icon in [
        Icons.skip_previous_rounded,
        Icons.pause_circle_filled_rounded,
        Icons.skip_next_rounded,
      ]) {
        final rect = tester.getRect(find.byIcon(icon));
        expect(playerRect.contains(rect.topLeft), isTrue);
        expect(playerRect.contains(rect.bottomRight), isTrue);
      }
      expect(find.byIcon(Icons.close), findsNothing);
      expect(c.screensaver.nowPlayingShared, isTrue);
      expect(tester.getSize(play).width, greaterThanOrEqualTo(44));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await c.screensaver.dispose();
    });
  }

  for (final size in [
    const Size(1280, 800),
    const Size(800, 1280),
    const Size(800, 480),
  ]) {
    testWidgets(
      'speaker menu stays below its pill inside the player at $size',
      (tester) async {
        await boot(
          tester,
          size: size,
          prefs: {
            'ks.sendspin.ma_url': 'http://ma.local',
            'ks.sendspin.ma_token': 'test',
            'ks.sendspin.client_id': 'tablet',
          },
        );
        c.sendspin.apiFactory = ({required baseUrl, required token}) =>
            _GroupApi();
        final pane = tester.getRect(player);
        await tester.tapAt(pane.topLeft + const Offset(8, 80));
        await tester.pump();
        final pill = find.ancestor(
          of: find.byIcon(Icons.expand_more_rounded),
          matching: find.byType(InkWell),
        );
        final pillRect = tester.getRect(pill);
        await tester.tap(pill);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final menu = tester.getRect(
          find.byKey(const ValueKey('speaker-group-menu')),
        );
        expect(menu.left, closeTo(pillRect.left, 1));
        expect(menu.top, closeTo(pillRect.bottom + 8, 1));
        expect(menu.left, greaterThanOrEqualTo(pane.left));
        expect(menu.right, lessThanOrEqualTo(pane.right));
        expect(menu.bottom, lessThanOrEqualTo(pane.bottom));
        expect(find.text('Speaker 0'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byKey(const ValueKey('speaker-group-menu')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await c.screensaver.dispose();
      },
    );
  }

  testWidgets('speaker menu scales at 70% of its pill', (tester) async {
    await boot(
      tester,
      prefs: {
        'ks.sendspin.ma_url': 'http://ma.local',
        'ks.sendspin.ma_token': 'test',
        'ks.sendspin.client_id': 'tablet',
        'ks.sendspin.fullscreen_text_scale': 150,
      },
    );
    c.sendspin.apiFactory = ({required baseUrl, required token}) => _GroupApi();
    final pane = tester.getRect(player);
    await tester.tapAt(pane.topLeft + const Offset(8, 120));
    await tester.pump();
    await tester.tap(
      find.ancestor(
        of: find.byIcon(Icons.expand_more_rounded),
        matching: find.byType(InkWell),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.getSize(find.byIcon(Icons.speaker_group_outlined)).width,
      closeTo(27, 0.01),
    );
    expect(
      tester
          .getSize(find.byIcon(Icons.check_box_outline_blank_rounded).first)
          .width,
      closeTo(32.4, 0.01),
    );
    expect(
      tester.widget<Text>(find.text('Speaker 0')).style!.fontSize,
      closeTo(20.25, 0.01),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  testWidgets('widget text shadow switches live independently of metadata', (
    tester,
  ) async {
    await boot(
      tester,
      mode: 'black',
      prefs: {
        'ks.screensaver.widgets':
            '[{"type":"clock","position":"top_left","config":{}}]',
        'ks.screensaver.immich_metadata_text_shadow': false,
      },
    );
    final text = find
        .descendant(
          of: find.byType(ClockWidgetOverlay),
          matching: find.byType(Text),
        )
        .first;
    expect(tester.widget<Text>(text).style!.shadows, isNotEmpty);
    await c.settings.set(defs.screensaverWidgetTextShadow, false);
    await tester.pump();
    await tester.pump();
    expect(tester.widget<Text>(text).style!.shadows, isEmpty);
    await c.settings.set(defs.screensaverWidgetTextShadow, true);
    await tester.pump();
    await tester.pump();
    expect(tester.widget<Text>(text).style!.shadows, isNotEmpty);
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  testWidgets('the toggle applies live and persists', (tester) async {
    await boot(tester, split: false);
    expect(saver, findsNothing);
    expect(tester.getSize(player), const Size(1280, 800));
    await c.settings.set(defs.sendspinFullscreenSplit, true);
    await tester.pump();
    await tester.pump();
    expect(saver, findsOneWidget);
    expect(tester.getSize(player).width, lessThan(640));
    final reopened = AppContainer();
    await reopened.settings.init();
    expect(reopened.settings.get(defs.sendspinFullscreenSplit), isTrue);
    await c.settings.set(defs.sendspinFullscreenSplit, false);
    await tester.pump();
    await tester.pump();
    expect(saver, findsNothing);
    expect(tester.getSize(player), const Size(1280, 800));
    // The page freezes a beat after Now Playing covers it.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  testWidgets('small screens retain the full screen player', (tester) async {
    await boot(tester, size: const Size(640, 480));
    expect(saver, findsNothing);
    expect(tester.getSize(player), const Size(640, 480));
    expect(
      tester
          .widget<SendspinFullscreenView>(find.byType(SendspinFullscreenView))
          .alongsideScreensaver,
      isFalse,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  // Plugins read the side through navigation.view (issue #1893).
  for (final (size, split, side, controls) in [
    (const Size(1280, 800), true, 'right', true),
    (const Size(800, 1280), true, 'bottom', true),
    (const Size(640, 480), true, null, true),
    (const Size(1280, 800), false, null, true),
    (const Size(1280, 800), false, null, false),
  ]) {
    testWidgets('the player reports side $side at $size, split $split, '
        'controls $controls', (tester) async {
      await boot(
        tester,
        size: size,
        split: split,
        controls: controls,
        prefs: {'ks.sendspin.fullscreen_layout': 'horizontal'},
      );
      expect(
        c.sendspin.fullscreenLayout.value,
        NowPlayingLayout(
          // Beside the screensaver the player is always vertical.
          layout: side == null ? 'horizontal' : 'vertical',
          side: side,
          controls: controls,
        ),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(c.sendspin.fullscreenLayout.value, isNull);
      await c.screensaver.dispose();
    });
  }

  testWidgets('photo fill override only applies to the shared screensaver', (
    tester,
  ) async {
    await boot(tester);
    String fill(String fallback) => PhotoFillOverride.resolve(
      tester.element(find.byType(ClockScreensaver)),
      fallback,
    );
    expect(fill('off'), 'always');
    for (final choice in ['off', 'smart', 'always', 'default']) {
      await c.settings.set(defs.sendspinFullscreenPhotoFill, choice);
      await tester.pump();
      await tester.pump();
      for (final fallback in ['off', 'smart', 'always']) {
        expect(fill(fallback), choice == 'default' ? fallback : choice);
      }
    }
    await c.settings.set(defs.sendspinFullscreenPhotoFill, 'always');
    c.sendspin.fullscreenActive.value = false;
    await tester.pump();
    await tester.pump();
    expect(fill('off'), 'off');
    expect(fill('smart'), 'smart');
    // The page freezes a beat after Now Playing covers it.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  testWidgets('playback ending expands the existing screensaver', (
    tester,
  ) async {
    // A screensaver already up when the music started, not one playback
    // launched: that one ends with the view.
    await boot(tester, prefs: {'ks.sendspin.fullscreen_on_play': false});
    final state = tester.state(find.byType(ClockScreensaver));
    c.sendspin.fullscreenActive.value = false;
    c.bus.publish(const SendspinNowPlayingChanged(active: false));
    await tester.pump();
    expect(player, findsNothing);
    expect(tester.getSize(saver), const Size(1280, 800));
    expect(tester.state(find.byType(ClockScreensaver)), same(state));
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  testWidgets(
    'Show Now Playing on the screensaver toggles the split pane live',
    (tester) async {
      await boot(
        tester,
        prefs: {
          'ks.sendspin.fullscreen': false,
          'ks.sendspin.fullscreen_on_play': false,
        },
      );
      final state = tester.state(find.byType(ClockScreensaver));
      expect(player, findsNothing);
      expect(tester.getSize(saver), const Size(1280, 800));
      await c.settings.set(defs.sendspinFullscreen, true);
      await tester.pump();
      await tester.pump();
      expect(player, findsOneWidget);
      expect(saver, findsOneWidget);
      expect(tester.state(find.byType(ClockScreensaver)), same(state));
      await c.settings.set(defs.sendspinFullscreen, false);
      await tester.pump();
      await tester.pump();
      expect(player, findsNothing);
      expect(tester.getSize(saver), const Size(1280, 800));
      expect(tester.state(find.byType(ClockScreensaver)), same(state));
      await tester.pumpWidget(const SizedBox());
      await c.screensaver.dispose();
    },
  );

  testWidgets('Now Playing covers the screen only while it has all of it', (
    tester,
  ) async {
    await boot(tester, split: false);
    expect(c.screensaver.nowPlayingCovers.value, isTrue);
    await c.settings.set(defs.sendspinFullscreenSplit, true);
    await tester.pump();
    await tester.pump();
    // Sharing the screen, the screensaver beside it shows.
    expect(saver, findsOneWidget);
    expect(c.screensaver.nowPlayingCovers.value, isFalse);
    await c.settings.set(defs.sendspinFullscreenSplit, false);
    await tester.pump();
    await tester.pump();
    expect(c.screensaver.nowPlayingCovers.value, isTrue);
    // An alarm puts Now Playing behind it.
    c.screensaver.alarmTakeover.value = 'ringing';
    expect(c.screensaver.nowPlayingCovers.value, isFalse);
    c.screensaver.alarmTakeover.value = null;
    expect(c.screensaver.nowPlayingCovers.value, isTrue);
    // Gone the moment the session starts to end, before the page thaws.
    final stopping = c.screensaver.stop();
    expect(c.screensaver.nowPlayingCovers.value, isFalse);
    await stopping;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  testWidgets('photo edge taps stay inside the screensaver panel', (
    tester,
  ) async {
    await boot(tester, mode: 'gallery');
    final steps = <int>[];
    c.screensaver.attachSlides((direction) async => steps.add(direction));
    final saverRect = tester.getRect(saver);
    await tester.tapAt(Offset(saverRect.right - 10, saverRect.center.dy));
    await tester.pump();
    expect(steps, [1]);
    expect(c.screensaver.isActive, isTrue);
    await tester.tapAt(tester.getRect(player).center);
    await tester.pump();
    expect(steps, [1]);
    expect(c.screensaver.isActive, isTrue);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tapAt(saverRect.center);
    await tester.pump();
    expect(c.screensaver.isActive, isFalse);
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  testWidgets('Hide lyrics takes the lyrics and their button off the panel', (
    tester,
  ) async {
    // Issue #1662: beside the screensaver the panel is too narrow for them.
    await boot(tester);
    c.sendspin.lyrics.value = const [
      LyricLine(Duration.zero, 'The first line'),
      LyricLine(Duration(seconds: 40), 'The next line'),
    ];
    await c.settings.set(defs.sendspinLyrics, true);
    await tester.pump();
    final button = find.byIcon(Icons.lyrics_rounded);
    expect(find.byType(LyricsView), findsOneWidget);
    expect(button, findsOneWidget);
    await c.settings.set(defs.sendspinFullscreenSplitHideLyrics, true);
    await tester.pump();
    expect(find.byType(LyricsView), findsNothing);
    expect(button, findsNothing);
    expect(find.byIcon(Icons.lyrics_outlined), findsNothing);
    expect(play, findsOneWidget);
    // The choice to show lyrics stays for the full screen view.
    expect(c.settings.get(defs.sendspinLyrics), isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  testWidgets('Hide album art leaves the cover out of the panel', (
    tester,
  ) async {
    await boot(tester);
    await tester.pump(const Duration(seconds: 1));
    final cover = find.descendant(
      of: find.descendant(of: player, matching: find.byType(ClipRRect)),
      matching: find.byType(Image),
    );
    expect(cover, findsOneWidget);
    await c.settings.set(defs.sendspinFullscreenSplitHideArt, true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(cover, findsNothing);
    expect(find.byIcon(Icons.music_note), findsNothing);
    expect(
      find.text('A long song title that needs to fit inside the player panel'),
      findsOneWidget,
    );
    expect(play, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  testWidgets('toggles that are off are dimmed well below the ones on', (
    tester,
  ) async {
    // Issue #1662: shuffle and repeat keep their icons, so the color alone
    // tells on from off.
    await boot(tester);
    Color? color(IconData icon) => tester
        .widget<IconButton>(
          find.ancestor(
            of: find.byIcon(icon),
            matching: find.byType(IconButton),
          ),
        )
        .color;
    expect(color(Icons.shuffle_rounded), Colors.white38);
    expect(color(Icons.repeat_rounded), Colors.white38);
    c.sendspin.nowPlaying.value = {
      ...c.sendspin.nowPlaying.value!,
      'shuffle': true,
      'repeat': 'all',
    };
    await tester.pump();
    expect(color(Icons.shuffle_rounded), Colors.white);
    expect(color(Icons.repeat_rounded), Colors.white);
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  testWidgets('lyrics remain available in a short player panel', (
    tester,
  ) async {
    await boot(tester, size: const Size(800, 480));
    c.sendspin.lyrics.value = const [
      LyricLine(Duration.zero, 'The first line'),
      LyricLine(Duration(seconds: 40), 'The next line'),
    ];
    await c.settings.set(defs.sendspinLyrics, true);
    await tester.pump();
    expect(find.byType(LyricsView), findsOneWidget);
    expect(play, findsOneWidget);
    expect(tester.takeException(), isNull);
    await c.settings.set(defs.sendspinLyrics, false);
    await tester.pump();
    expect(find.byType(LyricsView), findsNothing);
    expect(
      find.text('A long song title that needs to fit inside the player panel'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  for (final size in [
    const Size(1280, 800),
    const Size(1280, 695),
    const Size(800, 480),
  ]) {
    testWidgets('horizontal content stays vertically centered at $size', (
      tester,
    ) async {
      await boot(
        tester,
        size: size,
        split: false,
        prefs: {'ks.sendspin.fullscreen_layout': 'horizontal'},
      );
      final cover = find.byKey(const ValueKey('horizontal-cover'));
      final trackControls = find.byKey(
        const ValueKey('horizontal-track-controls'),
      );
      void expectCentered() {
        expect(tester.getCenter(cover).dy, closeTo(size.height / 2, 0.1));
        expect(
          tester.getCenter(trackControls).dy,
          closeTo(size.height / 2, 0.1),
        );
        expect(tester.takeException(), isNull);
      }

      expectCentered();
      final initialCover = tester.getSize(cover);
      await c.settings.set(defs.sendspinSpeakerPill, false);
      await tester.pump();
      await tester.pump();
      expectCentered();
      await c.settings.set(defs.sendspinFullscreenDoubleTap, true);
      await tester.pump();
      await tester.pump();
      expectCentered();
      expect(
        tester.getSize(cover).height,
        greaterThanOrEqualTo(initialCover.height),
      );
      await c.settings.set(defs.sendspinFullscreenControls, false);
      await tester.pump();
      await tester.pump();
      expectCentered();
      await tester.pumpWidget(const SizedBox());
      await c.screensaver.dispose();
    });
  }

  for (final controls in [true, false]) {
    testWidgets('horizontal artwork fits with controls $controls and lyrics', (
      tester,
    ) async {
      await boot(
        tester,
        split: false,
        controls: controls,
        prefs: {'ks.sendspin.fullscreen_layout': 'horizontal'},
      );
      final half = find.byKey(const ValueKey('horizontal-artwork-half'));
      final cover = find.byKey(const ValueKey('horizontal-cover'));
      final image = find.descendant(of: cover, matching: find.byType(Image));
      expect(image, findsOneWidget);
      final rect = tester.getRect(image);
      expect(rect.width, rect.height);
      expect(rect.right, lessThanOrEqualTo(tester.getRect(half).right));
      expect(play, controls ? findsOneWidget : findsNothing);
      c.sendspin.lyrics.value = const [LyricLine(Duration.zero, 'A lyric')];
      await c.settings.set(defs.sendspinLyrics, true);
      await tester.pump();
      await tester.pump();
      expect(find.byType(LyricsView), findsOneWidget);
      expect(
        tester.getRect(image).bottom,
        lessThanOrEqualTo(
          tester
              .getRect(find.byKey(const ValueKey('horizontal-track-details')))
              .top,
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await c.screensaver.dispose();
    });
  }

  testWidgets('controls off still dismisses through the screensaver panel', (
    tester,
  ) async {
    await boot(tester, controls: false);
    expect(play, findsNothing);
    expect(find.byIcon(Icons.close), findsNothing);
    await tester.tapAt(tester.getRect(player).center);
    await tester.pump();
    expect(c.screensaver.isActive, isTrue);
    await tester.tapAt(tester.getRect(saver).center);
    await tester.pump();
    expect(c.screensaver.isActive, isFalse);
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });
  for (final doubleTap in [false, true]) {
    testWidgets(
      'shared view dismisses with one screensaver tap with double tap $doubleTap',
      (tester) async {
        await boot(
          tester,
          prefs: {'ks.sendspin.fullscreen_double_tap': doubleTap},
        );
        expect(find.byIcon(Icons.close), findsNothing);
        await tester.tapAt(tester.getRect(player).center);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tapAt(tester.getRect(player).center);
        await tester.pump();
        expect(c.screensaver.isActive, isTrue);
        await tester.tapAt(tester.getRect(saver).center);
        await tester.pump();
        expect(c.screensaver.isActive, isFalse);
        await tester.pumpWidget(const SizedBox());
        await c.screensaver.dispose();
      },
    );
  }

  // Beside Now Playing a screensaver keeps the taps it takes by itself
  // (issue #1446).
  group('the screensaver keeps its own taps beside the player', () {
    // One tap as the kiosk hears it: the pane's report, the kiosk screen's
    // and the echo as the finger lifts.
    Future<void> tapPane(WidgetTester tester, String echo) async {
      c.screensaver.notifyActivity('pane_touch');
      c.screensaver.notifyActivity('touch');
      c.screensaver.notifyActivity(echo);
      await tester.pump();
    }

    for (final doubleTap in [false, true]) {
      testWidgets('the website with Double tap to dismiss $doubleTap', (
        tester,
      ) async {
        await boot(
          tester,
          mode: 'website',
          mount: false,
          prefs: {'ks.screensaver.website_double_tap': doubleTap},
        );
        expect(c.screensaver.nowPlayingShared, isTrue);
        await tapPane(tester, 'touch_page');
        expect(c.screensaver.isActive, doubleTap);
        if (doubleTap) {
          await tester.pump(const Duration(milliseconds: 250));
          await tapPane(tester, 'touch_page');
          expect(c.screensaver.isActive, isFalse);
        }
        await c.screensaver.dispose();
      });
    }

    // The Compass center would only open again (issue #1452).
    testWidgets('as the Compass center the pane keeps it up', (tester) async {
      await boot(tester, mount: false);
      expect(c.screensaver.nowPlayingShared, isTrue);
      c.compassCenter.value = 'now_playing';
      expect(c.screensaver.nowPlayingIsCenter, isTrue);
      await tapPane(tester, 'tap');
      expect(c.screensaver.isActive, isTrue);
      // On a side of the layout the pane's tap closes it.
      c.compassCenter.value = '';
      await tapPane(tester, 'tap');
      expect(c.screensaver.isActive, isFalse);
      await c.screensaver.dispose();
    });

    testWidgets('a slow second tap on the website starts over', (tester) async {
      await boot(
        tester,
        mode: 'website',
        mount: false,
        prefs: {'ks.screensaver.website_double_tap': true},
      );
      await tapPane(tester, 'touch_page');
      await tester.pump(const Duration(seconds: 2));
      await tapPane(tester, 'touch_page');
      expect(c.screensaver.isActive, isTrue);
      await c.screensaver.dispose();
    });

    for (final doubleTap in [false, true]) {
      testWidgets('the dashboard with Double tap to dismiss $doubleTap', (
        tester,
      ) async {
        var pressed = 0;
        await boot(
          tester,
          mode: 'dashboard',
          prefs: {'ks.screensaver.dashboard_double_tap': doubleTap},
          under: Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => pressed++,
            ),
          ),
        );
        expect(c.screensaver.nowPlayingShared, isTrue);
        final center = tester.getRect(saver).center;
        await tester.tapAt(center);
        await tester.pump();
        // With the option the tap presses the card under the finger.
        expect(pressed, doubleTap ? 1 : 0);
        expect(c.screensaver.isActive, doubleTap);
        if (doubleTap) {
          // The player's side still belongs to the player.
          await tester.pump(const Duration(seconds: 1));
          await tester.tapAt(tester.getRect(player).center);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.tapAt(tester.getRect(player).center);
          await tester.pump();
          expect(pressed, 1);
          expect(c.screensaver.isActive, isTrue);
          await tester.pump(const Duration(seconds: 1));
          await tester.tapAt(center);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.tapAt(center);
          await tester.pump();
          expect(c.screensaver.isActive, isFalse);
        }
        await tester.pumpWidget(const SizedBox());
        await c.screensaver.dispose();
      });
    }

    // Celestial and the calendar mark their touches as their own: a drag
    // looks around the sky and a tap opens an event.
    for (final mode in ['celestial', 'calendar']) {
      testWidgets('$mode keeps its touches', (tester) async {
        await boot(tester, mode: mode, mount: false);
        expect(c.screensaver.nowPlayingShared, isTrue);
        c.screensaver.markControlTouch();
        await tapPane(tester, 'tap');
        expect(c.screensaver.isActive, isTrue);
        // The view's own way out still closes it.
        c.screensaver.notifyActivity(
          mode == 'celestial' ? 'screensaver_touch' : 'close',
        );
        await tester.pump();
        expect(c.screensaver.isActive, isFalse);
        await c.screensaver.dispose();
      });
    }

    // The same through the views: their own report of a finger reaches
    // the manager ahead of the pane's.
    for (final mode in ['celestial', 'calendar']) {
      testWidgets('a tap on the $mode pane leaves it up', (tester) async {
        await boot(
          tester,
          mode: mode,
          prefs: {
            'ks.screensaver.celestial_location': 'manual',
            'ks.screensaver.celestial_coordinates': '40.71, -74.01',
          },
        );
        expect(c.screensaver.nowPlayingShared, isTrue);
        final rect = tester.getRect(saver);
        await tester.tapAt(rect.center);
        await tester.pump(const Duration(seconds: 1));
        expect(c.screensaver.isActive, isTrue);
        await tester.pumpWidget(const SizedBox());
        // The calendar's refresh timer runs out.
        await tester.pump(const Duration(seconds: 61));
        await c.screensaver.dispose();
      });
    }

    testWidgets('a touch on the player never counts for the screensaver', (
      tester,
    ) async {
      await boot(
        tester,
        mode: 'website',
        mount: false,
        prefs: {'ks.screensaver.website_double_tap': true},
      );
      for (var i = 0; i < 2; i++) {
        c.screensaver.notifyActivity('touch');
        c.screensaver.notifyActivity('tap');
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(c.screensaver.isActive, isTrue);
      await c.screensaver.dispose();
    });
  });

  for (final doubleTap in [false, true]) {
    testWidgets(
      'small-screen fallback retains standalone dismissal with double tap $doubleTap',
      (tester) async {
        await boot(
          tester,
          size: const Size(640, 480),
          prefs: {'ks.sendspin.fullscreen_double_tap': doubleTap},
        );
        expect(c.screensaver.nowPlayingShared, isFalse);
        expect(
          find.byIcon(Icons.close),
          doubleTap ? findsNothing : findsOneWidget,
        );
        if (doubleTap) {
          await tester.tapAt(tester.getRect(player).center);
          await tester.pump(const Duration(milliseconds: 200));
          expect(c.screensaver.isActive, isTrue);
          await tester.tapAt(tester.getRect(player).center);
        } else {
          await tester.tap(find.byIcon(Icons.close));
        }
        await tester.pump();
        expect(c.screensaver.isActive, isFalse);
        await tester.pumpWidget(const SizedBox());
        await c.screensaver.dispose();
      },
    );
  }

  for (final (key, event) in <(String, AppEvent)>[
    ('motion', const MotionDetected()),
    ('face', const FaceDetected()),
    ('person', const PersonDetected()),
    ('proximity', const ProximityDetected()),
  ]) {
    testWidgets('shared view follows the screensaver $key dismissal switch', (
      tester,
    ) async {
      await boot(
        tester,
        prefs: {
          'ks.screensaver.dismiss_on_motion': false,
          'ks.screensaver.dismiss_on_$key': true,
          'ks.sendspin.fullscreen_motion': false,
        },
      );
      c.bus.publish(event);
      await tester.pump();
      expect(c.screensaver.isActive, isFalse);
      await tester.pumpWidget(const SizedBox());
      await c.screensaver.dispose();
    });
  }

  testWidgets(
    'shared brightness follows the screensaver and restores on dismissal',
    (tester) async {
      await boot(
        tester,
        prefs: {
          'ks.screensaver.brightness_enabled': true,
          'ks.screensaver.brightness_level': 0.2,
        },
      );
      expect(brightness.last, 0.2);
      await c.settings.set(defs.screensaverBrightnessLevel, 0.3);
      await tester.pump();
      expect(brightness.last, 0.3);
      tester.view.physicalSize = const Size(640, 480);
      await tester.pump();
      await tester.pump();
      expect(c.screensaver.nowPlayingShared, isFalse);
      expect(brightness.last, 0.8);
      expect(find.byIcon(Icons.close), findsOneWidget);
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pump();
      await tester.pump();
      expect(c.screensaver.nowPlayingShared, isTrue);
      expect(brightness.last, 0.3);
      expect(find.byIcon(Icons.close), findsNothing);
      await tester.tapAt(tester.getRect(saver).center);
      await tester.pump();
      expect(brightness.last, 0.8);
      await tester.pumpWidget(const SizedBox());
      await c.screensaver.dispose();
    },
  );

  testWidgets('shared brightness honors the active schedule', (tester) async {
    await boot(
      tester,
      prefs: {
        'ks.screensaver.brightness_enabled': true,
        'ks.screensaver.brightness_level': 0.2,
        'ks.screensaver.schedule_enabled': true,
        'ks.screensaver.schedule':
            '[{"at":"00:00","mode":"clock","brightness":0.1}]',
      },
    );
    expect(brightness.last, 0.1);
    await c.settings.set(defs.screensaverBrightnessLevel, 0.3);
    await tester.pump();
    expect(brightness.last, 0.1);
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  });

  testWidgets(
    'shared brightness override applies live and ends with Now Playing',
    (tester) async {
      await boot(
        tester,
        prefs: {
          'ks.screensaver.brightness_enabled': true,
          'ks.screensaver.brightness_level': 0.2,
          'ks.sendspin.fullscreen_on_play': false,
        },
      );
      expect(brightness.last, 0.2);
      await c.settings.set(defs.sendspinFullscreenOverrideBrightness, true);
      await tester.pump();
      expect(brightness.last, 0.8);
      expect(c.screensaver.nowPlayingShared, isTrue);
      expect(find.byIcon(Icons.close), findsNothing);
      await c.settings.set(defs.screensaverBrightnessLevel, 0.3);
      await tester.pump();
      expect(brightness.last, 0.8);
      await c.settings.set(defs.sendspinFullscreenOverrideBrightness, false);
      await tester.pump();
      expect(brightness.last, 0.3);
      await c.settings.set(defs.sendspinFullscreenOverrideBrightness, true);
      await tester.pump();
      c.sendspin.fullscreenActive.value = false;
      c.bus.publish(const SendspinNowPlayingChanged(active: false));
      await tester.pump();
      await tester.pump();
      expect(player, findsNothing);
      expect(brightness.last, 0.3);
      await tester.tapAt(tester.getRect(saver).center);
      await tester.pump();
      expect(brightness.last, 0.8);
      await tester.pumpWidget(const SizedBox());
      await c.screensaver.dispose();
    },
  );

  for (final (mode, level) in [('dim', 0.1), ('black', 0.0), ('clock', 0.15)]) {
    testWidgets(
      'shared override keeps normal brightness over $mode and scheduled dimming',
      (tester) async {
        await boot(
          tester,
          mode: mode,
          prefs: {
            'ks.sendspin.fullscreen_override_brightness': true,
            'ks.screensaver.dim_level': 0.1,
            if (mode == 'clock') ...{
              'ks.screensaver.schedule_enabled': true,
              'ks.screensaver.schedule':
                  '[{"at":"00:00","mode":"clock","brightness":0.15}]',
            },
          },
        );
        expect(c.screensaver.nowPlayingShared, isTrue);
        expect(brightness.last, 0.8);
        await c.settings.set(defs.sendspinFullscreenOverrideBrightness, false);
        await tester.pump();
        expect(brightness.last, level);
        await tester.tapAt(tester.getRect(saver).center);
        await tester.pump();
        expect(brightness.last, 0.8);
        await tester.pumpWidget(const SizedBox());
        await c.screensaver.dispose();
      },
    );
  }

  for (final (mode, level) in [('dim', 0.1), ('black', 0.0)]) {
    testWidgets('$mode keeps its brightness alongside the player', (
      tester,
    ) async {
      await boot(tester, mode: mode, prefs: {'ks.screensaver.dim_level': 0.1});
      expect(player, findsOneWidget);
      expect(saver, findsOneWidget);
      expect(brightness.last, level);
      await tester.tapAt(tester.getRect(saver).center);
      await tester.pump();
      expect(brightness.last, 0.8);
      await tester.pumpWidget(const SizedBox());
      await c.screensaver.dispose();
    });
  }
  for (final split in [false, true]) {
    for (final scheduled in <bool?>[null, false, true]) {
      testWidgets(
        'scheduled Now Playing $scheduled overrides global split $split',
        (tester) async {
          await boot(
            tester,
            split: split,
            prefs: {
              'ks.screensaver.schedule_enabled': true,
              'ks.screensaver.schedule': jsonEncode([
                {'at': '00:00', 'mode': 'clock', 'now_playing': ?scheduled},
              ]),
              'ks.sendspin.fullscreen_override_brightness': true,
              'ks.screensaver.brightness_enabled': true,
              'ks.screensaver.brightness_level': 0.2,
            },
          );
          if (scheduled == false) {
            expect(player, findsNothing);
            expect(tester.getSize(saver), const Size(1280, 800));
            expect(brightness.last, 0.2);
            await tester.tapAt(tester.getRect(saver).center);
            await tester.pump();
            expect(c.screensaver.isActive, isFalse);
          } else {
            expect(player, findsOneWidget);
            expect(saver, (scheduled ?? split) ? findsOneWidget : findsNothing);
            expect(brightness.last, 0.8);
          }
          await tester.pumpWidget(const SizedBox());
          await c.screensaver.dispose();
        },
      );
    }
  }

  testWidgets(
    'schedule changes hide Now Playing live and restore the global layout',
    (tester) async {
      await boot(tester, prefs: {'ks.screensaver.schedule_enabled': true});
      final clockState = tester.state(find.byType(ClockScreensaver));
      await c.settings.set(
        defs.screensaverSchedule,
        '[{"at":"00:00","mode":"clock","now_playing":false}]',
      );
      await tester.pump();
      await tester.pump();
      expect(player, findsNothing);
      expect(tester.state(find.byType(ClockScreensaver)), same(clockState));
      await c.settings.set(defs.screensaverScheduleEnabled, false);
      await tester.pump();
      await tester.pump();
      expect(player, findsOneWidget);
      expect(saver, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await c.screensaver.dispose();
    },
  );

  testWidgets(
    'schedule boundaries update Now Playing with the same screensaver mode',
    (tester) async {
      var now = DateTime(2026, 9, 6, 11, 59, 50);
      await boot(
        tester,
        scheduleClock: () => now,
        prefs: {
          'ks.screensaver.schedule_enabled': true,
          'ks.screensaver.schedule':
              '[{"at":"00:00","mode":"clock","now_playing":true},'
              '{"at":"12:00","mode":"clock","now_playing":false}]',
        },
      );
      expect(player, findsOneWidget);
      final clockState = tester.state(find.byType(ClockScreensaver));
      now = DateTime(2026, 9, 6, 12, 0, 10);
      await tester.pump(const Duration(seconds: 20));
      await tester.pump();
      expect(player, findsNothing);
      expect(tester.state(find.byType(ClockScreensaver)), same(clockState));
      now = DateTime(2026, 9, 7, 0, 0, 10);
      await tester.pump(const Duration(seconds: 20));
      await tester.pump();
      expect(player, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await c.screensaver.dispose();
    },
  );
}
