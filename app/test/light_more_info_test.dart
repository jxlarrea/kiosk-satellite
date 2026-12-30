import 'dart:io';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/entity_store.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/group_members.dart';
import 'package:kiosk_satellite/ui/native_dashboard/light_more_info.dart';
import 'package:kiosk_satellite/ui/native_dashboard/more_info.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// A Home Assistant that answers the entity registry from [entries].
class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  final calls = <String>[];
  final asked = <String>[];
  Set<String> watched = const {};

  /// The registry entries Home Assistant holds, by entity.
  final entries = <String, Map<String, Object?>>{};

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) => watched = ids;

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    asked.add('${message['type']}');
    switch (message['type']) {
      case 'config/entity_registry/get':
        final entry = entries[message['entity_id']];
        return entry == null
            ? {
                'success': false,
                'error': {'code': 'not_found'},
              }
            : {'success': true, 'result': entry};
      case 'config/entity_registry/get_entries':
        return {
          'success': true,
          'result': {
            for (final id in message['entity_ids'] as List) '$id': entries[id],
          },
        };
    }
    return null;
  }

  @override
  int subscribe(
    Map<String, Object?> message,
    void Function(Map) onEvent, {
    void Function(String error)? onError,
  }) => 1;

  @override
  void unsubscribe(int handle) {}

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
}

