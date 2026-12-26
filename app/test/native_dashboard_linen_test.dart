import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/mdi_icon.dart';
import 'package:kiosk_satellite/ui/native_dashboard/camera_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/entity_readings.dart';
import 'package:kiosk_satellite/ui/native_dashboard/graph_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/media_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/navigation_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/managers/native_dashboards/entity_store.dart';
import 'package:kiosk_satellite/ui/native_dashboard/weather_scene.dart';
import 'package:kiosk_satellite/ui/weather_mood_screensaver.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// The Linen skin and what came with it for every skin: square Tile and
/// Button cards, cards with no background, readings on a Tile and a Heading
/// card, the badge of a Navigation button, the marks of a Mini graph and
/// the weather scene of a Clock and weather card.
class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  final calls = <Map<String, Object?>>[];
  Object? history;

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    calls.add(message);
    if (message['type'] == 'history/history_during_period') {
      return history == null ? null : {'result': history};
    }
    return {'success': true, 'result': null};
  }

  @override
  Future<bool> callService(
    String domain,
    String service, {
    Map<String, Object?> data = const {},
    Map<String, Object?>? target,
  }) async {
    calls.add({'action': '$domain.$service', ...?target});
    return true;
  }

  @override
  int subscribe(
    Map<String, Object?> message,
    void Function(Map) onEvent, {
    void Function(String error)? onError,
  }) => 1;

  @override
  void unsubscribe(int handle) {}
}

