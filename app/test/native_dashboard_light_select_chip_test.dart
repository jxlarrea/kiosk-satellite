import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/mdi_icon.dart';
import 'package:kiosk_satellite/ui/native_dashboard/confirm_dialog.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/light_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/more_info.dart';
import 'package:kiosk_satellite/ui/theme.dart';

const _skins = ['default', 'glass', 'notebook', 'wood', 'linen'];

/// A select or an input select on a Light card: among the scene chips
/// (#2122), a chip with the option picked, or on the extra button (#2136)
/// with the option under the name. Both open the list of its options.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a row of scenes is a select by its entity', () {
    expect(lightSceneIsSelect(const {'entity': 'select.preset'}), isTrue);
    expect(lightSceneIsSelect(const {'entity': 'input_select.mode'}), isTrue);
    expect(lightSceneIsSelect(const {'entity': 'scene.read'}), isFalse);
    expect(lightSceneIsSelect(const {'entity': 'script.select'}), isFalse);
    expect(lightSceneIsSelect(const {'name': 'None'}), isFalse);
    // A select is a row like a scene, so the card is as tall with it.
    final m = DashboardMetrics.of(ScreenClass.regular);
    DashboardCard card(Object row) => DashboardCard.fromJson({
      'type': 'light',
      'entity': 'light.strip',
      'scenes': [row],
    }, 'c');
    expect(
      lightCardHeight(card('select.preset'), m),
      lightCardHeight(card('scene.read'), m),
    );
    expect(lightScenes(card('select.preset')).single, {
      'entity': 'select.preset',
    });
  });

  group('on a Light card', () {
    late Directory dir;
    late NativeDashboardManager manager;
    late _Socket socket;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('dashboard-select-chip');
      final log = Logger();
      socket = _Socket(log);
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
      const options = {
        'options': ['Rainbow', 'Movie night', 'Reading'],
      };
      manager.entities.applyCompressed({
        'a': {
          'select.preset': {
            's': 'unknown',
            'a': {'friendly_name': 'Preset', ...options},
          },
          'select.picked': {
            's': 'Reading',
            'a': {
              'friendly_name': 'Playlist',
              'icon': 'mdi:playlist-play',
              ...options,
            },
          },
          'select.gone': {
            's': 'unavailable',
            'a': {'friendly_name': 'Gone'},
          },
          'select.long': {
            's': 'Slow sunrise over the mountains in winter',
            'a': {
              'friendly_name': 'Long',
              'options': ['Slow sunrise over the mountains in winter', 'Off'],
            },
          },
          'input_select.mode': {
            's': 'Evening',
            'a': {
              'friendly_name': 'Mode',
              'options': ['Morning', 'Evening'],
            },
          },
          'scene.movie': {
            's': '2026-12-01T10:00:00',
            'a': {'friendly_name': 'Movie'},
          },
          'light.strip': {
            's': 'on',
            'a': {
              'friendly_name': 'Strip',
              'brightness': 128,
              'supported_color_modes': ['color_temp', 'hs'],
              'color_mode': 'hs',
              'rgb_color': [255, 140, 60],
              'min_color_temp_kelvin': 2000,
              'max_color_temp_kelvin': 6500,
            },
          },
        },
      });
    });

    tearDown(() async {
      await dir.delete(recursive: true);
    });

    Map<String, Object?> light(List<Object?> scenes, {bool slider = true}) => {
      'type': 'light',
      'entity': 'light.strip',
      'scenes': scenes,
      if (!slider) 'show_slider': false,
    };

    Future<void> pump(
      WidgetTester tester,
      Map<String, Object?> config, {
      String skin = 'default',
      Brightness brightness = Brightness.light,
      ScreenClass screen = ScreenClass.regular,
      double width = 400,
    }) async {
      manager.themeId.value = skin;
      final card = DashboardCard.fromJson(config, 'card');
      final metrics = DashboardMetrics.of(screen);
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: buildTheme(brightness),
          home: Scaffold(
            body: Builder(
              builder: (context) => Stack(
                children: [
                  Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: width,
                      height: lightCardHeight(card, metrics),
                      child: DashboardCardView(
                        card: card,
                        scope: CardScope(
                          manager,
                          DashboardTheme.of(context, id: skin),
                          metrics,
                        ),
                      ),
                    ),
                  ),
                  NativeMoreInfoLayer(manager: manager),
                  NativeConfirmLayer(manager: manager),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Finder arrow() => find.byIcon(Icons.arrow_drop_down);
    Color iconColor(WidgetTester tester, String name) => tester
        .widget<MdiIcon>(
          find.byWidgetPredicate((w) => w is MdiIcon && w.name == name),
        )
        .color;

    for (final skin in _skins) {
      for (final brightness in Brightness.values) {
        for (final screen in [ScreenClass.regular, ScreenClass.compact]) {
          final look = '$skin ${brightness.name} ${screen.name}';

          testWidgets('a chip picks an option of a select, $look', (
            tester,
          ) async {
            await pump(
              tester,
              light([
                'select.preset',
                {'entity': 'scene.movie', 'name': 'Movie'},
              ]),
              skin: skin,
              brightness: brightness,
              screen: screen,
            );
            // With none picked the chip has the select's name, and one
            // drop arrow tells it from the scene beside it.
            expect(find.text('Preset'), findsOneWidget);
            expect(find.text('Movie'), findsOneWidget);
            expect(arrow(), findsOneWidget);
            await tester.tap(find.text('Preset'));
            await settle(tester);
            // No option is checked in the list.
            expect(find.byIcon(Icons.check), findsNothing);
            await tester.tap(find.text('Movie night'));
            await settle(tester);
            expect(find.text('Movie night'), findsNothing);
            // The scene still runs.
            await tester.tap(find.text('Movie'));
            await settle(tester);
            expect(socket.calls, [
              'select.select_option select.preset {option: Movie night}',
              'scene.turn_on scene.movie {}',
            ]);
            expect(tester.takeException(), isNull);
          });

          testWidgets('a chip stays in the card with a long option, $look', (
            tester,
          ) async {
            for (final slider in [true, false]) {
              await pump(
                tester,
                light([
                  'select.long',
                  'select.picked',
                  'scene.movie',
                ], slider: slider),
                skin: skin,
                brightness: brightness,
                screen: screen,
                width: 300,
              );
              final chip = tester.getRect(
                find
                    .ancestor(
                      of: find.textContaining('Slow sunrise'),
                      matching: find.byType(InkWell),
                    )
                    .first,
              );
              expect(chip.width, lessThanOrEqualTo(300 * .58));
              // The next chip starts in sight.
              expect(tester.getRect(find.text('Reading')).left, lessThan(300));
              expect(tester.takeException(), isNull, reason: 'slider $slider');
            }
          });
        }
      }
    }

    testWidgets('a chip shows the option picked and checks it in the list', (
      tester,
    ) async {
      await pump(
        tester,
        light([
          {'entity': 'select.picked', 'name': 'Scenes'},
        ]),
      );
      // The option, not the row's name, and the entity's own icon.
      expect(find.text('Reading'), findsOneWidget);
      expect(find.text('Scenes'), findsNothing);
      expect(iconColor(tester, 'mdi:playlist-play'), isNotNull);
      await tester.tap(find.text('Reading'));
      await settle(tester);
      expect(find.byIcon(Icons.check), findsOneWidget);
      // The option now picked sends nothing.
      await tester.tap(find.text('Reading').last);
      await settle(tester);
      expect(socket.calls, isEmpty);
      // Home Assistant says the new option and the chip shows it.
      manager.entities.applyCompressed({
        'c': {
          'select.picked': {
            '+': {'s': 'Rainbow'},
          },
        },
      });
      await tester.pump();
      expect(find.text('Rainbow'), findsOneWidget);
    });

    testWidgets('a row names its chip and gives it an icon', (tester) async {
      await pump(
        tester,
        light([
          {
            'entity': 'select.preset',
            'name': 'Look',
            'icon': 'mdi:palette-swatch-variant',
          },
        ]),
      );
      expect(find.text('Look'), findsOneWidget);
      expect(find.text('Preset'), findsNothing);
      expect(iconColor(tester, 'mdi:palette-swatch-variant'), isNotNull);
      // A select with no icon of its own has a list's.
      await pump(tester, light(['select.preset']));
      expect(iconColor(tester, 'mdi:format-list-bulleted'), isNotNull);
    });

    testWidgets('an input select picks with its own action', (tester) async {
      await pump(tester, light(['input_select.mode']));
      await tester.tap(find.text('Evening'));
      await settle(tester);
      await tester.tap(find.text('Morning'));
      await settle(tester);
      expect(socket.calls, [
        'input_select.select_option input_select.mode {option: Morning}',
      ]);
    });

    testWidgets('a select Home Assistant cannot reach opens no list', (
      tester,
    ) async {
      await pump(tester, light(['select.gone', 'select.missing']));
      expect(find.text('Gone'), findsOneWidget);
      // One Home Assistant does not have shows its id.
      expect(find.text('select.missing'), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is Opacity && w.opacity == .5),
        findsNWidgets(2),
      );
      await tester.tap(find.text('Gone'));
      await tester.tap(find.text('select.missing'));
      await settle(tester);
      expect(find.byType(ListView), findsOneWidget);
      expect(socket.calls, isEmpty);
    });

    testWidgets('the chips wear the colors of the skin', (tester) async {
      final chips = light([
        {'entity': 'select.preset', 'color': 'purple'},
        {'entity': 'scene.movie', 'icon': 'mdi:sofa', 'color': 'amber'},
      ]);
      for (final skin in _skins) {
        for (final brightness in Brightness.values) {
          await pump(tester, chips, skin: skin, brightness: brightness);
          final t = DashboardTheme.of(
            tester.element(find.byType(DashboardCardView)),
            id: skin,
          );
          final reason = '$skin ${brightness.name}';
          expect(
            iconColor(tester, 'mdi:format-list-bulleted'),
            t.namedColor('purple'),
            reason: reason,
          );
          expect(
            iconColor(tester, 'mdi:sofa'),
            t.namedColor('amber'),
            reason: reason,
          );
        }
      }
      // Linen's are its quiet ones, as on its tiles.
      await pump(tester, chips, skin: 'linen');
      expect(
        iconColor(tester, 'mdi:format-list-bulleted'),
        const Color(0xFF926E89),
      );
      expect(iconColor(tester, 'mdi:sofa'), const Color(0xFFBE821D));
      await pump(tester, chips, skin: 'linen', brightness: Brightness.dark);
      expect(
        iconColor(tester, 'mdi:format-list-bulleted'),
        const Color(0xFFCBA8C2),
      );
      expect(iconColor(tester, 'mdi:sofa'), const Color(0xFFEEC473));
    });

    // A select as the card's extra button (#2136): the card stays as tall
    // as it is with no select.
    Map<String, Object?> button(
      String select, [
      Map<String, Object?> more = const {},
    ]) => {
      'type': 'light',
      'entity': 'light.strip',
      'toggle_entity': select,
      ...more,
    };

    double heightOf(Map<String, Object?> config, [ScreenClass? screen]) =>
        lightCardHeight(
          DashboardCard.fromJson(config, 'c'),
          DashboardMetrics.of(screen ?? ScreenClass.regular),
        );

    for (final skin in _skins) {
      for (final brightness in Brightness.values) {
        for (final screen in [ScreenClass.regular, ScreenClass.compact]) {
          testWidgets('the extra button picks an option of a select, '
              '$skin ${brightness.name} ${screen.name}', (tester) async {
            for (final more in [
              const <String, Object?>{},
              const <String, Object?>{'show_slider': false},
            ]) {
              socket.calls.clear();
              final config = button('select.picked', more);
              expect(
                heightOf(config, screen),
                heightOf({...config}..remove('toggle_entity'), screen),
              );
              await pump(
                tester,
                config,
                skin: skin,
                brightness: brightness,
                screen: screen,
              );
              // The option under the name, both inside the header.
              final name = tester.getRect(find.text('Strip'));
              final option = tester.getRect(find.text('Reading'));
              expect(option.top, greaterThanOrEqualTo(name.bottom - .01));
              final m = DashboardMetrics.of(screen);
              expect(
                option.bottom - name.top,
                lessThanOrEqualTo(m.rowHeight * .85),
              );
              final t = DashboardTheme.of(
                tester.element(find.byType(DashboardCardView)),
                id: skin,
              );
              expect(iconColor(tester, 'mdi:playlist-play'), t.text);
              await tester.tap(find.bySemanticsLabel('Playlist'));
              await settle(tester);
              expect(find.byIcon(Icons.check), findsOneWidget);
              // The list ends where the button does.
              expect(
                tester.getRect(find.byType(ListView)).right,
                closeTo(
                  tester.getRect(find.bySemanticsLabel('Playlist')).right,
                  2,
                ),
              );
              await tester.tap(find.text('Rainbow'));
              await settle(tester);
              expect(socket.calls, [
                'select.select_option select.picked {option: Rainbow}',
              ]);
              expect(tester.takeException(), isNull);
            }
          });
        }
      }
    }

    testWidgets('the extra button of a select with no option, or gone', (
      tester,
    ) async {
      await pump(tester, button('select.preset'));
      final t = DashboardTheme.of(
        tester.element(find.byType(DashboardCardView)),
        id: 'default',
      );
      // The name alone, and a quiet icon that still opens the list.
      expect(find.text('Strip'), findsOneWidget);
      expect(find.text('unknown'), findsNothing);
      expect(
        iconColor(tester, 'mdi:format-list-bulleted'),
        t.controls.mutedIcon,
      );
      await tester.tap(find.bySemanticsLabel('Preset'));
      await settle(tester);
      expect(find.byIcon(Icons.check), findsNothing);
      await tester.tap(find.text('Movie night'));
      await settle(tester);
      expect(socket.calls, [
        'select.select_option select.preset {option: Movie night}',
      ]);
      // Home Assistant says the option and it shows under the name.
      manager.entities.applyCompressed({
        'c': {
          'select.preset': {
            '+': {'s': 'Movie night'},
          },
        },
      });
      await tester.pump();
      expect(find.text('Movie night'), findsOneWidget);

      socket.calls.clear();
      for (final (id, label) in [
        ('select.gone', 'Gone'),
        ('select.missing', 'select.missing'),
      ]) {
        await pump(tester, button(id));
        expect(find.text('unavailable'), findsNothing);
        await tester.tap(find.bySemanticsLabel(label));
        await settle(tester);
        expect(find.byType(ListView), findsNothing, reason: id);
      }
      expect(socket.calls, isEmpty);
    });

    testWidgets('the extra button of a select takes its icon and color', (
      tester,
    ) async {
      await pump(
        tester,
        button('input_select.mode', {
          'toggle_icon': 'mdi:palette-swatch-variant',
          'toggle_color': 'purple',
        }),
      );
      final t = DashboardTheme.of(
        tester.element(find.byType(DashboardCardView)),
        id: 'default',
      );
      expect(
        iconColor(tester, 'mdi:palette-swatch-variant'),
        t.namedColor('purple'),
      );
      await tester.tap(find.bySemanticsLabel('Mode'));
      await settle(tester);
      await tester.tap(find.text('Morning'));
      await settle(tester);
      expect(socket.calls, [
        'input_select.select_option input_select.mode {option: Morning}',
      ]);
    });

    testWidgets('the option yields to the name, and stands without one', (
      tester,
    ) async {
      // A Text scale where two lines do not fit the header.
      await pump(tester, button('select.picked', {'text_scale': 200}));
      expect(find.text('Strip'), findsOneWidget);
      expect(find.text('Reading'), findsNothing);
      expect(tester.takeException(), isNull);
      await pump(tester, button('select.picked', {'show_name': false}));
      expect(find.text('Strip'), findsNothing);
      expect(find.text('Reading'), findsOneWidget);
      // A long name and a long option on a narrow card are cut short.
      await pump(
        tester,
        button('select.long', {'name': 'The strip behind the television'}),
        screen: ScreenClass.compact,
        width: 178,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the percentage stays on one line on a narrow slider', (
      tester,
    ) async {
      var shown = 0;
      for (final skin in _skins) {
        for (final screen in [ScreenClass.regular, ScreenClass.compact]) {
          for (final width in [165.0, 178.0, 200.0, 220.0, 240.0, 400.0]) {
            for (final brightness in [3, 26, 90, 128, 166, 200, 255]) {
              manager.entities.applyCompressed({
                'c': {
                  'light.strip': {
                    '+': {
                      'a': {'brightness': brightness},
                    },
                  },
                },
              });
              await pump(
                tester,
                button('select.picked'),
                skin: skin,
                screen: screen,
                width: width,
              );
              final reason = '$skin ${screen.name} $width $brightness';
              final label = find.text('${(brightness / 255 * 100).round()}%');
              expect(tester.takeException(), isNull, reason: reason);
              final slider = tester.getRect(
                find.byWidgetPredicate(
                  (w) => w is Semantics && w.properties.slider == true,
                ),
              );
              // A slider narrower than the words has none.
              if (label.evaluate().isEmpty) {
                expect(slider.width, lessThan(60), reason: reason);
                continue;
              }
              shown++;
              final words = tester.getRect(label);
              final m = DashboardMetrics.of(screen);
              expect(words.height, lessThan(m.name * 2), reason: reason);
              expect(
                words.left,
                greaterThanOrEqualTo(slider.left),
                reason: reason,
              );
              expect(
                words.right,
                lessThanOrEqualTo(slider.right),
                reason: reason,
              );
            }
          }
        }
      }
      expect(shown, greaterThan(200));
    });
  });
}

class _Socket extends DashboardHaSocket {
  _Socket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  final calls = <String>[];

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async => null;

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
  int subscribe(
    Map<String, Object?> message,
    void Function(Map) onEvent, {
    void Function(String error)? onError,
  }) => 1;

  @override
  void unsubscribe(int handle) {}
}
