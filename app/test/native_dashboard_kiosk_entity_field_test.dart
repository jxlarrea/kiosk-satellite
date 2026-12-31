import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_conditions.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_editing.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_kiosks.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/entity_picker.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_editor.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/kiosk_entity_field.dart';
import 'package:kiosk_satellite/ui/theme.dart';

class _Manager extends NativeDashboardManager {
  _Manager(super.bus, super.commands, super.log, Directory dir)
    : super(
        baseUrl: () => '',
        token: () => '',
        language: () => 'en',
        directory: () async => dir,
      );

  /// What each kiosk's own entity is, by the entity asked about.
  Map<String, Map<String, String>> own = const {};

  @override
  Future<Map<String, String>> ownEntities(String entityId) async =>
      own[entityId] ?? const {};
}

const _names = {
  'sensor.kitchen': 'Kitchen temperature',
  'sensor.bedroom': 'Bedroom temperature',
  'sensor.kitchen_battery': 'Kitchen battery',
  'sensor.bedroom_battery': 'Bedroom battery',
};

void main() {
  late Directory dir;
  late _Manager manager;
  late DashboardEditor editor;

  setUp(() {
    PickCatalog.reset();
    dir = Directory.systemTemp.createTempSync('kiosk-entities');
    final log = Logger();
    final commands = CommandRegistry(log)
      ..register(
        Command(
          name: 'haListEntities',
          description: 'test',
          handler: (_) async => CommandResult.ok([
            for (final MapEntry(key: id, value: name) in _names.entries)
              {
                'entity_id': id,
                'name': name,
                'state': '21 °C',
                'domain': 'sensor',
              },
          ]),
        ),
      );
    manager = _Manager(EventBus(), commands, log, dir)
      ..kiosks = () => const [
        (id: 'k1', name: 'Kitchen tablet'),
        (id: 'k2', name: 'Bedroom tablet'),
      ];
    manager.kioskId = 'k1';
  });

  tearDown(() {
    dashboardKioskId = '';
    dir.deleteSync(recursive: true);
  });

  Future<void> open(WidgetTester tester, Map<String, Object?> card) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    editor = DashboardEditor({
      'schema': 1,
      'id': 'd',
      'path': 'd',
      'title': 'D',
      'views': [
        {
          'path': 'main',
          'sections': [
            {
              'cards': [card],
            },
          ],
        },
      ],
    });
    addTearDown(editor.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (c) => Align(
              alignment: Alignment.topRight,
              child: SizedBox(
                width: 396,
                child: CardSettingsPanel(
                  editor: editor,
                  at: (view: 0, section: 0, card: 0),
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(c),
                    DashboardMetrics.of(ScreenClass.regular),
                  ),
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Map<String, Object?> stored() =>
      cardAt(editor.doc, (view: 0, section: 0, card: 0));
  final toggle = find.byType(PerKioskButton);

  Future<void> pick(WidgetTester tester, String row, String what) async {
    await tester.tap(find.text(row));
    await tester.pumpAndSettle();
    await tester.tap(find.text(what).last);
    await tester.pumpAndSettle();
  }

  testWidgets('a card shows another entity on each kiosk', (tester) async {
    await open(tester, {'type': 'tile', 'entity': 'sensor.kitchen'});
    expect(find.text('Kitchen tablet'), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(stored()['entity'], 'sensor.kitchen');
    expect(find.text('Same as other kiosks'), findsNWidgets(2));
    expect(find.text('Other kiosks'), findsOneWidget);
    expect(find.text('Kitchen temperature'), findsOneWidget);
    expect(
      find.text('The card is hidden on kiosks that are not set.'),
      findsNothing,
    );

    // The picker has the kiosk's name and nothing to clear.
    await tester.tap(find.text('Bedroom tablet'));
    await tester.pumpAndSettle();
    expect(find.text('Bedroom tablet'), findsNWidgets(2));
    expect(find.text('Clear'), findsNothing);
    await tester.tap(find.text('Bedroom temperature').last);
    await tester.pumpAndSettle();
    expect(stored(), {
      'type': 'tile',
      'entity': 'sensor.kitchen',
      'kiosk_entities': {
        'entity': {'k2': 'sensor.bedroom'},
      },
    });
    // This kiosk still draws its own.
    String? drawn() =>
        editor.dashboard.views.first.sections.first.cards.first.entity;
    expect(drawn(), 'sensor.kitchen');
    editor.kiosk = 'k2';
    expect(drawn(), 'sensor.bedroom');
    editor.kiosk = null;

    // With nothing for the others the card goes from this kiosk.
    await tester.pumpAndSettle();
    await pick(tester, 'Other kiosks', 'Clear');
    expect(stored()['entity'], 'sensor.bedroom');
    expect(find.text('Not set'), findsNWidgets(2));
    expect(
      find.text('The card is hidden on kiosks that are not set.'),
      findsOneWidget,
    );

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(stored(), {'type': 'tile', 'entity': 'sensor.bedroom'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('the battery of a kiosk is each kiosk\'s own', (tester) async {
    const own = {
      'k1': 'sensor.kitchen_battery',
      'k2': 'sensor.bedroom_battery',
    };
    manager.own = {'sensor.kitchen_battery': own};
    await open(tester, {'type': 'tile', 'entity': 'sensor.kitchen_battery'});
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(stored()['kiosk_entities'], {
      'entity': {...own, 'others': false},
    });
    expect(find.text('Bedroom battery'), findsOneWidget);
    expect(find.text('Not set'), findsOneWidget);
  });

  testWidgets('a home with one kiosk has no Per kiosk', (tester) async {
    manager.kiosks = () => const [(id: 'k1', name: '')];
    await open(tester, {'type': 'tile', 'entity': 'sensor.kitchen'});
    expect(toggle, findsNothing);
    // A card that has it keeps it, to be turned off.
    await tester.pumpWidget(const SizedBox());
    await open(tester, {
      'type': 'tile',
      'entity': 'sensor.kitchen',
      'kiosk_entities': {'entity': <String, Object?>{}},
    });
    expect(toggle, findsOneWidget);
    expect(find.text('This kiosk'), findsOneWidget);
  });

  testWidgets('one entity of a list is picked per kiosk in its dialog', (
    tester,
  ) async {
    await open(tester, {
      'type': 'glance',
      'entities': [
        {'entity': 'sensor.kitchen', 'name': 'Room'},
      ],
    });
    if (find.text('Room').evaluate().isEmpty) {
      await tester.tap(find.text('Entities').last);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Room'));
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await pick(tester, 'Bedroom tablet', 'Bedroom temperature');
    // The name field says where a name comes from with none of its own.
    expect(find.text('From the entity'), findsOneWidget);
    // Nothing is kept until Save.
    expect(stored()['entities'], [
      {'entity': 'sensor.kitchen', 'name': 'Room'},
    ]);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(stored()['entities'], [
      {
        'entity': 'sensor.kitchen',
        'name': 'Room',
        'kiosk_entities': {
          'entity': {'k2': 'sensor.bedroom'},
        },
      },
    ]);
    expect(find.text('Per kiosk'), findsOneWidget);
    expect(find.text('sensor.kitchen'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long fleet folds the kiosks that are not set', (tester) async {
    manager.kiosks = () => [
      for (var i = 0; i < 9; i++) (id: 'k$i', name: 'Kiosk $i'),
    ];
    await open(tester, {
      'type': 'tile',
      'entity': 'sensor.kitchen',
      'kiosk_entities': {
        'entity': {'k8': 'sensor.bedroom'},
      },
    });
    expect(find.text('Kiosk 8'), findsOneWidget);
    expect(find.text('Kiosk 7'), findsNothing);
    await tester.tap(find.text('Show 3 more'));
    await tester.pumpAndSettle();
    expect(find.text('Kiosk 7'), findsOneWidget);
  });

  test('the dashboards are read again for a new fleet id', () async {
    await manager.init();
    await manager.put({
      'schema': 1,
      'id': 'd',
      'path': 'd',
      'views': [
        {
          'path': 'main',
          'sections': [
            {
              'cards': [
                {
                  'type': 'tile',
                  'entity': 'sensor.kitchen',
                  'kiosk_entities': {
                    'entity': {'k2': 'sensor.bedroom'},
                  },
                },
              ],
            },
          ],
        },
      ],
    });
    String? shown() => manager
        .dashboards
        .value['d']!
        .views
        .first
        .sections
        .first
        .cards
        .first
        .entity;
    expect(shown(), 'sensor.kitchen');
    manager.kioskId = 'k2';
    expect(shown(), 'sensor.bedroom');
    // Preview as another kiosk draws that kiosk's in edit mode.
    expect(manager.edit('d'), isTrue);
    manager.preview.value = const VisibilityPreview(kiosk: 'k1');
    expect(manager.editor.value!.kiosk, 'k1');
    expect(manager.shownKiosk, 'k1');
    expect(manager.editor.value!.dashboard.view('main').entityIds, {
      'sensor.kitchen',
    });
    manager.discardEditing();
    expect(manager.shownKiosk, 'k2');
    await manager.dispose();
  });
}
