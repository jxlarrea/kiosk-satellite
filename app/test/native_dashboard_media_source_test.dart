import 'dart:io';

import 'package:flutter/material.dart';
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
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/media_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// The Source button of the Mini media player card.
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
    calls.add('$domain.$service ${target?['entity_id']} $data');
    return true;
  }

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async => {'success': true, 'result': null};
}

/// The kiosk's own player, with nothing playing.
class _FakeMedia implements DashboardMedia {
  @override
  bool get grouped => false;
  @override
  final ValueNotifier<Map<String, Object?>?> nowPlaying = ValueNotifier({
    'title': 'Teardrop',
    'playing': true,
  });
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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _skins = ['default', 'glass', 'notebook', 'wood', 'linen'];
const _den = 'media_player.den';
const _on = {'entity': _den, 'show_source': true};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late NativeDashboardManager manager;
  late _FakeSocket socket;
  late BuildContext context;

  setUpAll(() async {
    for (final font in ['Rubik', 'Montserrat', 'PatrickHand']) {
      await (FontLoader(
        font,
      )..addFont(rootBundle.load('assets/fonts/$font.ttf'))).load();
    }
    dir = await Directory.systemTemp.createTemp('native-dashboards-source');
    final log = Logger();
    socket = _FakeSocket(log);
    manager = NativeDashboardManager(
      EventBus(),
      CommandRegistry(log),
      log,
      baseUrl: () => '',
      token: () => '',
      language: () => 'en',
      directory: () async => dir,
      socket: socket,
    );
    await manager.init();
  });

  tearDownAll(() async {
    manager.dispose();
    await dir.delete(recursive: true);
  });

  setUp(() {
    socket.calls.clear();
    manager.media = _FakeMedia();
  });

  // Pause, volume, mute, tracks, turn on and off, select source and play.
  const takes = 1 | 4 | 8 | 16 | 32 | 128 | 256 | 2048 | 16384;

  void tv({
    String state = 'playing',
    int features = takes,
    Object? sources = const ['HDMI 1', 'HDMI 2', 'TV'],
    String? source = 'HDMI 1',
  }) => manager.entities.applyCompressed({
    'a': {
      _den: {
        's': state,
        'a': {
          'friendly_name': 'Den TV',
          'device_class': 'tv',
          'supported_features': features,
          'volume_level': .4,
          if (state == 'playing') 'media_title': 'Movie',
          'source_list': ?sources,
          'source': ?source,
        },
      },
    },
  });

