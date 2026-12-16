import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_editing.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_fields.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/mdi_icon.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_preview.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/extra_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/native_dashboard_overlay.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// A card can have an Icon scale of its own (issue #1968): a Button, a
/// Tile, a Template, a Glance, an Entities and a Badges card draw the
/// icon of their entity at it, up to four times its usual size, and a
/// stack, a Swipe or a Tabs card passes it to the cards it holds. A card
/// sized to its content grows with its icon, and a card of set rows never
/// draws its icon past the room it has.
Map<String, Object?> _button(
  String name, {
  int? scale,
  String? layout,
  int? rows,
}) => {
  'type': 'button',
  'entity': 'light.desk',
  'name': name,
  'icon_scale': ?scale,
  'layout': ?layout,
  if (rows != null) 'grid_options': {'columns': 3, 'rows': rows},
};

Map<String, Object?> _doc() => {
  'schema': 1,
  'id': 'icons',
  'path': 'icons',
  'title': 'Icons',
  'views': [
    {
      'path': 'home',
      'title': 'Home',
      'sections': [
        {
          'cards': [
            _button('Plain'),
            _button('Big', scale: 200),
            {
              ..._button('Row', scale: 300, layout: 'horizontal'),
              'grid_options': {'columns': 6, 'rows': 'auto'},
            },
            _button('Fixed', scale: 400, rows: 1),
            {
              'type': 'tile',
              'entity': 'light.desk',
              'name': 'Tile',
              'icon_scale': 200,
            },
            {
              'type': 'tile',
              'entity': 'light.desk',
              'name': 'Tall',
              'vertical': true,
              'icon_scale': 300,
              'grid_options': {'columns': 6, 'rows': 3},
            },
            {
              'type': 'glance',
              'icon_scale': 200,
              'entities': [
                {'entity': 'sensor.a', 'name': 'G1'},
                {'entity': 'sensor.b', 'name': 'G2'},
              ],
            },
            {
              'type': 'entities',
              'icon_scale': 200,
              'entities': [
                {'entity': 'sensor.a', 'name': 'E1'},
              ],
            },
            {
              'type': 'badges',
              'icon_scale': 200,
              'show_name': true,
              'entities': [
                {'entity': 'sensor.a', 'name': 'B1'},
              ],
            },
            {
              'type': 'vertical-stack',
              'icon_scale': 200,
              'cards': [_button('Held'), _button('Own', scale: 100)],
            },
          ],
        },
      ],
    },
  ],
};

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

  @override
  int subscribe(
    Map<String, Object?> message,
    void Function(Map) onEvent, {
    void Function(String error)? onError,
  }) => 1;

  @override
  void unsubscribe(int handle) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late NativeDashboardManager manager;
  late CommandRegistry commands;

  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
    dir = await Directory.systemTemp.createTemp('native-dashboards-icon-scale');
    final log = Logger();
    commands = CommandRegistry(log);
    manager = NativeDashboardManager(
      EventBus(),
      commands,
      log,
      baseUrl: () => '',
      token: () => '',
      language: () => 'en',
      directory: () async => dir,
      socket: _FakeSocket(log),
    );
    await manager.init();
    manager.entities.applyCompressed({
      'a': {
        'light.desk': {'s': 'on', 'a': <String, Object?>{}},
        'sensor.a': {'s': '21.5', 'a': <String, Object?>{}},
        'sensor.b': {'s': '40', 'a': <String, Object?>{}},
      },
    });
  });

  setUp(() async {
    manager
      ..uiScale.value = 1
      ..textScale.value = 1;
    await manager.put(_doc());
  });

  tearDown(() {
    manager
      ..discardEditing()
      ..close();
  });

  tearDownAll(() async {
    manager.dispose();
    await dir.delete(recursive: true);
  });

  DashboardCard card(Map<String, Object?> config) =>
      DashboardCard.fromJson(config, 'c');

  SettingRow? row(List<SettingGroup> groups, String id) =>
      groups.expand((g) => g.rows).where((r) => r.id == id).firstOrNull;

  Future<BuildContext> contextOf(WidgetTester tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox();
          },
        ),
      ),
    );
    return captured;
  }

  test('a card reads its own Icon scale in percent', () {
    expect(card({'type': 'tile'}).iconScale, isNull);
    expect(card({'type': 'tile', 'icon_scale': 150}).iconScale, 1.5);
    expect(card({'type': 'tile', 'icon_scale': 100}).iconScale, 1);
    // Held from 50% to 400%, and nothing but a number is a scale.
    expect(card({'type': 'tile', 'icon_scale': 10}).iconScale, .5);
    expect(card({'type': 'tile', 'icon_scale': 900}).iconScale, 4);
    expect(card({'type': 'tile', 'icon_scale': '150'}).iconScale, isNull);
    expect(card({'type': 'tile', 'icon_scale': true}).iconScale, isNull);
  });

  test('the cards with an icon of their own and the cards that hold '
      'others take icon_scale', () {
    for (final type in DashboardCard.iconScaleTypes) {
      final field = fieldsOfCard(type)!['icon_scale']!;
      expect((field.min, field.max), (50, 400), reason: type);
    }
    expect(DashboardCard.iconScaleTypes, {
      'button',
      'tile',
      'template',
      'glance',
      'entities',
      'badges',
      'vertical-stack',
      'horizontal-stack',
      'grid',
      'swipe',
      'tabs',
    });
    // The others do not: their icons are controls, follow the text or
    // have a size setting of their own.
    for (final type in cardFields.keys) {
      if (DashboardCard.iconScaleTypes.contains(type)) continue;
      expect(fieldsOfCard(type)!.containsKey('icon_scale'), isFalse);
    }
  });

  test('an Icon scale takes the place of the one before it and moves '
      'nothing else', () {
    final base = DashboardMetrics.of(ScreenClass.regular);
    expect(base.iconScale, 1);
    expect(base.withIconScale(1), same(base));
    final held = base.withIconScale(2);
    expect(held.iconScale, 2);
    // The card's 150% is of the icon's own size, not of the stack's 200%.
    final own = held.forCard(card({'type': 'tile', 'icon_scale': 150}));
    expect(own.iconScale, 1.5);
    // The disc and the text keep their sizes, so a control sized by them
    // keeps its own.
    expect(
      (own.disc, own.rowHeight, own.gap, own.name, own.state, own.title),
      (base.disc, base.rowHeight, base.gap, base.name, base.state, base.title),
    );
    // A card with none keeps what it was given. A Text scale, a corner
    // radius and edit mode keep the Icon scale.
    expect(held.forCard(card({'type': 'tile'})), same(held));
    expect(own.withTextScale(1.2).iconScale, 1.5);
    expect(own.withRadius(4).iconScale, 1.5);
    expect(own.editing.iconScale, 1.5);
    // A card with both scales has both.
    final both = base.forCard(
      card({'type': 'tile', 'icon_scale': 300, 'text_scale': 150}),
    );
    expect((both.iconScale, both.textScale), (3, 1.5));
  });

  test('a card sized to its content grows with its icon', () {
    final m = DashboardMetrics.of(ScreenClass.regular);
    double tall(Map<String, Object?> config) =>
        cardAutoHeight(card(config), 400, m);
    final icon = m.disc * .7;

    // A Button's icon over its name, and beside it.
    final button = {'type': 'button', 'entity': 'light.desk'};
    final plain = tall(button);
    expect(tall({...button, 'icon_scale': 100}), plain);
    expect(tall({...button, 'icon_scale': 200}), closeTo(plain + icon, 1e-9));
    expect(
      tall({...button, 'icon_scale': 400}),
      closeTo(plain + 3 * icon, 1e-9),
    );
    expect(
      tall({...button, 'icon_scale': 50}),
      closeTo(plain - icon / 2, 1e-9),
    );
    // With no icon the scale changes nothing.
    final bare = {...button, 'show_icon': false};
    expect(tall({...bare, 'icon_scale': 400}), tall(bare));
    final beside = {...button, 'layout': 'horizontal'};
    expect(tall(beside), m.rowHeight);
    expect(tall({...beside, 'icon_scale': 50}), m.rowHeight);
    expect(
      tall({...beside, 'icon_scale': 300}),
      closeTo(3 * icon + 2 * m.inset + m.gap, 1e-9),
    );
    // A narrow Button grows only for the icon its width has room for:
    // all of it over the name, and half of it beside the name.
    expect(
      cardAutoHeight(card({...button, 'icon_scale': 400}), 94, m),
      closeTo(plain + 94 - 2 * m.inset - icon, 1e-9),
    );
    expect(cardAutoHeight(card(button), 40, m), plain);
    expect(
      cardAutoHeight(card({...beside, 'icon_scale': 400}), 128, m),
      closeTo((128 - 2 * m.pad) / 2 + 2 * m.inset + m.gap, 1e-9),
    );

    // A Glance entity's icon, on each of its lines.
    final glance = {
      'type': 'glance',
      'entities': ['sensor.a', 'sensor.b'],
    };
    expect(
      tall({...glance, 'icon_scale': 200}),
      closeTo(tall(glance) + 24, 1e-9),
    );
    expect(
      tall({...glance, 'icon_scale': 200, 'show_icon': false}),
      tall({...glance, 'show_icon': false}),
    );

    // An Entities line is as tall as its icon needs, and no shorter than
    // it was.
    final entities = {
      'type': 'entities',
      'entities': ['sensor.a', 'sensor.b', 'sensor.c'],
    };
    expect(entityLineHeight(m), m.rowHeight * .9);
    expect(entityLineHeight(m.withIconScale(.5)), m.rowHeight * .9);
    expect(entityLineHeight(m.withIconScale(2)), 60 + m.gap);
    // The card keeps less room over a line that leaves less around its
    // icon, so a larger icon is still as far from the top as from the side.
    expect(
      tall({...entities, 'icon_scale': 200}),
      closeTo(
        tall(entities) +
            3 * (60 + m.gap - m.rowHeight * .9) +
            2 * (entitiesEdge(m.withIconScale(2)) - entitiesEdge(m)),
        1e-9,
      ),
    );

    // A badge keeps the room it had around a larger icon.
    final badges = {
      'type': 'badges',
      'entities': ['sensor.a'],
    };
    expect(badgeHeight(m.withIconScale(.5)), badgeHeight(m));
    expect(badgeHeight(m.withIconScale(2)), badgeHeight(m) + 30);
    expect(tall({...badges, 'icon_scale': 200}), tall(badges) + 30);

    // A stack's cards are measured at the stack's scale, and one with a
    // scale of its own at its own.
    Map<String, Object?> stack(List<Map<String, Object?>> cards) => {
      'type': 'vertical-stack',
      'icon_scale': 200,
      'cards': cards,
    };
    expect(tall(stack([button])), closeTo(plain + icon, 1e-9));
    expect(
      tall(
        stack([
          {...button, 'icon_scale': 100},
        ]),
      ),
      plain,
    );
  });

  test('a held card starts from the scale of the nearest card that holds '
      'it', () {
    final tabs = <String, Object?>{
      'type': 'tabs',
      'icon_scale': 130,
      'cards': [
        {
          'type': 'vertical-stack',
          'icon_scale': 250,
          'cards': [
            {'type': 'tile', 'icon_scale': 60},
          ],
        },
        {
          'type': 'vertical-stack',
          'cards': [
            {'type': 'tile'},
          ],
        },
      ],
    };
    // The card itself has no holder, and its own scale does not count.
    expect(heldIconScale(tabs, const []), isNull);
    expect(heldIconScale(tabs, const [0]), 130);
    expect(heldIconScale(tabs, const [0, 0]), 250);
    expect(heldIconScale(tabs, const [1, 0]), 130);
    expect(heldIconScale({'type': 'vertical-stack'}, const [0]), isNull);
  });

  testWidgets('Size has an Icon scale that writes the card', (tester) async {
    final context = await contextOf(tester);
    final button = <String, Object?>{'type': 'button', 'entity': 'light.desk'};
    List<SettingGroup> of(Map<String, Object?> card, {int held = 100}) =>
        cardSettings(context, card, h24: true, iconScale: held);
    var groups = of(button);
    List<String> size() => [
      for (final r in groups.firstWhere((g) => g.key == 'size').rows) r.id,
    ];
    // Default to begin with, with no number to set, under Text scale.
    expect(size(), ['columns', 'fit', 'text_scale', 'icon_scale']);
    final scale = row(groups, 'icon_scale')!;
    expect(scale.kind, 'select');
    expect(scale.title, 'Icon scale');
    expect(scale.value, '');
    expect(scale.options, [('', 'Default'), ('own', 'Custom')]);
    // Custom starts at the usual size, so nothing moves yet, and in a
    // stack with a scale at the stack's.
    final own = scale.apply!('own');
    expect(own['icon_scale'], 100);
    expect(
      row(of(button, held: 250), 'icon_scale')!.apply!('own')['icon_scale'],
      250,
    );

    groups = of(own);
    expect(size(), [
      'columns',
      'fit',
      'text_scale',
      'icon_scale',
      'icon_scale_value',
    ]);
    expect(row(groups, 'icon_scale')!.value, 'own');
    final step = row(groups, 'icon_scale_value')!;
    expect(step.kind, 'step');
    expect(step.title, 'Scale');
    expect(step.parent, 'icon_scale');
    expect(step.value, 100);
    expect(step.shown, '100 %');
    expect((step.least, step.most, step.step), (50, 400, 10));
    expect(step.apply!(350)['icon_scale'], 350);
    expect(step.cleaned(900), 400);
    expect(step.cleaned(10), 50);
    // Custom again keeps the number, and Default takes the key away and
    // leaves the rest of the card.
    expect(row(groups, 'icon_scale')!.apply!('own')['icon_scale'], 100);
    final back = row(groups, 'icon_scale')!.apply!('');
    expect(back.containsKey('icon_scale'), isFalse);
    expect(back['entity'], 'light.desk');

    // Every card that takes the key has the row, and no other.
    for (final type in cardFields.keys) {
      groups = of({'type': type, 'cards': <Object?>[]});
      expect(
        row(groups, 'icon_scale') != null,
        DashboardCard.iconScaleTypes.contains(type),
        reason: type,
      );
    }
  });

  Future<void> pumpOpened(WidgetTester tester) async {
    tester.view.physicalSize = const Size(2400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: ListenableBuilder(
          listenable: manager.current,
          builder: (context, _) {
            final d = manager.current.value;
            if (d == null) return const SizedBox.shrink();
            return DashboardUiScale(
              manager: manager,
              dashboard: d,
              viewPath: manager.viewPath,
              child: NativeDashboardScreen(
                manager: manager,
                dashboard: d,
                viewPath: manager.viewPath,
                onClose: manager.close,
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  // The card that shows [text], the nearest one when a stack holds it.
  Finder cardOf(String text) => find
      .ancestor(of: find.text(text), matching: find.byType(DashboardCardView))
      .first;

  // The icon of that card as it is asked for, and as it is laid out.
  Finder iconOf(String text) =>
      find.descendant(of: cardOf(text), matching: find.byType(MdiIcon)).first;
  double asked(WidgetTester tester, String text) =>
      tester.widget<MdiIcon>(iconOf(text)).size;

  testWidgets('each card draws its icon at its own Icon scale', (tester) async {
    expect(manager.open('icons', view: 'home'), isTrue);
    await pumpOpened(tester);
    final m = DashboardMetrics.of(ScreenClass.regular);
    final icon = m.disc * .7;

    expect(asked(tester, 'Plain'), closeTo(icon, 1e-9));
    expect(asked(tester, 'Big'), closeTo(icon * 2, 1e-9));
    expect(tester.getSize(iconOf('Big')).height, closeTo(icon * 2, .01));
    // Beside its name, at its full size in a card wide enough.
    expect(asked(tester, 'Row'), closeTo(icon * 3, 1e-9));
    expect(tester.getSize(iconOf('Row')).height, closeTo(icon * 3, .01));

    // A Button of one row has no room for an icon at 400%: it is drawn as
    // large as fits over the name, inside the card.
    final fixed = tester.getRect(cardOf('Fixed'));
    expect(fixed.height, closeTo(m.rowHeight, .01));
    final shrunk = tester.getRect(
      find.descendant(of: cardOf('Fixed'), matching: find.byType(FittedBox)),
    );
    expect(shrunk.height, lessThan(icon));
    expect(shrunk.top, greaterThanOrEqualTo(fixed.top));
    expect(shrunk.bottom, lessThan(tester.getRect(find.text('Fixed')).top + 1));

    // A Tile of one row holds its disc to the row, and a taller one has
    // the room for it.
    expect(tester.getSize(cardOf('Tile')).height, closeTo(m.rowHeight, .01));
    expect(asked(tester, 'Tile'), closeTo((m.rowHeight - m.gap) * .6, 1e-9));
    expect(asked(tester, 'Tall'), closeTo(m.disc * 3 * .6, 1e-9));
    expect(
      tester
          .getSize(
            find.descendant(
              of: cardOf('Tall'),
              matching: find.byType(FittedBox),
            ),
          )
          .height,
      closeTo(m.disc * 3, .01),
    );

    // The entities of a Glance, an Entities and a Badges card.
    expect(asked(tester, 'G1'), 48);
    expect(asked(tester, 'G2'), 48);
    expect(asked(tester, 'E1'), 48);
    expect(tester.getSize(iconOf('E1')).height, closeTo(48, .01));
    expect(asked(tester, 'B1'), 44);
    expect(tester.getSize(iconOf('B1')).height, closeTo(44, .01));

    // The stack's cards take its scale, and one keeps its own.
    expect(asked(tester, 'Held'), closeTo(icon * 2, 1e-9));
    expect(asked(tester, 'Own'), closeTo(icon, 1e-9));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a narrow card never gives its icon more than half its '
      'width', (tester) async {
    await tester.runAsync(
      () => manager.put({
        ..._doc(),
        'views': [
          {
            'path': 'home',
            'title': 'Home',
            'sections': [
              {
                'cards': [
                  {
                    'type': 'tile',
                    'entity': 'light.desk',
                    'name': 'Slim',
                    'icon_scale': 400,
                    'grid_options': {'columns': 2, 'rows': 4},
                  },
                  {
                    ..._button('Thin', scale: 400, layout: 'horizontal'),
                    'grid_options': {'columns': 2, 'rows': 4},
                  },
                ],
              },
            ],
          },
        ],
      }),
    );
    expect(manager.open('icons', view: 'home'), isTrue);
    await pumpOpened(tester);
    for (final name in ['Slim', 'Thin']) {
      final card = tester.getRect(cardOf(name));
      final icon = tester.getRect(iconOf(name));
      expect(icon.width, lessThan(card.width / 2), reason: name);
      expect(icon.left, greaterThan(card.left), reason: name);
    }
    expect(tester.takeException(), isNull);
  });

  group('the remote admin', () {
    Future<void> host(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Stack(
            children: [
              DashboardPreviewHost(manager: manager, commands: commands),
            ],
          ),
        ),
      );
    }

    Future<Map<String, Object?>> run(
      WidgetTester tester,
      String name,
      Map<String, Object?> params,
    ) async {
      final r = (await tester.runAsync(
        () => commands.execute(name, {'id': 'icons', ...params}),
      ))!;
      expect(r.ok, isTrue, reason: '${r.error}');
      return (r.data as Map).cast<String, Object?>();
    }

    testWidgets("a card's Size lists the Icon scale and saves one", (
      tester,
    ) async {
      await host(tester);
      Map<String, Object?> at(int card) => {
        'target': 'card',
        'at': {'view': 0, 'section': 0, 'card': card},
      };
      Future<List<Map>> rows(Map<String, Object?> target) async {
        final d = await run(tester, 'dashboardSettings', target);
        final size = (d['groups'] as List).cast<Map>().firstWhere(
          (g) => g['key'] == 'size',
        );
        return (size['rows'] as List).cast<Map>();
      }

      String rev() => NativeDashboardManager.dashboardRev(
        manager.dashboards.value['icons']!,
      );
      List<DashboardCard> cards() =>
          manager.dashboards.value['icons']!.views[0].sections.first.cards;

      expect((await rows(at(0))).last['id'], 'icon_scale');
      expect((await rows(at(0))).last['title'], 'Icon scale');
      // Its own starts at the usual size.
      await run(tester, 'dashboardSetting', {
        ...at(0),
        'rev': rev(),
        'row': 'icon_scale',
        'value': 'own',
      });
      expect(cards()[0].config['icon_scale'], 100);
      final step = (await rows(at(0))).last;
      expect(step['id'], 'icon_scale_value');
      expect((step['min'], step['max']), (50, 400));
      await run(tester, 'dashboardSetting', {
        ...at(0),
        'rev': rev(),
        'row': 'icon_scale_value',
        'value': 320,
      });
      expect(cards()[0].config['icon_scale'], 320);

      // A card in a stack starts at the stack's.
      final held = {...at(9), 'child': 0};
      await run(tester, 'dashboardSetting', {
        ...held,
        'rev': rev(),
        'row': 'icon_scale',
        'value': 'own',
      });
      expect(cards()[9].stackCards.first.config['icon_scale'], 200);
      expect(tester.takeException(), isNull);
    });
  });
}