EntityState _light(Map<String, Object?> attributes, {String state = 'on'}) =>
    EntityState(entityId: 'light.lamp', state: state, attributes: attributes);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('favorite colors', () {
    final both = _light({
      'supported_color_modes': ['color_temp', 'hs'],
      'min_color_temp_kelvin': 2000,
      'max_color_temp_kelvin': 6500,
    });

    test('the ones saved in Home Assistant are used as they are', () {
      final favorites = lightFavoriteColors(both, {
        'options': {
          'light': {
            'favorite_colors': [
              {'color_temp_kelvin': 3000},
              {
                'hs_color': [120, 80],
              },
              {
                'rgb_color': [255, 0, 0],
              },
              {
                'rgbw_color': [0, 0, 255, 64],
              },
              {
                'rgbww_color': [0, 255, 0, 10, 20],
              },
              // Nothing a light takes: left out.
              {'effect': 'rainbow'},
              'red',
            ],
          },
        },
      });
      expect(favorites, [
        {'color_temp_kelvin': 3000},
        {
          'hs_color': [120, 80],
        },
        {
          'rgb_color': [255, 0, 0],
        },
        {
          'rgbw_color': [0, 0, 255, 64],
        },
        {
          'rgbww_color': [0, 255, 0, 10, 20],
        },
      ]);
    });

    test('a light with none saved gets Home Assistant defaults', () {
      // Four whites across its color temperatures, then four colors.
      expect(lightFavoriteColors(both, const {'options': {}}), [
        {'color_temp_kelvin': 2000},
        {'color_temp_kelvin': 3500},
        {'color_temp_kelvin': 5000},
        {'color_temp_kelvin': 6500},
        {
          'rgb_color': [127, 172, 255],
        },
        {
          'rgb_color': [215, 150, 255],
        },
        {
          'rgb_color': [255, 158, 243],
        },
        {
          'rgb_color': [255, 110, 84],
        },
      ]);
      // The same when its registry entry could not be read.
      expect(lightFavoriteColors(both, null), hasLength(8));
      // Color temperatures only: the whites.
      final whites = lightFavoriteColors(
        _light({
          'supported_color_modes': ['color_temp'],
          'min_color_temp_kelvin': 2700,
          'max_color_temp_kelvin': 6500,
        }),
        null,
      );
      expect(whites, [
        {'color_temp_kelvin': 2700},
        {'color_temp_kelvin': 3967},
        {'color_temp_kelvin': 5233},
        {'color_temp_kelvin': 6500},
      ]);
      // Colors only: the whites as colors, from 2000 K to 6500 K.
      final colors = lightFavoriteColors(
        _light({
          'supported_color_modes': ['rgb'],
        }),
        null,
      );
      expect(colors, hasLength(8));
      expect(colors.first, {'rgb_color': kelvinRgb(2000)});
      expect(colors[3], {'rgb_color': kelvinRgb(6500)});
    });

    test('a light with every favorite removed, or no color, has none', () {
      expect(
        lightFavoriteColors(both, {
          'options': {
            'light': {'favorite_colors': <Object?>[]},
          },
        }),
        isEmpty,
      );
      expect(
        lightFavoriteColors(
          _light({
            'supported_color_modes': ['brightness'],
          }),
          null,
        ),
        isEmpty,
      );
    });

    test('each draws in its own color', () {
      expect(
        lightFavoriteSwatch({
          'rgb_color': [255, 110, 84],
        }, both),
        const Color(0xFFFF6E54),
      );
      expect(
        lightFavoriteSwatch({
          'hs_color': [120, 100],
        }, both),
        const Color(0xFF00FF00),
      );
      // White added to every channel, the brightest staying as bright.
      expect(
        lightFavoriteSwatch({
          'rgbw_color': [0, 0, 255, 255],
        }, both),
        const Color(0xFF8080FF),
      );
      expect(
        lightFavoriteSwatch({'color_temp_kelvin': 3000}, both),
        kelvinColor(3000),
      );
      expect(
        lightFavoriteLabel({'color_temp_kelvin': 3000}, both, 'Color'),
        '3000 K',
      );
      expect(
        lightFavoriteLabel(
          {
            'rgb_color': [255, 110, 84],
          },
          both,
          'Color',
        ),
        'Color #FF6E54',
      );
    });

    test('the one the light shows now is known', () {
      final warm = _light({
        'supported_color_modes': ['color_temp', 'hs'],
        'color_mode': 'color_temp',
        // What a light makes of 3000 K, by its own steps.
        'color_temp_kelvin': 3003,
        'rgb_color': [255, 180, 107],
      });
      expect(lightFavoriteIsCurrent({'color_temp_kelvin': 3000}, warm), isTrue);
      expect(
        lightFavoriteIsCurrent({'color_temp_kelvin': 3500}, warm),
        isFalse,
      );
      // A color favorite is not picked by a white of about that color.
      expect(
        lightFavoriteIsCurrent({
          'rgb_color': [255, 180, 107],
        }, warm),
        isFalse,
      );
      final red = _light({
        'supported_color_modes': ['hs'],
        'color_mode': 'hs',
        'hs_color': [9, 67],
        'rgb_color': [255, 112, 86],
      });
      expect(
        lightFavoriteIsCurrent({
          'rgb_color': [255, 110, 84],
        }, red),
        isTrue,
      );
      expect(
        lightFavoriteIsCurrent({
          'rgb_color': [127, 172, 255],
        }, red),
        isFalse,
      );
      expect(
        lightFavoriteIsCurrent({
          'rgb_color': [255, 110, 84],
        }, _light(red.attributes, state: 'off')),
        isFalse,
      );
    });
  });

  group('a group', () {
    test('lists its lights from its state or its registry entry', () {
      final group = _light({
        'entity_id': ['light.a', 'light.b', 'light.lamp', 'light.a', 7],
      });
      // Each once, without the group itself.
      expect(groupMembers(group, null), ['light.a', 'light.b']);
      expect(
        groupMembers(group, {
          'capabilities': {
            'group_entities': ['light.c'],
          },
        }),
        ['light.c'],
      );
      expect(groupMembers(_light(const {}), null), isEmpty);
    });
  });

  test('a light shows its color while it is on and in a color mode', () {
    expect(
      lightHueSaturation(
        _light({
          'color_mode': 'hs',
          'hs_color': [200.5, 40],
        }),
      ),
      (200.5, 40.0),
    );
    expect(
      lightHueSaturation(
        _light({
          'color_mode': 'color_temp',
          'hs_color': [28, 60],
        }),
      ),
      isNull,
    );
    expect(
      lightHueSaturation(
        _light({
          'color_mode': 'hs',
          'hs_color': [200, 40],
        }, state: 'off'),
      ),
      isNull,
    );
  });

  group('the dialog', () {
    late Directory dir;
    late NativeDashboardManager manager;
    late _FakeSocket socket;

    setUpAll(() async {
      final font = FontLoader('Rubik')
        ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
      await font.load();
    });

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('light-more-info');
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

    tearDown(() async {
      await dir.delete(recursive: true);
    });

    Future<void> pumpDialog(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Stack(children: [NativeMoreInfoLayer(manager: manager)]),
        ),
      );
    }

    void seedLamp({Map<String, Object?> more = const {}}) =>
        manager.entities.applyCompressed({
          'a': {
            'light.lamp': {
              's': 'on',
              'a': {
                'friendly_name': 'Lamp',
                'brightness': 204,
                'supported_color_modes': ['color_temp', 'hs'],
                'color_mode': 'color_temp',
                'color_temp_kelvin': 2000,
                'min_color_temp_kelvin': 2000,
                'max_color_temp_kelvin': 6500,
                ...more,
              },
            },
          },
        });

    void seedGroup() => manager.entities.applyCompressed({
      'a': {
        'light.kitchen': {
          's': 'on',
          'a': {
            'friendly_name': 'Kitchen',
            'brightness': 128,
            'supported_color_modes': ['brightness'],
            'color_mode': 'brightness',
            'entity_id': [
              'light.kitchen_a',
              'light.kitchen_b',
              'light.kitchen_c',
            ],
          },
        },
        'light.kitchen_a': {
          's': 'on',
          'a': {
            'friendly_name': 'Counter',
            'brightness': 128,
            'supported_color_modes': ['brightness'],
            'color_mode': 'brightness',
          },
        },
        'light.kitchen_b': {
          's': 'off',
          'a': {
            'friendly_name': 'Pantry',
            'supported_color_modes': ['onoff'],
          },
        },
        'light.kitchen_c': {
          's': 'on',
          'a': {
            'friendly_name': 'Hood',
            'supported_color_modes': ['onoff'],
          },
        },
      },
    });

    final sliders = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.slider == true,
    );

    testWidgets('shows the favorite colors saved in Home Assistant', (
      tester,
    ) async {
      socket.entries['light.lamp'] = {
        'entity_id': 'light.lamp',
        'options': {
          'light': {
            'favorite_colors': [
              {'color_temp_kelvin': 3000},
              {
                'rgb_color': [255, 0, 0],
              },
            ],
          },
        },
      };
      seedLamp();
      await pumpDialog(tester, const Size(1280, 800));
      manager.showMoreInfo('light.lamp');
      await tester.pumpAndSettle();
      // The entry is read once, for the area and the favorites alike.
      expect(
        socket.asked.where((t) => t == 'config/entity_registry/get'),
        hasLength(1),
      );
      expect(find.bySemanticsLabel('3000 K'), findsOneWidget);
      expect(find.bySemanticsLabel('Color #FF0000'), findsOneWidget);
      // None of the defaults.
      expect(find.bySemanticsLabel('6500 K'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Color #FF0000'));
      await tester.tap(find.bySemanticsLabel('3000 K'));
      expect(socket.calls, [
        'light.turn_on light.lamp {rgb_color: [255, 0, 0], transition: 2}',
        'light.turn_on light.lamp {color_temp_kelvin: 3000, transition: 2}',
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows Home Assistant default favorites with none saved', (
      tester,
    ) async {
      // Not in the registry at all, as a light with no unique id.
      seedLamp();
      await pumpDialog(tester, const Size(1280, 800));
      manager.showMoreInfo('light.lamp');
      await tester.pumpAndSettle();
      for (final label in [
        '2000 K',
        '3500 K',
        '5000 K',
        '6500 K',
        'Color #7FACFF',
        'Color #D796FF',
        'Color #FF9EF3',
        'Color #FF6E54',
      ]) {
        expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      }
      // The one the light shows is marked.
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('2000 K'))
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the color button brings up a wheel to pick any color', (
      tester,
    ) async {
      seedLamp();
      await pumpDialog(tester, const Size(1280, 800));
      manager.showMoreInfo('light.lamp');
      await tester.pumpAndSettle();
      expect(find.byType(LightColorWheel), findsNothing);
      await tester.tap(find.bySemanticsLabel('Color'));
      await tester.pumpAndSettle();
      // In the brightness slider's place.
      expect(sliders, findsNothing);
      final box = tester.getRect(find.byType(LightColorWheel));
      expect(box.width, 320);
      expect(box.height, 320);
      // Red is to the right and the middle is white: halfway out is 50%.
      await tester.tapAt(box.center + const Offset(80, 0));
      await tester.pump();
      expect(socket.calls, [
        'light.turn_on light.lamp {hs_color: [0, 50], transition: 2}',
      ]);
      // A drag follows the finger, up and down too, and sends where it
      // ends: straight down from the middle is 90 degrees.
      socket.calls.clear();
      await tester.dragFrom(
        box.center + const Offset(0, 40),
        const Offset(0, 120),
      );
      await tester.pump();
      expect(socket.calls, [
        'light.turn_on light.lamp {hs_color: [90, 100], transition: 2}',
      ]);
      // Brightness comes back with its own button.
      await tester.tap(find.bySemanticsLabel('Brightness'));
      await tester.pumpAndSettle();
      expect(find.byType(LightColorWheel), findsNothing);
      expect(sliders, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the wheel marks the color the light shows', (tester) async {
      seedLamp(
        more: {
          'color_mode': 'hs',
          'hs_color': [180, 50],
        },
      );
      await pumpDialog(tester, const Size(1280, 800));
      manager.showMoreInfo('light.lamp');
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Color'));
      await tester.pumpAndSettle();
      final wheel = find.byType(LightColorWheel);
      final marker = find.descendant(
        of: wheel,
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              (w.decoration as BoxDecoration).shape == BoxShape.circle,
        ),
      );
      // Cyan is to the left, halfway out.
      expect(
        tester.getCenter(marker),
        tester.getCenter(wheel) - const Offset(80, 0),
      );
      // No marker while the light shows a white.
      manager.entities.applyCompressed({
        'c': {
          'light.lamp': {
            '+': {
              'a': {'color_mode': 'color_temp'},
            },
          },
        },
      });
      await tester.pumpAndSettle();
      expect(marker, findsNothing);
    });

    testWidgets('the temperature button brings up a warm to cool slider', (
      tester,
    ) async {
      seedLamp();
      await pumpDialog(tester, const Size(1280, 800));
      manager.showMoreInfo('light.lamp');
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Color temperature'));
      await tester.pumpAndSettle();
      expect(find.text('2000 K', findRichText: true), findsOneWidget);
      final box = tester.getRect(sliders);
      expect(box.height, greaterThan(box.width));
      // Warm is at the top and cool at the bottom.
      await tester.tapAt(box.center);
      await tester.tapAt(box.bottomCenter - const Offset(0, 1));
      await tester.tapAt(box.topCenter + const Offset(0, 1));
      expect(socket.calls, [
        'light.turn_on light.lamp {color_temp_kelvin: 4250, transition: 2}',
        'light.turn_on light.lamp {color_temp_kelvin: 6500, transition: 2}',
        'light.turn_on light.lamp {color_temp_kelvin: 2000, transition: 2}',
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a group lists its lights, each with its own controls', (
      tester,
    ) async {
      // Home Assistant hides the third.
      socket.entries['light.kitchen_c'] = {
        'entity_id': 'light.kitchen_c',
        'hidden_by': 'integration',
      };
      socket.entries['light.kitchen_a'] = {
        'entity_id': 'light.kitchen_a',
        'hidden_by': null,
      };
      seedGroup();
      await pumpDialog(tester, const Size(1280, 800));
      manager.showMoreInfo('light.kitchen');
      await tester.pumpAndSettle();
      expect(find.text('Counter'), findsOneWidget);
      expect(find.text('Pantry'), findsOneWidget);
      expect(find.text('Hood'), findsNothing);
      // Their states stay live while the dialog is up.
      expect(
        socket.watched,
        containsAll(['light.kitchen', 'light.kitchen_a', 'light.kitchen_b']),
      );
      final members = find.byType(LightGroupMembers);
      // A light that dims has its brightness on its row.
      final dimmer = find.descendant(
        of: members,
        matching: find.byType(FeatureSlider),
      );
      expect(dimmer, findsOneWidget);
      await tester.ensureVisible(dimmer);
      final bar = tester.getRect(dimmer);
      await tester.tapAt(bar.centerLeft + Offset(bar.width * .25, 0));
      // One that does not has a switch, and each icon turns its light.
      await tester.tap(
        find.descendant(of: members, matching: find.byType(DashboardSwitch)),
      );
      await tester.tap(
        find.descendant(
          of: members,
          matching: find.bySemanticsLabel('Turn off'),
        ),
      );
      expect(socket.calls, [
        'light.turn_on light.kitchen_a {brightness_pct: 25, transition: 2}',
        'light.turn_on light.kitchen_b {transition: 2}',
        'light.turn_off light.kitchen_a {transition: 2}',
      ]);
      // A tap on a row opens that light's own more info, with a way back.
      expect(find.byType(BackButtonIcon), findsNothing);
      await tester.tap(find.text('Counter'));
      await tester.pumpAndSettle();
      expect(manager.moreInfo.value, 'light.kitchen_a');
      expect(find.byType(LightGroupMembers), findsNothing);
      await tester.tap(find.byType(BackButtonIcon));
      await tester.pumpAndSettle();
      expect(manager.moreInfo.value, 'light.kitchen');
      expect(find.text('Pantry'), findsOneWidget);
      expect(find.byType(BackButtonIcon), findsNothing);
      // Closing a member's dialog closes it all.
      await tester.tap(find.text('Pantry'));
      await tester.pumpAndSettle();
      expect(manager.moreInfoFromGroup, isTrue);
      manager.closeMoreInfo();
      await tester.pumpAndSettle();
      expect(manager.moreInfo.value, isNull);
      expect(manager.moreInfoFromGroup, isFalse);
      expect(socket.watched, isNot(contains('light.kitchen_a')));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Back goes from a member to its group, then closes', (
      tester,
    ) async {
      seedGroup();
      await pumpDialog(tester, const Size(1280, 800));
      manager.showMoreInfo('light.kitchen');
      await tester.pumpAndSettle();
      manager.showMoreInfoMember('light.kitchen_b');
      await tester.pumpAndSettle();
      expect(manager.moreInfoBack(), isTrue);
      expect(manager.moreInfo.value, 'light.kitchen');
      expect(manager.moreInfoBack(), isFalse);
      // A dialog opened by a card starts over, with nothing to go back to.
      manager.showMoreInfoMember('light.kitchen_b');
      manager.showMoreInfo('light.kitchen_a');
      expect(manager.moreInfoFromGroup, isFalse);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    for (final size in const [
      Size(787, 393),
      Size(960, 600),
      Size(390, 844),
      Size(320, 568),
      Size(1280, 800),
    ]) {
      testWidgets('every light control fits at $size', (tester) async {
        seedLamp(
          more: {
            'entity_id': ['light.kitchen_a', 'light.kitchen_b'],
          },
        );
        seedGroup();
        await pumpDialog(tester, size);
        manager.showMoreInfo('light.lamp');
        await tester.pumpAndSettle();
        expect(find.text('Counter'), findsOneWidget);
        for (final control in ['Color', 'Color temperature', 'Brightness']) {
          final button = find.bySemanticsLabel(control).first;
          await tester.ensureVisible(button);
          await tester.pumpAndSettle();
          await tester.tap(button);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$control at $size');
        }
      });
    }
  });
}
