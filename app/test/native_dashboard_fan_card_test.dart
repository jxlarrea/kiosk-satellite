import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/entity_store.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dial_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/fan_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/more_info.dart';
import 'package:kiosk_satellite/ui/native_dashboard/pill_card.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// A fan on a native dashboard: the Fan card in its four layouts, the
/// fan's features on a Tile, a Pill's slider and its more info. Each one
/// shows what the fan supports and no more.

class FakeFanSocket extends DashboardHaSocket {
  FakeFanSocket(Logger log)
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
    calls.add(
      [
        '$domain.$service ${target?['entity_id'] ?? ''}'.trim(),
        if (data.isNotEmpty) '$data',
      ].join(' '),
    );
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

// Home Assistant's fan features.
const _speed = 1, _sways = 2, _reverses = 4, _presets = 8, _power = 48;

const _skins = ['default', 'glass', 'notebook', 'wood', 'linen'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late NativeDashboardManager manager;
  late FakeFanSocket socket;

  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
    dir = await Directory.systemTemp.createTemp('native-dashboards-fan');
    final log = Logger();
    socket = FakeFanSocket(log);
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

  setUp(() {
    socket.calls.clear();
    manager.entities.applyCompressed({
      'a': {
        // A ceiling fan with three speeds that runs both ways.
        'fan.bedroom': {
          's': 'on',
          'a': {
            'friendly_name': 'Bedroom fan',
            'supported_features': _speed | _reverses | _power,
            'percentage': 66,
            'percentage_step': 33.333333333333336,
            'direction': 'forward',
          },
        },
        // A tower fan with everything and ten speeds.
        'fan.tower': {
          's': 'on',
          'a': {
            'friendly_name': 'Tower fan',
            'supported_features':
                _speed | _sways | _reverses | _presets | _power,
            'percentage': 40,
            'percentage_step': 10,
            'direction': 'reverse',
            'oscillating': true,
            'preset_mode': 'breeze',
            'preset_modes': ['auto', 'breeze', 'sleep'],
          },
        },
        // An air purifier on auto, which reports no speed.
        'fan.purifier': {
          's': 'on',
          'a': {
            'friendly_name': 'Purifier',
            'supported_features': _speed | _presets | _power,
            'percentage': null,
            'percentage_step': 25,
            'preset_mode': 'auto',
            'preset_modes': ['auto', 'pet', 'sleep'],
          },
        },
        // Off or on and nothing else.
        'fan.attic': {
          's': 'off',
          'a': {'friendly_name': 'Attic fan', 'supported_features': _power},
        },
        'fan.gone': {
          's': 'unavailable',
          'a': {'friendly_name': 'Gone', 'supported_features': _speed | _power},
        },
        'light.bedroom': {
          's': 'on',
          'a': {
            'friendly_name': 'Bedroom light',
            'brightness': 128,
            'supported_color_modes': ['brightness'],
            'color_mode': 'brightness',
          },
        },
        'light.plain': {
          's': 'off',
          'a': {
            'friendly_name': 'Plain light',
            'supported_color_modes': ['onoff'],
          },
        },
      },
    });
  });

  void change(String id, {String? state, Map<String, Object?>? attributes}) =>
      manager.entities.applyCompressed({
        'c': {
          id: {
            '+': {'s': ?state, 'a': ?attributes},
          },
        },
      });

  Future<void> pumpCard(
    WidgetTester tester,
    Map<String, Object?> config, {
    double width = 400,
    double? height,
    Brightness brightness = Brightness.light,
    String skin = 'default',
    ScreenClass screen = ScreenClass.regular,
    double textScale = 1,
    bool preview = false,
  }) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final card = DashboardCard.fromJson({
      'type': 'fan',
      if (height != null) 'grid_options': {'rows': 3},
      ...config,
    }, 'a');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(brightness),
        home: Builder(
          builder: (context) => Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: width,
              height: height,
              child: DashboardCardView(
                key: UniqueKey(),
                card: card,
                scope: CardScope(
                  manager,
                  DashboardTheme.of(context, id: skin),
                  DashboardMetrics.of(screen).withTextScale(textScale),
                  preview: preview,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Finder key(String name) => find.byKey(ValueKey(name));
  ModeButton button(WidgetTester tester, String name) =>
      tester.widget<ModeButton>(key(name));

  group('what a fan has', () {
    test('its controls are the ones it supports, of those asked for', () {
      final e = manager.entities;
      expect(fanControls(e['fan.tower']), fanControlNames.toSet());
      expect(fanControls(e['fan.bedroom']), {'speed', 'direction', 'power'});
      expect(fanControls(e['fan.purifier']), {
        'speed',
        'preset_modes',
        'power',
      });
      expect(fanControls(e['fan.attic']), {'power'});
      expect(fanControls(null), {'power'});
      expect(fanControls(e['fan.tower'], ['power', 'oscillate', 'other']), {
        'oscillate',
        'power',
      });
      expect(fanControls(e['fan.tower'], const <Object?>[]), isEmpty);
      // Modes listed by a fan that does not take them are not offered.
      expect(
        fanPresetModes(
          const EntityState(
            entityId: 'fan.a',
            state: 'on',
            attributes: {
              'supported_features': 1,
              'preset_modes': ['auto'],
            },
          ),
        ),
        isEmpty,
      );
    });

    test('its layout is horizontal unless set to another', () {
      expect(fanLayoutOf(const {}), 'horizontal');
      expect(fanLayoutOf(const {'layout': 'ring'}), 'ring');
      expect(fanLayoutOf(const {'layout': 'large'}), 'horizontal');
      expect(fanLayoutOf(const {'layout': 3}), 'horizontal');
    });

    test('a fraction of its range is the nearest of its speeds', () {
      final fan = manager.entities['fan.bedroom'];
      expect(
        [
          for (final f in [0.0, .1, .3, .5, .6, .9, 1.0]) fanSpeedAt(fan, f),
        ],
        [0, 0, 33, 66, 66, 100, 100],
      );
    });

    test('a speed is refused by a fan that has none, so it is turned on', () {
      expect(
        fanSpeedAction(manager.entities['fan.attic']!, 100),
        allOf(
          containsPair('perform_action', 'fan.turn_on'),
          isNot(contains('data')),
        ),
      );
      expect(fanSpeedAction(manager.entities['fan.bedroom']!, 66), {
        'action': 'perform-action',
        'perform_action': 'fan.set_percentage',
        'target': {'entity_id': 'fan.bedroom'},
        'data': {'percentage': 66},
      });
    });

    test('a card follows its light too and opens more info on a tap', () {
      final card = DashboardCard.fromJson(const {
        'type': 'fan',
        'entity': 'fan.bedroom',
        'light_entity': 'light.bedroom',
      }, 'a');
      expect(card.entityIds, {'fan.bedroom', 'light.bedroom'});
      expect(defaultTapKind('fan', 'fan.bedroom'), 'more-info');
      // A tile of a fan toggles it, as before.
      expect(defaultTapKind('tile', 'fan.bedroom'), 'toggle');
      (int?, int?) size(String? layout) {
        final g = DashboardCard.fromJson({
          'type': 'fan',
          'entity': 'fan.a',
          'layout': ?layout,
        }, 'a').grid;
        return (g.columns, g.rows);
      }

      expect(size(null).$1, 12);
      expect(size('compact').$1, 12);
      expect(size('vertical').$1, 6);
      expect(size('ring').$1, 6);
    });
  });

  group('the card', () {
    testWidgets('runs each control of the fan', (tester) async {
      await pumpCard(tester, {'entity': 'fan.tower'});
      expect(find.text('Tower fan'), findsOneWidget);
      expect(find.textContaining('40%'), findsOneWidget);
      expect(button(tester, 'fan-oscillate').on, isTrue);
      expect(button(tester, 'fan-direction').on, isTrue);
      await tester.tap(key('fan-oscillate'));
      await tester.tap(key('fan-direction'));
      await tester.tap(key('fan-power'));
      expect(socket.calls, [
        'fan.oscillate fan.tower {oscillating: false}',
        'fan.set_direction fan.tower {direction: forward}',
        'fan.turn_off fan.tower',
      ]);
      // Another preset mode, from the list.
      await tester.tap(key('fan-preset-modes'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(RegExp('^[Ss]leep')).last);
      await tester.pumpAndSettle();
      expect(
        socket.calls.last,
        'fan.set_preset_mode fan.tower {preset_mode: sleep}',
      );
      // Ten speeds are a bar.
      final bar = tester.getRect(find.byType(FeatureSlider));
      await tester.tapAt(Offset(bar.left + bar.width * .71, bar.center.dy));
      expect(
        socket.calls.last,
        'fan.set_percentage fan.tower {percentage: 70}',
      );
      // What it says and does the other way around.
      change(
        'fan.tower',
        state: 'off',
        attributes: {'oscillating': false, 'direction': 'forward'},
      );
      await tester.pump();
      socket.calls.clear();
      expect(button(tester, 'fan-oscillate').on, isFalse);
      await tester.tap(key('fan-oscillate'));
      await tester.tap(key('fan-direction'));
      await tester.tap(key('fan-power'));
      expect(socket.calls, [
        'fan.oscillate fan.tower {oscillating: true}',
        'fan.set_direction fan.tower {direction: reverse}',
        'fan.turn_on fan.tower',
      ]);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows only what the fan supports and the card asks for', (
      tester,
    ) async {
      await pumpCard(tester, {'entity': 'fan.bedroom'});
      expect(key('fan-speed-66'), findsOneWidget);
      expect(key('fan-oscillate'), findsNothing);
      expect(key('fan-preset-modes'), findsNothing);
      expect(key('fan-direction'), findsOneWidget);
      // Beside the name, with no preset modes to stand beside.
      expect(
        tester.getCenter(key('fan-direction')).dy,
        tester.getCenter(key('fan-power')).dy,
      );
      // Too narrow for that, in a row under the speed.
      await pumpCard(tester, {'entity': 'fan.bedroom'}, width: 180);
      expect(
        tester.getCenter(key('fan-direction')).dy,
        greaterThan(tester.getCenter(key('fan-speed-66')).dy),
      );
      await pumpCard(tester, {'entity': 'fan.attic'});
      expect(find.byType(ModeButton), findsOneWidget);
      expect(button(tester, 'fan-power').on, isFalse);
      await pumpCard(tester, {
        'entity': 'fan.tower',
        'controls': ['oscillate'],
      });
      expect(find.byType(ModeButton), findsOneWidget);
      expect(find.byType(FeatureSlider), findsNothing);
      await pumpCard(tester, {'entity': 'fan.tower', 'controls': const []});
      expect(find.byType(ModeButton), findsNothing);
      expect(key('fan-preset-modes'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('its off button is muted, as the one of a thermostat', (
      tester,
    ) async {
      change('fan.bedroom', state: 'off');
      await pumpCard(tester, {'entity': 'fan.bedroom'});
      final theme = DashboardTheme.of(tester.element(find.byType(FanCard)));
      expect(button(tester, 'fan-speed-0').on, isTrue);
      expect(button(tester, 'fan-speed-0').color, theme.muted);
      expect(
        button(tester, 'fan-speed-66').color,
        theme.domainColor(manager.entities['fan.bedroom']),
      );
    });

    testWidgets('a purifier on auto has no speed picked', (tester) async {
      await pumpCard(tester, {'entity': 'fan.purifier'});
      for (final p in [0, 25, 50, 75, 100]) {
        expect(button(tester, 'fan-speed-$p').on, isFalse, reason: '$p');
      }
      expect(find.textContaining('%'), findsNothing);
      // With no mode on, the list says what it picks.
      change(
        'fan.purifier',
        attributes: {'preset_mode': null, 'percentage': 50},
      );
      await tester.pump();
      expect(find.text('Preset mode'), findsOneWidget);
      expect(button(tester, 'fan-speed-50').on, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('its light turns on and dims beside the fan', (tester) async {
      await pumpCard(tester, {
        'entity': 'fan.bedroom',
        'light_entity': 'light.bedroom',
      });
      expect(button(tester, 'fan-light').on, isTrue);
      await tester.tap(key('fan-light'));
      expect(socket.calls.single, contains('light.bedroom'));
      final bar = tester.getRect(find.byType(BrightnessFeature));
      await tester.tapAt(bar.center);
      expect(socket.calls.last, startsWith('light.turn_on light.bedroom {'));
      // A light that does not dim is a button across the card.
      await pumpCard(tester, {
        'entity': 'fan.bedroom',
        'light_entity': 'light.plain',
      });
      expect(find.byType(BrightnessFeature), findsNothing);
      expect(button(tester, 'fan-light').on, isFalse);
      expect(tester.getSize(key('fan-light')).width, greaterThan(300));
      // One Home Assistant does not have cannot be tapped.
      await pumpCard(tester, {
        'entity': 'fan.bedroom',
        'light_entity': 'light.missing',
      });
      expect(button(tester, 'fan-light').onTap, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a fan that is unavailable takes no tap', (tester) async {
      for (final layout in fanLayouts) {
        for (final entity in ['fan.gone', 'fan.missing', null]) {
          await pumpCard(tester, {'entity': ?entity, 'layout': layout});
          expect(button(tester, 'fan-power').onTap, isNull, reason: layout);
          await tester.tap(key('fan-power'));
          if (layout == 'ring') {
            await tester.tapAt(
              tester.getRect(key('fan-ring')).topCenter + const Offset(0, 8),
            );
          }
          await tester.pump();
        }
      }
      expect(socket.calls, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a compact card keeps the name beside its controls', (
      tester,
    ) async {
      final config = {
        'entity': 'fan.bedroom',
        'layout': 'compact',
        'light_entity': 'light.bedroom',
      };
      await pumpCard(tester, config, width: 480);
      expect(key('fan-speed-66'), findsOneWidget);
      expect(key('fan-direction'), findsNothing);
      expect(key('fan-light'), findsOneWidget);
      // Narrower, the speeds are a bar with the same speeds.
      await pumpCard(tester, config, width: 330);
      expect(key('fan-speed-66'), findsNothing);
      final bar = tester.getRect(find.byType(FeatureSlider));
      await tester.tapAt(Offset(bar.left + 6, bar.center.dy));
      expect(socket.calls.last, 'fan.turn_off fan.bedroom');
      await tester.tapAt(Offset(bar.left + bar.width * .4, bar.center.dy));
      expect(
        socket.calls.last,
        'fan.set_percentage fan.bedroom {percentage: 33}',
      );
      // On half a section the power button is what stays.
      await pumpCard(tester, config, width: 170);
      expect(find.byType(FeatureSlider), findsNothing);
      expect(key('fan-power'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the ring stops at the speeds of the fan', (tester) async {
      await pumpCard(tester, {
        'entity': 'fan.bedroom',
        'layout': 'ring',
      }, width: 220);
      expect(find.text('66%'), findsOneWidget);
      // The state stands under the name, since the ring says the speed.
      expect(find.textContaining('On'), findsOneWidget);
      final ring = tester.getRect(key('fan-ring'));
      // The dial opens at the bottom: a point at [fraction] of its sweep.
      Offset at(double fraction) {
        final r = ring.width / 2 - 8;
        for (var a = 0.0; a < 2 * math.pi; a += .01) {
          final p = Offset(math.cos(a), math.sin(a)) * r;
          if ((dialFraction(ring.size.center(Offset.zero) + p, ring.size) -
                      fraction)
                  .abs() <
              .01) {
            return ring.center + p;
          }
        }
        fail('no such point');
      }

      final drag = await tester.startGesture(at(.4));
      await tester.pump();
      expect(find.text('33%'), findsOneWidget);
      await drag.moveTo(at(.95));
      await tester.pump();
      expect(find.text('100%'), findsOneWidget);
      // One call, when the finger lifts.
      expect(socket.calls, isEmpty);
      await drag.up();
      await tester.pump();
      expect(socket.calls, [
        'fan.set_percentage fan.bedroom {percentage: 100}',
      ]);
      // It stays there until the fan reports it.
      expect(find.text('100%'), findsOneWidget);
      change('fan.bedroom', attributes: {'percentage': 100});
      await tester.pumpAndSettle();
      expect(find.text('100%'), findsOneWidget);
      // A fan with no speed, and a card without it, has a ring that stays.
      socket.calls.clear();
      for (final config in [
        {'entity': 'fan.attic'},
        {
          'entity': 'fan.bedroom',
          'controls': ['power'],
        },
      ]) {
        await pumpCard(tester, {...config, 'layout': 'ring'}, width: 220);
        final still = await tester.startGesture(at(.4));
        await still.moveTo(at(.95));
        await still.up();
        await tester.pump();
      }
      expect(socket.calls, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('the ring has the colors of a Thermostat card', (tester) async {
      for (final skin in _skins) {
        for (final brightness in Brightness.values) {
          for (final (fan, climate) in [('on', 'cool'), ('off', 'off')]) {
            change('fan.bedroom', state: fan);
            manager.entities.applyCompressed({
              'a': {
                'climate.a': {
                  's': climate,
                  'a': {'temperature': 21, 'min_temp': 7, 'max_temp': 35},
                },
              },
            });
            Future<DialPainter> dial(Map<String, Object?> config) async {
              await pumpCard(
                tester,
                config,
                width: 260,
                height: 300,
                skin: skin,
                brightness: brightness,
              );
              return tester
                  .widgetList<CustomPaint>(find.byType(CustomPaint))
                  .map((p) => p.painter)
                  .whereType<DialPainter>()
                  .single;
            }

            final ring = await dial({
              'entity': 'fan.bedroom',
              'layout': 'ring',
            });
            final climateRing = await dial({
              'type': 'thermostat',
              'entity': 'climate.a',
            });
            final reason = '$skin $brightness $fan';
            expect(ring.color, climateRing.color, reason: reason);
            expect(ring.track, climateRing.track, reason: reason);
          }
        }
      }
    });

    testWidgets('the icon turns only while the fan runs', (tester) async {
      Finder turning() => find.descendant(
        of: find.byType(FanCard),
        matching: find.byType(RotationTransition),
      );
      for (final layout in fanLayouts) {
        final config = {
          'entity': 'fan.bedroom',
          'layout': layout,
          'icon_animation': true,
        };
        change('fan.bedroom', state: 'on');
        await pumpCard(tester, config);
        expect(turning(), findsOneWidget, reason: layout);
        expect(tester.hasRunningAnimations, isTrue, reason: layout);
        // Off, it stands still.
        change('fan.bedroom', state: 'off');
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(turning(), findsNothing, reason: layout);
        expect(tester.hasRunningAnimations, isFalse, reason: layout);
        change('fan.bedroom', state: 'on');
        await tester.pump();
        expect(turning(), findsOneWidget, reason: layout);
        // Still in the remote admin's editor, and unless turned on.
        await pumpCard(tester, config, preview: true);
        expect(turning(), findsNothing, reason: layout);
        await pumpCard(tester, {...config, 'icon_animation': false});
        expect(turning(), findsNothing, reason: layout);
      }
    });

    testWidgets('the second line says the state, the time or nothing', (
      tester,
    ) async {
      await pumpCard(tester, {'entity': 'fan.bedroom'});
      expect(find.text('66%'), findsOneWidget);
      await pumpCard(tester, {
        'entity': 'fan.bedroom',
        'secondary_info': 'none',
        'name': 'Breeze',
      });
      expect(find.text('66%'), findsNothing);
      expect(find.text('Breeze'), findsOneWidget);
      change('fan.bedroom', state: 'off');
      await pumpCard(tester, {'entity': 'fan.bedroom'});
      expect(find.text('Off'), findsOneWidget);
    });

    for (final skin in _skins) {
      testWidgets('fits at every size in $skin', (tester) async {
        for (final brightness in Brightness.values) {
          for (final layout in fanLayouts) {
            for (final entity in ['fan.tower', 'fan.bedroom', 'fan.attic']) {
              for (final width in [110.0, 150.0, 190.0, 260.0, 400.0]) {
                for (final height in [null, 56.0, 120.0, 220.0, 420.0]) {
                  final compact = width < 200;
                  await pumpCard(
                    tester,
                    {
                      'entity': entity,
                      'layout': layout,
                      'light_entity': 'light.bedroom',
                    },
                    width: width,
                    height: height,
                    brightness: brightness,
                    skin: skin,
                    screen: compact ? ScreenClass.compact : ScreenClass.regular,
                    textScale: width == 260 ? 1.4 : 1,
                  );
                  expect(
                    tester.takeException(),
                    isNull,
                    reason: '$layout $entity $width x $height $brightness',
                  );
                }
              }
            }
          }
        }
      });
    }
  });

  group('the other cards', () {
    testWidgets('a tile has its preset modes, oscillation and direction', (
      tester,
    ) async {
      await pumpCard(tester, {
        'type': 'tile',
        'entity': 'fan.tower',
        'features': [
          {
            'type': 'fan-preset-modes',
            'style': 'icons',
            'preset_modes': ['auto', 'breeze'],
          },
          {'type': 'fan-oscillate'},
          {'type': 'fan-direction'},
        ],
      }, height: 260);
      expect(button(tester, 'fan-preset-breeze').on, isTrue);
      expect(button(tester, 'fan-preset-auto').on, isFalse);
      expect(key('fan-preset-sleep'), findsNothing);
      expect(button(tester, 'fan-oscillating-true').on, isTrue);
      expect(button(tester, 'fan-oscillating-false').on, isFalse);
      expect(button(tester, 'fan-direction-reverse').on, isTrue);
      for (final name in [
        'fan-preset-auto',
        'fan-oscillating-false',
        'fan-direction-forward',
      ]) {
        await tester.tap(key(name));
      }
      expect(socket.calls, [
        'fan.set_preset_mode fan.tower {preset_mode: auto}',
        'fan.oscillate fan.tower {oscillating: false}',
        'fan.set_direction fan.tower {direction: forward}',
      ]);
      // A dropdown unless set to buttons.
      await pumpCard(tester, {
        'type': 'tile',
        'entity': 'fan.tower',
        'features': [
          {'type': 'fan-preset-modes'},
        ],
      }, height: 120);
      expect(key('fan-preset-modes'), findsOneWidget);
      expect(find.byType(ModeButton), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tile of a fan with no speed turns it on', (tester) async {
      await pumpCard(tester, {
        'type': 'tile',
        'entity': 'fan.attic',
        'features': [
          {'type': 'fan-speed'},
        ],
      }, height: 120);
      await tester.tap(key('fan-speed-100'));
      expect(socket.calls, ['fan.turn_on fan.attic']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tile and a pill say the speed the fan runs at', (
      tester,
    ) async {
      for (final type in ['tile', 'pill']) {
        change('fan.bedroom', state: 'on');
        await pumpCard(tester, {
          'type': type,
          'entity': 'fan.bedroom',
        }, height: 60);
        expect(find.text('66%'), findsOneWidget, reason: type);
        change('fan.bedroom', state: 'off');
        await tester.pump();
        expect(find.text('66%'), findsNothing, reason: type);
        // On auto it has none to say.
        await pumpCard(tester, {
          'type': type,
          'entity': 'fan.purifier',
        }, height: 60);
        expect(find.text('On'), findsOneWidget, reason: type);
      }
    });

    test('a pill sets one of the speeds of the fan', () {
      final level = PillLevel.of(manager.entities['fan.bedroom'], const {});
      Object? sent(double f) =>
          (level.actionFor(f)!['data'] as Map?)?['percentage'];
      expect([sent(.35), sent(.6), sent(1)], [33, 66, 100]);
      expect(level.actionFor(0)!['perform_action'], 'fan.turn_off');
      expect(
        PillLevel.of(
          manager.entities['fan.attic'],
          const {},
        ).actionFor(1)!['perform_action'],
        'fan.turn_on',
      );
    });
  });

  group('more info', () {
    Future<void> open(WidgetTester tester, String id) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Builder(
            builder: (context) => Material(
              child: MoreInfoDialog(
                key: UniqueKey(),
                manager: manager,
                entityId: id,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('has every control the fan supports', (tester) async {
      await open(tester, 'fan.tower');
      await tester.tap(find.bySemanticsLabel(RegExp('^Oscillating')));
      await tester.tap(find.bySemanticsLabel(RegExp('^Direction')));
      expect(socket.calls, [
        'fan.oscillate fan.tower {oscillating: false}',
        'fan.set_direction fan.tower {direction: forward}',
      ]);
      expect(find.text('Preset mode'), findsOneWidget);
      await tester.tap(key('fan-preset-modes'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(RegExp('^[Aa]uto')).last);
      await tester.pumpAndSettle();
      expect(
        socket.calls.last,
        'fan.set_preset_mode fan.tower {preset_mode: auto}',
      );
      // A fan without them has its speed and its power alone.
      await open(tester, 'fan.bedroom');
      expect(find.bySemanticsLabel(RegExp('^Oscillating')), findsNothing);
      expect(key('fan-preset-modes'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('^Direction')), findsOneWidget);
      await open(tester, 'fan.attic');
      expect(find.bySemanticsLabel(RegExp('^Direction')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
