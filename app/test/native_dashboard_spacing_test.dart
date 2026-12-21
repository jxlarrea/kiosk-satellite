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
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_preview.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/native_dashboard_overlay.dart';
import 'package:kiosk_satellite/ui/native_dashboard/popup_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// A dashboard sets the room between the cards of its views and between
/// their sections with `spacing`, and a view sets its own over it. With
/// neither the cards stand where they always did: 8 px apart, 12 px
/// between a section and the one under it and 16 px between columns, or
/// 6, 10 and 12 on a small screen.
Map<String, Object?> _tile(String name, {int? rows}) => {
  'type': 'tile',
  'entity': 'light.${name.replaceAll('-', '_')}',
  'name': name,
  'grid_options': ?(rows == null ? null : {'columns': 6, 'rows': rows}),
};

/// Two columns: a section of four cards in the first, the third of them
/// two rows tall, and two sections one under the other in the second.
Map<String, Object?> _view(
  String path, {
  Map<String, Object?>? spacing,
  Map<String, Object?>? first,
  Map<String, Object?>? stacked,
}) => {
  'path': path,
  'title': path,
  'max_columns': 2,
  'spacing': ?spacing,
  'sections': [
    {
      'spacing': ?first,
      'cards': [
        _tile('a-$path'),
        _tile('b-$path'),
        _tile('c-$path', rows: 2),
        _tile('d-$path'),
      ],
    },
    {
      'cards': [_tile('e-$path')],
    },
    {
      'spacing': ?stacked,
      'cards': [
        {
          'type': 'horizontal-stack',
          'cards': [_tile('f-$path'), _tile('g-$path')],
        },
      ],
    },
  ],
};

