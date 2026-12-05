import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_builder.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/navigation/compass_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/cover_card.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';

/// A card's Kiosk Satellite action, set in its settings and run as a
/// gesture runs it, and the states a visibility condition offers.
void main() {
  late Directory dir;
  late NativeDashboardManager manager;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dashboard-actions');
    final log = Logger();
    manager = NativeDashboardManager(
      EventBus(),
      CommandRegistry(log),
      log,
      baseUrl: () => '',
      token: () => '',
      language: () => 'en',
      directory: () async => dir,
      socket: _QuietSocket(log),
    );
    await manager.init();
  });

  tearDown(() => dir.delete(recursive: true));

  testWidgets('a Kiosk Satellite action is set in the card settings', (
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
    SettingRow row(Map<String, Object?> card, String id) => cardSettings(
      context,
      card,
      h24: false,
    ).expand((g) => g.rows).firstWhere((r) => r.id == id);
    var card = <String, Object?>{'type': 'button', 'entity': 'light.desk'};
    card = row(card, 'tap_action').apply!('kiosk-action');
    expect(card['tap_action'], {'action': 'kiosk-action'});
    final kiosk = row(card, 'tap_action:kiosk');
    expect(kiosk.kind, 'kioskAction');
    expect(kiosk.parent, 'tap_action');
    card = kiosk.apply!({'type': 'calendar'});
    expect(card['tap_action'], {
      'action': 'kiosk-action',
      'kiosk_action': {'type': 'calendar'},
    });
    expect(row(card, 'tap_action').value, 'kiosk-action');
    expect(row(card, 'tap_action:kiosk').value, {'type': 'calendar'});
  });

  testWidgets('Default says what the card does by default', (tester) async {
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
    String label(Map<String, Object?> card, String key) {
      final row = cardSettings(
        context,
        card,
        h24: false,
      ).expand((g) => g.rows).firstWhere((r) => r.id == key);
      return row.options.firstWhere((o) => o.$1 == 'default').$2;
    }

    Map<String, Object?> button(String entity) => {
      'type': 'button',
      'entity': entity,
    };
    expect(label(button('light.desk'), 'tap_action'), 'Default (Toggle)');
    expect(label(button('script.movie'), 'tap_action'), 'Default (Run)');
    expect(label(button('scene.cozy'), 'tap_action'), 'Default (Run)');
    expect(label(button('button.restart'), 'tap_action'), 'Default (Press)');
    expect(
      label(button('sensor.temperature'), 'tap_action'),
      'Default (More info)',
    );
    expect(label(button('light.desk'), 'hold_action'), 'Default (More info)');
    // A Light card's controls are on it: a tap opens more info.
    expect(
      label({'type': 'light', 'entity': 'light.desk'}, 'tap_action'),
      'Default (More info)',
    );
    expect(label({'type': 'picture'}, 'tap_action'), 'Default (Nothing)');
    expect(label({'type': 'picture'}, 'hold_action'), 'Default (Nothing)');
  });

  testWidgets('a card takes a background color of its own', (tester) async {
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
    // Every card but a Heading offers it.
    SettingRow? row(String type) =>
        cardSettings(context, {'type': type}, h24: false)
            .expand((g) => g.rows)
            .where((r) => r.id == 'background_color')
            .firstOrNull;
    for (final type in ['tile', 'entities', 'clock', 'mini-media-player']) {
      expect(row(type)?.kind, 'color', reason: type);
    }
    expect(row('heading'), isNull);
    expect(row('tile')!.apply!('#ff0000')['background_color'], '#ff0000');
    // The card takes the color, and text that reads on it.
    const amber = Color(0xFFFFC107);
    const navy = Color(0xFF1E3A8A);
    final plain = DashboardTheme.of(context);
    final onAmber = plain.onCard(amber);
    expect(onAmber.card, amber);
    expect(onAmber.cardDecoration(12).color, amber);
    expect(onAmber.text.computeLuminance(), lessThan(.1));
    expect(plain.onCard(navy).text, const Color(0xFFFFFFFF));
    expect(onAmber.controls.fill, isNot(plain.controls.fill));
    // Glass stays glass, and Notebook fills inside its ink.
    final glass = DashboardTheme.of(context, id: 'glass').onCard(amber);
    final tint = glass.cardDecoration(12).gradient as LinearGradient;
    expect(tint.colors.last.r, amber.r);
    expect(tint.colors.last.a, lessThan(1));
    // Notebook colors it in with marker inside the ink, which stays the
    // notebook's where it reads and takes the paper's where it does not.
    final notebook = DashboardTheme.of(context, id: 'notebook');
    expect(notebook.onCard(amber).card, amber);
    expect(notebook.onCard(amber).cardDecoration(12).color, isNull);
    expect(notebook.onCard(amber).text, notebook.text);
    expect(notebook.onCard(navy).text, notebook.background);
  });

  test(
    'a Cover card opens its more info, the way it says the cover opens',
    () async {
      expect(defaultTapKind('cover', 'cover.blinds'), 'more-info');
      // A tile of a cover still toggles it.
      expect(defaultTapKind('tile', 'cover.blinds'), 'toggle');
      expect(coverOpens(null), 'left');
      expect(coverOpens('up'), 'up');
      expect(coverOpens('sideways'), 'left');
      expect(coverOpenIcon(null, 'right'), 'mdi:arrow-expand-horizontal');
      expect(coverCloseIcon(null, 'left'), 'mdi:arrow-collapse-horizontal');
      expect(coverCloseIcon(null, 'up'), 'mdi:arrow-down');
      // Unset, the buttons keep Home Assistant's by device class.
      expect(coverOpenIcon(null), 'mdi:arrow-up');
      expect(withCoverOpens({'action': 'more-info'}, 'both'), {
        'action': 'more-info',
        'cover_opens': 'both',
      });
      expect(withCoverOpens({'action': 'toggle'}, 'both'), {
        'action': 'toggle',
      });
      await manager.runAction({
        'action': 'more-info',
        'cover_opens': 'down',
      }, entity: 'cover.blinds');
      expect(manager.moreInfo.value, 'cover.blinds');
      expect(manager.moreInfoOpens, 'down');
      manager.showMoreInfo('cover.other');
      expect(manager.moreInfoOpens, isNull);
    },
  );

  test('Compass holds as many native dashboards as it has room for', () {
    final a = CompassView.fromJson({
      'kind': 'native_dashboard',
      'path': 'home',
    });
    final b = CompassView.fromJson({'kind': 'native_dashboard', 'path': 'den'});
    expect(a?.isNative, isTrue);
    expect(a?.toJson(), {'kind': 'native_dashboard', 'path': 'home'});
    // One without a dashboard is no view.
    expect(CompassView.fromJson({'kind': 'native_dashboard'}), isNull);
    final layout = CompassLayout.decode(
      '{"center": {"kind": "dashboard", "path": ""}, '
      '"right": [{"kind": "native_dashboard", "path": "home"}, '
      '{"kind": "native_dashboard", "path": "den"}], '
      '"left": [{"kind": "native_dashboard", "path": "home"}]}',
    );
    expect(layout.right, [a, b]);
    // The same dashboard goes in once.
    expect(layout.left.where((v) => v.isNative), isEmpty);
    expect(layout.holds(a!), isTrue);
    expect(
      layout.holds(const CompassView('native_dashboard', path: 'x')),
      isFalse,
    );
  });

  testWidgets('each kiosk of a fleet can pick its own value for a field', (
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
    manager.kioskId = 'hall';
    addTearDown(() => DashboardCard.kiosk = '');
    List<SettingRow> rows(Map<String, Object?> card) => cardSettings(
      context,
      card,
      h24: false,
      manager: manager,
    ).expand((g) => g.rows).toList();
    SettingRow row(Map<String, Object?> card, String id) =>
        rows(card).firstWhere((r) => r.id == id);
    var card = <String, Object?>{'type': 'tile', 'entity': 'light.hall'};
    // Outside a fleet there is nothing to pick.
    expect(rows(card).any((r) => r.id == 'entity:per_kiosk'), isFalse);
    manager.sharedInFleet = () => true;
    final toggle = row(card, 'entity:per_kiosk');
    expect(toggle.parent, 'entity');
    expect(toggle.value, isFalse);
    // On: this kiosk starts from the shared value, the card gets an id.
    card = toggle.apply!(true);
    expect(card['per_kiosk'], ['entity']);
    expect(card['kiosk_values'], {
      'hall': {'entity': 'light.hall'},
    });
    expect(card['id'], isA<String>());
    // The entity row now edits this kiosk's own value, not the shared one.
    card = row(card, 'entity').apply!('light.porch');
    expect(card['entity'], 'light.hall');
    expect((card['kiosk_values'] as Map)['hall'], {'entity': 'light.porch'});
    expect(row(card, 'entity').value, 'light.porch');
    // This kiosk draws its own, another kiosk the shared one.
    expect(DashboardCard.fromJson(card, 'x').config['entity'], 'light.porch');
    expect(DashboardCard.forKiosk(card, 'den')['entity'], 'light.hall');
    // Other kiosks with their own are counted.
    card = {
      ...card,
      'kiosk_values': {
        ...(card['kiosk_values'] as Map),
        'den': {'entity': 'light.den'},
      },
    };
    expect(row(card, 'entity:others').title, contains('1'));
    // Off: one value again, the shared one, on every kiosk.
    card = row(card, 'entity:per_kiosk').apply!(false);
    expect(card.containsKey('per_kiosk'), isFalse);
    expect(card.containsKey('kiosk_values'), isFalse);
    expect(card['entity'], 'light.hall');
  });

  test('a dashboard records the screen it was made on', () {
    final doc = createdOn(
      blankDashboard(title: 'Hall', path: 'hall'),
      const Size(787.4, 393),
    );
    expect(doc['created_size'], {'width': 787, 'height': 393});
    expect(
      createdOn(
        blankDashboard(title: 'Hall', path: 'hall'),
        null,
      ).containsKey('created_size'),
      isFalse,
    );
  });

  test('a Kiosk Satellite action runs as a gesture does', () async {
    final ran = <Map<String, Object?>>[];
    manager.runKioskAction = (a) async {
      ran.add(a);
      return const CommandResult.ok();
    };
    await manager.runAction({
      'action': 'kiosk-action',
      'kiosk_action': {'type': 'screensaver'},
    });
    // One with no action chosen yet does nothing.
    await manager.runAction({'action': 'kiosk-action'});
    expect(ran, [
      {'type': 'screensaver'},
    ]);
  });

  test('a condition offers the states Home Assistant names', () {
    manager.words.value = {
      'component.switch.entity_component._.state.on': 'Encendido',
      'component.switch.entity_component._.state.off': 'Apagado',
      'component.binary_sensor.entity_component._.state.on': 'On',
      'component.binary_sensor.entity_component._.state.off': 'Off',
      'component.binary_sensor.entity_component.door.state.on': 'Abierta',
      'component.binary_sensor.entity_component.door.state.off': 'Cerrada',
      'component.binary_sensor.entity_component.window.state.on': 'Ventana',
      // An attribute's states are not the entity's.
      'component.climate.entity_component._.state_attributes.hvac_action.state.cooling':
          'Enfriando',
    };
    manager.entities.applyCompressed({
      'a': {
        'binary_sensor.front_door': {
          's': 'off',
          'a': {'device_class': 'door'},
        },
        'select.mode': {
          's': 'eco',
          'a': {
            'options': ['eco', 'comfort'],
          },
        },
        'sensor.temperature': {'s': '21.5', 'a': <String, Object?>{}},
      },
    });
    expect(manager.knownStates('switch.lamp'), [
      ('on', 'Encendido'),
      ('off', 'Apagado'),
      ('unavailable', 'Unavailable'),
      ('unknown', 'Unknown'),
    ]);
    expect(manager.knownStates('binary_sensor.front_door').take(2).toList(), [
      ('on', 'Abierta'),
      ('off', 'Cerrada'),
    ]);
    expect(
      manager.knownStates('select.mode').map((s) => s.$1).take(2).toList(),
      ['eco', 'comfort'],
    );
    // Free states are typed.
    expect(manager.knownStates('sensor.temperature'), isEmpty);
    expect(manager.knownStates('climate.office'), isEmpty);
  });
}

/// A Home Assistant socket that never connects.
class _QuietSocket extends DashboardHaSocket {
  _QuietSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  @override
  void watch(Set<String> ids) {}
}