  Future<void> pump(
    WidgetTester tester,
    Map<String, Object?> config, {
    Size size = const Size(380, 184),
    String skin = 'default',
    Brightness brightness = Brightness.dark,
    double text = 1,
    ScreenClass screen = ScreenClass.regular,
  }) async {
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final card = DashboardCard.fromJson({
      'type': 'mini-media-player',
      ...config,
    }, 'a');
    // One for each call, and the same while a list opens over the card.
    final key = UniqueKey();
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
              child: Material(
                type: MaterialType.transparency,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox.fromSize(
                    size: size,
                    child: DashboardCardView(
                      key: key,
                      card: card,
                      scope: CardScope(
                        manager,
                        theme,
                        DashboardMetrics.of(screen).forTheme(theme),
                      ),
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

  Finder source() => find.bySemanticsLabel('Source');

  testWidgets('lists the sources, checks the active one and picks another', (
    tester,
  ) async {
    for (final skin in _skins) {
      for (final brightness in Brightness.values) {
        tv();
        await pump(tester, _on, skin: skin, brightness: brightness);
        expect(tester.getSemantics(source()).value, 'HDMI 1');
        await tester.tap(source());
        await tester.pumpAndSettle();
        for (final name in ['HDMI 1', 'HDMI 2', 'TV']) {
          expect(find.text(name), findsOneWidget, reason: skin);
        }
        Finder row(String name) =>
            find.ancestor(of: find.text(name), matching: find.byType(Row));
        final check = find.byIcon(Icons.check);
        expect(check, findsOneWidget);
        expect(
          find.descendant(of: row('HDMI 1').first, matching: check),
          findsOneWidget,
        );
        expect(socket.calls, isEmpty);
        await tester.tap(find.text('HDMI 2'));
        await tester.pumpAndSettle();
        expect(find.text('HDMI 2'), findsNothing);
        expect(socket.calls, [
          'media_player.select_source $_den {source: HDMI 2}',
        ]);
        // The tap is not the card's.
        expect(manager.moreInfo.value, isNull);
        // What the player reports is what counts, from here or elsewhere.
        expect(tester.getSemantics(source()).value, 'HDMI 1');
        tv(source: 'TV');
        await tester.pump();
        expect(tester.getSemantics(source()).value, 'TV');
        expect(tester.takeException(), isNull);
        socket.calls.clear();
      }
    }
  });

  testWidgets('a list closed with no pick changes nothing', (tester) async {
    tv(source: null);
    await pump(tester, _on);
    expect(tester.getSemantics(source()).value, '');
    await tester.tap(source());
    await tester.pumpAndSettle();
    // With no source reported none is checked.
    expect(find.text('HDMI 2'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsNothing);
    await tester.tapAt(const Offset(20, 900));
    await tester.pumpAndSettle();
    expect(find.text('HDMI 2'), findsNothing);
    expect(socket.calls, isEmpty);
  });

  testWidgets('shows only where asked for and where there are sources', (
    tester,
  ) async {
    const layouts = [
      <String, Object?>{},
      {'show_controls': false},
      {'layout': 'cover'},
      {'layout': 'poster'},
    ];
    for (final layout in layouts) {
      Future<Finder> shown(Map<String, Object?> config) async {
        await pump(tester, {...config, ...layout}, size: const Size(380, 312));
        return source();
      }

      tv();
      expect(await shown(_on), findsOneWidget, reason: '$layout');
      // Off until it is turned on.
      expect(await shown({'entity': _den}), findsNothing);
      expect(await shown({..._on, 'show_source': false}), findsNothing);
      // The kiosk's own player has no sources.
      expect(await shown({'show_source': true}), findsNothing);
      // One that cannot switch, or has nothing to switch to.
      tv(features: takes & ~2048);
      expect(await shown(_on), findsNothing);
      for (final none in [null, const <String>[], 'HDMI 1', 7]) {
        tv(sources: none);
        expect(await shown(_on), findsNothing, reason: '$none');
      }
      tv(state: 'unavailable');
      expect(await shown(_on), findsNothing);
      // A TV that is off can still take one.
      tv(state: 'off', source: null);
      expect(await shown(_on), findsOneWidget);
      // It comes and goes with what the player reports.
      tv(sources: const <String>[]);
      await tester.pump();
      expect(source(), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  test('reads the sources as they are, each once', () {
    tv(sources: const ['TV', 'HDMI 1', '', 3, null, 'TV', ' ']);
    expect(playerSources(manager.entities.watch(_den).value), ['TV', 'HDMI 1']);
    expect(playerSources(null), isEmpty);
  });

  testWidgets('ends the controls, or stands beside the power button', (
    tester,
  ) async {
    tv();
    await pump(tester, _on);
    final power = find.bySemanticsLabel('Turn off');
    var at = tester.getRect(source());
    expect(at.right, closeTo(tester.getRect(power).right, .5));
    expect(
      at.center.dy,
      closeTo(tester.getCenter(find.bySemanticsLabel('Next track')).dy, .5),
    );
    expect(
      at.left,
      greaterThan(tester.getRect(find.bySemanticsLabel('Volume')).right),
    );
    for (final config in [
      {'show_controls': false},
      {'layout': 'cover', 'show_power': true},
      {'layout': 'poster', 'show_power': true},
    ]) {
      await pump(tester, {..._on, ...config}, size: const Size(380, 312));
      at = tester.getRect(source());
      final beside = tester.getRect(power);
      expect(at.center.dy, closeTo(beside.center.dy, .5));
      expect(at.right, lessThan(beside.left));
      expect(beside.left - at.right, lessThan(16));
      // Alone it takes the corner.
      await pump(tester, {
        ..._on,
        ...config,
        'show_power': false,
      }, size: const Size(380, 312));
      expect(tester.getRect(source()).right, closeTo(beside.right, .5));
    }
  });

  testWidgets('stands under the power button on a narrow card with no '
      'controls', (tester) async {
    tv();
    for (final (screen, width) in [
      (ScreenClass.compact, 160.0),
      (ScreenClass.regular, 186.0),
    ]) {
      await pump(
        tester,
        {..._on, 'show_controls': false},
        size: Size(width, 96),
        screen: screen,
      );
      final at = tester.getRect(source());
      final power = tester.getRect(find.bySemanticsLabel('Turn off'));
      expect(at.top, greaterThanOrEqualTo(power.bottom));
      expect(at.right, closeTo(power.right, .5));
      expect(tester.getSize(find.text('Movie')).width, greaterThan(20));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the volume makes way for the button on a narrow card', (
    tester,
  ) async {
    Finder volume() => find.bySemanticsLabel('Volume');
    Finder mute() => find.bySemanticsLabel('Mute');
    tv();
    for (final (width, muted, slid) in [
      (186.0, false, false),
      (220.0, true, false),
      (380.0, true, true),
    ]) {
      await pump(tester, _on, size: Size(width, 184));
      expect(source(), findsOneWidget, reason: '$width');
      expect(mute(), muted ? findsOneWidget : findsNothing, reason: '$width');
      expect(volume(), slid ? findsOneWidget : findsNothing, reason: '$width');
      expect(tester.takeException(), isNull);
    }
    // Without the button they stay.
    await pump(tester, {'entity': _den}, size: const Size(186, 184));
    expect(mute(), findsOneWidget);
    expect(volume(), findsOneWidget);
    // The Music Library button on the kiosk's own player fits too.
    await pump(tester, const {}, size: const Size(186, 184));
    expect(find.bySemanticsLabel('Music Library'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits every skin, layout and size with large text', (
    tester,
  ) async {
    final sizes = [
      for (final w in [160.0, 240.0, 380.0, 620.0])
        for (final h in [56.0, 120.0, 184.0, 312.0]) Size(w, h),
    ];
    for (final playing in [true, false]) {
      tv(state: playing ? 'playing' : 'idle');
      for (final skin in _skins) {
        for (final layout in ['cover', 'poster']) {
          for (final size in sizes) {
            await pump(
              tester,
              {..._on, 'layout': layout, 'show_power': true},
              size: size,
              skin: skin,
              text: 1.3,
            );
            final reason = '$skin $layout $size playing: $playing';
            expect(tester.takeException(), isNull, reason: reason);
            final card = tester.getRect(find.byType(MiniMediaPlayerCard));
            final at = tester.getRect(source());
            expect(at.left, greaterThan(card.left), reason: reason);
            // Side by side the words stay clear of the buttons.
            if (size.width >= size.height * 1.7 && layout == 'cover') {
              final words = find.text(playing ? 'Movie' : 'Nothing playing');
              expect(
                tester.getRect(words).right,
                lessThanOrEqualTo(at.left),
                reason: reason,
              );
            }
          }
        }
        for (final config in [
          <String, Object?>{},
          {'show_controls': false},
          {'show_volume': false},
          {'artwork': 'cover'},
        ]) {
          // Half a section of a phone and of a tablet, and up.
          for (final (screen, w) in [
            (ScreenClass.compact, 160.0),
            for (final w in [186.0, 200.0, 240.0, 380.0])
              (ScreenClass.regular, w),
          ]) {
            await pump(
              tester,
              {..._on, ...config},
              size: Size(w, 184),
              skin: skin,
              screen: screen,
            );
            expect(tester.takeException(), isNull, reason: '$skin $config $w');
            expect(source(), findsOneWidget);
          }
        }
      }
    }
  });

  testWidgets('the setting shows for a Home Assistant media player', (
    tester,
  ) async {
    await pump(tester, const {});
    Map<String, SettingRow> rows(Map<String, Object?> card) => {
      for (final g in cardSettings(context, card, h24: true, manager: manager))
        for (final r in g.rows) r.id: r,
    };
    const own = {'type': 'mini-media-player'};
    expect(rows(own).keys, isNot(contains('show_source')));
    for (final layout in [null, 'cover', 'poster']) {
      final den = {...own, 'entity': _den, 'layout': ?layout};
      final row = rows(den)['show_source']!;
      expect(row.title, 'Source button');
      expect(row.value, isFalse);
      final on = row.apply!(true);
      expect(on['show_source'], isTrue);
      expect(rows(on)['show_source']!.value, isTrue);
      expect(rows(on)['show_source']!.apply!(false), den);
    }
  });
}
