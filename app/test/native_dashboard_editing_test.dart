import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_editing.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';

/// Two sections: a heading and two tiles, then one tile.
Map<String, Object?> doc() => {
  'schema': 1,
  'id': 'hall',
  'path': 'hall',
  'title': 'Hall',
  'views': [
    {
      'path': 'main',
      'title': 'Hall',
      'sections': [
        {
          'cards': [
            {'type': 'heading', 'heading': 'Lights'},
            {'type': 'tile', 'entity': 'light.a'},
            {'type': 'tile', 'entity': 'light.b'},
          ],
        },
        {
          'cards': [
            {'type': 'tile', 'entity': 'cover.c'},
          ],
        },
      ],
    },
  ],
};

List<List<String>> layout(Map<String, Object?> d) => [
  for (final s in NativeDashboard.fromJson(d).views.single.sections)
    [for (final c in s.cards) c.entity ?? c.type],
];

void main() {
  test('moves a card within its section and across into the next', () {
    final up = moveCard(doc(), (view: 0, section: 0, card: 2), -1)!;
    expect(layout(up.doc), [
      ['heading', 'light.b', 'light.a'],
      ['cover.c'],
    ]);
    expect(up.at, (view: 0, section: 0, card: 1));
    // Past the end of a section it opens the next one.
    final down = moveCard(doc(), (view: 0, section: 0, card: 2), 1)!;
    expect(layout(down.doc), [
      ['heading', 'light.a'],
      ['light.b', 'cover.c'],
    ]);
    expect(down.at, (view: 0, section: 1, card: 0));
    // A section a move empties stays, as in Home Assistant.
    final back = moveCard(doc(), (view: 0, section: 1, card: 0), -1)!;
    expect(layout(back.doc), [
      ['heading', 'light.a', 'light.b', 'cover.c'],
      <String>[],
    ]);
    expect(back.at, (view: 0, section: 0, card: 3));
    // Nothing before the first card of the first section.
    expect(moveCard(doc(), (view: 0, section: 0, card: 0), -1), isNull);
  });

  test('removes and duplicates cards', () {
    expect(layout(removeCard(doc(), (view: 0, section: 1, card: 0))), [
      ['heading', 'light.a', 'light.b'],
      <String>[],
    ]);
    final copy = duplicateCard(doc(), (view: 0, section: 0, card: 1));
    expect(layout(copy.doc).first, [
      'heading',
      'light.a',
      'light.a',
      'light.b',
    ]);
    expect(copy.at.card, 2);
  });

  test('adds a card to a section or in a new one', () {
    final into = addCard(doc(), 0, 1, newCard('tile'));
    expect(layout(into.doc).last, ['cover.c', 'tile']);
    expect(into.at, (view: 0, section: 1, card: 1));
    final fresh = addCard(doc(), 0, null, newCard('thermostat'));
    expect(layout(fresh.doc).length, 3);
    expect(fresh.at, (view: 0, section: 2, card: 0));
    // The new thermostat has its HVAC modes.
    expect(cardAt(fresh.doc, fresh.at)['features'], [
      {'type': 'climate-hvac-modes'},
    ]);
  });

  test('adds, moves, copies, widens and removes sections', () {
    final added = addSection(doc(), 0);
    expect(added.section, 2);
    expect(layout(added.doc).last, isEmpty);
    final up = moveSection(doc(), 0, 1, -1)!;
    expect(layout(up.doc).first, ['cover.c']);
    expect(up.section, 0);
    expect(moveSection(doc(), 0, 0, -1), isNull);
    // A drag drops a section at another one's place.
    final dropped = moveSectionTo(doc(), 0, 0, 1)!;
    expect(layout(dropped.doc).last.first, 'heading');
    expect(dropped.section, 1);
    expect(moveSectionTo(doc(), 0, 1, 1), isNull);
    expect(moveSectionTo(doc(), 0, 0, 5), isNull);
    final copy = duplicateSection(doc(), 0, 0);
    expect(layout(copy.doc).length, 3);
    expect(layout(copy.doc)[1], layout(doc())[0]);
    expect(layout(removeSection(doc(), 0, 0)), [
      ['cover.c'],
    ]);
    final wide = withSectionSpan(doc(), 0, 0, 2);
    expect(
      NativeDashboard.fromJson(wide).views.single.sections.first.columnSpan,
      2,
    );
    final narrow = withSectionSpan(wide, 0, 0, 1);
    expect(
      ((narrow['views'] as List).first as Map)['sections'].first,
      isNot(contains('column_span')),
    );
  });

  test('adds, moves, changes and removes views', () {
    final added = addView(doc(), 'Living Room');
    expect(added.path, 'living-room');
    final views = NativeDashboard.fromJson(added.doc).views;
    expect(views.length, 2);
    expect(
      views.last.sections.single.cards.single.config['heading'],
      'Living Room',
    );
    // A second view of the same name takes a free path.
    expect(addView(added.doc, 'Living Room').path, 'living-room-2');
    final moved = moveView(added.doc, 1, -1)!;
    expect(NativeDashboard.fromJson(moved).views.first.path, 'living-room');
    expect(moveView(added.doc, 0, -1), isNull);
    final named = withViewField(added.doc, 1, 'icon', 'mdi:sofa');
    expect(NativeDashboard.fromJson(named).views.last.icon, 'mdi:sofa');
    final plain = withViewField(named, 1, 'icon', null);
    expect(NativeDashboard.fromJson(plain).views.last.icon, isNull);
    expect(NativeDashboard.fromJson(removeView(added.doc, 1)!).views.length, 1);
    expect(removeView(doc(), 0), isNull);
  });

  test('places a section in a column, above another or at its bottom', () {
    // Two sections, both flowing on screen into column 0 and 1.
    final placed = placeSection(
      doc(),
      0,
      0,
      1,
      null,
      columns: [0, 1],
      count: 2,
    );
    final sections = NativeDashboard.fromJson(placed.doc).views.single.sections;
    expect(sections.map((s) => s.column), [1, 1]);
    expect(sections.last.cards.first.config['heading'], 'Lights');
    expect(placed.section, 1);
    expect(placed.order, [1, 0]);
    // Above a section of the column.
    final above = placeSection(doc(), 0, 1, 0, 0, columns: [0, 1], count: 2);
    expect(above.order, [1, 0]);
    expect(above.section, 0);
    // A view laid out by the shortest column keeps its column count.
    final view = NativeDashboard.fromJson(placed.doc).views.single;
    expect(view.maxColumns, 2);
    final added = addSectionTo(doc(), 0, 1, columns: [0, 0], count: 3);
    final after = NativeDashboard.fromJson(added.doc).views.single;
    expect(after.maxColumns, 3);
    expect(after.sections.map((s) => s.column), [0, 0, 1]);
  });

  test('column widths are shares of the view', () {
    final wide = withColumnWidths(
      withViewField(doc(), 0, 'max_columns', 3),
      0,
      [28, 44, 28],
    );
    final view = NativeDashboard.fromJson(wide).views.single;
    expect(view.columnWidths.map((w) => (w * 100).round()), [28, 44, 28]);
    // A shorter list is padded with its average.
    final two = NativeDashboard.fromJson(
      withColumnWidths(withViewField(doc(), 0, 'max_columns', 3), 0, [50, 50]),
    ).views.single;
    expect(two.columnWidths.length, 3);
  });

  test('cards go into the header and footer, and stay there', () {
    final added = addCard(doc(), 0, headerSection, newCard('heading'));
    expect(added.at, (view: 0, section: headerSection, card: 0));
    final view = NativeDashboard.fromJson(added.doc).views.single;
    expect(view.header!.cards.single.type, 'heading');
    expect(view.footer, isNull);
    // A header card does not move out of its band.
    expect(moveCard(added.doc, added.at, -1), isNull);
    expect(moveCard(added.doc, added.at, 1), isNull);
    final footer = addCard(added.doc, 0, footerSection, newCard('button'));
    final both = NativeDashboard.fromJson(footer.doc).views.single;
    expect(both.footer!.cards.single.type, 'button');
    final gone = removeCard(footer.doc, footer.at);
    expect(NativeDashboard.fromJson(gone).views.single.footer!.cards, isEmpty);
  });

  test('a card and a section are never picked together', () {
    final editor = DashboardEditor(doc());
    editor.select((view: 0, section: 0, card: 1));
    editor.selectSection(1);
    expect(editor.selected, isNull);
    expect(editor.selectedSection, 1);
    editor.select((view: 0, section: 0, card: 1));
    expect(editor.selectedSection, isNull);
  });

  test('sizes and fields write as Home Assistant keeps them', () {
    final card = withGrid({'type': 'tile'}, 15, 0);
    expect(card['grid_options'], {'columns': 12, 'rows': 1});
    expect(withField(card, 'name', ''), isNot(contains('name')));
    expect(withField(card, 'name', 'Hall')['name'], 'Hall');
    expect(tileFeaturesFor('light.a'), [
      'light-brightness',
      'light-color-temp',
      'toggle',
    ]);
    expect(tileFeaturesFor('fan.a'), [
      'fan-speed',
      'fan-preset-modes',
      'fan-oscillate',
      'fan-direction',
      'toggle',
    ]);
    expect(tileFeaturesFor('fan.a', {'supported_features': 1 | 8}), [
      'fan-speed',
      'fan-preset-modes',
      'toggle',
    ]);
    expect(tileFeaturesFor('fan.a', {'supported_features': 2 | 4}), [
      'fan-speed',
      'fan-oscillate',
      'fan-direction',
      'toggle',
    ]);
    expect(tileFeaturesFor('switch.a'), ['toggle']);
    expect(tileFeaturesFor('sensor.a'), isEmpty);
    expect(tileFeaturesFor('climate.a'), [
      'climate-hvac-modes',
      'target-temperature',
    ]);
    expect(tileFeaturesFor('lock.a'), ['lock-commands']);
    expect(tileFeaturesFor('alarm_control_panel.a'), ['alarm-modes']);
    expect(tileFeaturesFor('number.a'), ['numeric-input']);
    expect(tileFeaturesFor('input_number.a'), ['numeric-input']);
    expect(tileFeaturesFor('text.a'), ['text-input']);
    expect(tileFeaturesFor('input_text.a'), ['text-input']);
    expect(tileFeaturesFor('media_player.a'), ['media-player-volume-slider']);
    // With what the entity can do, a feature it cannot is left out.
    expect(
      tileFeaturesFor('light.a', {
        'supported_color_modes': ['brightness'],
      }),
      ['light-brightness', 'toggle'],
    );
    expect(tileFeaturesFor('cover.a'), ['cover-open-close', 'cover-position']);
    expect(tileFeaturesFor('cover.a', {'supported_features': 3}), [
      'cover-open-close',
    ]);
    expect(tileFeaturesFor('cover.a', {'supported_features': 15}), [
      'cover-open-close',
      'cover-position',
    ]);
  });

  test('the editor undoes and redoes, and never touches the original', () {
    final original = doc();
    final editor = DashboardEditor(original);
    final moved = moveCard(editor.doc, (view: 0, section: 0, card: 2), -1)!;
    editor.apply(moved.doc, select: moved.at);
    expect(editor.selected, moved.at);
    expect(editor.canUndo, isTrue);
    expect(layout(original).first, ['heading', 'light.a', 'light.b']);
    editor.undo();
    expect(layout(editor.doc).first, ['heading', 'light.a', 'light.b']);
    expect(editor.canRedo, isTrue);
    editor.redo();
    expect(layout(editor.doc).first, ['heading', 'light.b', 'light.a']);
    expect(
      editor.dashboard.views.single.sections.first.cards[1].entity,
      'light.b',
    );
  });
}
