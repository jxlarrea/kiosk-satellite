import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_media.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_preview.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/media_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/media_cover.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// The Cover and Poster layouts of the Mini media player card, and its
/// standard one with the controls hidden.
class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  final calls = <String>[];

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}

  @override
  Future<bool> callService(
    String domain,
    String service, {
    Map<String, Object?> data = const {},
    Map<String, Object?>? target,
  }) async {
    calls.add('$domain.$service');
    return true;
  }

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async => {'success': true, 'result': null};
}

/// The kiosk's player with the artwork each address names.
class _FakeMedia implements DashboardMedia {
  @override
  bool get grouped => false;
  final art = <String, Uint8List>{};
  int shown = 0;

  @override
  final ValueNotifier<Map<String, Object?>?> nowPlaying = ValueNotifier(null);
  @override
  String get playerName => 'Living room';
  @override
  bool get volumeAvailable => true;
  @override
  int? get volumeLevel => 40;
  @override
  bool get muted => false;
  @override
  bool get libraryAvailable => true;
  @override
  Future<Uint8List?> artwork(String url) async => art[url];
  @override
  Future<void> showNowPlaying() async => shown++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _skins = ['default', 'glass', 'notebook', 'wood', 'linen'];

Future<Uint8List> _png(Color color, {double w = 90, double h = 90}) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(Offset.zero & Size(w, h), Paint()..color = color);
  final image = await recorder.endRecording().toImage(w.round(), h.round());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late NativeDashboardManager manager;
  late CommandRegistry commands;
  late _FakeSocket socket;
  late _FakeMedia media;
  late BuildContext context;

  setUpAll(() async {
    for (final font in ['Rubik', 'Montserrat', 'PatrickHand']) {
      await (FontLoader(
        font,
      )..addFont(rootBundle.load('assets/fonts/$font.ttf'))).load();
    }
    dir = await Directory.systemTemp.createTemp('native-dashboards-cover');
    final log = Logger();
    socket = _FakeSocket(log);
    manager = NativeDashboardManager(
      EventBus(),
      commands = CommandRegistry(log),
      log,
      baseUrl: () => '',
      token: () => '',
      language: () => 'en',
      directory: () async => dir,
      socket: socket,
    );
    await manager.init();
  });

  tearDownAll(() => dir.delete(recursive: true));

  setUp(() {
    socket.calls.clear();
    manager.media = media = _FakeMedia();
  });

  void tv(String state, {String? title}) => manager.entities.applyCompressed({
    'a': {
      'media_player.den': {
        's': state,
        'a': {
          'friendly_name': 'Den TV',
          'device_class': 'tv',
          // Pause, turn on, turn off and play.
          'supported_features': 1 | 128 | 256 | 16384,
          'media_title': ?title,
        },
      },
    },
  });

  void plays({
    String title = 'Teardrop',
    String? artist = 'Massive Attack',
    String url = '',
    bool playing = true,
  }) => media.nowPlaying.value = {
    'title': title,
    'artist': ?artist,
    'album': 'Mezzanine',
    'playing': playing,
    'durationMs': 330000,
    'positionMs': 60000,
    'artworkUrl': url,
  };

  DashboardMetrics metrics(String skin) =>
      DashboardMetrics.of(ScreenClass.regular);