const _skins = ['default', 'glass', 'notebook', 'wood', 'linen'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late NativeDashboardManager manager;
  late _FakeSocket socket;

  setUpAll(() async {
    for (final font in ['Rubik', 'Montserrat']) {
      await (FontLoader(
        font,
      )..addFont(rootBundle.load('assets/fonts/$font.ttf'))).load();
    }
    dir = await Directory.systemTemp.createTemp('native-dashboards-linen');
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

  tearDownAll(() => dir.delete(recursive: true));

  Map<String, Object?> e(String s, [Map<String, Object?> a = const {}]) => {
    's': s,
    'a': a,
  };

  setUp(() {
    socket.calls.clear();
    manager.entities.applyCompressed({
      'a': {
        'light.sofa': e('on', {
          'friendly_name': 'Sofa',
          'brightness': 128,
          'supported_color_modes': ['brightness'],
          'color_mode': 'brightness',
        }),
        'light.desk': e('off', {
          'friendly_name': 'Desk',
          'supported_color_modes': ['onoff'],
        }),
        'switch.coffee': e('off', {'friendly_name': 'Coffee'}),
        'script.movie': e('off', {'friendly_name': 'Movie'}),
        'sensor.temp': e('27.4', {
          'friendly_name': 'Temperature',
          'unit_of_measurement': '°C',
        }),
        'sensor.hum': e('46', {
          'friendly_name': 'Humidity',
          'unit_of_measurement': '%',
        }),
        'sensor.tasks': e('7', {'friendly_name': 'Tasks'}),
        'climate.ac': e('cool', {'friendly_name': 'A/C'}),
        'weather.home': e('cloudy', {
          'friendly_name': 'Home',
          'temperature': 30,
          'temperature_unit': '°C',
          'supported_features': 1,
        }),
      },
    });
  });

  void change(String id, String state) => manager.entities.applyCompressed({
    'c': {
      id: {
        '+': {'s': state},
      },
    },
  });

  late BuildContext context;
  late DashboardTheme theme;

  Future<void> pump(
    WidgetTester tester,
    Map<String, Object?> config, {
    double width = 200,
    double? height,
    // At the height the layout gives it, which it must fit in.
    bool laidOut = false,
    Brightness brightness = Brightness.light,
    String skin = 'linen',
    ScreenClass screen = ScreenClass.regular,
  }) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final card = DashboardCard.fromJson(config, 'a');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(brightness),
        home: Builder(
          builder: (c) {
            context = c;
            theme = DashboardTheme.of(c, id: skin);
            return Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: width,
                height: laidOut
                    ? cardAutoHeight(
                        card,
                        width,
                        DashboardMetrics.of(screen).forTheme(theme),
                      )
                    : height,
                child: DashboardCardView(
                  key: UniqueKey(),
                  card: card,
                  scope: CardScope(
                    manager,
                    theme,
                    DashboardMetrics.of(screen).forTheme(theme),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Rect box(WidgetTester tester) =>
      tester.getRect(find.byType(DashboardCardView));

  /// The settings rows of [card] by their ids.
  Map<String, SettingRow> rows(Map<String, Object?> card) => {
    for (final g in cardSettings(context, card, h24: true, manager: manager))
      for (final r in g.rows) r.id: r,
  };

  group('the skin', () {
    testWidgets('every card and the navigation bar have one color', (
      tester,
    ) async {
      for (final brightness in Brightness.values) {
        final colors = <Color?>{};
        for (final card in <Map<String, Object?>>[
          {'type': 'tile', 'entity': 'light.sofa'},
          {'type': 'button', 'entity': 'light.sofa'},
          {'type': 'light', 'entity': 'light.sofa'},
          {
            'type': 'entities',
            'entities': ['light.sofa'],
          },
          {'type': 'clock'},
          {
            'type': 'navigation',
            'items': [
              {'name': 'Home', 'icon': 'mdi:home'},
            ],
          },
        ]) {
          await pump(tester, card, brightness: brightness);
          final looks = tester
              .widgetList<DecoratedBox>(
                find.descendant(
                  of: find.byType(DashboardCardView),
                  matching: find.byType(DecoratedBox),
                ),
              )
              .map((d) => d.decoration)
              .whereType<BoxDecoration>()
              .where((d) => d.color == theme.forCards.card);
          expect(looks, isNotEmpty, reason: '${card['type']}');
          expect(looks.first.border, isNull, reason: '${card['type']}');
          expect(looks.first.boxShadow, isNull, reason: '${card['type']}');
          colors.add(looks.first.color);
        }
        expect(colors, hasLength(1));
      }
      expect(theme.id, 'linen');
      expect(theme.fontFamily, 'Montserrat');
      expect(theme.forCards.controls.lifted, isTrue);
      // A card in a stack or a popup of its own color keeps that color.
      final sheet = theme.onSheet(const Color(0xFF33557A));
      expect(sheet.forCards.card, sheet.card);
      // Another skin's cards are as the skin has them.
      final other = DashboardTheme.of(context);
      expect(other.forCards, same(other));
    });

    testWidgets('its controls are neutral and its icons colored', (
      tester,
    ) async {
      await pump(tester, {'type': 'tile', 'entity': 'light.sofa'});
      const amber = Color(0xFFBE821D), blue = Color(0xFF4F73A3);
      final ctl = theme.controls;
      expect(ctl.onFill(amber), ctl.onFill(blue));
      expect(ctl.sliderFill(amber), ctl.sliderFill(blue));
      expect(theme.soft(amber), isNot(theme.soft(blue)));
      expect(
        tester.widget<MdiIcon>(find.byType(MdiIcon)).color,
        theme.domainColor(manager.entities['light.sofa']),
      );
    });

    testWidgets(
      'a Mini media player has its levels in shades of the card by day',
      (tester) async {
        manager.entities.applyCompressed({
          'a': {
            'media_player.den': e('playing', {
              'friendly_name': 'Den speaker',
              'supported_features': 16437,
              'media_title': 'Teardrop',
              'media_duration': 330,
              'media_position': 60,
              'volume_level': .3,
            }),
          },
        });
        await pump(tester, {
          'type': 'mini-media-player',
          'entity': 'media_player.den',
        }, width: 360);
        final t = theme.forCards;
        final track = Color.lerp(t.card, t.text, .1)!;
        expect(track.computeLuminance(), lessThan(t.card.computeLuminance()));
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is CustomPaint &&
                '${w.painter.runtimeType}' == '_ProgressBar',
          ),
          paints
            ..rect(color: track)
            ..rect(color: Color.lerp(t.card, t.text, .4)),
        );
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is CustomPaint &&
                '${w.painter.runtimeType}' == '_VolumePainter',
          ),
          paints
            ..rrect(color: t.box)
            ..rrect(color: Color.lerp(t.card, t.text, .4))
            ..circle(color: Color.lerp(t.card, t.text, .6)),
        );
      },
    );

    testWidgets('text reads on every surface', (tester) async {
      for (final brightness in Brightness.values) {
        await pump(tester, {
          'type': 'tile',
          'entity': 'light.sofa',
        }, brightness: brightness);
        double contrast(Color a, Color b) {
          final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
          return x > y ? x / y : y / x;
        }

        for (final t in [theme, theme.bare, theme.forCards]) {
          expect(contrast(t.text, t.card), greaterThan(4.5));
          expect(contrast(t.muted, t.card), greaterThan(4.5));
          expect(contrast(t.text, t.box), greaterThan(4.5));
        }
      }
    });
  });

  group('square cards', () {
    testWidgets('icon at the top left, name and state at the bottom', (
      tester,
    ) async {
      for (final skin in _skins) {
        for (final type in ['tile', 'button']) {
          await pump(tester, {
            'type': type,
            'entity': 'light.sofa',
            'layout': 'square',
            if (type == 'button') 'show_state': true,
          }, skin: skin);
          final why = '$skin $type';
          expect(tester.takeException(), isNull, reason: why);
          final card = box(tester);
          final icon = tester.getRect(find.byType(MdiIcon).first);
          final name = tester.getRect(find.text('Sofa'));
          final state = tester.getRect(find.text('50%'));
          expect(icon.center.dx, lessThan(card.left + 60), reason: why);
          expect(icon.center.dy, lessThan(card.top + 60), reason: why);
          expect(name.top, greaterThan(icon.bottom), reason: why);
          expect(state.top, greaterThanOrEqualTo(name.bottom), reason: why);
          expect(card.bottom - state.bottom, lessThan(20), reason: why);
          expect(name.left, lessThan(card.left + 20), reason: why);
        }
      }
    });

    testWidgets('it is as tall as the layout makes it', (tester) async {
      for (final screen in ScreenClass.values) {
        for (final width in [90.0, 160.0, 420.0]) {
          for (final config in <Map<String, Object?>>[
            {'type': 'tile', 'entity': 'light.sofa', 'layout': 'square'},
            {
              'type': 'tile',
              'entity': 'light.sofa',
              'layout': 'square',
              'icon_scale': 200,
              'features': [
                {'type': 'light-brightness'},
              ],
            },
            {
              'type': 'button',
              'entity': 'light.sofa',
              'layout': 'square',
              'show_state': true,
              'icon_scale': 200,
            },
          ]) {
            final self = config['type'] == 'tile';
            await pump(
              tester,
              config,
              width: width,
              screen: screen,
              laidOut: !self,
            );
            expect(tester.takeException(), isNull);
            if (!self) continue;
            final m = DashboardMetrics.of(screen).forTheme(theme);
            final card = DashboardCard.fromJson(config, 'a');
            expect(
              box(tester).height,
              closeTo(cardAutoHeight(card, width, m), .6),
              reason: '$screen $width $config',
            );
          }
        }
      }
    });

    testWidgets('a corner button and switch run on their own entity', (
      tester,
    ) async {
      for (final corner in ['button', 'switch']) {
        socket.calls.clear();
        await pump(tester, {
          'type': 'tile',
          'entity': 'light.sofa',
          'layout': 'square',
          'corner': corner,
          'corner_entity': 'switch.coffee',
        });
        final card = box(tester);
        await tester.tapAt(card.topRight + const Offset(-30, 30));
        await tester.pump(const Duration(seconds: 1));
        expect(
          socket.calls.where((c) => c['action'] != null).single['entity_id'],
          'switch.coffee',
          reason: corner,
        );
      }
    });

    testWidgets('a corner icon leaves its tap to the card', (tester) async {
      await pump(tester, {
        'type': 'tile',
        'entity': 'light.sofa',
        'layout': 'square',
        'corner': 'icon',
        'tap_action': {'action': 'toggle'},
      });
      expect(find.byType(MdiIcon), findsNWidgets(2));
      await tester.tapAt(box(tester).topRight + const Offset(-30, 30));
      await tester.pump(const Duration(seconds: 1));
      expect('${socket.calls}', contains('light.sofa'));
      // A quarter of a phone's screen has room for the icon alone.
      await pump(tester, {
        'type': 'tile',
        'entity': 'light.sofa',
        'layout': 'square',
        'corner': 'icon',
      }, width: 74);
      expect(find.byType(MdiIcon), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('its settings', (tester) async {
      await pump(tester, {'type': 'tile', 'entity': 'light.sofa'});
      final tile = <String, Object?>{
        'type': 'tile',
        'entity': 'light.sofa',
        'vertical': true,
        'grid_options': {'columns': 4, 'rows': 1},
      };
      expect(rows(tile).keys, isNot(contains('corner')));
      final square = rows(tile)['layout']!.apply!('square');
      expect(square['layout'], 'square');
      expect(square.containsKey('vertical'), isFalse);
      expect((square['grid_options'] as Map?)?['rows'], isNot(1));
      expect(rows(square)['layout']!.value, 'square');
      expect(rows(square)['corner']!.value, 'none');
      expect(rows(square).keys, isNot(contains('corner_entity')));
      final button = rows(square)['corner']!.apply!('button');
      expect(
        rows(button).keys,
        containsAll(['corner_entity', 'corner_icon', 'corner_action']),
      );
      final back = rows(square)['layout']!.apply!('horizontal');
      expect(back.containsKey('layout'), isFalse);
      // A Button card is vertical unless it says.
      final own = rows({'type': 'button'})['layout']!;
      expect(own.apply!('square')['layout'], 'square');
      expect(own.apply!('vertical').containsKey('layout'), isFalse);
    });
  });

  group('no background', () {
    // The boxes a card draws behind its content.
    int boxes() => find
        .descendant(
          of: find.byType(CardShell),
          matching: find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color == theme.forCards.card,
          ),
        )
        .evaluate()
        .length;

    testWidgets('nothing is drawn behind the card in any skin', (tester) async {
      for (final skin in _skins) {
        for (final type in ['entities', 'mini-graph', 'light']) {
          final card = {
            'type': type,
            'entity': 'light.sofa',
            'entities': ['light.sofa', 'sensor.temp'],
          };
          await pump(tester, card, skin: skin, width: 360);
          final drawn = boxes();
          await pump(
            tester,
            {
              ...card,
              'show_background': false,
              // Kept on the card for when its background is back on.
              'background_color': 'red',
            },
            skin: skin,
            width: 360,
          );
          expect(tester.takeException(), isNull, reason: '$skin $type');
          expect(boxes(), 0, reason: '$skin $type');
          if (skin == 'default' || skin == 'linen') {
            expect(drawn, greaterThan(0), reason: '$skin $type');
          }
        }
      }
    });

    testWidgets('what reaches its edges keeps the corners of the skin', (
      tester,
    ) async {
      final clips = find.descendant(
        of: find.byType(DashboardCardView),
        matching: find.byType(ClipRRect),
      );
      for (final skin in _skins) {
        await pump(
          tester,
          {
            'type': 'clock-weather',
            'entity': 'weather.home',
            'weather_scene': true,
            'show_background': false,
          },
          skin: skin,
          width: 360,
        );
        final view = tester.widget<DashboardCardView>(
          find.byType(DashboardCardView),
        );
        expect(
          tester.widget<ClipRRect>(clips.first).borderRadius,
          BorderRadius.circular(view.scope.metrics.radius),
          reason: skin,
        );
        expect(
          tester.getTopLeft(clips.first),
          tester.getTopLeft(find.byType(WeatherScene)),
          reason: skin,
        );
        // The lines of a graph run on.
        await pump(
          tester,
          {
            'type': 'mini-graph',
            'entities': ['sensor.temp'],
            'show_background': false,
          },
          skin: skin,
          width: 360,
        );
        expect(clips, findsNothing, reason: skin);
      }
    });

    testWidgets('a Mini media player has its progress on a track of its own', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'media_player.den': e('playing', {
            'friendly_name': 'Den speaker',
            'supported_features': 16437,
            'media_title': 'Teardrop',
            'media_duration': 330,
            'media_position': 60,
          }),
        },
      });
      final bar = find.byWidgetPredicate(
        (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_ProgressBar',
      );
      for (final skin in _skins) {
        for (final shown in [true, false]) {
          await pump(
            tester,
            {
              'type': 'mini-media-player',
              'entity': 'media_player.den',
              'show_background': shown,
            },
            skin: skin,
            width: 360,
          );
          final card = tester.getRect(find.byType(MiniMediaPlayerCard));
          final at = tester.getRect(bar);
          final view = tester.widget<DashboardCardView>(
            find.byType(DashboardCardView),
          );
          final side = shown ? 0.0 : view.scope.metrics.inset;
          expect(at.left - card.left, side, reason: skin);
          expect(card.right - at.right, side, reason: skin);
          // On Notebook it lies on the ink around the card.
          final ink = shown && skin == 'notebook' ? SketchBoxPainter.inset : 0;
          expect(card.bottom - at.bottom, ink, reason: skin);
          // No corners cut its ends.
          expect(
            find.ancestor(of: bar, matching: find.byType(ClipRRect)),
            shown ? anything : findsNothing,
            reason: skin,
          );
          expect(bar, shown ? (paints..rect()) : (paints..rrect()));
          expect(tester.takeException(), isNull, reason: skin);
        }
      }
    });

    testWidgets('its controls have the soft shadow of the icon chips', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'climate.den': e('cool', {
            'friendly_name': 'Den',
            'hvac_modes': ['off', 'cool'],
            'min_temp': 16,
            'max_temp': 30,
            'temperature': 24,
            'current_temperature': 26,
            'supported_features': 1,
          }),
          'cover.blind': e('open', {
            'friendly_name': 'Blind',
            'supported_features': 15,
            'current_position': 60,
          }),
          'media_player.den': e('playing', {
            'friendly_name': 'Den speaker',
            'supported_features': 16437,
            'media_title': 'Teardrop',
          }),
        },
      });
      final shadows = find.descendant(
        of: find.byType(LiftedControl),
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              ((w.decoration as BoxDecoration).boxShadow ?? const [])
                  .isNotEmpty,
        ),
      );
      for (final (type, entity) in [
        ('cover', 'cover.blind'),
        ('mini-media-player', 'media_player.den'),
        ('thermostat', 'climate.den'),
      ]) {
        final card = <String, Object?>{
          'type': type,
          'entity': entity,
          'show_buttons_control': true,
          'show_position_control': true,
        };
        for (final skin in _skins) {
          await pump(
            tester,
            {...card, 'show_background': false},
            skin: skin,
            width: 360,
          );
          expect(find.byType(LiftedControl), findsWidgets, reason: type);
          expect(
            shadows,
            skin == 'linen' ? findsWidgets : findsNothing,
            reason: '$skin $type',
          );
          // Material's own shadow has a hard edge.
          for (final m in tester.widgetList<Material>(
            find.descendant(
              of: find.byType(DashboardCardView),
              matching: find.byType(Material),
            ),
          )) {
            expect(m.elevation, 0, reason: '$skin $type');
          }
          expect(tester.takeException(), isNull, reason: '$skin $type');
        }
        // The same with its background. On a color of its own they are flat.
        await pump(tester, card, skin: 'linen', width: 360);
        expect(shadows, findsWidgets, reason: type);
        await pump(
          tester,
          {...card, 'background_color': 'red'},
          skin: 'linen',
          width: 360,
        );
        expect(shadows, findsNothing, reason: type);
      }
    });

    testWidgets('a Camera card leaves only its picture', (tester) async {
      final card = <String, Object?>{
        'type': 'picture-entity',
        'entity': 'camera.door',
        'show_name': false,
        'show_state': false,
      };
      Material behind() => tester.widget<Material>(
        find
            .descendant(
              of: find.byType(CameraCard),
              matching: find.byType(Material),
            )
            .first,
      );
      for (final skin in _skins) {
        await pump(tester, card, skin: skin, width: 360);
        expect(behind().color, Colors.black, reason: skin);
        final drawn = boxes();
        await pump(
          tester,
          {...card, 'show_background': false},
          skin: skin,
          width: 360,
        );
        expect(behind().color, Colors.transparent, reason: skin);
        expect(boxes(), 0, reason: skin);
        if (skin == 'default' || skin == 'linen') {
          expect(drawn, greaterThan(0), reason: skin);
        }
        // The picture keeps the skin's corners.
        final view = tester.widget<DashboardCardView>(
          find.byType(DashboardCardView),
        );
        expect(
          tester
              .widget<ClipRRect>(
                find.descendant(
                  of: find.byType(CameraCard),
                  matching: find.byType(ClipRRect),
                ),
              )
              .borderRadius,
          BorderRadius.circular(view.scope.metrics.radius),
          reason: skin,
        );
        expect(tester.takeException(), isNull, reason: skin);
      }
      final row = rows(card)['show_background']!;
      expect(row.value, isTrue);
      expect(row.apply!(false)['show_background'], isFalse);
      expect(row.apply!(true).containsKey('show_background'), isFalse);
    });

    testWidgets('its settings', (tester) async {
      await pump(tester, {'type': 'tile', 'entity': 'light.sofa'});
      final card = <String, Object?>{'type': 'light', 'entity': 'light.sofa'};
      final row = rows(card)['show_background']!;
      expect(row.value, isTrue);
      final off = row.apply!(false);
      expect(off['show_background'], isFalse);
      expect(rows(card).keys, contains('background_color'));
      expect(rows(off).keys, isNot(contains('background_color')));
      expect(
        rows(
          off,
        )['show_background']!.apply!(true).containsKey('show_background'),
        isFalse,
      );
      for (final type in ['heading', 'separator', 'picture', 'map']) {
        expect(
          rows({'type': type}).keys,
          isNot(contains('show_background')),
          reason: type,
        );
      }
    });
  });

  group('readings', () {
    testWidgets('a tile shows other entities under its name', (tester) async {
      await pump(tester, {
        'type': 'tile',
        'entity': 'light.sofa',
        'layout': 'square',
        'state_content': 'entities',
        'state_entities': [
          'sensor.temp',
          {'entity': 'sensor.hum', 'name': 'Air'},
          'sensor.gone',
        ],
        'dot_entity': 'sensor.temp',
      }, width: 300);
      expect(find.text('27.4 °C · Air 46 %'), findsOneWidget);
      expect(find.text('50%'), findsNothing);
    });

    testWidgets('a heading counts what is on', (tester) async {
      await pump(tester, {
        'type': 'heading',
        'heading': 'Living room',
        'info': 'count',
        'entities': ['light.sofa', 'light.desk', 'switch.coffee'],
      }, width: 400);
      expect(find.text('1 of 3 on'), findsOneWidget);
      change('light.desk', 'on');
      await tester.pump();
      expect(find.text('2 of 3 on'), findsOneWidget);
      change('light.desk', 'off');
      change('light.sofa', 'off');
      await tester.pump();
      expect(find.text('All off'), findsOneWidget);
    });

    testWidgets('the dot goes from blue to red with a temperature', (
      tester,
    ) async {
      await pump(tester, {'type': 'heading', 'heading': 'A'});
      Color dot(String value, String unit) => readingDotColor(
        theme,
        (manager.entities..applyCompressed({
          'a': {
            'sensor.x': e(value, {'unit_of_measurement': unit}),
          },
        }))['sensor.x'],
      )!;
      final cold = dot('5', '°C'), hot = dot('34', '°C');
      expect(cold.b, greaterThan(cold.r));
      expect(hot.r, greaterThan(hot.b));
      expect(dot('41', '°F'), cold);
      expect(
        readingDotColor(theme, manager.entities['light.desk']),
        theme.inactive,
      );
    });
  });

  group('navigation badge', () {
    testWidgets('it counts what is on and hides at none', (tester) async {
      Map<String, Object?> card(Object entities) => {
        'type': 'navigation',
        'buttons': [
          {
            'icon': 'mdi:lightbulb',
            'name': 'Lights',
            'navigation_path': 'lights',
            'badge_entities': entities,
          },
        ],
        'show_name': false,
      };
      Finder badge(String text) => find.descendant(
        of: find.byType(NavigationBadge),
        matching: find.text(text),
      );
      for (final skin in _skins) {
        await pump(
          tester,
          card(['light.sofa', 'light.desk', 'switch.coffee']),
          width: 400,
          height: 56,
          skin: skin,
        );
        expect(badge('1'), findsOneWidget, reason: skin);
        expect(tester.takeException(), isNull, reason: skin);
      }
      change('light.sofa', 'off');
      await tester.pump();
      expect(badge('1'), findsNothing);
      // One entity with a number shows the number.
      await pump(tester, card('sensor.tasks'), width: 400, height: 56);
      expect(badge('7'), findsOneWidget);
    });

    test('its entities are watched with the card', () {
      final card = DashboardCard.fromJson({
        'type': 'navigation',
        'buttons': [
          {
            'navigation_path': 'a',
            'badge_entities': ['light.sofa'],
          },
        ],
      }, 'a');
      expect(card.entityIds, contains('light.sofa'));
    });
  });

  group('mini graph', () {
    final now = DateTime(2026, 12, 9, 9, 30);
    final points = [
      for (var h = 0; h <= 24; h++)
        (at: now.subtract(Duration(hours: 24 - h)), value: 20.0 + h % 7),
    ];

    GraphPainter painter({
      bool right = false,
      bool latest = false,
      bool dashed = false,
      List<({DateTime from, DateTime? to})> shade = const [],
      ({double from, double to, String name})? band,
      void Function(String)? onLabel,
    }) => GraphPainter(
      lines: [
        (
          color: const Color(0xFFFF0000),
          points: points,
          thresholds: const [],
          dashed: dashed,
        ),
      ],
      width: 4,
      smooth: false,
      fill: false,
      valueLabel: onLabel == null
          ? null
          : (v, step) {
              onLabel('$v');
              return '$v';
            },
      unit: '°C',
      labelsRight: right,
      latest: latest,
      shade: shade,
      shadeColor: const Color(0xFF0000FF),
      band: band,
      bandColor: const Color(0xFF00FF00),
    );

    /// How many of the pixels of each column are [of]'s color.
    Future<List<int>> columns(
      WidgetTester tester,
      GraphPainter p,
      bool Function(int r, int g, int b) of,
    ) async => (await tester.runAsync(() async {
      const size = Size(200, 100);
      final recorder = ui.PictureRecorder();
      p.paint(Canvas(recorder), size);
      final image = await recorder.endRecording().toImage(200, 100);
      final data = (await image.toByteData())!;
      image.dispose();
      return [
        for (var x = 0; x < 200; x++)
          [
            for (var y = 0; y < 100; y++)
              if (data.getUint8((y * 200 + x) * 4 + 3) > 60 &&
                  of(
                    data.getUint8((y * 200 + x) * 4),
                    data.getUint8((y * 200 + x) * 4 + 1),
                    data.getUint8((y * 200 + x) * 4 + 2),
                  ))
                y,
          ].length,
      ];
    }))!;
    bool red(int r, int g, int b) => r > 150 && b < 80 && g < 80;
    bool blue(int r, int g, int b) => b > 150 && r < 80;
    bool green(int r, int g, int b) => g > 150 && r < 80;

    testWidgets('labels at the right leave the lines room', (tester) async {
      final labels = <String>{};
      final plain = await columns(tester, painter(), red);
      expect(plain.last, greaterThan(0));
      final right = await columns(
        tester,
        painter(right: true, onLabel: labels.add),
        red,
      );
      expect(labels, isNotEmpty);
      expect(right.sublist(185).every((n) => n == 0), isTrue);
      expect(right[60], greaterThan(0));
    });

    testWidgets('dashes, shade, band and the newest reading', (tester) async {
      final whole = await columns(tester, painter(), red);
      final dashed = await columns(tester, painter(dashed: true), red);
      expect(
        dashed.fold(0, (a, b) => a + b),
        lessThan(whole.fold(0, (a, b) => a + b) * .85),
      );
      // On from 12 to 6 hours ago and again for the last 3.
      final shade = await columns(
        tester,
        painter(
          shade: [
            (
              from: now.subtract(const Duration(hours: 12)),
              to: now.subtract(const Duration(hours: 6)),
            ),
            (from: now.subtract(const Duration(hours: 3)), to: null),
          ],
        ),
        blue,
      );
      expect(shade[50], 0);
      expect(shade[125], greaterThan(50));
      expect(shade[160], 0);
      expect(shade[190], greaterThan(50));
      final band = await columns(
        tester,
        painter(band: (from: 21, to: 23, name: 'Good')),
        green,
      );
      expect(band[20], inInclusiveRange(10, 60));
      final dot = await columns(tester, painter(latest: true), red);
      expect(dot.sublist(180).reduce((a, b) => a > b ? a : b), greaterThan(6));
    });

    testWidgets('it shades for when an entity was on', (tester) async {
      final at = DateTime.now().millisecondsSinceEpoch / 1000;
      socket.history = {
        'climate.ac': [
          {'s': 'off', 'lu': at - 80000},
          {'s': 'cool', 'lu': at - 60000},
          {'s': 'dry', 'lu': at - 50000},
          {'s': 'off', 'lu': at - 40000},
          {'s': 'cool', 'lu': at - 1000},
        ],
        'sensor.temp': [
          for (var i = 0; i < 20; i++) {'s': '${20 + i}', 'lu': at - i * 3600},
        ],
      };
      addTearDown(() => socket.history = null);
      for (final skin in _skins) {
        await pump(
          tester,
          {
            'type': 'mini-graph',
            'entities': [
              {'entity': 'sensor.temp', 'dashed': true, 'show_state': true},
            ],
            'shade_entity': 'climate.ac',
            'legend_position': 'state',
            'labels_side': 'right',
            'band': {'from': 24, 'to': 22, 'name': 'Good'},
            'show': {'labels': true, 'time_labels': true, 'latest': true},
          },
          skin: skin,
          width: 420,
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: skin);
        final p = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<GraphPainter>()
            .single;
        expect(p.shade.length, 2, reason: skin);
        // Cooling into drying is one stretch.
        expect(
          p.shade.first.to!.difference(p.shade.first.from).inSeconds,
          20000,
        );
        expect(p.shade.last.to, isNull);
        expect(p.band, (from: 22.0, to: 24.0, name: 'Good'));
        // The legend names both, under the value.
        expect(find.text('A/C'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('Temperature').last).dy,
          greaterThan(tester.getTopLeft(find.text('27.4')).dy),
        );
      }
    });

    test('names share a line', () {
      expect(namesCap([40, 60], 100), double.infinity);
      // The short one keeps its width and the long ones share the rest.
      expect(namesCap([200, 20, 300], 120), 50);
      expect(namesCap([10], 0), 0);
      expect(namesCap([], 100), double.infinity);
    });

    testWidgets('long names are cut and not made smaller', (tester) async {
      const long = 'Outside temperature on the balcony by the kitchen';
      for (final skin in _skins) {
        for (final position in ['row', 'state']) {
          await pump(
            tester,
            {
              'type': 'mini-graph',
              'entities': [
                {'entity': 'sensor.temp', 'name': long, 'show_state': true},
                {
                  'entity': 'sensor.hum',
                  'name': 'Hall',
                  // A hidden value leaves the names a row of their own.
                  'show_state': position == 'state',
                },
              ],
              'show': {'name': false},
              'shade_entity': 'climate.ac',
              'legend_position': position,
            },
            skin: skin,
            width: position == 'row' ? 320 : 460,
          );
          expect(tester.takeException(), isNull, reason: '$skin $position');
          final box = tester.renderObject<RenderBox>(find.text(long));
          final height =
              box.localToGlobal(Offset(0, box.size.height)).dy -
              box.localToGlobal(Offset.zero).dy;
          expect(
            height / box.size.height,
            greaterThan(.85),
            reason: '$skin $position',
          );
          // A name with room for it is whole.
          final hall = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.text('Hall'),
              matching: find.byType(RichText),
            ),
          );
          expect(hall.didExceedMaxLines, isFalse);
        }
      }
    });

    testWidgets('unnamed lines have quiet colors on Linen', (tester) async {
      final card = {
        'type': 'mini-graph',
        'entities': ['sensor.temp', 'sensor.hum'],
      };
      Color second() => tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<GraphPainter>()
          .single
          .lines[1]
          .color;
      await pump(tester, card, skin: 'linen', width: 420);
      expect(second(), const Color(0xFFB64444));
      await pump(tester, card, skin: 'default', width: 420);
      expect(second(), const Color(0xFF3498DB));
    });

    testWidgets('it is as tall as the layout makes it', (tester) async {
      double? usual;
      for (final config in <Map<String, Object?>>[
        {},
        {'legend_position': 'row'},
        {'legend_position': 'state', 'show_background': false},
        {'shade_entity': 'climate.ac'},
        {
          'show': {'state': false},
          'legend_position': 'state',
        },
        {
          'show': {'name': false, 'icon': false},
          'show_background': false,
        },
      ]) {
        final card = {
          'type': 'mini-graph',
          'entities': ['sensor.temp', 'sensor.hum'],
          ...config,
        };
        await pump(tester, card, width: 420, laidOut: true);
        expect(tester.takeException(), isNull, reason: '$config');
        // The lines keep the room they have without these options.
        final graph = find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is GraphPainter,
        );
        expect(
          tester.getSize(graph).height,
          closeTo(usual ??= tester.getSize(graph).height, 1),
          reason: '$config',
        );
      }
    });

    testWidgets('names start or end where their values do', (tester) async {
      for (final skin in _skins) {
        for (final (align, shown) in [
          (null, true),
          ('center', true),
          ('right', true),
          (null, false),
          ('right', false),
        ]) {
          final reason = '$skin $align $shown';
          await pump(
            tester,
            {
              'type': 'mini-graph',
              'entities': [
                {'entity': 'sensor.temp', 'name': 'One'},
                {
                  'entity': 'sensor.hum',
                  'name': 'Another one',
                  if (!shown) 'show_state': false,
                },
              ],
              'align_state': ?align,
              'show': {'name': false, 'graph': 'bar'},
            },
            skin: skin,
            width: 420,
          );
          expect(tester.takeException(), isNull, reason: reason);
          Rect column(String text) => tester.getRect(
            find
                .ancestor(of: find.text(text), matching: find.byType(Row))
                .first,
          );
          final value = column('27.4'), one = column('One');
          final another = column('Another one');
          expect(one.top, greaterThan(value.top), reason: reason);
          expect(another.top, closeTo(one.top, .5), reason: reason);
          if (!shown) {
            // A row of its own, from the same edge.
            align == 'right'
                ? expect(another.right, closeTo(value.right, 1), reason: reason)
                : expect(one.left, closeTo(value.left, 1), reason: reason);
            continue;
          }
          for (final (v, n) in [(value, one), (column('46'), another)]) {
            final (a, b) = switch (align) {
              'center' => (v.center.dx, n.center.dx),
              'right' => (v.right, n.right),
              _ => (v.left, n.left),
            };
            expect(b, closeTo(a, 1), reason: reason);
          }
        }
      }
    });

    test('names are under the values of several entities', () {
      expect(
        graphNamesUnder({
          'entities': ['a', 'b'],
        }),
        isTrue,
      );
      expect(
        graphNamesUnder({
          'entities': ['a'],
        }),
        isFalse,
      );
      expect(
        graphNamesUnder({
          'entities': ['a', 'b'],
          'legend_position': 'row',
        }),
        isTrue,
      );
      expect(
        graphNamesUnder({
          'entities': ['a'],
          'legend_position': 'state',
        }),
        isTrue,
      );
      expect(
        graphNamesUnder({
          'entities': [
            'a',
            {'entity': 'b', 'show_state': false},
          ],
        }),
        isFalse,
      );
    });

    testWidgets('its settings', (tester) async {
      await pump(tester, {'type': 'heading', 'heading': 'A'});
      final one = <String, Object?>{
        'type': 'mini-graph',
        'entities': ['sensor.temp'],
      };
      expect(rows(one)['legend_position']!.value, isFalse);
      final under = rows(one)['legend_position']!.apply!(true);
      expect(under['legend_position'], 'state');
      expect(rows(under)['legend_position']!.apply!(false), one);
      // Names are always under the values of several entities.
      expect(
        rows({
          ...one,
          'entities': ['sensor.temp', 'sensor.hum'],
        }).keys,
        isNot(contains('legend_position')),
      );
      final card = <String, Object?>{
        'type': 'mini-graph',
        'entities': [
          'sensor.temp',
          {'entity': 'sensor.hum', 'color': 'red'},
        ],
      };
      final dashed = rows(card)['dashed']!;
      expect(dashed.value, isEmpty);
      final next = dashed.apply!(['sensor.hum']);
      expect(next['entities'], [
        'sensor.temp',
        {'entity': 'sensor.hum', 'color': 'red', 'dashed': true},
      ]);
      expect(rows(next)['dashed']!.value, ['sensor.hum']);
      expect(rows(next)['dashed']!.apply!([])['entities'], card['entities']);
      // Both ends of a range, then its name.
      expect(rows(card).keys, isNot(contains('band_name')));
      final from = rows(card)['band_from']!.apply!('22');
      expect(from['band'], {'from': 22});
      final to = rows(from)['band_to']!.apply!('24.5');
      expect(to['band'], {'from': 22, 'to': 24.5});
      expect(rows(to)['band_to']!.value, '24.5');
      final named = rows(to)['band_name']!.apply!('Good');
      expect(named['band'], {'from': 22, 'to': 24.5, 'name': 'Good'});
      final none = rows(rows(named)['band_from']!.apply!(''))['band_to']!;
      expect(none.apply!('').containsKey('band'), isFalse);
      expect(rows(card).keys, isNot(contains('labels_side')));
      final labels = rows(card)['show']!.apply!(['name', 'labels', 'latest']);
      expect(labels['show'], containsPair('latest', true));
      expect(rows(labels).keys, contains('labels_side'));
    });
  });

  group('weather scene', () {
    test('the time of day comes from the sun', () {
      final noon = DateTime(2026, 12, 9, 12), late = DateTime(2026, 12, 9, 23);
      EntityState sun(String state, double elevation, bool rising) =>
          EntityState(
            entityId: 'sun.sun',
            state: state,
            attributes: {'elevation': elevation, 'rising': rising},
          );
      expect(skyTimeOf(sun('above_horizon', 40, true), late), SkyTime.day);
      expect(skyTimeOf(sun('below_horizon', -40, true), noon), SkyTime.night);
      expect(skyTimeOf(sun('above_horizon', 1, true), noon), SkyTime.dawn);
      expect(skyTimeOf(sun('below_horizon', -1, true), noon), SkyTime.dawn);
      expect(skyTimeOf(sun('above_horizon', 1, false), noon), SkyTime.dusk);
      expect(skyTimeOf(sun('below_horizon', -1, false), noon), SkyTime.dusk);
      // Without the sun entity the local time says.
      expect(skyTimeOf(null, noon), SkyTime.day);
      expect(skyTimeOf(null, late), SkyTime.night);
      expect(skyTimeOf(null, DateTime(2026, 12, 9, 6)), SkyTime.dawn);
      expect(skyTimeOf(null, DateTime(2026, 12, 9, 18)), SkyTime.dusk);
      expect(skyTimeOf(null, noon, condition: 'clear-night'), SkyTime.night);
    });

    testWidgets('every condition has a scene of its own at each time', (
      tester,
    ) async {
      Future<List<int>> drawn(String? condition, SkyTime time, bool dark) =>
          tester
              .runAsync(() async {
                final key = find.byType(RepaintBoundary).last;
                await Future<void>.value();
                final image =
                    await (tester.renderObject(key) as RenderRepaintBoundary)
                        .toImage();
                final data = await image.toByteData();
                image.dispose();
                return data!.buffer.asUint8List().toList();
              })
              .then((v) => v!);
      final seen = <int>{};
      final conditions = [...weatherMoodConditions, 'something-new', null];
      for (final dark in [false, true]) {
        for (final time in SkyTime.values) {
          for (final condition in conditions) {
            await tester.pumpWidget(
              Center(
                child: SizedBox(
                  width: 210,
                  height: 70,
                  child: WeatherScene(
                    condition: condition,
                    time: time,
                    dark: dark,
                  ),
                ),
              ),
            );
            expect(tester.takeException(), isNull);
            seen.add(Object.hashAll(await drawn(condition, time, dark)));
          }
        }
      }
      // Sunny and clear night share one, an unknown condition has the one
      // of exceptional and none has the one of partly cloudy.
      expect(seen.length, 14 * 4 * 2);
    });

    test('the words read on every sky', () {
      for (final dark in [false, true]) {
        for (final condition in weatherMoodConditions) {
          expect(
            WeatherScene.ink(condition, SkyTime.night, dark),
            Colors.white,
            reason: condition,
          );
        }
        expect(
          WeatherScene.ink('sunny', SkyTime.day, dark) == Colors.white,
          dark,
        );
      }
    });

    testWidgets('it holds the time over the days in every weather', (
      tester,
    ) async {
      final card = {
        'type': 'clock-weather',
        'entity': 'weather.home',
        'weather_scene': true,
        'show_seconds': true,
      };
      await pump(tester, card, width: 420, laidOut: true);
      expect(tester.takeException(), isNull);
      expect(find.byType(WeatherScene), findsOneWidget);
      expect(find.text('Cloudy · 30°C'), findsOneWidget);
      for (final skin in _skins) {
        for (final condition in [
          'sunny',
          'clear-night',
          'partlycloudy',
          'rainy',
          'pouring',
          'snowy-rainy',
          'lightning-rainy',
          'fog',
          'exceptional',
        ]) {
          change('weather.home', condition);
          await pump(tester, card, width: 420, skin: skin, laidOut: true);
          expect(tester.takeException(), isNull, reason: '$skin $condition');
        }
      }
      // A narrow card and one of the scene alone.
      await pump(tester, card, width: 150, laidOut: true);
      expect(tester.takeException(), isNull);
      await pump(
        tester,
        {...card, 'hide_forecast_section': true, 'hide_weather': true},
        width: 420,
        laidOut: true,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(WeatherScene), findsOneWidget);
      // Without a time or the weather now there is nothing to put on it.
      await pump(tester, {
        ...card,
        'hide_clock': true,
        'hide_weather': true,
      }, width: 420);
      expect(find.byType(WeatherScene), findsNothing);
    });

    group('in motion', () {
      /// [condition] at [time] in motion, on for as long as [on].
      Widget scene(
        String? condition,
        SkyTime time, {
        bool on = true,
        bool reduced = false,
        double width = 420,
        bool dark = false,
      }) => MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: TickerMode(
          enabled: on,
          child: Center(
            child: SizedBox(
              width: width,
              height: 140,
              child: WeatherScene(
                condition: condition,
                time: time,
                dark: dark,
                animate: true,
              ),
            ),
          ),
        ),
      );

      Future<int> drawn(WidgetTester tester) async =>
          (await tester.runAsync(() async {
            final image =
                await (tester.renderObject(find.byType(RepaintBoundary).last)
                        as RenderRepaintBoundary)
                    .toImage();
            final data = await image.toByteData();
            image.dispose();
            return Object.hashAll(data!.buffer.asUint8List());
          }))!;

      Future<void> run(WidgetTester tester, double seconds) async {
        for (var i = 0; i < seconds * 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      testWidgets('every condition moves at every time', (tester) async {
        for (final time in SkyTime.values) {
          for (final condition in [...weatherMoodConditions, null]) {
            await tester.pumpWidget(
              scene(condition, time, dark: time.index.isOdd),
            );
            final first = await drawn(tester);
            await run(tester, 3);
            expect(tester.takeException(), isNull);
            expect(await drawn(tester), isNot(first), reason: '$condition');
          }
        }
        // On a narrow card and a wide one too.
        for (final width in [90.0, 1200.0]) {
          for (final condition in weatherMoodConditions) {
            await tester.pumpWidget(
              scene(condition, SkyTime.night, width: width),
            );
            await run(tester, .5);
            expect(tester.takeException(), isNull);
          }
        }
        expect(weatherScenesMoving, 1);
        await tester.pumpWidget(const SizedBox());
        expect(weatherScenesMoving, 0);
      });

      testWidgets('it stops off screen and goes on from there', (tester) async {
        await tester.pumpWidget(scene('rainy', SkyTime.day));
        await run(tester, 1);
        await tester.pumpWidget(scene('rainy', SkyTime.day, on: false));
        expect(weatherScenesMoving, 0);
        final stopped = await drawn(tester);
        // Nothing is left that would wake the app.
        expect(tester.binding.hasScheduledFrame, isFalse);
        await run(tester, 2);
        expect(await drawn(tester), stopped);
        await tester.pumpWidget(scene('rainy', SkyTime.day));
        expect(weatherScenesMoving, 1);
        await run(tester, .5);
        expect(await drawn(tester), isNot(stopped));
        await tester.pumpWidget(const SizedBox());
      });

      testWidgets('it stops while it is scrolled out of view', (tester) async {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        Widget view(double above) => Directionality(
          textDirection: TextDirection.ltr,
          child: SingleChildScrollView(
            controller: scroll,
            child: Column(
              children: [
                SizedBox(height: above),
                scene('rainy', SkyTime.day),
                const SizedBox(height: 3000),
              ],
            ),
          ),
        );
        await tester.pumpWidget(view(0));
        await run(tester, 1);
        expect(weatherScenesMoving, 1);
        // Partly in view it goes on.
        scroll.jumpTo(100);
        await run(tester, 1);
        expect(weatherScenesMoving, 1);
        scroll.jumpTo(400);
        await run(tester, 1);
        expect(weatherScenesMoving, 0);
        expect(tester.binding.hasScheduledFrame, isFalse);
        // Scrolling elsewhere does not leave it running.
        scroll.jumpTo(900);
        await run(tester, 1);
        expect(weatherScenesMoving, 0);
        scroll.jumpTo(60);
        await run(tester, 1);
        expect(weatherScenesMoving, 1);
        // Out of view and back by a change of the cards above it.
        await tester.pumpWidget(view(2000));
        await run(tester, 1);
        expect(weatherScenesMoving, 0);
        await tester.pumpWidget(view(0));
        await run(tester, 1);
        expect(weatherScenesMoving, 1);
        await tester.pumpWidget(const SizedBox());
        expect(weatherScenesMoving, 0);
      });

      testWidgets('it holds still while animations are off', (tester) async {
        await tester.pumpWidget(scene('snowy', SkyTime.day, reduced: true));
        final still = await drawn(tester);
        expect(weatherScenesMoving, 0);
        await run(tester, 1);
        expect(await drawn(tester), still);
      });

      test('no more pictures than the motion needs or the GPU can take', () {
        // Clouds 15 times a second, rain 20 and the sun 10, on any screen.
        expect(weatherSceneRefreshes('cloudy', 60, 8), 4);
        expect(weatherSceneRefreshes('cloudy', 120, 8), 8);
        expect(weatherSceneRefreshes('pouring', 60, 11), 3);
        expect(weatherSceneRefreshes('sunny', 60, 11), 6);
        // Where the screen takes 30 ms to draw, a scene leaves half free.
        expect(weatherSceneRefreshes('pouring', 60, 30), 4);
        expect(weatherSceneRefreshes('cloudy', 60, 30), 4);
        expect(weatherSceneRefreshes('something-new', 60, 0), 6);
      });

      testWidgets('it is a setting of the card, on at first, in every skin', (
        tester,
      ) async {
        final card = {'type': 'clock-weather', 'entity': 'weather.home'};
        await pump(tester, card, width: 420);
        expect(rows(card).keys, isNot(contains('weather_scene_animation')));
        final moving = {...card, 'weather_scene': true};
        final row = rows(moving)['weather_scene_animation']!;
        expect(row.value, true);
        final still = row.apply!(false);
        expect(still['weather_scene_animation'], false);
        expect(rows(still)['weather_scene_animation']!.apply!(true), moving);
        await pump(tester, still, width: 420, laidOut: true);
        expect(weatherScenesMoving, 0);
        for (final skin in _skins) {
          for (final brightness in Brightness.values) {
            await pump(
              tester,
              moving,
              width: 420,
              skin: skin,
              brightness: brightness,
              laidOut: true,
            );
            await run(tester, .5);
            expect(tester.takeException(), isNull, reason: skin);
            expect(weatherScenesMoving, 1, reason: skin);
          }
        }
        // The weather changes under it.
        for (final condition in ['pouring', 'snowy', 'windy', 'sunny']) {
          change('weather.home', condition);
          await run(tester, .3);
          expect(tester.takeException(), isNull);
          expect(weatherScenesMoving, 1);
        }
        // Default and Linen cards clip the sky inside its own boundary
        // instead of wrapping the whole card in a composited ClipRRect.
        for (final skin in ['default', 'linen']) {
          await pump(tester, moving, width: 420, skin: skin, laidOut: true);
          expect(
            find.descendant(
              of: find.byType(DashboardCardView),
              matching: find.byType(ClipRRect),
            ),
            findsNothing,
            reason: skin,
          );
        }
        await tester.pumpWidget(const SizedBox());
        expect(weatherScenesMoving, 0);
      });
    });
  });
}