Map<String, Object?> _doc(
  String id, {
  Map<String, Object?>? spacing,
  Map<String, Object?>? own,
}) => {
  'schema': 1,
  'id': id,
  'path': id,
  'title': id,
  'spacing': ?spacing,
  'docks': [
    {
      'edge': 'bottom',
      'cards': [
        {
          'type': 'horizontal-stack',
          'cards': [_tile('dock-1'), _tile('dock-2')],
        },
        _tile('dock-3'),
      ],
    },
  ],
  'views': [
    _view('home'),
    _view('own', spacing: own),
    // Sections with a room of their own between cards.
    _view('parts', first: {'cards': 20}, stacked: {'cards': 0}),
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

/// The room a laid out view keeps: between two cards side by side, between
/// a card and the one under it, how tall its two row card is, between its
/// columns, between a section and the one under it and inside a stack.
typedef _Rooms = ({
  double beside,
  double under,
  double twoRows,
  double columns,
  double sections,
  double stack,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late NativeDashboardManager manager;
  late CommandRegistry commands;

  // One manager and one registry for every test: the preview host
  // registers its commands once for the life of the app.
  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
    dir = await Directory.systemTemp.createTemp('native-dashboards-spacing');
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
  });

  setUp(() async {
    manager
      ..uiScale.value = 1
      ..textScale.value = 1
      ..viewsToKeep = 4;
    await manager.put(_doc('usual'));
    await manager.put(
      _doc('spaced', spacing: {'cards': 4, 'sections': 20}, own: {'cards': 12}),
    );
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

  /// The rooms of [view] of [d] laid out 1000 wide on a screen of [c].
  _Rooms rooms(
    NativeDashboard d,
    String view, {
    ScreenClass c = ScreenClass.regular,
  }) {
    final v = d.view(view);
    final m = DashboardMetrics.of(c).forView(d, v);
    final layout = layoutView(v, 1000, m);
    Rect at(String name) => layout.cards
        .firstWhere((p) => p.card.config['name'] == '$name-$view')
        .rect;
    final stack = layout.cards.firstWhere(
      (p) => p.card.type == 'horizontal-stack',
    );
    final inner = stackLayout(
      stack.card,
      stack.rect.width,
      m.forSection(stack.section),
    ).cards;
    return (
      beside: at('b').left - at('a').right,
      under: at('c').top - at('a').bottom,
      twoRows: at('c').height,
      columns: at('e').left - at('b').right,
      sections: stack.rect.top - at('e').bottom,
      stack: inner[1].$2.left - inner[0].$2.right,
    );
  }

  Matcher closeRooms(_Rooms want) => predicate<_Rooms>(
    (got) =>
        (got.beside - want.beside).abs() < .01 &&
        (got.under - want.under).abs() < .01 &&
        (got.twoRows - want.twoRows).abs() < .01 &&
        (got.columns - want.columns).abs() < .01 &&
        (got.sections - want.sections).abs() < .01 &&
        (got.stack - want.stack).abs() < .01,
    '$want',
  );

  test('a dashboard and a view read their spacing in pixels', () {
    NativeDashboard dashboard(Object? spacing) =>
        NativeDashboard.fromJson({..._doc('d'), 'spacing': spacing});
    DashboardView view(Object? spacing) => DashboardView.fromJson({
      'path': 'v',
      'sections': <Object?>[],
      'spacing': spacing,
    }, 0);
    expect(dashboard(null).spacing('cards'), isNull);
    expect(dashboard(null).spacing('sections'), isNull);
    expect(dashboard({'cards': 4}).spacing('cards'), 4);
    expect(dashboard({'cards': 4}).spacing('sections'), isNull);
    expect(dashboard({'sections': 20.5}).spacing('sections'), 20.5);
    expect(view({'cards': 0}).spacing('cards'), 0);
    expect(view({'sections': 24}).spacing('sections'), 24);
    // Held to 0 to 64, and nothing but a number is a room.
    expect(view({'cards': 900}).spacing('cards'), 64);
    expect(view({'cards': -4}).spacing('cards'), isNull);
    expect(view({'cards': '4'}).spacing('cards'), isNull);
    expect(view({'cards': double.nan}).spacing('cards'), isNull);
    expect(view(8).spacing('cards'), isNull);
    // A section has the room between its cards alone.
    DashboardSection section(Object? spacing) => DashboardSection.fromJson({
      'cards': <Object?>[],
      'spacing': spacing,
    }, 's');
    expect(section(null).cardSpacing, isNull);
    expect(section({'cards': 20}).cardSpacing, 20);
    expect(section({'cards': 900}).cardSpacing, 64);
    expect(section({'sections': 20}).cardSpacing, isNull);
  });

  test('a view takes its own spacing, else its dashboard, else the usual', () {
    final usual = NativeDashboard.fromJson(_doc('usual'));
    final spaced = NativeDashboard.fromJson(
      _doc('spaced', spacing: {'cards': 4, 'sections': 20}, own: {'cards': 12}),
    );
    final m = DashboardMetrics.of(ScreenClass.regular);
    // With no spacing the metrics are the ones every dashboard had.
    expect(m.forView(usual, usual.view('home')), same(m));
    expect((m.gap, m.cardGap, m.sectionGap, m.columnGap), (8, 8, 12, 16));
    final home = m.forView(spaced, spaced.view('home'));
    expect((home.cardGap, home.sectionGap, home.columnGap), (4, 20, 20));
    // The view's own cards, with the sections of its dashboard.
    final own = m.forView(spaced, spaced.view('own'));
    expect((own.cardGap, own.sectionGap, own.columnGap), (12, 20, 20));
    // What a card keeps inside itself and what the docks are sized by
    // stay as they were, and so does every other size.
    expect((home.gap, own.gap), (8, 8));
    expect(dockPadding(home), dockPadding(m));
    expect((home.rowHeight, home.padding, home.radius), (56, 24, 24));
    // The same in edit mode and with a Text scale, a radius and an Icon
    // scale after it.
    expect(home.withTextScale(1.2).withRadius(4).withIconScale(2).cardGap, 4);
    expect(home.editing.cardGap, 4);
    expect(
      home.editing.columnGap - home.columnGap,
      m.editing.columnGap - m.columnGap,
    );
    // No dashboard and no view: as they are.
    expect(m.forView(null, null), same(m));
  });

  test('the cards and sections of a view stand as far apart as it says', () {
    final usual = NativeDashboard.fromJson(_doc('usual'));
    expect(
      rooms(usual, 'home'),
      closeRooms((
        beside: 8,
        under: 8,
        twoRows: 2 * 56 + 8,
        columns: 16,
        sections: 12,
        stack: 8,
      )),
    );
    expect(
      rooms(usual, 'home', c: ScreenClass.compact),
      closeRooms((
        beside: 6,
        under: 6,
        twoRows: 2 * 48 + 6,
        columns: 12,
        sections: 10,
        stack: 6,
      )),
    );
    final spaced = NativeDashboard.fromJson(
      _doc('spaced', spacing: {'cards': 4, 'sections': 20}, own: {'cards': 12}),
    );
    expect(
      rooms(spaced, 'home'),
      closeRooms((
        beside: 4,
        under: 4,
        twoRows: 2 * 56 + 4,
        columns: 20,
        sections: 20,
        stack: 4,
      )),
    );
    // A view's own room between cards, with its dashboard's between
    // sections. The same on a small screen: the room is in pixels.
    for (final c in [ScreenClass.regular, ScreenClass.compact]) {
      final row = c == ScreenClass.regular ? 56 : 48;
      expect(
        rooms(spaced, 'own', c: c),
        closeRooms((
          beside: 12,
          under: 12,
          twoRows: 2.0 * row + 12,
          columns: 20,
          sections: 20,
          stack: 12,
        )),
      );
    }
    // A section's own room between its cards goes over its view's and
    // its dashboard's: the first section's cards and the last one's stack.
    // The sections stay as far apart as the dashboard says.
    expect(
      rooms(spaced, 'parts'),
      closeRooms((
        beside: 20,
        under: 20,
        twoRows: 2 * 56 + 20,
        columns: 20,
        sections: 20,
        stack: 0,
      )),
    );
    expect(
      rooms(usual, 'parts'),
      closeRooms((
        beside: 20,
        under: 20,
        twoRows: 2 * 56 + 20,
        columns: 16,
        sections: 12,
        stack: 0,
      )),
    );
    // No room at all: the cards and the sections touch.
    final none = NativeDashboard.fromJson(
      _doc('none', spacing: {'cards': 0, 'sections': 0}),
    );
    expect(
      rooms(none, 'home'),
      closeRooms((
        beside: 0,
        under: 0,
        twoRows: 112,
        columns: 0,
        sections: 0,
        stack: 0,
      )),
    );
    // Only between sections: the cards keep the usual room.
    final wide = NativeDashboard.fromJson(
      _doc('wide', spacing: {'sections': 8}),
    );
    expect(
      rooms(wide, 'home'),
      closeRooms((
        beside: 8,
        under: 8,
        twoRows: 120,
        columns: 8,
        sections: 8,
        stack: 8,
      )),
    );
  });

  test('a card as tall as two rows stays two rows tall', () {
    // A To-do card showing its count and a plugin card not yet measured
    // are two rows: they line up with a two row card beside them at any
    // room between cards.
    final m = DashboardMetrics.of(ScreenClass.regular).withSpacing(cards: 20);
    final todo = DashboardCard.fromJson({
      'type': 'todo',
      'entity': 'todo.list',
      'layout': 'count',
    }, 'c');
    expect(cardAutoHeight(todo, 300, m), 2 * 56 + 20);
    final two = DashboardCard.fromJson({
      'type': 'tile',
      'grid_options': {'rows': 2},
    }, 't');
    expect(stackedHeight(two, 300, m), 2 * 56 + 20);
  });

  testWidgets('Dashboard settings has the spacing under Layout', (
    tester,
  ) async {
    final context = await contextOf(tester);
    var d = NativeDashboard.fromJson(_doc('d'));
    var groups = dashboardSettings(context, d, cardGap: 8, sectionGap: 16);
    expect(
      [for (final g in groups) g.key],
      [
        'order',
        'idle_return',
        'close_button',
        'entity_names',
        'popup',
        'popup_size',
        'popup_margins',
        'popup_appearance',
        'layout',
        'skin',
        'background',
      ],
    );
    final layout = groups.firstWhere((g) => g.key == 'layout');
    expect(layout.title, 'Layout');
    // Default to begin with, with no number to set.
    expect(
      [for (final r in layout.rows) r.id],
      ['spacing:cards', 'spacing:sections'],
    );
    final cards = row(groups, 'spacing:cards')!;
    expect(cards.kind, 'select');
    expect(cards.title, 'Space between cards');
    expect(cards.value, '');
    expect(cards.options, [('', 'Default'), ('own', 'Custom')]);
    expect(row(groups, 'spacing:sections')!.title, 'Space between sections');
    // Custom starts at the usual room on this screen.
    final doc = cards.applyDoc!(d.raw, 'own');
    expect(doc['spacing'], {'cards': 8});
    expect(
      row(groups, 'spacing:sections')!.applyDoc!(d.raw, 'own')['spacing'],
      {'sections': 16},
    );
    // A dashboard that never set it keeps its document.
    expect(d.raw.containsKey('spacing'), isFalse);

    d = NativeDashboard.fromJson({
      ...doc,
      'spacing': {'cards': 8, 'sections': 20},
    });
    groups = dashboardSettings(context, d, cardGap: 8, sectionGap: 16);
    expect(
      [for (final r in groups.firstWhere((g) => g.key == 'layout').rows) r.id],
      [
        'spacing:cards',
        'spacing:cards_value',
        'spacing:sections',
        'spacing:sections_value',
      ],
    );
    expect(row(groups, 'spacing:cards')!.value, 'own');
    final step = row(groups, 'spacing:cards_value')!;
    expect(step.kind, 'step');
    expect(step.title, 'Spacing');
    expect(step.parent, 'spacing:cards');
    expect(step.value, 8);
    expect(step.shown, '8 px');
    expect((step.least, step.most, step.step), (0, 64, 2));
    expect(step.cleaned(900), 64);
    expect(step.applyDoc!(d.raw, 4)['spacing'], {'cards': 4, 'sections': 20});
    expect(row(groups, 'spacing:sections_value')!.value, 20);
    // Custom again keeps the number. Default takes the entry away and
    // leaves the other, and the last one takes the key with it.
    expect(row(groups, 'spacing:cards')!.applyDoc!(d.raw, 'own')['spacing'], {
      'cards': 8,
      'sections': 20,
    });
    final back = row(groups, 'spacing:cards')!.applyDoc!(d.raw, '');
    expect(back['spacing'], {'sections': 20});
    expect(back['title'], 'd');
    final gone = withDashboardSpacing(back, 'sections', null);
    expect(gone.containsKey('spacing'), isFalse);
  });

  testWidgets('View settings has the spacing under Layout', (tester) async {
    final context = await contextOf(tester);
    final plain = DashboardView.fromJson({
      'path': 'v',
      'title': 'V',
      'max_columns': 2,
      'sections': <Object?>[],
    }, 0);
    var groups = viewSettings(
      context,
      plain,
      edges: (_) => 16,
      cardGap: 4,
      sectionGap: 20,
    );
    expect(
      [for (final g in groups) g.key],
      ['general', 'layout', 'margins', 'sizing', 'background', 'visibility'],
    );
    expect(
      [for (final r in groups.firstWhere((g) => g.key == 'layout').rows) r.id],
      ['max_columns', 'column_widths', 'spacing:cards', 'spacing:sections'],
    );
    final cards = row(groups, 'spacing:cards')!;
    expect(cards.title, 'Space between cards');
    expect(cards.value, '');
    // The view follows its dashboard until it has its own.
    expect(cards.options, [('', 'Dashboard default'), ('own', 'Custom')]);
    // Custom starts at what the view takes from its dashboard, so nothing
    // moves yet.
    final own = cards.apply!('own');
    expect(own['spacing'], {'cards': 4});
    expect(row(groups, 'spacing:sections')!.apply!('own')['spacing'], {
      'sections': 20,
    });

    groups = viewSettings(
      context,
      DashboardView.fromJson(own, 0),
      edges: (_) => 16,
      cardGap: 4,
      sectionGap: 20,
    );
    expect(
      [for (final r in groups.firstWhere((g) => g.key == 'layout').rows) r.id],
      [
        'max_columns',
        'column_widths',
        'spacing:cards',
        'spacing:cards_value',
        'spacing:sections',
      ],
    );
    final step = row(groups, 'spacing:cards_value')!;
    expect(step.value, 4);
    expect(step.shown, '4 px');
    expect(step.parent, 'spacing:cards');
    expect(step.apply!(10)['spacing'], {'cards': 10});
    final back = row(groups, 'spacing:cards')!.apply!('');
    expect(back.containsKey('spacing'), isFalse);
    expect(back['title'], 'V');
    expect(back['max_columns'], 2);
  });

  testWidgets('Section settings has the space between its cards', (
    tester,
  ) async {
    final context = await contextOf(tester);
    final view = DashboardView.fromJson(_view('v'), 0);
    final plain = <String, Object?>{'cards': <Object?>[], 'column_span': 2};
    var groups = sectionSettings(context, view, plain, cardGap: 12);
    expect([for (final g in groups) g.key], ['size', 'layout', 'visibility']);
    final layout = groups.firstWhere((g) => g.key == 'layout');
    expect(layout.title, 'Layout');
    // Between its cards alone: the room between sections is the view's.
    expect([for (final r in layout.rows) r.id], ['spacing:cards']);
    final cards = row(groups, 'spacing:cards')!;
    expect(cards.title, 'Space between cards');
    expect(cards.value, '');
    expect(cards.options, [('', 'View default'), ('own', 'Custom')]);
    // Custom starts at what the section takes from its view.
    final own = cards.apply!('own');
    expect(own['spacing'], {'cards': 12});
    expect(own['column_span'], 2);

    groups = sectionSettings(context, view, own, cardGap: 12);
    expect(
      [for (final r in groups.firstWhere((g) => g.key == 'layout').rows) r.id],
      ['spacing:cards', 'spacing:cards_value'],
    );
    final step = row(groups, 'spacing:cards_value')!;
    expect(step.title, 'Spacing');
    expect(step.value, 12);
    expect(step.shown, '12 px');
    expect(step.parent, 'spacing:cards');
    expect((step.least, step.most, step.step), (0, 64, 2));
    expect(step.apply!(30)['spacing'], {'cards': 30});
    final back = row(groups, 'spacing:cards')!.apply!('');
    expect(back.containsKey('spacing'), isFalse);
    expect(back['column_span'], 2);
  });

  testWidgets('Dock settings has its margins and the space between its '
      'cards', (tester) async {
    final context = await contextOf(tester);
    final plain = <String, Object?>{'edge': 'left', 'cards': <Object?>[]};
    List<SettingGroup> of(Map<String, Object?> dock) => dockSettings(
      context,
      dock,
      ScreenClass.regular,
      edges: (side) => side == 'right' ? 6 : 12,
      cardGap: 12,
    );
    var groups = of(plain);
    expect(
      [for (final g in groups) g.key],
      ['general', 'layout', 'margins', 'visibility'],
    );
    final layout = groups.firstWhere((g) => g.key == 'layout');
    expect(layout.title, 'Layout');
    expect([for (final r in layout.rows) r.id], ['spacing:cards']);
    final cards = row(groups, 'spacing:cards')!;
    expect(cards.title, 'Space between cards');
    expect(cards.value, '');
    expect(cards.options, [('', 'Default'), ('own', 'Custom')]);
    // Custom starts at the usual room between a dock's cards.
    final spaced = cards.apply!('own');
    expect(spaced['spacing'], {'cards': 12});

    final margins = groups.firstWhere((g) => g.key == 'margins');
    expect(margins.title, 'Margins');
    expect(
      [for (final r in margins.rows) (r.id, r.title, r.value, r.shown)],
      [
        ('margin:top', 'Top', 12, '12 px'),
        ('margin:left', 'Left', 12, '12 px'),
        ('margin:bottom', 'Bottom', 12, '12 px'),
        ('margin:right', 'Right', 6, '6 px'),
      ],
    );
    final left = row(groups, 'margin:left')!;
    expect(left.kind, 'step');
    expect((left.least, left.most, left.step), (0, 64, 2));
    expect(left.cleaned(900), 64);
    // One side is written and the others keep the usual room.
    final own = left.apply!(4);
    expect(own['margins'], {'left': 4});
    expect(own['edge'], 'left');
    groups = of({...own, 'spacing': spaced['spacing']});
    expect(row(groups, 'margin:top')!.apply!(0)['margins'], {
      'left': 4,
      'top': 0,
    });
    final step = row(groups, 'spacing:cards_value')!;
    expect(step.title, 'Spacing');
    expect(step.shown, '12 px');
    expect(step.apply!(2)['spacing'], {'cards': 2});
    expect(
      row(groups, 'spacing:cards')!.apply!('').containsKey('spacing'),
      isFalse,
    );

    // With nothing passed the dock is taken to stand alone on its edge.
    final alone = dockSettings(context, {
      'edge': 'bottom',
      'cards': <Object?>[],
    }, ScreenClass.compact);
    expect(
      [
        for (final r in alone.firstWhere((g) => g.key == 'margins').rows)
          r.value,
      ],
      [5, 9, 9, 9],
    );
    // A flat dock's cards fill it: it has neither group, and keeps what
    // it had for when it floats again.
    final flat = of({...own, 'style': 'flat'});
    expect([for (final g in flat) g.key], ['general', 'visibility']);
    final back = row(flat, 'style')!.apply!('floating');
    expect(back['margins'], {'left': 4});
  });

  test('the code editor takes the spacing of a dashboard and of a view', () {
    List<String> wrong(CodeScope scope, Map<String, Object?> part) => [
      for (final i in checkDashboardCode(scope, part))
        if (!i.warning) i.code,
    ];
    final view = {'path': 'a', 'sections': <Object?>[]};
    expect(
      wrong(CodeScope.view, {
        ...view,
        'spacing': {'cards': 4, 'sections': 20},
      }),
      isEmpty,
    );
    expect(
      wrong(CodeScope.dashboard, {
        'title': 'D',
        'spacing': {'cards': 0},
      }),
      isEmpty,
    );
    Map<String, Object?> withSection(Map<String, Object?> spacing) => {
      'path': 'a',
      'sections': [
        {'cards': <Object?>[], 'spacing': spacing},
      ],
    };
    expect(wrong(CodeScope.view, withSection({'cards': 20})), isEmpty);
    // A section sets nothing between sections.
    expect(wrong(CodeScope.view, withSection({'sections': 20})), isNotEmpty);
    expect(wrong(CodeScope.view, withSection({'cards': 65})), isNotEmpty);
    // A dock takes margins on its four sides and the room between its
    // cards.
    List<String> dockWrong(Map<String, Object?> more) =>
        wrong(CodeScope.dashboard, {
          'title': 'D',
          'docks': [
            {'edge': 'left', 'cards': <Object?>[], ...more},
          ],
        });
    expect(
      dockWrong({
        'margins': {'top': 0, 'left': 4, 'bottom': 64, 'right': 6.5},
        'spacing': {'cards': 2},
      }),
      isEmpty,
    );
    expect(
      dockWrong({
        'margins': {'left': 65},
      }),
      isNotEmpty,
    );
    expect(
      dockWrong({
        'margins': {'inner': 4},
      }),
      isNotEmpty,
    );
    expect(
      dockWrong({
        'spacing': {'sections': 4},
      }),
      isNotEmpty,
    );
    // Past the most, a word and an entry it does not have.
    for (final spacing in [
      {'cards': 65},
      {'sections': -1},
      {'cards': 'wide'},
      {'columns': 8},
    ]) {
      expect(
        wrong(CodeScope.view, {...view, 'spacing': spacing}),
        isNotEmpty,
        reason: '$spacing',
      );
    }
  });

  /// The dashboard as the kiosk draws one opened over it.
  Future<void> pumpOpened(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: ListenableBuilder(
          listenable: Listenable.merge([manager.current, manager.editor]),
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
                editor: manager.editor.value,
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Rect card(WidgetTester tester, String name) => tester.getRect(
    find.byWidgetPredicate(
      (w) => w is DashboardCardView && w.card.config['name'] == name,
    ),
  );
  Future<void> show(WidgetTester tester, String view) async {
    manager.viewPath.value = view;
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  /// The rooms of [view] as it is drawn.
  _Rooms drawn(WidgetTester tester, String view) => (
    beside: card(tester, 'b-$view').left - card(tester, 'a-$view').right,
    under: card(tester, 'c-$view').top - card(tester, 'a-$view').bottom,
    twoRows: card(tester, 'c-$view').height,
    columns: card(tester, 'e-$view').left - card(tester, 'b-$view').right,
    sections: card(tester, 'f-$view').top - card(tester, 'e-$view').bottom,
    stack: card(tester, 'g-$view').left - card(tester, 'f-$view').right,
  );

  /// Where the dock's cards are drawn.
  List<Rect> dock(WidgetTester tester) => [
    for (final n in ['dock-1', 'dock-2', 'dock-3']) card(tester, n),
  ];

  testWidgets('each view is drawn with its spacing and the docks keep '
      'theirs', (tester) async {
    expect(manager.open('usual', view: 'home'), isTrue);
    await pumpOpened(tester);
    expect(
      drawn(tester, 'home'),
      closeRooms((
        beside: 8,
        under: 8,
        twoRows: 120,
        columns: 16,
        sections: 12,
        stack: 8,
      )),
    );
    final docked = dock(tester);
    manager.close();
    await tester.pump();

    expect(manager.open('spaced', view: 'home'), isTrue);
    await tester.pump();
    await tester.pump();
    expect(
      drawn(tester, 'home'),
      closeRooms((
        beside: 4,
        under: 4,
        twoRows: 116,
        columns: 20,
        sections: 20,
        stack: 4,
      )),
    );
    // The dock, and the stack in it, are where the other dashboard has
    // them.
    expect(dock(tester), docked);

    // The view with a room of its own between cards.
    await show(tester, 'own');
    expect(
      drawn(tester, 'own'),
      closeRooms((
        beside: 12,
        under: 12,
        twoRows: 124,
        columns: 20,
        sections: 20,
        stack: 12,
      )),
    );
    expect(dock(tester), docked);
    // Sections with a room of their own, a stack in one of them too.
    await show(tester, 'parts');
    expect(
      drawn(tester, 'parts'),
      closeRooms((
        beside: 20,
        under: 20,
        twoRows: 132,
        columns: 20,
        sections: 20,
        stack: 0,
      )),
    );
    expect(dock(tester), docked);
    await show(tester, 'home');
    expect(drawn(tester, 'home').beside, closeTo(4, .01));
    expect(tester.takeException(), isNull);
  });

  testWidgets("a popup's cards keep the room its dashboard's cards keep", (
    tester,
  ) async {
    Future<double> apart(String id, Map<String, Object?>? spacing) async {
      await tester.runAsync(
        () => manager.put({
          'schema': 1,
          'id': id,
          'path': id,
          'title': id,
          'spacing': ?spacing,
          'views': [
            {
              'path': 'main',
              'title': 'Main',
              'sections': [
                {
                  'cards': [
                    {
                      'type': 'popup',
                      'hash': 'lights',
                      'cards': [_tile('p1'), _tile('p2')],
                    },
                  ],
                },
              ],
            },
          ],
        }),
      );
      expect(manager.open(id), isTrue);
      expect(manager.openPopup('lights'), isTrue);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: NativePopupLayer(manager: manager)),
        ),
      );
      await tester.pumpAndSettle();
      final room = card(tester, 'p2').left - card(tester, 'p1').right;
      manager.closePopup();
      await tester.pumpAndSettle();
      manager.close();
      return room;
    }

    expect(await apart('pop-usual', null), closeTo(8, .01));
    expect(await apart('pop-spaced', {'cards': 20}), closeTo(20, .01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a dock is drawn with its own margins and room between '
      'cards', (tester) async {
    expect(manager.open('usual', view: 'home'), isTrue);
    await pumpOpened(tester);
    // The usual room: 12 from the screen's left and bottom, 6 from the
    // view above it and 12 between its two cards.
    final usual = dock(tester);
    expect(usual[0].left, closeTo(12, .01));
    expect(800 - usual[2].bottom, closeTo(12, .01));
    expect(usual[2].top - (800 - 80), closeTo(6, .01));
    expect(usual[2].left - usual[1].right, closeTo(12, .01));
    final home = drawn(tester, 'home');
    manager.close();
    await tester.pump();

    final doc = _doc('docked');
    await tester.runAsync(
      () => manager.put({
        ...doc,
        'docks': [
          {
            ...((doc['docks'] as List).single as Map).cast<String, Object?>(),
            'margins': {'left': 40, 'bottom': 0, 'top': 20},
            'spacing': {'cards': 30},
          },
        ],
      }),
    );
    expect(manager.open('docked', view: 'home'), isTrue);
    await tester.pump();
    await tester.pump();
    final own = dock(tester);
    expect(own[0].left, closeTo(40, .01));
    expect(800 - own[2].bottom, closeTo(0, .01));
    expect(own[2].top - (800 - 80), closeTo(20, .01));
    expect(own[2].left - own[1].right, closeTo(30, .01));
    // The stack in the dock keeps the dock's room between its cards, and
    // the view is where it was: the dock takes the room it took.
    expect(usual[1].left - usual[0].right, closeTo(8, .01));
    expect(own[1].left - own[0].right, closeTo(30, .01));
    expect(drawn(tester, 'home'), closeRooms(home));
    expect(card(tester, 'a-home').topLeft, isNot(own[0].topLeft));

    // And in edit mode, changed there.
    manager.close();
    await tester.pump();
    expect(manager.edit('docked', view: 'home'), isTrue);
    await tester.pump();
    await tester.pump();
    final editor = manager.editor.value!;
    expect(dock(tester)[0].left, closeTo(40, .01));
    expect(dock(tester)[2].left - dock(tester)[1].right, closeTo(30, .01));
    editor.apply(
      replaceDock(editor.doc, 0, {
        ...dockAt(editor.doc, 0),
        'margins': {'left': 2},
        'spacing': {'cards': 0},
      }),
    );
    await tester.pump();
    await tester.pump();
    expect(dock(tester)[0].left, closeTo(2, .01));
    expect(dock(tester)[2].left - dock(tester)[1].right, closeTo(0, .01));
    expect(dock(tester)[1].left - dock(tester)[0].right, closeTo(0, .01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a spacing changed in edit mode shows at once', (tester) async {
    expect(manager.edit('usual', view: 'home'), isTrue);
    await pumpOpened(tester);
    final editor = manager.editor.value!;
    expect(drawn(tester, 'home').beside, closeTo(8, .01));
    expect(drawn(tester, 'home').stack, closeTo(8, .01));
    final apart = drawn(tester, 'home').columns;
    final docked = dock(tester);

    editor.apply(withDashboardSpacing(editor.doc, 'cards', 2));
    await tester.pump();
    await tester.pump();
    expect(drawn(tester, 'home').beside, closeTo(2, .01));
    expect(drawn(tester, 'home').under, closeTo(2, .01));
    expect(drawn(tester, 'home').twoRows, closeTo(114, .01));
    expect(drawn(tester, 'home').stack, closeTo(2, .01));
    expect(drawn(tester, 'home').columns, closeTo(apart, .01));
    expect(dock(tester), docked);

    // The outlines of edit mode keep their room around each section, so
    // the columns move apart by what the sections do.
    editor.apply(withDashboardSpacing(editor.doc, 'sections', 40));
    await tester.pump();
    await tester.pump();
    expect(drawn(tester, 'home').columns, closeTo(apart + 40 - 16, .01));
    expect(dock(tester), docked);
    // A section's own: its cards alone move, and the stack in the last
    // section when that one has its own.
    Map<String, Object?> section(int i) =>
        ((((editor.doc['views'] as List).first as Map)['sections'] as List)[i]
                as Map)
            .cast<String, Object?>();
    editor.apply(
      replaceSection(editor.doc, 0, 0, {
        ...section(0),
        'spacing': {'cards': 30},
      }),
    );
    await tester.pump();
    await tester.pump();
    expect(drawn(tester, 'home').beside, closeTo(30, .01));
    expect(drawn(tester, 'home').twoRows, closeTo(142, .01));
    expect(drawn(tester, 'home').stack, closeTo(2, .01));
    editor.apply(
      replaceSection(editor.doc, 0, 2, {
        ...section(2),
        'spacing': {'cards': 18},
      }),
    );
    await tester.pump();
    await tester.pump();
    expect(drawn(tester, 'home').stack, closeTo(18, .01));
    expect(drawn(tester, 'home').beside, closeTo(30, .01));
    expect(dock(tester), docked);
    // Nothing is stored until the edit is saved.
    expect(manager.dashboards.value['usual']!.spacing('cards'), isNull);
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
        () => commands.execute(name, {'id': 'usual', ...params}),
      ))!;
      expect(r.ok, isTrue, reason: '${r.error}');
      return (r.data as Map).cast<String, Object?>();
    }

    testWidgets('Dashboard settings and View settings list the spacing and '
        'save it', (tester) async {
      await host(tester);
      Future<List<Map>> rows(Map<String, Object?> target) async {
        final d = await run(tester, 'dashboardSettings', target);
        final layout = (d['groups'] as List).cast<Map>().firstWhere(
          (g) => g['key'] == 'layout',
        );
        return (layout['rows'] as List).cast<Map>();
      }

      String rev() => NativeDashboardManager.dashboardRev(
        manager.dashboards.value['usual']!,
      );
      const whole = {'target': 'dashboard'};
      const first = {'target': 'view', 'view': 0};
      expect(
        [for (final r in await rows(whole)) r['id']],
        ['spacing:cards', 'spacing:sections'],
      );
      await run(tester, 'dashboardSetting', {
        ...whole,
        'rev': rev(),
        'row': 'spacing:cards',
        'value': 'own',
      });
      // Its own starts at the usual room.
      expect(manager.dashboards.value['usual']!.raw['spacing'], {'cards': 8});
      final step = (await rows(
        whole,
      )).firstWhere((r) => r['id'] == 'spacing:cards_value');
      expect(step['value'], 8);
      expect(step['parent'], 'spacing:cards');
      await run(tester, 'dashboardSetting', {
        ...whole,
        'rev': rev(),
        'row': 'spacing:cards_value',
        'value': 4,
      });
      expect(manager.dashboards.value['usual']!.spacing('cards'), 4);

      // The view starts at its dashboard's between cards and at the usual
      // room between sections.
      expect(
        [for (final r in await rows(first)) r['id']],
        ['max_columns', 'column_widths', 'spacing:cards', 'spacing:sections'],
      );
      for (final between in ['cards', 'sections']) {
        await run(tester, 'dashboardSetting', {
          ...first,
          'rev': rev(),
          'row': 'spacing:$between',
          'value': 'own',
        });
      }
      final home = manager.dashboards.value['usual']!.view('home');
      expect(home.raw['spacing'], {'cards': 4, 'sections': 16});

      // A section starts at its view's.
      const part = {'target': 'section', 'view': 0, 'section': 1};
      expect([for (final r in await rows(part)) r['id']], ['spacing:cards']);
      await run(tester, 'dashboardSetting', {
        ...part,
        'rev': rev(),
        'row': 'spacing:cards',
        'value': 'own',
      });
      expect(
        manager.dashboards.value['usual']!.view('home').sections[1].raw,
        containsPair('spacing', {'cards': 4}),
      );
      expect(
        [for (final r in await rows(part)) r['id']],
        ['spacing:cards', 'spacing:cards_value'],
      );

      // A dock: the room it keeps where it stands, then its own.
      const bar = {'target': 'dock', 'dock': 0};
      final described = await run(tester, 'dashboardSettings', bar);
      final groups = (described['groups'] as List).cast<Map>();
      expect(
        [for (final g in groups) g['key']],
        ['general', 'layout', 'margins', 'visibility'],
      );
      final margins =
          (groups.firstWhere((g) => g['key'] == 'margins')['rows'] as List)
              .cast<Map>();
      expect(
        [for (final r in margins) (r['id'], r['value'])],
        [
          ('margin:top', 6),
          ('margin:left', 12),
          ('margin:bottom', 12),
          ('margin:right', 12),
        ],
      );
      await run(tester, 'dashboardSetting', {
        ...bar,
        'rev': rev(),
        'row': 'margin:left',
        'value': 4,
      });
      await run(tester, 'dashboardSetting', {
        ...bar,
        'rev': rev(),
        'row': 'spacing:cards',
        'value': 'own',
      });
      final saved = manager.dashboards.value['usual']!.docks.single;
      expect(saved.margin('left'), 4);
      expect(saved.raw['spacing'], {'cards': 12});
      expect(tester.takeException(), isNull);
    });

    testWidgets("the editor's picture is drawn with the spacing", (
      tester,
    ) async {
      await host(tester);
      final r = (await tester.runAsync(
        () => commands.execute('dashboardPreview', {
          'id': 'spaced',
          'view': 'own',
        }),
      ))!;
      expect(r.ok, isTrue, reason: '${r.error}');
      expect((r.data as Map)['failures'], isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
