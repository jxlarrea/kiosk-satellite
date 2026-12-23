import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/managers/native_dashboards/plugin_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/theme.dart';

class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async => null;
}

const _tunable = ['color_temp', 'hs'];

/// The state of a Tile's and a Button's light (#2118).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late NativeDashboardManager manager;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('light-state-test-');
    final log = Logger();
    manager = NativeDashboardManager(
      EventBus(),
      CommandRegistry(log),
      log,
      baseUrl: () => '',
      token: () => '',
      language: () => 'en',
      directory: () async => dir,
      socket: _FakeSocket(log),
    );
    await manager.init();
  });

  tearDownAll(() async {
    manager.dispose();
    await dir.delete(recursive: true);
  });

  setUp(() {
    Map<String, Object?> light(String state, Map<String, Object?> a) => {
      's': state,
      'a': a,
    };
    manager.entities.applyCompressed({
      'a': {
        'light.warm': light('on', {
          'supported_color_modes': _tunable,
          'color_mode': 'color_temp',
          'color_temp_kelvin': 2703,
          'brightness': 51,
        }),
        'light.red': light('on', {
          'supported_color_modes': _tunable,
          'color_mode': 'hs',
          'color_temp_kelvin': null,
          'brightness': 51,
        }),
        'light.off': light('off', {
          'supported_color_modes': _tunable,
          'color_mode': null,
          'brightness': null,
        }),
        'light.dims': light('on', {
          'supported_color_modes': ['brightness'],
          'color_mode': 'brightness',
          'brightness': 128,
        }),
        'light.plain': light('on', {
          'supported_color_modes': ['onoff'],
          'color_mode': 'onoff',
        }),
        'light.gone': light('unavailable', {}),
        'sensor.a': light('21', {'unit_of_measurement': '°C'}),
      },
    });
  });

  tearDown(() => dashboardPluginCards.replaceAll(const {}));

  Future<void> pumpCard(
    WidgetTester tester,
    Map<String, Object?> config, {
    String skin = 'default',
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Builder(
          builder: (context) => Center(
            child: SizedBox(
              width: 400,
              height: 160,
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
        ),
      ),
    );
    await tester.pump();
  }

  const wanted = [
    // The brightness until something else is picked.
    ('light.warm', null, '20%'),
    ('light.warm', 'brightness', '20%'),
    ('light.warm', 'state', 'On'),
    ('light.warm', 'color_temp_kelvin', '2703 K'),
    // A light that shows a color has no color temperature.
    ('light.red', 'color_temp_kelvin', '20%'),
    ('light.off', null, 'Off'),
    ('light.off', 'state', 'Off'),
    ('light.off', 'color_temp_kelvin', 'Off'),
    ('light.plain', null, 'On'),
    ('light.plain', 'color_temp_kelvin', 'On'),
    ('light.gone', 'color_temp_kelvin', 'Unavailable'),
    // Any other entity shows what it always has.
    ('sensor.a', 'state', '21 °C'),
  ];

  for (final type in ['tile', 'button']) {
    testWidgets('a $type shows the picked state of its light', (tester) async {
      for (final (entity, content, text) in wanted) {
        await pumpCard(tester, {
          'type': type,
          'entity': entity,
          'name': 'Worktop',
          'show_state': ?(type == 'button' ? true : null),
          'state_content': ?content,
        });
        expect(find.text(text), findsOneWidget, reason: '$entity $content');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a $type shows it in every skin and layout', (tester) async {
      for (final skin in ['default', 'glass', 'notebook', 'wood', 'linen']) {
        for (final layout in [null, 'square']) {
          await pumpCard(tester, {
            'type': type,
            'entity': 'light.warm',
            'name': 'Worktop',
            'layout': ?layout,
            'show_state': ?(type == 'button' ? true : null),
            'state_content': 'state',
          }, skin: skin);
          expect(find.text('On'), findsOneWidget, reason: '$skin $layout');
          expect(find.text('20%'), findsNothing, reason: '$skin $layout');
        }
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the state follows the light', (tester) async {
    await pumpCard(tester, {
      'type': 'tile',
      'entity': 'light.warm',
      'state_content': 'state',
    });
    expect(find.text('On'), findsOneWidget);
    manager.entities.applyCompressed({
      'c': {
        'light.warm': {
          '+': {'s': 'off'},
        },
      },
    });
    await tester.pump();
    await tester.pump();
    expect(find.text('Off'), findsOneWidget);
  });

  testWidgets('a template reads the picked state', (tester) async {
    dashboardPluginCards.replaceAll({
      'plugin:test-light/card': PluginCard(
        type: 'plugin:test-light/card',
        name: 'Test Light',
        settings: const [],
        template: const {'type': 'text', 'text': '=card.state'},
        asset: (name) => name,
      ),
    });
    for (final (content, text) in [(null, '20%'), ('state', 'On')]) {
      await pumpCard(tester, {
        'type': 'plugin:test-light/card',
        'entity': 'light.warm',
        'state_content': ?content,
      });
      expect(find.text(text), findsOneWidget);
    }
  });

  group('settings', () {
    late BuildContext context;

    Future<void> ready(WidgetTester tester) => tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );

    SettingRow? lightState(Map<String, Object?> card) => cardSettings(
      context,
      card,
      h24: false,
      manager: manager,
    ).expand((g) => g.rows).where((r) => r.id == 'light_state').firstOrNull;

    List<String> choices(SettingRow? row) => [
      for (final (id, _) in row!.options) id,
    ];

    testWidgets('store the choice, the brightness as no key', (tester) async {
      await ready(tester);
      for (final card in <Map<String, Object?>>[
        {'type': 'tile', 'entity': 'light.warm'},
        {'type': 'button', 'entity': 'light.warm', 'show_state': true},
      ]) {
        final row = lightState(card)!;
        expect(row.value, 'brightness');
        expect(choices(row), ['brightness', 'state', 'color_temp_kelvin']);
        final next = row.apply!('state');
        expect(next['state_content'], 'state');
        expect(lightState(next)!.value, 'state');
        expect(
          lightState(next)!.apply!('brightness').containsKey('state_content'),
          isFalse,
        );
      }
    });

    testWidgets('offer what the light supports', (tester) async {
      await ready(tester);
      Map<String, Object?> tile(String id, [String? content]) => {
        'type': 'tile',
        'entity': id,
        'state_content': ?content,
      };
      expect(choices(lightState(tile('light.dims'))), ['brightness', 'state']);
      // Off, it still says what it supports. Out of reach, it does not.
      expect(choices(lightState(tile('light.off'))), hasLength(3));
      expect(choices(lightState(tile('light.gone'))), hasLength(3));
      expect(choices(lightState(tile('light.unknown'))), hasLength(3));
      // On and off is all it has, so there is nothing to pick until a card
      // written by hand picked something.
      expect(lightState(tile('light.plain')), isNull);
      expect(lightState(tile('light.plain', 'state')), isNotNull);
      expect(lightState(tile('sensor.a')), isNull);
    });

    testWidgets('leave it out while the card shows no state', (tester) async {
      await ready(tester);
      for (final card in <Map<String, Object?>>[
        {'type': 'tile', 'entity': 'light.warm', 'hide_state': true},
        for (final content in ['last_changed', 'entities'])
          {'type': 'tile', 'entity': 'light.warm', 'state_content': content},
        {'type': 'button', 'entity': 'light.warm'},
        {'type': 'pill', 'entity': 'light.warm', 'show_state': true},
      ]) {
        expect(lightState(card), isNull, reason: '$card');
      }
    });
  });
}
