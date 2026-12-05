import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';

void main() {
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

  SettingRow row(List<SettingGroup> groups, String id) =>
      groups.expand((g) => g.rows).firstWhere((r) => r.id == id);

  testWidgets('a tile describes its settings and applies them', (tester) async {
    final context = await contextOf(tester);
    final card = {'type': 'tile', 'entity': 'light.desk', 'name': 'Desk'};
    final groups = cardSettings(context, card, h24: false);
    expect(groups.map((g) => g.key), [
      'general',
      'appearance',
      'features',
      'actions',
      'visibility',
      'size',
    ]);
    // The tile's hide_state and state_content behind one dropdown.
    final none = row(groups, 'secondary_info').apply!('none');
    expect(none['hide_state'], true);
    final changed = row(groups, 'secondary_info').apply!('last_changed');
    expect(changed['state_content'], 'last_changed');
    expect(changed.containsKey('hide_state'), isFalse);
    // A new entity drops the features it does not offer.
    final withFeature = {
      ...card,
      'features': [
        {'type': 'light-brightness'},
      ],
    };
    final cover = row(
      cardSettings(context, withFeature, h24: false),
      'entity',
    ).apply!('cover.blind');
    expect(cover['features'], isNull);
    // The size as grid_options.
    final wide = row(groups, 'columns').apply!(12);
    expect((wide['grid_options'] as Map)['columns'], 12);
    expect(groups.first.toJson()['rows'], isA<List<Object?>>());
  });

  testWidgets('a card that fits its content keeps doing so until told', (
    tester,
  ) async {
    final context = await contextOf(tester);
    final card = {'type': 'mini-media-player'};
    var groups = cardSettings(context, card, h24: false);
    expect(row(groups, 'fit').value, isTrue);
    expect(groups.expand((g) => g.rows).any((r) => r.id == 'rows'), isFalse);
    // Width keeps the height its content's.
    final wide = row(groups, 'columns').apply!(6);
    expect(wide['grid_options'], {'columns': 6});
    // Off, Rows sets the height, under the switch.
    final fixed = row(groups, 'fit').apply!(false);
    expect((fixed['grid_options'] as Map)['rows'], 3);
    groups = cardSettings(context, fixed, h24: false);
    expect(row(groups, 'rows').parent, 'fit');
    final taller = row(groups, 'rows').apply!(4);
    // On again, the rows go.
    final back = row(cardSettings(context, taller, h24: false), 'fit').apply!(
      true,
    );
    expect(back['grid_options'], {'columns': 12});
    // A tile has no switch: its height is its rows.
    final tile = cardSettings(context, {'type': 'tile'}, h24: false);
    expect(tile.expand((g) => g.rows).any((r) => r.id == 'fit'), isFalse);
    expect(row(tile, 'rows').parent, isNull);
  });

  testWidgets('a clock follows its format and a view its margins', (
    tester,
  ) async {
    final context = await contextOf(tester);
    var groups = cardSettings(context, {'type': 'clock-weather'}, h24: false);
    expect(row(groups, 'hide_am_pm').value, true);
    final on24 = row(groups, 'time_format').apply!(true);
    expect(on24['time_format'], '24');
    groups = cardSettings(context, on24, h24: false);
    expect(
      groups.expand((g) => g.rows).any((r) => r.id == 'hide_am_pm'),
      isFalse,
    );
    final view = DashboardView.fromJson({
      'path': 'home',
      'max_columns': 2,
      'sections': <Object?>[],
    }, 0);
    final viewGroups = viewSettings(context, view, edges: (_) => 16);
    final margin = row(viewGroups, 'margin:left').apply!(40);
    expect(margin['margins'], {'left': 40});
    final widths = row(viewGroups, 'column_widths').apply!([30, 70]);
    expect(widths['column_widths'], [30, 70]);
    expect(
      row(viewGroups, 'column_widths').apply!(<int>[])['column_widths'],
      isNull,
    );
  });

  testWidgets('a dock and a Navigation card describe their settings', (
    tester,
  ) async {
    final context = await contextOf(tester);
    final dock = <String, Object?>{'edge': 'left'};
    final groups = dockSettings(context, dock, ScreenClass.regular);
    expect(row(groups, 'style').value, 'floating');
    expect(row(groups, 'style').apply!('flat')['style'], 'flat');
    expect(row(groups, 'size').value, 100);
    // A new edge starts at its own usual size.
    final bottom = row(groups, 'edge').apply!('bottom');
    expect(bottom, {'edge': 'bottom'});
    final d = NativeDashboard.fromJson({
      'schema': 1,
      'id': 'home',
      'path': 'home',
      'views': [
        {'path': 'main', 'title': 'Main'},
      ],
    });
    final nav = row(
      cardSettings(context, {'type': 'navigation'}, h24: false, views: d.views),
      'buttons',
    );
    expect(nav.value, [
      {
        'icon': 'mdi:view-dashboard-outline',
        'name': 'Main',
        'navigation_path': 'main',
      },
    ]);
    expect(nav.allowClear, isFalse);
    final own = nav.apply!([
      {
        'icon': 'mdi:calendar',
        'name': 'Calendar',
        'navigation_path': 'ks://calendar',
      },
    ]);
    expect((own['buttons'] as List).length, 1);
    expect(nav.apply!(null).containsKey('buttons'), isFalse);
  });
}
