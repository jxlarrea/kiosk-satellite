import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/sendspin/lyrics.dart';
import 'package:kiosk_satellite/managers/sendspin/visualizer_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/lyrics_view.dart';
import 'package:kiosk_satellite/ui/sendspin_player_overlay.dart';
import 'package:kiosk_satellite/ui/visualizer/demo_song.dart';
import 'package:kiosk_satellite/ui/visualizer/now_playing_visualizer.dart';
import 'package:kiosk_satellite/ui/visualizer/visualizer_marks.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Set to a folder to save a picture of every layout there:
/// `flutter test --dart-define=SHOTS=/some/folder`.
const _shots = String.fromEnvironment('SHOTS');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppContainer c;
  late List<MethodCall> sent;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const view = Key('view');
  const title = 'Midnight Signals';

  setUpAll(() async {
    if (_shots.isEmpty) return;
    final root = Platform.environment['FLUTTER_ROOT']!;
    for (final (family, file) in [
      ('Roboto', 'Roboto-Regular.ttf'),
      ('MaterialIcons', 'MaterialIcons-Regular.otf'),
    ]) {
      final bytes = File(
        '$root/bin/cache/artifacts/material_fonts/$file',
      ).readAsBytesSync();
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });

  Future<Uint8List> cover(double width, double height) async {
    final recorder = ui.PictureRecorder();
    final rect = Rect.fromLTWH(0, 0, width, height);
    Canvas(recorder).drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, [
          const Color(0xFFF2A65A),
          const Color(0xFF6A3FB5),
        ]),
    );
    final image = await recorder.endRecording().toImage(
      width.ceil(),
      height.ceil(),
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  Future<void> boot(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    String style = 'halo',
    String layout = 'vertical',
    bool lyrics = false,
    Size? art = const Size(200, 200),
    bool on = true,
    bool playing = true,
    String? side,
    Map<String, Object> prefs = const {},
    Map<String, Object?>? plugin,
  }) async {
    SharedPreferences.setMockInitialValues({
      'ks.sendspin.visualizer': on,
      'ks.sendspin.visualizer_style': style,
      'ks.sendspin.fullscreen_layout': layout,
      'ks.sendspin.fullscreen_controls': true,
      'ks.sendspin.lyrics': lyrics,
      ...prefs,
    });
    sent = [];
    messenger.setMockMethodCallHandler(VisualizerManager.channel, (call) async {
      sent.add(call);
      return call.method == 'playing' ? playing : null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(VisualizerManager.channel, null),
    );
    c = AppContainer();
    await c.settings.init();
    if (plugin != null) c.plugins.visualizers.value = {style: plugin};
    final bytes = art == null
        ? null
        : await tester.runAsync(() => cover(art.width, art.height));
    c.sendspin.artworkFetcher = (_) async => bytes;
    c.sendspin.nowPlaying.value = {
      'title': title,
      'artist': 'The Paper Lanterns',
      'album': 'Night Drive',
      'artworkUrl': art == null ? '' : 'cover',
      'playing': true,
      'durationMs': 200000,
      'positionMs': 30000,
      'receivedAt': DateTime.now().millisecondsSinceEpoch,
      'supportedCommands': ['play', 'pause', 'next', 'previous'],
    };
    if (lyrics) {
      c.sendspin.lyrics.value = [
        for (var i = 0; i < 20; i++)
          LyricLine(Duration(seconds: i * 4), 'A line of the song, number $i'),
      ];
    }
    await c.visualizer.init();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: view,
        child: MaterialApp(
          theme: ThemeData(fontFamily: _shots.isEmpty ? null : 'Roboto'),
          home: Material(
            child: SendspinFullscreenView(container: c, sharedSide: side),
          ),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  int listener() =>
      (sent.lastWhere((m) => m.method == 'listen').arguments as Map)['id']
          as int;

  Future<void> sound(WidgetTester tester, {int frames = 1}) async {
    for (var i = 0; i < frames; i++) {
      await messenger.handlePlatformMessage(
        VisualizerManager.channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('frame', [listener(), demoSong(20 + i / 60).values]),
        ),
        (_) {},
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 4)),
      );
    }
    await tester.pump(const Duration(milliseconds: 16));
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    unawaited(c.visualizer.dispose());
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (_shots.isEmpty) return;
    final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(view));
    await tester.runAsync(() async {
      final image = await box.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  Rect mark(WidgetTester tester, VisualizerPlace place) => tester.getRect(
    find.byWidgetPredicate((w) => w is VisualizerMark && w.place == place).last,
  );

  const screens = {
    'tablet': Size(1280, 800),
    'echo': Size(960, 480),
    'portrait': Size(800, 1280),
    'phone': Size(411, 860),
  };
  for (final MapEntry(key: screen, value: size) in screens.entries) {
    for (final layout in ['vertical', 'horizontal', 'art_only']) {
      for (final lyrics in [false, true]) {
        for (final style in ['halo', 'ridge']) {
          final name = '$screen-$layout${lyrics ? '-lyrics' : ''}-$style';
          testWidgets('$name draws clear of the words', (tester) async {
            await boot(
              tester,
              size: size,
              style: style,
              layout: layout,
              lyrics: lyrics,
            );
            await sound(tester, frames: _shots.isEmpty ? 2 : 60);
            await shot(tester, name);
            expect(tester.takeException(), isNull);
            expect(find.byType(NowPlayingVisualizer), findsOneWidget);
            final screenRect = Offset.zero & size;
            final own = style == 'halo';
            final room = mark(tester, VisualizerPlace.focus);
            expect(room.shortestSide, greaterThan(90));
            if (own) {
              final cover = mark(tester, VisualizerPlace.cover);
              expect(cover.shortestSide, greaterThan(60));
              // Its rays end where the room does.
              expect(room.width - cover.width, greaterThan(30));
              expect((room.center - cover.center).distance, lessThan(1));
            }
            expect(
              screenRect.inflate(1).contains(room.topLeft) &&
                  screenRect.inflate(1).contains(room.bottomRight),
              isTrue,
              reason: '$room',
            );
            // Art only shows its words over the picture, after a touch.
            if (layout != 'art_only' || lyrics) {
              final words = tester.getRect(find.text(title).first);
              final seen = own ? room : _core(room);
              expect(words.overlaps(seen), isFalse, reason: '$room $words');
              if (lyrics) {
                expect(
                  tester.getRect(find.byType(LyricsView)).overlaps(seen),
                  isFalse,
                );
              }
            }
            await end(tester);
          });
        }
      }
    }
  }

  testWidgets('turned off it leaves Now Playing the way it was', (
    tester,
  ) async {
    await boot(tester, on: false);
    expect(find.byType(NowPlayingVisualizer), findsNothing);
    expect(find.byType(VisualizerMark), findsNothing);
    expect(sent.where((m) => m.method == 'listen'), isEmpty);
    await end(tester);
  });

  testWidgets('a wide cover and no cover have room for Halo', (tester) async {
    await boot(tester, art: const Size(320, 180));
    final wide = mark(tester, VisualizerPlace.cover);
    expect(wide.width / wide.height, closeTo(16 / 9, .02));
    await sound(tester, frames: 40);
    await shot(tester, 'wide-cover');
    await end(tester);
    await boot(tester, art: null);
    final none = mark(tester, VisualizerPlace.cover);
    expect(none.width, none.height);
    expect(find.byIcon(Icons.music_note), findsOneWidget);
    await sound(tester, frames: 40);
    await shot(tester, 'no-cover');
    await end(tester);
  });

  testWidgets('a plugin that draws the album art is the only one to', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      (_) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        SystemChannels.platform_views,
        null,
      ),
    );
    final cover = find.byWidgetPredicate(
      (w) => '${w.runtimeType}' == '_PulsingCover',
    );
    await boot(tester);
    expect(cover, findsOneWidget);
    final place = mark(tester, VisualizerPlace.cover);
    await end(tester);
    await boot(
      tester,
      style: 'plugin:wave:wave',
      plugin: {'pluginId': 'wave', 'title': 'Wave', 'drawsCover': true},
    );
    expect(cover, findsNothing);
    expect(mark(tester, VisualizerPlace.cover), place);
    await end(tester);
  });

  testWidgets('Show album art takes the small cover off', (tester) async {
    await boot(tester, style: 'ridge');
    final small = find.byWidgetPredicate(
      (w) => '${w.runtimeType}' == '_SmallCover',
    );
    expect(small, findsOneWidget);
    await c.settings.set(defs.sendspinVisualizerShowArt, false);
    await tester.pump(const Duration(seconds: 1));
    expect(small, findsNothing);
    await end(tester);
  });

  testWidgets('the button turns it on and off', (tester) async {
    await boot(
      tester,
      on: false,
      prefs: {'ks.sendspin.visualizer_button': true},
    );
    await tester.tap(find.byIcon(Icons.graphic_eq));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(NowPlayingVisualizer), findsOneWidget);
    await tester.tap(find.byIcon(Icons.graphic_eq));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(NowPlayingVisualizer), findsNothing);
    await end(tester);
  });

  testWidgets('holding the button picks another', (tester) async {
    await boot(tester, prefs: {'ks.sendspin.visualizer_button': true});
    await tester.longPress(find.byIcon(Icons.graphic_eq));
    await tester.pumpAndSettle();
    await shot(tester, 'picker');
    await tester.tap(find.text('Ridge'));
    await tester.pumpAndSettle();
    expect(c.settings.get(defs.sendspinVisualizerStyle), 'ridge');
    expect(mark(tester, VisualizerPlace.focus).width, 1280);
    await end(tester);
  });

  testWidgets('it settles once the sound stops and asks for nothing more', (
    tester,
  ) async {
    await boot(tester);
    await sound(tester, frames: 10);
    for (var i = 0; i < 200; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 40));
      if (i > 20 && !tester.binding.hasScheduledFrame) break;
    }
    expect(tester.binding.hasScheduledFrame, isFalse);
    await end(tester);
    expect(sent.last.method, 'unlisten');
  });

  testWidgets('music on another speaker shows the album art', (tester) async {
    await boot(tester, playing: false);
    // A player followed on another speaker plays nowhere near this kiosk.
    if (c.sendspin.musicOrigin == MusicOrigin.elsewhere) {
      expect(find.byType(NowPlayingVisualizer), findsNothing);
    } else {
      expect(find.byType(NowPlayingVisualizer), findsOneWidget);
    }
    await end(tester);
  });
}

/// The part of the room a drawing has at full strength. It fades out toward
/// words on its right.
Rect _core(Rect room) => Rect.fromLTRB(
  room.left,
  room.top,
  room.left + room.width * .8,
  room.bottom,
);