  Future<void> pump(
    WidgetTester tester,
    Map<String, Object?> config, {
    Size size = const Size(380, 184),
    String skin = 'default',
    Brightness brightness = Brightness.dark,
    double text = 1,
  }) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final card = DashboardCard.fromJson({
      'type': 'mini-media-player',
      ...config,
    }, 'a');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(brightness),
        home: Builder(
          builder: (c) {
            context = c;
            final theme = DashboardTheme.of(c, id: skin);
            return MediaQuery(
              data: MediaQuery.of(
                c,
              ).copyWith(textScaler: TextScaler.linear(text)),
              child: Align(
                alignment: Alignment.topCenter,
                child: SizedBox.fromSize(
                  size: size,
                  child: DashboardCardView(
                    key: UniqueKey(),
                    card: card,
                    scope: CardScope(
                      manager,
                      theme,
                      metrics(skin).forTheme(theme),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();
  }

  /// Lets the artwork load and be made ready, which takes real time.
  Future<void> bake(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      if (playerArtworkPending == 0 && i > 2) break;
    }
    await tester.pump();
  }

  PlayerCover cover(WidgetTester tester) =>
      tester.widget<PlayerCover>(find.byType(PlayerCover));

  group('the ground under the words', () {
    Uint8List pixels(List<Color> colors) => Uint8List.fromList([
      for (final c in colors)
        for (var i = 0; i < 64; i++) ...[
          (c.r * 255).round(),
          (c.g * 255).round(),
          (c.b * 255).round(),
          (c.a * 255).round(),
        ],
    ]);

    double contrast(Color ground) {
      final words = Color.alphaBlend(
        const Color(0xD6FFFFFF),
        ground,
      ).computeLuminance();
      return (words + .05) / (ground.computeLuminance() + .05);
    }

    test('is the artwork\'s strongest color, dark enough to read on', () {
      final hues = {
        for (final c in [
          Colors.red,
          Colors.amber,
          Colors.lime,
          Colors.cyan,
          Colors.indigo,
          Colors.pinkAccent,
        ])
          c: artworkTone(pixels([c, c, Colors.white])),
      };
      hues.forEach((from, tone) {
        final a = HSLColor.fromColor(from).hue;
        final b = HSLColor.fromColor(tone).hue;
        expect((a - b).abs(), lessThan(4), reason: '$from');
        expect(contrast(tone), greaterThanOrEqualTo(4.5), reason: '$from');
      });
    });

    test('is a gray for a black and white cover', () {
      for (final colors in [
        [Colors.black, Colors.white],
        [Colors.white],
        [Colors.black],
        [const Color(0x00FF0000)],
      ]) {
        final tone = artworkTone(pixels(colors));
        expect(HSLColor.fromColor(tone).saturation, lessThan(.02));
        expect(HSLColor.fromColor(tone).lightness, inInclusiveRange(.1, .25));
        expect(contrast(tone), greaterThanOrEqualTo(4.5));
      }
      expect(artworkTone(Uint8List(0)).a, 1);
    });
  });

  test('a card sizes to its layout', () {
    final m = DashboardMetrics.of(ScreenClass.regular);
    double height(Map<String, Object?> config, [double width = 380]) =>
        cardAutoHeight(
          DashboardCard.fromJson({'type': 'mini-media-player', ...config}, 'a'),
          width,
          m,
        );
    double rows(int n) => n * m.rowHeight + (n - 1) * m.cardGap;
    final z = MiniPlayerSizes(m);
    expect(height(const {}), z.height);
    expect(
      height(const {'show_controls': false}),
      z.height - z.controls - z.controlsGap,
    );
    expect(height(const {'layout': 'cover'}), rows(3));
    expect(height(const {'layout': 'poster'}), rows(5));
    // A narrow one is as tall as its artwork is wide, and the words.
    expect(height(const {'layout': 'poster'}, 186), rows(4));
    // One it does not know is the standard one.
    expect(height(const {'layout': 'vinyl'}), z.height);
  });

  testWidgets('the standard card hides its controls', (tester) async {
    plays();
    await pump(tester, const {'show_controls': false});
    expect(find.text('Teardrop'), findsOneWidget);
    for (final label in [
      'Pause',
      'Next track',
      'Previous track',
      'Volume',
      'Mute',
      'Music Library',
    ]) {
      expect(find.bySemanticsLabel(label), findsNothing, reason: label);
    }
    await tester.tap(find.text('Teardrop'));
    expect(media.shown, 1);
    // A taller card keeps the track in its middle.
    final card = tester.getRect(find.byType(MiniMediaPlayerCard));
    final words = tester.getRect(find.text('Massive Attack · Mezzanine'));
    expect(words.center.dy, closeTo(card.center.dy, 2));
    // The power button has a setting of its own.
    tv('playing', title: 'Movie');
    await pump(tester, const {
      'entity': 'media_player.den',
      'show_controls': false,
    });
    expect(find.bySemanticsLabel('Turn off'), findsOneWidget);
    expect(find.bySemanticsLabel('Pause'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Cover and a Poster have only the words and one tap', (
    tester,
  ) async {
    for (final layout in ['cover', 'poster']) {
      media.shown = 0;
      plays();
      const size = Size(380, 312);
      await pump(tester, {'layout': layout}, size: size);
      expect(find.text('Teardrop'), findsOneWidget);
      for (final label in ['Pause', 'Next track', 'Volume', 'Music Library']) {
        expect(find.bySemanticsLabel(label), findsNothing, reason: label);
      }
      // Anywhere on the card opens Now Playing.
      final card = tester.getRect(find.byType(MiniMediaPlayerCard));
      await tester.tapAt(card.topLeft + const Offset(40, 8));
      await tester.tapAt(card.bottomRight - const Offset(40, 8));
      expect(media.shown, 2, reason: layout);
      media.nowPlaying.value = null;
      await tester.pump();
      expect(find.text('Nothing playing'), findsOneWidget);
      expect(find.text('Living room'), findsOneWidget);
      await tester.tapAt(card.center);
      expect(media.shown, 2, reason: layout);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a Cover and a Poster run the card\'s own tap', (tester) async {
    final ran = <Object?>[];
    manager.runKioskAction = (a) async {
      ran.add(a['type']);
      return const CommandResult.ok();
    };
    addTearDown(() => manager.runKioskAction = null);
    const library = {
      'action': 'navigate',
      'navigation_path': 'ks://music-library',
    };
    for (final layout in ['cover', 'poster']) {
      ran.clear();
      media.nowPlaying.value = null;
      await pump(tester, {
        'layout': layout,
        'tap_action': library,
        'hold_action': library,
      });
      final at = tester.getCenter(find.byType(MiniMediaPlayerCard));
      await tester.tapAt(at);
      await tester.longPressAt(at);
      await tester.pump();
      expect(ran, ['music_library', 'music_library'], reason: layout);
      expect(media.shown, 0);
    }
  });

  // Issue #2196: an LG TV plays with a source and a picture, no title.
  testWidgets('a player that plays with no title still shows', (tester) async {
    final picture = await tester.runAsync(() => _png(const Color(0xFFE50914)));
    media.art['http://ha.local/icon.png'] = picture!;
    void lg(String state, {String? source, bool image = true}) =>
        manager.entities.applyCompressed({
          'a': {
            'media_player.den': {
              's': state,
              'a': {
                'friendly_name': 'Den TV',
                'device_class': 'tv',
                // Pause, volume set, previous, next and play.
                'supported_features': 1 | 4 | 16 | 32 | 16384,
                'volume_level': .3,
                'media_title': null,
                'source': ?source,
                if (image) 'entity_picture': 'http://ha.local/icon.png',
              },
            },
          },
        });
    const den = {'entity': 'media_player.den'};
    for (final layout in [null, 'cover', 'poster']) {
      for (final state in ['playing', 'buffering', 'paused']) {
        final reason = '$layout $state';
        lg(state, source: 'Netflix');
        await pump(tester, {...den, 'layout': ?layout});
        expect(find.text('Netflix'), findsOneWidget, reason: reason);
        expect(find.text('Nothing playing'), findsNothing, reason: reason);
        // With no source either it goes by its name, said once.
        lg(state, image: false);
        await tester.pump();
        expect(find.text('Den TV'), findsOneWidget, reason: reason);
        expect(find.text('Nothing playing'), findsNothing, reason: reason);
        expect(tester.takeException(), isNull, reason: reason);
      }
      // Idle, a source is not something that plays.
      lg('idle', source: 'Netflix');
      await tester.pump();
      expect(find.text('Netflix'), findsNothing);
      expect(find.text('Nothing playing'), findsOneWidget);
    }
    // The picture and every control the player takes are there.
    lg('playing', source: 'Netflix');
    await pump(tester, den);
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(MiniMediaPlayerCard),
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
    expect(find.text('Den TV'), findsOneWidget);
    expect(find.bySemanticsLabel('Volume'), findsOneWidget);
    socket.calls.clear();
    for (final label in ['Previous track', 'Pause', 'Next track']) {
      await tester.tap(find.bySemanticsLabel(label));
    }
    await tester.pump();
    expect(socket.calls, [
      'media_player.media_previous_track',
      'media_player.media_pause',
      'media_player.media_next_track',
    ]);
  });

  testWidgets('a Cover and a Poster get a power button once asked for', (
    tester,
  ) async {
    for (final layout in ['cover', 'poster']) {
      for (final rows in [1, 3, 5]) {
        final size = Size(380, rows * 56.0 + (rows - 1) * 8);
        final config = {'entity': 'media_player.den', 'layout': layout};
        tv('playing', title: 'Movie');
        await pump(tester, config, size: size);
        expect(find.bySemanticsLabel('Turn off'), findsNothing);
        await pump(tester, {...config, 'show_power': true}, size: size);
        socket.calls.clear();
        final card = tester.getRect(find.byType(MiniMediaPlayerCard));
        final button = tester.getRect(find.bySemanticsLabel('Turn off'));
        expect(button.right, lessThan(card.right));
        if (rows == 1) {
          expect(button.center.dy, closeTo(card.center.dy, .5));
        } else {
          expect(card.right - button.right, closeTo(button.top - card.top, .5));
        }
        // Its tap is not the card's.
        await tester.tap(find.bySemanticsLabel('Turn off'));
        await tester.pump();
        expect(socket.calls, ['media_player.turn_off']);
        expect(manager.moreInfo.value, isNull);
        // Off, the card says so and turns the player on.
        tv('off');
        await tester.pump();
        expect(find.text('Nothing playing'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Turn on'));
        await tester.pump();
        expect(socket.calls.last, 'media_player.turn_on');
        expect(tester.takeException(), isNull);
      }
    }
    // The kiosk's own player has no power to switch.
    plays();
    await pump(tester, const {'layout': 'cover', 'show_power': true});
    expect(find.bySemanticsLabel('Turn off'), findsNothing);
    manager.closeMoreInfo();
  });

  testWidgets('the artwork of the track before stays until the next is ready', (
    tester,
  ) async {
    media.art['red'] = (await tester.runAsync(() => _png(Colors.red)))!;
    media.art['blue'] = (await tester.runAsync(
      () => _png(Colors.blue, w: 160),
    ))!;
    media.art['bad'] = Uint8List.fromList([1, 2, 3]);
    plays(url: 'red');
    await pump(tester, const {'layout': 'cover'});
    expect(cover(tester).art, isNull);
    // No icon while the artwork is on its way.
    expect(cover(tester).loading, isTrue);
    expect(find.byIcon(Icons.music_note), findsNothing);
    await bake(tester);
    final red = cover(tester).art!;
    expect(cover(tester).loading, isFalse);
    expect(HSLColor.fromColor(red.tone).hue, closeTo(4, 4));
    // Beside the words it is square and as tall as the card.
    expect(red.picture.width, red.picture.height);
    // Another track, and the first stays up until the second is ready.
    plays(title: 'Angel', url: 'blue');
    await tester.pump();
    expect(find.text('Angel'), findsOneWidget);
    expect(cover(tester).art, same(red));
    await bake(tester);
    final blue = cover(tester).art!;
    expect(HSLColor.fromColor(blue.tone).hue, closeTo(207, 5));
    // One that does not decode, or none, leaves the icon.
    for (final url in ['bad', 'missing', '']) {
      plays(url: url);
      await bake(tester);
      expect(cover(tester).art, isNull, reason: url);
      expect(cover(tester).loading, isFalse, reason: url);
      expect(find.byIcon(Icons.music_note), findsOneWidget, reason: url);
    }
    plays(url: 'red');
    await bake(tester);
    expect(cover(tester).art, isNotNull);
    media.nowPlaying.value = null;
    await tester.pump();
    expect(cover(tester).art, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Poster keeps the shape of its artwork', (tester) async {
    media.art['wide'] = (await tester.runAsync(
      () => _png(Colors.teal, w: 160),
    ))!;
    plays(url: 'wide');
    await pump(tester, const {'layout': 'poster'}, size: const Size(380, 312));
    await bake(tester);
    final art = cover(tester).art!;
    final drawn = tester.getSize(
      find.byWidgetPredicate(
        (w) => w is RawImage && (w.image?.isCloneOf(art.picture) ?? false),
      ),
    );
    expect(drawn.aspectRatio, closeTo(160 / 90, .02));
    expect(drawn.width, lessThanOrEqualTo(380));
    // Too low for an artwork over the words, it draws as a Cover.
    await pump(tester, const {'layout': 'poster'}, size: const Size(380, 120));
    await bake(tester);
    final low = cover(tester).art!.picture;
    expect(low.width, low.height);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the icon in place of an artwork stands clear of the title', (
    tester,
  ) async {
    tv('playing', title: 'The Long Way Round the Mountain and Back Again');
    for (final power in [false, true]) {
      for (final h in [56.0, 120.0, 184.0]) {
        await pump(tester, {
          'layout': 'cover',
          'entity': 'media_player.den',
          'show_power': power,
        }, size: Size(380, h));
        final icon = tester.getRect(find.byIcon(Icons.tv));
        final words = tester.getRect(find.textContaining('The Long Way'));
        expect(words.right, lessThan(icon.left + icon.width * .2));
        if (power) {
          final button = tester.getRect(find.bySemanticsLabel('Turn off'));
          expect(words.right, lessThan(button.left));
        }
      }
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the editor\'s picture of a view has the artwork', (
    tester,
  ) async {
    media.art['red'] = (await tester.runAsync(
      () => _png(const Color(0xFFFF0000)),
    ))!;
    plays(url: 'red');
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: DashboardPreviewHost(manager: manager, commands: commands),
      ),
    );
    for (final config in [
      <String, Object?>{},
      {'layout': 'cover'},
      {'layout': 'poster'},
    ]) {
      final pixels = await tester.runAsync(() async {
        await manager.put({
          'schema': 1,
          'id': 'p',
          'path': 'p',
          'title': 'P',
          'skin': 'default',
          'views': [
            {
              'path': 'v',
              'title': 'V',
              'sections': [
                {
                  'cards': [
                    {'type': 'mini-media-player', ...config},
                  ],
                },
              ],
            },
          ],
        });
        // Cards that load something later draw again on the next frame.
        var at = Duration.zero;
        final frames = Timer.periodic(const Duration(milliseconds: 16), (_) {
          at += const Duration(milliseconds: 16);
          SchedulerBinding.instance
            ..handleBeginFrame(at)
            ..handleDrawFrame();
        });
        final result = await commands.execute('dashboardPreview', {
          'id': 'p',
          'view': 'v',
          'width': 600,
          'height': 500,
          'dark': true,
        });
        frames.cancel();
        expect(result.ok, isTrue, reason: '${result.error}');
        final codec = await ui.instantiateImageCodec(
          base64Decode((result.data as Map)['image'] as String),
        );
        final image = (await codec.getNextFrame()).image;
        return (await image.toByteData())!.buffer.asUint8List();
      });
      expect(tester.takeException(), isNull, reason: '$config');
      var red = 0;
      for (var i = 0; i < pixels!.length; i += 4) {
        if (pixels[i] > 240 && pixels[i + 1] < 12 && pixels[i + 2] < 12) red++;
      }
      expect(red, greaterThan(2000), reason: '$config');
    }
  });

  testWidgets('every size, skin and state fits its card', (tester) async {
    media.art['a'] = (await tester.runAsync(() => _png(Colors.orange)))!;
    const long = 'The Long Way Round the Mountain and Back Again Before Dawn';
    for (final skin in _skins) {
      for (final layout in ['cover', 'poster']) {
        for (final size in const [
          Size(90, 56),
          Size(186, 56),
          Size(380, 56),
          Size(186, 120),
          Size(380, 120),
          Size(186, 184),
          Size(380, 184),
          Size(186, 312),
          Size(380, 312),
          Size(780, 184),
          Size(780, 440),
        ]) {
          for (final text in [1.0, 1.6]) {
            for (final state in ['long', 'paused', 'bare', 'none']) {
              switch (state) {
                case 'long':
                  plays(title: long, artist: long, url: 'a');
                case 'paused':
                  plays(url: 'a', playing: false);
                case 'bare':
                  plays(artist: null);
                default:
                  media.nowPlaying.value = null;
              }
              await pump(
                tester,
                {'layout': layout, 'show_background': state != 'bare'},
                size: size,
                skin: skin,
                brightness: text == 1 ? Brightness.light : Brightness.dark,
                text: text,
              );
              final what = '$skin $layout $size $text $state';
              expect(tester.takeException(), isNull, reason: what);
              final card = tester.getRect(find.byType(MiniMediaPlayerCard));
              for (final t in find.byType(Text).evaluate()) {
                final box = tester.getRect(find.byWidget(t.widget));
                expect(
                  card.inflate(.5).expandToInclude(box),
                  card.inflate(.5),
                  reason: '$what ${(t.widget as Text).data}',
                );
              }
              expect(
                find.byIcon(Icons.pause_rounded).evaluate().length,
                lessThanOrEqualTo(state == 'paused' ? 1 : 0),
                reason: what,
              );
            }
          }
        }
      }
    }
    await bake(tester);
  });

  testWidgets('the settings follow the layout', (tester) async {
    plays();
    await pump(tester, const {'layout': 'cover'});
    Map<String, SettingRow> rows(Map<String, Object?> card) => {
      for (final g in cardSettings(context, card, h24: true, manager: manager))
        for (final r in g.rows) r.id: r,
    };
    const standard = {'type': 'mini-media-player'};
    final layout = rows(standard)['layout']!;
    expect(layout.value, 'standard');
    expect(
      [for (final (_, name) in layout.options) name],
      ['Standard', 'Cover', 'Poster'],
    );
    expect(rows(standard)['show_controls']!.title, 'Show controls');
    expect(rows(standard)['show_controls']!.value, isTrue);
    // With no controls there is no volume or library to pick either.
    final plain = rows(standard)['show_controls']!.apply!(false);
    expect(plain['show_controls'], isFalse);
    expect(rows(plain).keys, contains('artwork'));
    expect(rows(plain).keys, isNot(contains('show_volume')));
    expect(rows(plain).keys, isNot(contains('show_library')));
    expect(rows(plain)['show_controls']!.apply!(true), standard);
    for (final pick in ['cover', 'poster']) {
      final card = layout.apply!(pick);
      expect(card['layout'], pick);
      for (final id in [
        'artwork',
        'show_controls',
        'show_volume',
        'show_library',
        'show_power',
      ]) {
        expect(rows(card).keys, isNot(contains(id)), reason: '$pick $id');
      }
      // A Home Assistant media player's power button is off until it is
      // turned on.
      final den = {...card, 'entity': 'media_player.den'};
      expect(rows(den)['show_power']!.value, isFalse);
      final on = rows(den)['show_power']!.apply!(true);
      expect(on['show_power'], isTrue);
      expect(rows(on)['show_power']!.value, isTrue);
      expect(rows(on)['show_power']!.apply!(false), den);
      expect(rows(card)['layout']!.apply!('standard'), standard);
    }
  });
}
