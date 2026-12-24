import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_fields.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/confirm_dialog.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/more_info.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// The seconds a light takes to change from a native dashboard (#2123):
/// 2 on every call to a light, a card's own `transition` in its place and
/// none with `transition: 0`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a card transition is a number of seconds from 0 up', () {
    expect(lightTransitionOf(null), isNull);
    expect(lightTransitionOf('2'), isNull);
    expect(lightTransitionOf(-1), isNull);
    expect(lightTransitionOf(double.nan), isNull);
    expect(lightTransitionOf(double.infinity), isNull);
    expect(lightTransitionOf(0), 0);
    expect(lightTransitionOf(.5), .5);
    expect(lightTransitionOf(5), 5);
    expect(lightTransitionOf(99999), lightTransitionMost);
  });

  test('the data of a light call takes the transition', () {
    expect(withLightTransition(const {}, null), {'transition': 2});
    expect(withLightTransition(const {'brightness_pct': 40}, 5), {
      'brightness_pct': 40,
      'transition': 5,
    });
    expect(withLightTransition(const {}, .5), {'transition': .5});
    // None with 0, so the light changes as it does by itself.
    expect(withLightTransition(const {'brightness_pct': 40}, 0), {
      'brightness_pct': 40,
    });
    // Data that names its own keeps it, 0 too.
    expect(withLightTransition(const {'transition': 9}, 5), {'transition': 9});
    expect(withLightTransition(const {'transition': 0}, null), {
      'transition': 0,
    });
  });

  test('any card takes a transition in its code', () {
    for (final type in ['light', 'tile', 'button', 'entities', 'pill']) {
      expect(fieldsOfCard(type), contains('transition'), reason: type);
    }
    List<String> errors(Object? value) => [
      for (final issue in checkDashboardCode(CodeScope.card, {
        'type': 'light',
        'entity': 'light.desk',
        'transition': value,
      }))
        if (!issue.warning) issue.code,
    ];
    expect(errors(3), isEmpty);
    expect(errors(0), isEmpty);
    expect(errors(.5), isEmpty);
    expect(errors(-1), hasLength(1));
    expect(errors('slow'), hasLength(1));
    expect(errors(lightTransitionMost + 1), hasLength(1));
  });

  group('with a kiosk', () {
    late Directory dir;
    late NativeDashboardManager manager;
    late _Socket socket;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('dashboard-transition');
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
      manager.entities.applyCompressed({
        'a': {
          'light.desk': {
            's': 'on',
            'a': {
              'friendly_name': 'Desk',
              'brightness': 204,
              'supported_color_modes': ['color_temp'],
              'color_mode': 'color_temp',
              'color_temp_kelvin': 3000,
              'min_color_temp_kelvin': 2000,
              'max_color_temp_kelvin': 6500,
            },
          },
          'light.hall': {
            's': 'off',
            'a': {
              'friendly_name': 'Hall',
              'supported_color_modes': ['onoff'],
            },
          },
          'switch.pump': {
            's': 'off',
            'a': {'friendly_name': 'Pump'},
          },
        },
      });
    });

    tearDown(() async {
      await dir.delete(recursive: true);
    });

    test('a toggle on a light is its own, with 2 seconds', () async {
      await manager.runAction(const {'action': 'toggle'}, entity: 'light.desk');
      expect(socket.calls, ['light.toggle light.desk {transition: 2}']);
    });

    test('a toggle takes the transition of its card', () async {
      const toggle = {'action': 'toggle'};
      await manager.runAction(toggle, entity: 'light.desk', transition: 5);
      await manager.runAction(toggle, entity: 'light.desk', transition: .5);
      await manager.runAction(toggle, entity: 'light.desk', transition: 0);
      expect(socket.calls, [
        'light.toggle light.desk {transition: 5}',
        'light.toggle light.desk {transition: 0.5}',
        'light.toggle light.desk {}',
      ]);
    });

    test('a toggle on anything else is as it was', () async {
      const toggle = {'action': 'toggle'};
      await manager.runAction(toggle, entity: 'switch.pump', transition: 5);
      await manager.runAction(toggle, entity: 'scene.read', transition: 5);
      expect(socket.calls, [
        'homeassistant.toggle switch.pump {}',
        'scene.turn_on scene.read {}',
      ]);
    });

    test('a call to a light takes 2 seconds, or its own', () async {
      Future<void> call(
        String service, {
        Map<String, Object?>? data,
        num? transition,
      }) => manager.runAction({
        'action': 'perform-action',
        'perform_action': service,
        'target': {'entity_id': 'light.desk'},
        'data': ?data,
      }, transition: transition);
      await call('light.turn_on', data: {'brightness_pct': 40});
      await call('light.turn_off');
      await call('light.toggle');
      await call('light.turn_on', data: {'brightness_pct': 40}, transition: 7);
      await call('light.turn_off', transition: 0);
      // What the call says itself wins over the card's.
      await call('light.turn_on', data: {'transition': 9}, transition: 7);
      await call('light.turn_on', data: {'transition': 0});
      expect(socket.calls, [
        'light.turn_on light.desk {brightness_pct: 40, transition: 2}',
        'light.turn_off light.desk {transition: 2}',
        'light.toggle light.desk {transition: 2}',
        'light.turn_on light.desk {brightness_pct: 40, transition: 7}',
        'light.turn_off light.desk {}',
        'light.turn_on light.desk {transition: 9}',
        'light.turn_on light.desk {transition: 0}',
      ]);
    });

    test('a call to anything else takes none', () async {
      for (final service in [
        'switch.turn_on',
        'scene.turn_on',
        'homeassistant.toggle',
        'fan.turn_on',
      ]) {
        await manager.runAction({
          'action': 'perform-action',
          'perform_action': service,
          'target': {'entity_id': 'switch.pump'},
        }, transition: 5);
      }
      expect(socket.calls, [
        'switch.turn_on switch.pump {}',
        'scene.turn_on switch.pump {}',
        'homeassistant.toggle switch.pump {}',
        'fan.turn_on switch.pump {}',
      ]);
    });

    test('more info keeps the transition of the card that opened it', () {
      manager.runAction(
        const {'action': 'more-info'},
        entity: 'light.desk',
        transition: 5,
      );
      expect(manager.moreInfo.value, 'light.desk');
      expect(manager.moreInfoTransition, 5);
      // A group's member and the way back keep it.
      manager.showMoreInfoMember('light.hall');
      expect(manager.moreInfoTransition, 5);
      manager.moreInfoBack();
      expect(manager.moreInfoTransition, 5);
      // The next one opened starts over.
      manager.showMoreInfo('light.hall');
      expect(manager.moreInfoTransition, isNull);
    });

    Future<void> pump(
      WidgetTester tester,
      Map<String, Object?> config, {
      Size size = const Size(420, 240),
      num? around,
    }) async {
      manager.closeMoreInfo();
      socket.calls.clear();
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => Stack(
                children: [
                  Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox.fromSize(
                      size: size,
                      child: DashboardCardView(
                        card: DashboardCard.fromJson(config, 'card'),
                        scope: CardScope(
                          manager,
                          DashboardTheme.of(context),
                          DashboardMetrics.of(ScreenClass.regular),
                          transition: around,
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

    final sliders = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.slider == true,
    );

    for (final (transition, fade) in [
      (null, ', transition: 2'),
      (5, ', transition: 5'),
      (0.5, ', transition: 0.5'),
      (0, ''),
    ]) {
      final named = 'transition $transition';
      String data(String own) {
        final all = '$own$fade';
        return '{${all.startsWith(', ') ? all.substring(2) : all}}';
      }

      testWidgets('the Light card fades its light, $named', (tester) async {
        await pump(tester, {
          'type': 'light',
          'entity': 'light.desk',
          'toggle_entity': 'light.hall',
          'transition': ?transition,
        });
        // The slider: half, then off at its start.
        final box = tester.getRect(sliders.first);
        await tester.tapAt(box.center);
        await tester.pump();
        await tester.dragFrom(box.center, Offset(-box.width, 0));
        await tester.pump();
        // The power button and the extra button, a light too.
        await tester.tap(find.bySemanticsLabel('Desk').last);
        await tester.tap(find.bySemanticsLabel('Hall'));
        // Its color temperature.
        await tester.tap(find.bySemanticsLabel('Color temperature'));
        await tester.pump();
        await tester.tapAt(tester.getRect(sliders.first).center);
        await tester.pump();
        expect(socket.calls, [
          'light.turn_on light.desk ${data('brightness_pct: 50')}',
          'light.turn_off light.desk ${data('')}',
          'light.toggle light.desk ${data('')}',
          'light.toggle light.hall ${data('')}',
          'light.turn_on light.desk ${data('color_temp_kelvin: 4250')}',
        ]);
        await tester.pump(const Duration(seconds: 6));
        expect(tester.takeException(), isNull);
      });

      testWidgets('a Tile fades its light, $named', (tester) async {
        await pump(tester, {
          'type': 'tile',
          'entity': 'light.desk',
          'features': [
            {'type': 'toggle'},
            {'type': 'light-brightness'},
            {'type': 'light-color-temp'},
          ],
          'transition': ?transition,
        });
        // A tap on the tile, whose tap layer lies over its name, then each
        // feature.
        await tester.tap(find.text('Desk'), warnIfMissed: false);
        await tester.tap(find.byKey(const ValueKey('toggle-off')));
        await tester.tap(find.byKey(const ValueKey('toggle-on')));
        await tester.tapAt(tester.getRect(sliders.at(0)).center);
        await tester.pump();
        await tester.tapAt(tester.getRect(sliders.at(1)).center);
        await tester.pump();
        expect(socket.calls, [
          'light.toggle light.desk ${data('')}',
          'light.turn_off light.desk ${data('')}',
          'light.turn_on light.desk ${data('')}',
          'light.turn_on light.desk ${data('brightness_pct: 50')}',
          'light.turn_on light.desk ${data('color_temp_kelvin: 4250')}',
        ]);
        await tester.pump(const Duration(seconds: 6));
        expect(tester.takeException(), isNull);
      });

      testWidgets('more info fades the light of its card, $named', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await pump(tester, {
          'type': 'light',
          'entity': 'light.hall',
          'show_slider': false,
          'transition': ?transition,
        });
        // A tap on the name opens more info, with one large toggle for a
        // light that is on or off.
        await tester.tap(find.text('Hall'));
        await tester.pumpAndSettle();
        expect(manager.moreInfo.value, 'light.hall');
        final toggle = tester.getRect(find.bySemanticsLabel('Turn on'));
        await tester.tapAt(toggle.topCenter + const Offset(0, 20));
        expect(socket.calls, ['light.turn_on light.hall ${data('')}']);
        manager.closeMoreInfo();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('an Entities card fades its rows', (tester) async {
      await pump(tester, {
        'type': 'entities',
        'entities': ['light.desk', 'switch.pump'],
        'transition': 3,
      });
      await tester.tap(find.byType(DashboardSwitch).first);
      await tester.tap(find.byType(DashboardSwitch).last);
      expect(socket.calls, [
        'light.toggle light.desk {transition: 3}',
        'homeassistant.toggle switch.pump {}',
      ]);
    });

    testWidgets('a Pill card fades its light', (tester) async {
      await pump(tester, {
        'type': 'pill',
        'entity': 'light.desk',
        'button_type': 'slider',
        'transition': 4,
      }, size: const Size(420, 60));
      final box = tester.getRect(find.byType(DashboardCardView));
      await tester.dragFrom(
        box.centerLeft + const Offset(40, 0),
        const Offset(120, 0),
      );
      await tester.pump();
      expect(socket.calls, hasLength(1));
      expect(socket.calls.single, startsWith('light.turn_on light.desk {'));
      expect(socket.calls.single, endsWith(', transition: 4}'));
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('a card takes the transition of the card that holds it', (
      tester,
    ) async {
      await pump(tester, {
        'type': 'vertical-stack',
        'transition': 6,
        'cards': [
          {'type': 'tile', 'entity': 'light.desk'},
          {'type': 'tile', 'entity': 'light.hall', 'transition': 1},
          {
            'type': 'tile',
            'entity': 'light.hall',
            'name': 'None',
            'transition': 0,
          },
        ],
      }, size: const Size(420, 360));
      await tester.tap(find.text('Desk'), warnIfMissed: false);
      await tester.tap(find.text('Hall'), warnIfMissed: false);
      await tester.tap(find.text('None'), warnIfMissed: false);
      expect(socket.calls, [
        'light.toggle light.desk {transition: 6}',
        'light.toggle light.hall {transition: 1}',
        'light.toggle light.hall {}',
      ]);
    });

    testWidgets('a card with none keeps the one around it', (tester) async {
      await pump(tester, {'type': 'tile', 'entity': 'light.desk'}, around: 8);
      await tester.tap(find.text('Desk'), warnIfMissed: false);
      expect(socket.calls, ['light.toggle light.desk {transition: 8}']);
    });

    testWidgets('the settings have a Transition row for a light', (
      tester,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      SettingRow? row(Map<String, Object?> card, {String? group}) {
        for (final g in cardSettings(context, card, h24: false)) {
          for (final r in g.rows) {
            if (r.id != 'transition') continue;
            if (group != null) expect(g.key, group, reason: '$card');
            return r;
          }
        }
        return null;
      }

      const light = {'type': 'light', 'entity': 'light.desk'};
      final usual = row(light, group: 'controls')!;
      expect(usual.kind, 'step');
      expect(usual.title, 'Transition');
      expect(usual.value, 2);
      expect(usual.shown, '2 s');
      expect(usual.least, 0);
      expect(usual.most, lightTransitionRowMost);
      // The usual 2 seconds write nothing.
      expect(usual.apply!(5), {...light, 'transition': 5});
      expect(usual.apply!(0), {...light, 'transition': 0});
      expect(row({...light, 'transition': 5})!.apply!(2), light);
      expect(row({...light, 'transition': 5})!.shown, '5 s');
      expect(row({...light, 'transition': 0})!.shown, 'Off');
      expect(row({...light, 'transition': 0})!.value, 0);
      // A fraction written in code shows as it is.
      expect(row({...light, 'transition': .5})!.shown, '0.5 s');
      expect(row({...light, 'transition': 'slow'})!.shown, '2 s');
      // A Tile and a Button have it with a light, among their actions.
      for (final type in ['tile', 'button']) {
        expect(
          row({'type': type, 'entity': 'light.desk'}, group: 'actions'),
          isNotNull,
          reason: type,
        );
        expect(row({'type': type, 'entity': 'switch.pump'}), isNull);
        expect(row({'type': type}), isNull);
      }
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
