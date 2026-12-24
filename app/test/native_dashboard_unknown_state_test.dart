import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/entity_store.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/confirm_dialog.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dial_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/more_info.dart';
import 'package:kiosk_satellite/ui/theme.dart';

const _skins = ['default', 'glass', 'notebook', 'wood', 'linen'];

/// Entities whose state is `unknown` in Home Assistant and that still take
/// a tap: a select with none of its options picked, such as a WLED light's
/// preset, and a scene that never ran.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  EntityState entity(String id, String state) {
    final store = EntityStore()
      ..applyCompressed({
        'a': {
          id: {'s': state, 'a': <String, Object?>{}},
        },
      });
    return store[id]!;
  }

  test('a select and a scene with no state are in reach', () {
    for (final id in ['select.preset', 'input_select.mode', 'scene.read']) {
      expect(entity(id, 'unknown').unavailable, isFalse, reason: id);
      expect(entity(id, 'unavailable').unavailable, isTrue, reason: id);
    }
    // Any other entity with no state stays out of reach.
    for (final id in ['sensor.a', 'light.a', 'switch.a', 'script.a']) {
      expect(entity(id, 'unknown').unavailable, isTrue, reason: id);
    }
  });

  test('a select with no state has no option picked', () {
    expect(entity('select.preset', 'Rainbow').pickedOption, 'Rainbow');
    expect(entity('select.preset', 'unknown').pickedOption, isNull);
    expect(entity('select.preset', 'unavailable').pickedOption, isNull);
  });

  group('on a card', () {
    late Directory dir;
    late NativeDashboardManager manager;
    late _Socket socket;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('dashboard-unknown');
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
            'a': {'friendly_name': 'Picked', ...options},
          },
          'select.gone': {
            's': 'unavailable',
            'a': {'friendly_name': 'Gone', ...options},
          },
          'scene.never': {
            's': 'unknown',
            'a': {'friendly_name': 'Never ran'},
          },
          'scene.gone': {
            's': 'unavailable',
            'a': {'friendly_name': 'Deleted'},
          },
          'light.strip': {
            's': 'on',
            'a': {
              'friendly_name': 'Strip',
              'brightness': 128,
              'supported_color_modes': ['brightness'],
            },
          },
        },
      });
    });

    tearDown(() async {
      await dir.delete(recursive: true);
    });

    Future<void> pump(
      WidgetTester tester,
      Map<String, Object?> config, {
      String skin = 'default',
      Brightness brightness = Brightness.light,
    }) async {
      manager.themeId.value = skin;
      manager.closeMoreInfo();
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
                      width: 420,
                      height: 240,
                      child: DashboardCardView(
                        card: DashboardCard.fromJson(config, 'card'),
                        scope: CardScope(
                          manager,
                          DashboardTheme.of(context, id: skin),
                          DashboardMetrics.of(ScreenClass.regular),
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

    Map<String, Object?> tile(String id) => {
      'type': 'tile',
      'entity': id,
      'features': [
        {'type': 'select-options'},
      ],
    };

    for (final skin in _skins) {
      for (final brightness in Brightness.values) {
        final look = '$skin ${brightness.name}';

        testWidgets('a tile picks an option of a select with none, $look', (
          tester,
        ) async {
          await pump(
            tester,
            tile('select.preset'),
            skin: skin,
            brightness: brightness,
          );
          // The card is whole, with Home Assistant's word for the state
          // and an empty dropdown.
          expect(find.text('Unknown'), findsOneWidget);
          expect(find.text('unknown'), findsNothing);
          expect(
            find.byWidgetPredicate((w) => w is Opacity && w.opacity == .5),
            findsNothing,
          );
          final dropdown = tester.widget<ModeDropdown>(
            find.byType(ModeDropdown),
          );
          expect(dropdown.enabled, isTrue);
          expect(dropdown.current, isNull);
          await tester.tap(find.byType(ModeDropdown));
          await settle(tester);
          await tester.tap(find.text('Movie night'));
          await settle(tester);
          expect(socket.calls, [
            'select.select_option select.preset {option: Movie night}',
          ]);
          expect(tester.takeException(), isNull);
        });

        testWidgets('a row picks an option of a select with none, $look', (
          tester,
        ) async {
          await pump(
            tester,
            {
              'type': 'entities',
              'entities': ['select.preset', 'select.picked'],
            },
            skin: skin,
            brightness: brightness,
          );
          expect(find.text('Unknown'), findsOneWidget);
          expect(find.text('Reading'), findsOneWidget);
          await tester.tap(find.text('Unknown'));
          await settle(tester);
          await tester.tap(find.text('Rainbow'));
          await settle(tester);
          expect(socket.calls, [
            'select.select_option select.preset {option: Rainbow}',
          ]);
          expect(tester.takeException(), isNull);
        });

        testWidgets('a chip runs a scene that never ran, $look', (
          tester,
        ) async {
          await pump(
            tester,
            {
              'type': 'light',
              'entity': 'light.strip',
              'scenes': [
                {'entity': 'scene.never', 'name': 'Never'},
                {'entity': 'scene.gone', 'name': 'Gone'},
              ],
            },
            skin: skin,
            brightness: brightness,
          );
          await tester.tap(find.text('Never'));
          // One Home Assistant no longer has runs nothing.
          await tester.tap(find.text('Gone'));
          await settle(tester);
          expect(socket.calls, ['scene.turn_on scene.never {}']);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('more info picks an option of a select with none', (
      tester,
    ) async {
      await pump(tester, tile('select.preset'));
      manager.showMoreInfo('select.preset');
      await settle(tester);
      // No option is checked.
      expect(find.byIcon(Icons.check), findsNothing);
      await tester.tap(find.text('Reading'));
      await settle(tester);
      expect(socket.calls, [
        'select.select_option select.preset {option: Reading}',
      ]);
    });

    testWidgets('a select Home Assistant cannot reach opens no list', (
      tester,
    ) async {
      await pump(tester, tile('select.gone'));
      expect(
        tester.widget<ModeDropdown>(find.byType(ModeDropdown)).enabled,
        isFalse,
      );
      await tester.tap(find.byType(ModeDropdown));
      await settle(tester);
      expect(find.text('Rainbow'), findsNothing);
      await pump(tester, {
        'type': 'entities',
        'entities': ['select.gone'],
      });
      expect(find.text('Unavailable'), findsOneWidget);
      await tester.tap(find.text('Unavailable'));
      await settle(tester);
      expect(find.text('Rainbow'), findsNothing);
      manager.showMoreInfo('select.gone');
      await settle(tester);
      await tester.tap(find.text('Rainbow'));
      await settle(tester);
      expect(socket.calls, isEmpty);
    });

    testWidgets('a picked option shows and is checked in the list', (
      tester,
    ) async {
      await pump(tester, tile('select.picked'));
      expect(
        tester.widget<ModeDropdown>(find.byType(ModeDropdown)).current,
        'Reading',
      );
      await tester.tap(find.byType(ModeDropdown));
      await settle(tester);
      // The option now picks nothing again.
      await tester.tap(find.text('Reading').last);
      await settle(tester);
      expect(socket.calls, isEmpty);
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
