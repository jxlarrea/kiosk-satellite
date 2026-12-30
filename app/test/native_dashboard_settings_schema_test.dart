import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_editing.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_skins.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/native_dashboard/fan_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/vacuum_card.dart';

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
      'colors',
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
    // With a feature on, it can sit beside the name. Not on a vertical
    // tile, nor before a feature is on.
    final position = row(
      cardSettings(context, withFeature, h24: false),
      'features_position',
    );
    expect(position.value, 'bottom');
    expect(position.apply!('inline')['features_position'], 'inline');
    expect(position.apply!('bottom').containsKey('features_position'), isFalse);
    bool offers(Map<String, Object?> c) => cardSettings(
      context,
      c,
      h24: false,
    ).expand((g) => g.rows).any((r) => r.id == 'features_position');
    expect(offers(card), isFalse);
    expect(offers({...withFeature, 'vertical': true}), isFalse);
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

  testWidgets('a Mini media player follows the kiosk or a media player', (
    tester,
  ) async {
    final context = await contextOf(tester);
    final card = {'type': 'mini-media-player'};
    var groups = cardSettings(context, card, h24: false);
    final player = row(groups, 'entity');
    expect(player.title, 'Player');
    expect(player.value, isNull);
    expect(player.domains, ['media_player']);
    // This kiosk's player is a pick of its own, listed first, so going
    // back to it needs no Clear.
    expect(player.allowClear, isFalse);
    expect(player.pinned?.id, '');
    expect(player.pinned?.name, "This kiosk's player");
    expect(player.toJson()['pinned'], {
      'name': "This kiosk's player",
      'sub': 'The player Now Playing shows on this kiosk.',
      'icon': 'mdi:tablet-cellphone',
    });
    expect(
      row(groups, 'player_note').title,
      'The player Now Playing shows on this kiosk.',
    );
    expect(row(groups, 'show_library').value, isTrue);
    // The kiosk's own player has no power to switch.
    expect(
      groups.expand((g) => g.rows).map((r) => r.id),
      isNot(contains('show_power')),
    );
    // A Home Assistant media player has no Music Library button and no
    // note about the kiosk's player.
    final den = player.apply!('media_player.den');
    expect(den['entity'], 'media_player.den');
    groups = cardSettings(context, den, h24: false);
    final ids = groups.expand((g) => g.rows).map((r) => r.id);
    expect(ids, isNot(contains('show_library')));
    expect(ids, isNot(contains('player_note')));
    // It gets a power button instead, under Appearance, on until it is
    // turned off.
    final appearance = groups.firstWhere((g) => g.key == 'appearance');
    final power = appearance.rows.firstWhere((r) => r.id == 'show_power');
    expect(power.title, 'Power button');
    expect(power.value, isTrue);
    final hidden = power.apply!(false);
    expect(hidden['show_power'], isFalse);
    expect(
      row(cardSettings(context, hidden, h24: false), 'show_power').value,
      isFalse,
    );
    expect(
      row(cardSettings(context, hidden, h24: false), 'show_power').apply!(true),
      den,
    );
    // This kiosk's player picked again, the card follows the kiosk.
    expect(row(groups, 'entity').apply!(null), card);
  });

  testWidgets('a Statistic card picks what it shows and its period', (
    tester,
  ) async {
    final context = await contextOf(tester);
    List<SettingGroup> of(Map<String, Object?> card) =>
        cardSettings(context, card, h24: false);
    // A new card is on today, and shows an average until it says.
    final card = newCard('statistic');
    expect(card, {
      'type': 'statistic',
      'period': {
        'calendar': {'period': 'day'},
      },
    });
    final groups = of(card);
    expect(groups.map((g) => g.key), [
      'general',
      'appearance',
      'actions',
      'colors',
      'visibility',
      'size',
    ]);
    expect(row(groups, 'entity').domains, ['sensor']);
    final stat = row(groups, 'stat_type');
    expect(stat.kind, 'choice');
    expect(stat.title, 'Statistic');
    expect(stat.value, 'mean');
    expect(stat.options, [
      ('mean', 'Average'),
      ('min', 'Min'),
      ('max', 'Max'),
      ('change', 'Change'),
    ]);
    expect(stat.apply!('change')['stat_type'], 'change');
    final period = row(groups, 'period');
    expect(period.kind, 'select');
    expect(period.title, 'Period');
    expect(period.value, 'today');
    expect(
      [for (final o in period.options) o.$2],
      [
        'Today',
        'Yesterday',
        'This week',
        'Last week',
        'This month',
        'Last month',
        'This year',
        'Last year',
      ],
    );
    // Each is written as Home Assistant's card writes it.
    expect(period.apply!('last_week')['period'], {
      'calendar': {'period': 'week', 'offset': -1},
    });
    expect(period.apply!('this_year')['period'], {
      'calendar': {'period': 'year'},
    });
    for (final name in statisticPeriods.keys) {
      expect(statisticPeriodName(statisticPeriodOf(name)), name);
      expect(row(of(period.apply!(name)), 'period').value, name, reason: name);
    }
    // A period typed by hand is Custom until one of the list is picked,
    // and picking Custom leaves it.
    final rolling = {
      ...card,
      'period': {
        'rolling_window': {
          'duration': {'hours': 6},
        },
      },
    };
    final custom = row(of(rolling), 'period');
    expect(custom.value, 'custom');
    expect(custom.options.last, ('custom', 'Custom'));
    expect(custom.apply!('custom'), rolling);
    expect(custom.apply!('today')['period'], {
      'calendar': {'period': 'day'},
    });
    // The unit, the icon and its color.
    expect(row(groups, 'unit').apply!(' kWh ')['unit'], 'kWh');
    expect(row(groups, 'icon').apply!('mdi:flash')['icon'], 'mdi:flash');
    expect(row(groups, 'color').apply!('amber')['color'], 'amber');
    // What it shows with no stat type follows the entity's state class.
    expect(statisticTypeOf(null), 'mean');
    expect(statisticTypeOf('sum'), 'mean');
    expect(statisticTypeOf(null, stateClass: 'total_increasing'), 'change');
    expect(statisticTypeOf(null, stateClass: 'total'), 'change');
    expect(statisticTypeOf(null, stateClass: 'measurement'), 'mean');
    expect(statisticTypeOf('max', stateClass: 'total'), 'max');
  });

  testWidgets('an Image card picks the entity it shows the name and state of', (
    tester,
  ) async {
    final context = await contextOf(tester);
    List<SettingGroup> of(Map<String, Object?> card) =>
        cardSettings(context, card, h24: false);
    bool has(List<SettingGroup> groups, String id) =>
        groups.expand((g) => g.rows).any((r) => r.id == id);
    const card = <String, Object?>{'type': 'picture', 'image': '/local/a.png'};
    final plain = of(card);
    // The entity whose picture shows, and the one whose name and state do.
    expect(row(plain, 'image_entity').title, 'Image entity');
    final entity = row(plain, 'entity');
    expect(entity.title, 'Entity');
    expect(entity.allowClear, isTrue);
    expect(entity.domains, isNull);
    // Its name and the switches come with the entity.
    for (final id in [
      'name',
      'show_name',
      'show_state',
      'show_last_updated',
    ]) {
      expect(has(plain, id), isFalse, reason: id);
    }
    final picked = entity.apply!('sensor.charger');
    expect(picked, {...card, 'entity': 'sensor.charger'});
    final groups = of(picked);
    expect(row(groups, 'show_name').value, isTrue);
    expect(row(groups, 'show_state').value, isTrue);
    // The last update is off until asked for (#2199).
    final updated = row(groups, 'show_last_updated');
    expect(updated.title, 'Show last updated');
    expect(updated.value, isFalse);
    final on = updated.apply!(true);
    expect(on, {...picked, 'show_last_updated': true});
    expect(row(of(on), 'show_last_updated').apply!(false), picked);
    // Only off is written.
    final hidden = row(groups, 'show_name').apply!(false);
    expect(hidden['show_name'], isFalse);
    expect(row(of(hidden), 'show_name').apply!(true), picked);
    expect(row(groups, 'show_state').apply!(false)['show_state'], isFalse);
    expect(row(groups, 'name').apply!(' Car ')['name'], 'Car');
    // Cleared, the card is a plain picture again.
    expect(row(groups, 'entity').apply!(null), card);
    // A tap and a hold open more info once it has an entity.
    expect(defaultTapKind('picture', null), isNull);
    expect(defaultHoldKind('picture', null), isNull);
    expect(defaultTapKind('picture', 'light.desk'), 'more-info');
    expect(defaultHoldKind('picture', 'light.desk'), 'more-info');
  });

  testWidgets('a Grid card sets its columns and a Tabs card its alignment', (
    tester,
  ) async {
    final context = await contextOf(tester);
    List<SettingGroup> of(Map<String, Object?> card) =>
        cardSettings(context, card, h24: false);
    bool has(List<SettingGroup> groups, String id) =>
        groups.expand((g) => g.rows).any((r) => r.id == id);
    // A grid has its columns and its cards, and no entity or name.
    final grid = newCard('grid');
    final groups = of(grid);
    expect(groups.first.key, 'general');
    expect(groups.map((g) => g.key), contains('cards'));
    expect(has(groups, 'entity'), isFalse);
    expect(has(groups, 'name'), isFalse);
    final columns = row(groups, 'grid_columns');
    expect(columns.kind, 'step');
    expect(columns.title, 'Columns');
    expect(columns.value, 3);
    expect((columns.least, columns.most), (1, 6));
    expect(columns.apply!(2)['columns'], 2);
    // Three is the default, left out.
    expect(row(of(columns.apply!(2)), 'grid_columns').apply!(3), grid);
    expect(row(groups, 'cards').holder, 'grid');
    // Square cells are off until asked, and only on is written.
    final square = row(groups, 'square');
    expect(square.kind, 'switch');
    expect(square.title, 'Square cells');
    expect(square.value, isFalse);
    final squared = square.apply!(true);
    expect(squared['square'], isTrue);
    expect(row(of(squared), 'square').value, isTrue);
    expect(row(of(squared), 'square').apply!(false), grid);
    expect(has(of({'type': 'vertical-stack', 'cards': []}), 'square'), false);
    // No other card has the row.
    expect(
      has(of({'type': 'vertical-stack', 'cards': []}), 'grid_columns'),
      false,
    );

    // A Tabs card's row of tabs starts on the left.
    const tabs = <String, Object?>{'type': 'tabs', 'cards': <Object?>[]};
    final alignment = row(of(tabs), 'alignment');
    expect(alignment.kind, 'choice');
    expect(alignment.title, 'Alignment');
    expect(alignment.value, 'start');
    expect(alignment.options, [
      ('start', 'Left'),
      ('center', 'Center'),
      ('end', 'Right'),
    ]);
    final centered = alignment.apply!('center');
    expect(centered['alignment'], 'center');
    expect(row(of(centered), 'alignment').value, 'center');
    expect(alignment.apply!('end')['alignment'], 'end');
    // Left writes nothing, so a card that never set it keeps its document.
    expect(row(of(centered), 'alignment').apply!('start'), tabs);
    expect(has(of({'type': 'swipe', 'cards': []}), 'alignment'), isFalse);

    // A Digital clock's lines are centered until set (#1884).
    const clock = <String, Object?>{'type': 'clock'};
    final clockAlignment = row(of(clock), 'alignment');
    expect(clockAlignment.kind, 'choice');
    expect(clockAlignment.title, 'Alignment');
    expect(clockAlignment.value, 'center');
    expect(clockAlignment.options, [
      ('start', 'Left'),
      ('center', 'Center'),
      ('end', 'Right'),
    ]);
    final left = clockAlignment.apply!('start');
    expect(left['alignment'], 'start');
    expect(row(of(left), 'alignment').value, 'start');
    expect(clockAlignment.apply!('end')['alignment'], 'end');
    // Center writes nothing.
    expect(row(of(left), 'alignment').apply!('center'), clock);

    // A Digital clock's font and font weight are the Clock screensaver's,
    // with Default first for the skin's font and a light time (#2055).
    final font = row(of(clock), 'font');
    expect(font.kind, 'select');
    expect(font.title, 'Font Family');
    expect(font.value, 'default');
    expect(font.options, [
      ('default', 'Default'),
      ('rubik', 'Rubik'),
      ('nunito', 'Nunito'),
      ('inter', 'Inter'),
      ('oswald', 'Oswald'),
      ('roboto_slab', 'Roboto Slab'),
      ('system', 'System'),
      ('serif', 'Serif'),
      ('condensed', 'Condensed'),
      ('monospace', 'Monospace'),
      ('casual', 'Casual'),
      ('cursive', 'Cursive'),
      ('lcd', 'LCD'),
    ]);
    final slab = font.apply!('roboto_slab');
    expect(slab['font'], 'roboto_slab');
    expect(row(of(slab), 'font').value, 'roboto_slab');
    // Default writes nothing, and a font the app lacks reads as Default.
    expect(row(of(slab), 'font').apply!('default'), clock);
    expect(row(of({...clock, 'font': 'comic'}), 'font').value, 'default');

    final weight = row(of(clock), 'font_weight');
    expect(weight.kind, 'select');
    expect(weight.title, 'Font weight');
    expect(weight.value, 'default');
    expect(weight.options, [
      ('default', 'Default'),
      ('light', 'Light'),
      ('regular', 'Regular'),
      ('medium', 'Medium'),
      ('bold', 'Bold'),
      ('black', 'Black'),
    ]);
    final bold = weight.apply!('bold');
    expect(bold['font_weight'], 'bold');
    expect(row(of(bold), 'font_weight').value, 'bold');
    expect(row(of(bold), 'font_weight').apply!('default'), clock);
    expect(
      row(of({...clock, 'font_weight': 'heavy'}), 'font_weight').value,
      'default',
    );
    // Only the Digital clock has them.
    expect(has(of({'type': 'clock-weather'}), 'font'), isFalse);
    expect(has(of({'type': 'clock-weather'}), 'font_weight'), isFalse);
  });

  testWidgets('a badge has colors by state of its own', (tester) async {
    final context = await contextOf(tester);
    const card = <String, Object?>{
      'type': 'badges',
      'entities': [
        'binary_sensor.window',
        {'entity': 'binary_sensor.door', 'name': 'Door'},
      ],
    };
    List<SettingGroup> of(Map<String, Object?> c, int i) =>
        badgeSettings(context, c, i);
    final groups = of(card, 1);
    expect(groups.map((g) => g.key), [
      'general',
      'actions',
      'colors',
      'visibility',
    ]);
    final colors = groups.singleWhere((g) => g.key == 'colors');
    expect(colors.title, 'Colors and icons by state');
    final rules = colors.rows.single;
    expect(rules.id, 'color_rules');
    expect(rules.kind, 'color_rules');
    expect(rules.title, 'Colors and icons by state');
    expect(rules.value, isEmpty);
    // The icon and both colors, about the badge's own entity until a
    // condition names another.
    expect(rules.options, [
      ('icon', 'Icon'),
      ('color', 'Icon color'),
      ('background_color', 'Background color'),
    ]);
    expect(rules.shown, 'binary_sensor.door');
    expect(rules.placeholder, "The badge's entity");
    // A rule goes on that badge alone, and the card keeps the rest.
    final next = rules.apply!([
      {
        'conditions': [
          {'condition': 'state', 'state': 'on'},
        ],
        'color': 'red',
        'background_color': '',
        'icon': 'mdi:door-open',
      },
    ]);
    expect(next['entities'], [
      {'entity': 'binary_sensor.window'},
      {
        'entity': 'binary_sensor.door',
        'name': 'Door',
        'color_rules': [
          {
            'conditions': [
              {'condition': 'state', 'state': 'on'},
            ],
            'icon': 'mdi:door-open',
            'color': 'red',
          },
        ],
      },
    ]);
    expect(next.containsKey('color_rules'), isFalse);
    expect(row(of(next, 1), 'color_rules').value, hasLength(1));
    expect(row(of(next, 0), 'color_rules').value, isEmpty);
    // The last rule removed leaves the badge as it was.
    expect(
      (row(of(next, 1), 'color_rules').apply!(const <Object?>[])['entities']
          as List)[1],
      {'entity': 'binary_sensor.door', 'name': 'Door'},
    );
    // A badge written as its entity ID alone takes rules too.
    final first = row(of(card, 0), 'color_rules').apply!([
      {'color': 'green'},
    ]);
    expect((first['entities'] as List).first, {
      'entity': 'binary_sensor.window',
      'color_rules': [
        {'color': 'green'},
      ],
    });
  });

  testWidgets('a Button card shows or hides its name, icon and state '
      '(issue #1853)', (tester) async {
    final context = await contextOf(tester);
    List<SettingGroup> of(Map<String, Object?> card) =>
        cardSettings(context, card, h24: false);
    const card = <String, Object?>{'type': 'button', 'entity': 'light.desk'};
    final groups = of(card);
    final appearance = groups.singleWhere((g) => g.key == 'appearance');
    final ids = [for (final r in appearance.rows) r.id];
    // The three switches together, in the order the card draws them.
    expect(
      ids.sublist(ids.indexOf('show_name'), ids.indexOf('show_name') + 3),
      ['show_name', 'show_icon', 'show_state'],
    );
    // The name and the icon show until turned off, and only off is
    // written, so a card that never set them keeps its document.
    for (final (id, title) in [
      ('show_name', 'Show name'),
      ('show_icon', 'Show icon'),
    ]) {
      final shown = row(groups, id);
      expect(shown.kind, 'switch', reason: id);
      expect(shown.title, title);
      expect(shown.value, isTrue, reason: id);
      final hidden = shown.apply!(false);
      expect(hidden[id], isFalse, reason: id);
      expect(row(of(hidden), id).value, isFalse, reason: id);
      expect(row(of(hidden), id).apply!(true), card, reason: id);
      expect(shown.apply!(true), card, reason: id);
    }
    // The state shows once asked, as before.
    expect(row(groups, 'show_state').value, isFalse);
    expect(row(groups, 'show_state').apply!(true)['show_state'], isTrue);
    // A Tile has Show name alone: its icon always shows, and its state
    // is under Secondary info.
    final tile = of({'type': 'tile', 'entity': 'light.desk'});
    for (final id in ['show_icon', 'show_state']) {
      expect(
        tile.expand((g) => g.rows).any((r) => r.id == id),
        isFalse,
        reason: id,
      );
    }
  });

  testWidgets('a Tile and a Light card show or hide their name, and an '
      'Entities card each of its rows\' (issue #1853)', (tester) async {
    final context = await contextOf(tester);
    List<SettingGroup> of(Map<String, Object?> card) =>
        cardSettings(context, card, h24: false);
    for (final type in ['tile', 'light']) {
      final card = <String, Object?>{'type': type, 'entity': 'light.desk'};
      final groups = of(card);
      // Under Appearance, a switch that is on until turned off.
      final appearance = groups.singleWhere((g) => g.key == 'appearance');
      final shown = appearance.rows.singleWhere((r) => r.id == 'show_name');
      expect(shown.kind, 'switch', reason: type);
      expect(shown.title, 'Show name', reason: type);
      expect(shown.value, isTrue, reason: type);
      // Only off is written, so a card that never set it keeps its
      // document.
      expect(shown.apply!(true), card, reason: type);
      final hidden = shown.apply!(false);
      expect(hidden, {...card, 'show_name': false}, reason: type);
      expect(row(of(hidden), 'show_name').value, isFalse, reason: type);
      expect(row(of(hidden), 'show_name').apply!(true), card, reason: type);
      // Off keeps the card's own name for when it shows again.
      final named = {...card, 'name': 'Desk lamp'};
      final kept = row(of(named), 'show_name').apply!(false);
      expect(kept, {...named, 'show_name': false}, reason: type);
      expect(row(of(kept), 'show_name').apply!(true), named, reason: type);
      // A card that came with a name of no text, as Home Assistant's
      // editor writes for an emptied Name field, reads as off, and on
      // takes that name away.
      for (final name in ['', ' ']) {
        final blank = {...card, 'name': name};
        expect(row(of(blank), 'show_name').value, isFalse, reason: type);
        expect(row(of(blank), 'show_name').apply!(true), card, reason: type);
      }
    }
    // Each row of an Entities card takes the switch, in its own dialog.
    // No other list of entities does.
    final entities = row(
      of({
        'type': 'entities',
        'entities': ['light.desk'],
      }),
      'entities',
    );
    expect(entities.rowNames, isTrue);
    expect(entities.toJson()['rowNames'], isTrue);
    expect(entities.withApply((v) => const {}).rowNames, isTrue);
    for (final type in ['glance', 'badges', 'mini-graph', 'map']) {
      final other = row(
        of({
          'type': type,
          'entities': ['light.desk'],
        }),
        'entities',
      );
      expect(other.rowNames, isFalse, reason: type);
      expect(other.toJson().containsKey('rowNames'), isFalse, reason: type);
    }
    final scenes = row(
      of({
        'type': 'light',
        'entity': 'light.desk',
        'scenes': ['scene.read'],
      }),
      'scenes',
    );
    expect(scenes.rowNames, isFalse);
    // A select is a chip too, beside the scenes and scripts.
    expect(scenes.domains, ['scene', 'script', 'select', 'input_select']);
    // What the switch of a row writes.
    const plain = <String, Object?>{'entity': 'light.desk', 'name': 'Desk'};
    expect(showsOwnName(plain), isTrue);
    expect(withNameShown(plain, true), plain);
    expect(withNameShown(plain, false), {...plain, 'show_name': false});
    expect(showsOwnName(withNameShown(plain, false)), isFalse);
    expect(withNameShown(withNameShown(plain, false), true), plain);
    expect(showsOwnName(const {'entity': 'light.desk', 'name': ''}), isFalse);
    expect(withNameShown(const {'entity': 'light.desk', 'name': ''}, true), {
      'entity': 'light.desk',
    });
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
    // Seconds off until asked (#1797), and gone with the clock.
    final seconds = row(groups, 'show_seconds');
    expect(seconds.value, isFalse);
    expect(seconds.apply!(true)['show_seconds'], isTrue);
    expect(
      cardSettings(context, {
        'type': 'clock-weather',
        'hide_clock': true,
      }, h24: false).expand((g) => g.rows).any((r) => r.id == 'show_seconds'),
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
    // The order of the views is the dashboard's own setting, not a view's.
    expect(viewGroups.any((g) => g.key == 'order'), isFalse);
    NativeDashboard dashboard(List<String> paths) => NativeDashboard.fromJson({
      'schema': 1,
      'id': 'd',
      'path': 'd',
      'views': [
        for (final p in paths) {'path': p, 'title': p, 'sections': <Object?>[]},
      ],
    });
    // One view has no order to set. Beside others, View order lists them
    // and sets their order in the dashboard.
    expect(dashboardSettings(context, dashboard(['home'])).map((g) => g.key), [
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
    ]);
    final views = dashboard(['home', 'lights', 'climate']).views;
    final ordered = dashboardSettings(
      context,
      dashboard(['home', 'lights', 'climate']),
    );
    expect(ordered.map((g) => g.key), [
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
    ]);
    final order = row(ordered, 'view_order');
    expect(
      [for (final v in order.value as List) (v as Map)['path']],
      ['home', 'lights', 'climate'],
    );
    final doc = order.applyDoc!(
      {
        'views': [
          for (final v in views) {'path': v.path},
        ],
        'docks': [
          {
            'edge': 'left',
            'cards': [
              {
                'type': 'navigation',
                'buttons': [
                  {'navigation_path': 'home'},
                  {'navigation_path': 'ks://calendar'},
                  {'navigation_path': 'lights'},
                  {'navigation_path': 'climate'},
                ],
              },
            ],
          },
        ],
      },
      [
        {'path': 'climate'},
        {'path': 'home'},
        {'path': 'lights'},
      ],
    );
    expect(
      [for (final v in doc['views'] as List) (v as Map)['path']],
      ['climate', 'home', 'lights'],
    );
    // A Navigation card's own buttons for views follow, and its link keeps
    // its place.
    final nav = ((doc['docks'] as List).single as Map)['cards'] as List;
    expect(
      [
        for (final b in (nav.single as Map)['buttons'] as List)
          (b as Map)['navigation_path'],
      ],
      ['climate', 'ks://calendar', 'home', 'lights'],
    );
  });

  testWidgets('Dashboard settings give a dashboard a skin of its own '
      '(#1883)', (tester) async {
    final context = await contextOf(tester);
    dashboardSkins.replaceAll({
      'plugin:neon-skins/neon': const DashboardSkin(
        name: 'Neon',
        light: SkinMode(dark: false),
        dark: SkinMode(dark: true),
      ),
    });
    addTearDown(() => dashboardSkins.replaceAll(const {}));
    Map<String, Object?> doc([Object? skin]) => {
      'schema': 1,
      'id': 'd',
      'path': 'd',
      'views': [
        {'path': 'home', 'title': 'Home', 'sections': <Object?>[]},
      ],
      'skin': ?skin,
    };
    List<SettingGroup> of(Map<String, Object?> d) =>
        dashboardSettings(context, NativeDashboard.fromJson(d));

    // A dashboard that never set one wears the skin of Settings.
    expect(NativeDashboard.fromJson(doc()).skin, isNull);
    final group = of(doc()).singleWhere((g) => g.key == 'skin');
    expect(group.title, 'Skin');
    expect([for (final r in group.rows) r.id], ['skin']);
    final shown = row(of(doc()), 'skin');
    expect(shown.kind, 'select');
    expect(shown.title, 'Skin');
    expect(shown.value, '');
    // The skin of Settings first, then every skin, a plugin's included.
    expect(shown.options, [
      ('', 'Same as Settings'),
      ('default', 'Default'),
      ('glass', 'Glass'),
      ('notebook', 'Notebook'),
      ('wood', 'Wood'),
      ('linen', 'Linen'),
      ('plugin:neon-skins/neon', 'Neon'),
    ]);

    // A skin of its own is the only value written.
    final wood = shown.applyDoc!(doc(), 'wood');
    expect(wood['skin'], 'wood');
    expect(NativeDashboard.fromJson(wood).skin, 'wood');
    expect(row(of(wood), 'skin').value, 'wood');
    // The Default skin is a skin of its own too, not the one of Settings.
    expect(shown.applyDoc!(doc(), 'default')['skin'], 'default');
    // Same as Settings leaves the document as it was before.
    expect(row(of(wood), 'skin').applyDoc!(wood, ''), doc());
    expect(shown.applyDoc!(doc(), ''), doc());

    // A plugin's skin whose plugin is gone stays in the list, named so.
    final gone = row(of(doc('plugin:gone/skin')), 'skin');
    expect(gone.value, 'plugin:gone/skin');
    expect(gone.options.last, ('plugin:gone/skin', 'Unavailable plugin skin'));
    // Nothing but text names a skin in a file changed by hand.
    expect(NativeDashboard.fromJson(doc(true)).skin, isNull);
    expect(NativeDashboard.fromJson(doc(' ')).skin, isNull);
  });

  testWidgets('Dashboard settings turn Short entity names on and back off '
      '(#1875)', (tester) async {
    final context = await contextOf(tester);
    Map<String, Object?> doc([Object? short]) => {
      'schema': 1,
      'id': 'd',
      'path': 'd',
      'views': [
        {'path': 'home', 'title': 'Home', 'sections': <Object?>[]},
      ],
      'short_names': ?short,
    };
    List<SettingGroup> of(Map<String, Object?> d) =>
        dashboardSettings(context, NativeDashboard.fromJson(d));

    // A dashboard that never set it shows Home Assistant's full names.
    expect(NativeDashboard.fromJson(doc()).shortNames, isFalse);
    final group = of(doc()).singleWhere((g) => g.key == 'entity_names');
    expect(group.title, 'Entity names');
    expect(
      [for (final r in group.rows) r.id],
      ['short_names', 'short_names_note'],
    );
    final shown = row(of(doc()), 'short_names');
    expect(shown.kind, 'switch');
    expect(shown.title, 'Short entity names');
    expect(shown.value, isFalse);

    // On is the only value written.
    final on = shown.applyDoc!(doc(), true);
    expect(on['short_names'], isTrue);
    expect(NativeDashboard.fromJson(on).shortNames, isTrue);
    expect(row(of(on), 'short_names').value, isTrue);
    // Off again leaves the document as it was before.
    expect(row(of(on), 'short_names').applyDoc!(on, false), doc());
    expect(shown.applyDoc!(doc(), false), doc());
    // Anything but true in a file changed by hand keeps the full names.
    expect(NativeDashboard.fromJson(doc('yes')).shortNames, isFalse);
    expect(NativeDashboard.fromJson(doc(false)).shortNames, isFalse);
  });

  testWidgets('Dashboard settings turn a dashboard\'s close button off and '
      'back on', (tester) async {
    final context = await contextOf(tester);
    Map<String, Object?> doc([Object? close]) => {
      'schema': 1,
      'id': 'd',
      'path': 'd',
      'views': [
        {'path': 'home', 'title': 'Home', 'sections': <Object?>[]},
      ],
      'close_button': ?close,
    };
    List<SettingGroup> of(Map<String, Object?> d) =>
        dashboardSettings(context, NativeDashboard.fromJson(d));

    // A dashboard that never set it shows its button, and the switch is on.
    expect(NativeDashboard.fromJson(doc()).closeButton, isTrue);
    final group = of(doc()).singleWhere((g) => g.key == 'close_button');
    expect(group.title, 'Close button');
    expect(
      [for (final r in group.rows) r.id],
      ['close_button', 'close_button_note'],
    );
    final shown = row(of(doc()), 'close_button');
    expect(shown.kind, 'switch');
    expect(shown.title, 'Show close button');
    expect(shown.value, isTrue);

    // Off is the only value written.
    final off = shown.applyDoc!(doc(), false);
    expect(off['close_button'], isFalse);
    expect(NativeDashboard.fromJson(off).closeButton, isFalse);
    expect(row(of(off), 'close_button').value, isFalse);
    // On again leaves the document as it was before.
    expect(row(of(off), 'close_button').applyDoc!(off, true), doc());
    // Turning on a button that is on writes nothing.
    expect(shown.applyDoc!(doc(), true), doc());
    // Anything but false in a file changed by hand keeps the button.
    expect(NativeDashboard.fromJson(doc('no')).closeButton, isTrue);
    expect(NativeDashboard.fromJson(doc(true)).closeButton, isTrue);
  });

  testWidgets('a cover\'s Open and Close buttons each have a switch to ask '
      'first, on a Cover card and on a Tile\'s feature', (tester) async {
    final context = await contextOf(tester);
    List<String> ids(Map<String, Object?> card) => [
      for (final g in cardSettings(context, card, h24: false))
        for (final r in g.rows) r.id,
    ];
    SettingRow of(Map<String, Object?> card, String id) =>
        row(cardSettings(context, card, h24: false), id);

    // What the buttons read: which of them asks, and with what.
    expect(coverConfirmation(null, 'open_cover'), isNull);
    expect(coverConfirmation({'open': true}, 'open_cover'), isTrue);
    expect(coverConfirmation({'open': true}, 'close_cover'), isNull);
    expect(
      coverConfirmation({'close': true, 'text': ' Sure? '}, 'close_cover'),
      {'text': 'Sure?'},
    );
    // Stop and a slider never ask, and a value of the wrong kind asks
    // nothing.
    final all = {'open': true, 'close': true, 'text': 'Sure?'};
    expect(coverConfirmation(all, 'stop_cover'), isNull);
    expect(coverConfirmation(all, 'set_cover_position'), isNull);
    expect(coverConfirmation(true, 'open_cover'), isNull);
    expect(coverConfirmation({'open': 'yes'}, 'open_cover'), isNull);
    expect(coverConfirmation({'open': true, 'text': 7}, 'open_cover'), {
      'text': '7',
    });

    // A Cover card: the switches show with its buttons, under them.
    final cover = <String, Object?>{'type': 'cover', 'entity': 'cover.garage'};
    expect(ids(cover), isNot(contains('confirm_open')));
    final buttons = {...cover, 'show_buttons_control': true};
    expect(ids(buttons), containsAll(['confirm_open', 'confirm_close']));
    expect(ids(buttons), isNot(contains('confirm_text')));
    final open = of(buttons, 'confirm_open');
    expect(
      (open.kind, open.title, open.value, open.parent),
      ('switch', 'Ask before opening', false, 'show_buttons_control'),
    );
    expect(of(buttons, 'confirm_close').title, 'Ask before closing');
    // One on: only that button, and the question shows.
    var asks = open.apply!(true);
    expect(asks['confirmation'], {'open': true});
    expect(of(asks, 'confirm_open').value, isTrue);
    expect(of(asks, 'confirm_close').value, isFalse);
    final question = of(asks, 'confirm_text');
    expect(
      (question.kind, question.title, question.value),
      ('text', 'Question', ''),
    );
    expect(question.placeholder, 'Are you sure?');
    asks = question.apply!(' Open the garage? ');
    expect(asks['confirmation'], {'open': true, 'text': 'Open the garage?'});
    expect(of(asks, 'confirm_text').value, 'Open the garage?');
    asks = of(asks, 'confirm_close').apply!(true);
    expect(asks['confirmation'], {
      'open': true,
      'text': 'Open the garage?',
      'close': true,
    });
    // An emptied question asks the usual one again.
    expect(of(asks, 'confirm_text').apply!('')['confirmation'], {
      'open': true,
      'close': true,
    });
    // One off keeps the other and the question. Both off leave nothing.
    asks = of(asks, 'confirm_open').apply!(false);
    expect(asks['confirmation'], {'text': 'Open the garage?', 'close': true});
    expect(of(asks, 'confirm_close').apply!(false), buttons);

    // A Light card's Slider is on until it is turned off, and the buttons
    // that change what it sets go with it.
    const light = <String, Object?>{'type': 'light', 'entity': 'light.a'};
    final shown = of(light, 'show_slider');
    expect((shown.kind, shown.title, shown.value), ('switch', 'Slider', true));
    for (final id in ['show_color_temp_control', 'show_color_control']) {
      expect(of(light, id).parent, 'show_slider');
    }
    final bare = shown.apply!(false);
    expect(bare, {...light, 'show_slider': false});
    expect(ids(bare), contains('show_power'));
    expect(ids(bare), isNot(contains('show_color_temp_control')));
    expect(ids(bare), isNot(contains('show_color_control')));
    expect(of(bare, 'show_slider').apply!(true), light);

    // Invert slider shows under the position slider and is kept only on.
    expect(ids(cover), isNot(contains('invert_position')));
    final slider = {...cover, 'show_position_control': true};
    final invert = of(slider, 'invert_position');
    expect(
      (invert.kind, invert.title, invert.value, invert.parent),
      ('switch', 'Invert slider', false, 'show_position_control'),
    );
    final inverted = invert.apply!(true);
    expect(inverted['invert_position'], isTrue);
    expect(of(inverted, 'invert_position').value, isTrue);
    expect(of(inverted, 'invert_position').apply!(false), slider);

    // A Tile: the same rows under its Cover open and close feature, kept
    // on the feature.
    const f = 'cover-open-close';
    final tile = <String, Object?>{'type': 'tile', 'entity': 'cover.garage'};
    expect(ids(tile), isNot(contains('confirm_open:$f')));
    final feature = of(tile, 'feature:$f').apply!(true);
    expect(feature['features'], [
      {'type': f},
    ]);
    expect(ids(feature), containsAll(['confirm_open:$f', 'confirm_close:$f']));
    expect(of(feature, 'confirm_open:$f').parent, 'feature:$f');
    var tileAsks = of(feature, 'confirm_close:$f').apply!(true);
    expect(tileAsks['features'], [
      {
        'type': f,
        'confirmation': {'close': true},
      },
    ]);
    tileAsks = of(tileAsks, 'confirm_text:$f').apply!('Close it?');
    expect(tileAsks['features'], [
      {
        'type': f,
        'confirmation': {'close': true, 'text': 'Close it?'},
      },
    ]);
    // Another feature beside it stays as it is.
    final two = of(tileAsks, 'feature:cover-position').apply!(true);
    expect(of(two, 'confirm_open:$f').apply!(true)['features'], [
      {
        'type': f,
        'confirmation': {'close': true, 'text': 'Close it?', 'open': true},
      },
      {'type': 'cover-position'},
    ]);
    expect(of(tileAsks, 'confirm_close:$f').apply!(false), feature);
  });

  testWidgets('a Fan card picks its layout, controls and light, and a Tile the '
      'features of its fan', (tester) async {
    final context = await contextOf(tester);
    List<String> ids(Map<String, Object?> card) => [
      for (final g in cardSettings(context, card, h24: false))
        for (final r in g.rows) r.id,
    ];
    SettingRow of(Map<String, Object?> card, String id) =>
        row(cardSettings(context, card, h24: false), id);

    final card = <String, Object?>{'type': 'fan', 'entity': 'fan.bedroom'};
    expect(
      ids(card),
      containsAll([
        'entity',
        'icon',
        'color',
        'layout',
        'secondary_info',
        'icon_animation',
        'controls',
        'light_entity',
      ]),
    );
    expect(of(card, 'entity').domains, ['fan']);
    final layout = of(card, 'layout');
    expect((layout.kind, layout.value), ('select', 'horizontal'));
    expect(layout.options, [
      ('horizontal', 'Horizontal'),
      ('vertical', 'Vertical'),
      ('compact', 'Compact'),
      ('ring', 'Ring'),
    ]);
    final ring = layout.apply!('ring');
    expect(ring['layout'], 'ring');
    expect(of(ring, 'layout').apply!('horizontal'), card);
    expect(of(card, 'icon_animation').value, isFalse);
    expect(of(card, 'icon_animation').apply!(true)['icon_animation'], isTrue);
    final light = of(card, 'light_entity');
    expect(
      (light.kind, light.title, light.allowClear),
      ('entity', 'Light', true),
    );
    expect(light.domains, ['light', 'switch']);
    final lit = light.apply!('light.bedroom');
    expect(lit['light_entity'], 'light.bedroom');
    expect(of(lit, 'light_entity').apply!(null), card);

    // Every control until some are left out.
    final controls = of(card, 'controls');
    expect((controls.kind, controls.title), ('chips', 'Controls'));
    expect(controls.value, fanControlNames);
    expect(controls.options, [
      ('speed', 'Fan speed'),
      ('preset_modes', 'Preset modes'),
      ('oscillate', 'Oscillation'),
      ('direction', 'Direction'),
      ('power', 'Power button'),
    ]);
    final two = controls.apply!(['power', 'speed']);
    expect(two['controls'], ['speed', 'power']);
    expect(of(two, 'controls').apply!(fanControlNames), card);
    // None of them stays a card with none.
    final none = controls.apply!(const <String>[]);
    expect(none['controls'], isEmpty);
    expect(of(none, 'controls').value, isEmpty);
    // A compact card has room for two, and the others keep their choice.
    final compact = {...card, 'layout': 'compact'};
    expect(
      [for (final o in of(compact, 'controls').options) o.$1],
      ['speed', 'power'],
    );
    expect(of(compact, 'controls').apply!(['speed'])['controls'], [
      'speed',
      'preset_modes',
      'oscillate',
      'direction',
    ]);

    // A Tile's preset modes are a list or buttons.
    final tile = <String, Object?>{'type': 'tile', 'entity': 'fan.bedroom'};
    expect(of(tile, 'feature:fan-preset-modes').title, 'Preset modes');
    expect(of(tile, 'feature:fan-oscillate').title, 'Oscillation');
    expect(of(tile, 'feature:fan-direction').title, 'Direction');
    expect(ids(tile), isNot(contains('style:fan-preset-modes')));
    final modes = of(tile, 'feature:fan-preset-modes').apply!(true);
    expect(modes['features'], [
      {'type': 'fan-preset-modes'},
    ]);
    expect(of(modes, 'style:fan-preset-modes').apply!('icons')['features'], [
      {'type': 'fan-preset-modes', 'style': 'icons'},
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Vacuum card picks its layout, buttons, fan speed and battery, '
      'and a Tile its Vacuum commands', (tester) async {
    final context = await contextOf(tester);
    List<String> ids(Map<String, Object?> card) => [
      for (final g in cardSettings(context, card, h24: false))
        for (final r in g.rows) r.id,
    ];
    SettingRow of(Map<String, Object?> card, String id) =>
        row(cardSettings(context, card, h24: false), id);

    final card = <String, Object?>{'type': 'vacuum', 'entity': 'vacuum.robo'};
    expect(
      ids(card),
      containsAll([
        'entity',
        'icon',
        'color',
        'layout',
        'secondary_info',
        'icon_animation',
        'commands',
        'entities',
        'show_fan_speed',
        'battery_entity',
      ]),
    );
    // What else it shows of the vacuum, not on a compact card.
    final entities = of(card, 'entities');
    expect((entities.kind, entities.title), ('entities', 'Entities'));
    expect(
      entities.apply!([
        {'entity': 'sensor.robo_progress'},
      ])['entities'],
      [
        {'entity': 'sensor.robo_progress'},
      ],
    );
    expect(ids({...card, 'layout': 'compact'}), isNot(contains('entities')));
    expect(of(card, 'entity').domains, ['vacuum']);
    // Horizontal unless set, and only another layout is kept.
    final layout = of(card, 'layout');
    expect((layout.kind, layout.value), ('select', 'horizontal'));
    expect(layout.options, [
      ('horizontal', 'Horizontal'),
      ('vertical', 'Vertical'),
      ('compact', 'Compact'),
      ('large', 'Large'),
    ]);
    final large = layout.apply!('large');
    expect(large['layout'], 'large');
    expect(of(large, 'layout').apply!('horizontal'), card);
    // A compact card has no row for the fan speed.
    expect(ids(layout.apply!('compact')), isNot(contains('show_fan_speed')));
    expect(of(card, 'show_fan_speed').apply!(true)['show_fan_speed'], isTrue);
    expect(of(card, 'icon_animation').title, 'Animate icon');
    expect(of(card, 'icon_animation').apply!(true)['icon_animation'], isTrue);
    final battery = of(card, 'battery_entity');
    expect(
      (battery.kind, battery.title, battery.allowClear),
      ('entity', 'Battery sensor', true),
    );
    expect(battery.domains, ['sensor']);
    expect(
      battery.apply!('sensor.robo_battery')['battery_entity'],
      'sensor.robo_battery',
    );
    // Every button until some are left out, in Home Assistant's order.
    final commands = of(card, 'commands');
    expect((commands.kind, commands.title), ('chips', 'Buttons'));
    expect(commands.value, vacuumCommandNames);
    expect(commands.options, [
      ('start_pause', 'Start / Pause'),
      ('stop', 'Stop'),
      ('clean_spot', 'Clean spot'),
      ('clean_area', 'Clean rooms'),
      ('locate', 'Locate'),
      ('return_home', 'Return to dock'),
    ]);
    final two = commands.apply!(['return_home', 'start_pause']);
    expect(two['commands'], ['start_pause', 'return_home']);
    expect(of(two, 'commands').value, ['start_pause', 'return_home']);
    expect(of(two, 'commands').apply!(vacuumCommandNames), card);
    expect(commands.apply!(const <String>[])['commands'], isEmpty);
    // Its icon takes a color by state, as a Tile's.
    expect(
      row(cardSettings(context, card, h24: false), 'color_rules').options,
      contains(('color', 'Icon color')),
    );

    // A Picture card can open its picture full screen on a tap or a hold.
    // No other card offers it.
    List<String> actions(String type, String key) => [
      for (final o in of({'type': type}, key).options) o.$1,
    ];
    expect(actions('picture', 'tap_action'), contains('fullscreen'));
    expect(actions('picture', 'hold_action'), contains('fullscreen'));
    expect(actions('tile', 'tap_action'), isNot(contains('fullscreen')));
    final picture = of({'type': 'picture'}, 'tap_action');
    final opened = picture.apply!('fullscreen');
    expect(opened['tap_action'], {'action': 'fullscreen'});
    expect(of(opened, 'tap_action').value, 'fullscreen');

    // A Tile of a vacuum offers Vacuum commands, with the same buttons.
    const f = 'vacuum-commands';
    final tile = <String, Object?>{'type': 'tile', 'entity': 'vacuum.robo'};
    expect(tileFeaturesFor('vacuum.robo'), [f]);
    expect(of(tile, 'feature:$f').title, 'Vacuum commands');
    expect(ids(tile), isNot(contains('commands:$f')));
    final feature = of(tile, 'feature:$f').apply!(true);
    expect(feature['features'], [
      {'type': f},
    ]);
    final chips = of(feature, 'commands:$f');
    expect((chips.kind, chips.parent), ('chips', 'feature:$f'));
    expect(chips.value, vacuumCommandNames);
    expect(chips.apply!(['stop'])['features'], [
      {
        'type': f,
        'commands': ['stop'],
      },
    ]);
  });

  testWidgets('Dashboard settings put a dashboard\'s popups at the bottom, in '
      'the center or against another edge', (tester) async {
    final context = await contextOf(tester);
    Map<String, Object?> doc([Object? position]) => {
      'schema': 1,
      'id': 'd',
      'path': 'd',
      'views': [
        {'path': 'home', 'title': 'Home', 'sections': <Object?>[]},
      ],
      'popup_position': ?position,
    };
    List<SettingGroup> of(Map<String, Object?> d) =>
        dashboardSettings(context, NativeDashboard.fromJson(d));

    // A dashboard that never set it opens its popups at the bottom.
    expect(NativeDashboard.fromJson(doc()).popupPosition, 'bottom');
    final group = of(doc()).singleWhere((g) => g.key == 'popup');
    expect(group.title, 'Popup');
    expect(
      [for (final r in group.rows) r.id],
      ['popup_position', 'popup_close_button', 'popup_close_on_backdrop'],
    );
    final bottom = row(of(doc()), 'popup_position');
    expect(bottom.kind, 'select');
    expect(bottom.title, 'Position');
    expect(bottom.value, 'bottom');
    expect(bottom.options, [
      ('bottom', 'Bottom'),
      ('center', 'Center'),
      ('top', 'Top'),
      ('left', 'Left'),
      ('right', 'Right'),
      ('top-left', 'Top left'),
      ('top-right', 'Top right'),
      ('bottom-left', 'Bottom left'),
      ('bottom-right', 'Bottom right'),
    ]);

    // Every position but the bottom is written.
    for (final (value, _) in bottom.options.skip(1)) {
      final set = bottom.applyDoc!(doc(), value);
      expect(set['popup_position'], value);
      expect(NativeDashboard.fromJson(set).popupPosition, value);
      expect(row(of(set), 'popup_position').value, value);
      // Bottom again leaves the document as it was before.
      expect(row(of(set), 'popup_position').applyDoc!(set, 'bottom'), doc());
    }
    // Picking the bottom for popups already there writes nothing.
    expect(bottom.applyDoc!(doc(), 'bottom'), doc());
    // Bottom typed in the dashboard's code reads as the bottom, and so
    // does anything else in a file changed by hand.
    expect(NativeDashboard.fromJson(doc('bottom')).popupPosition, 'bottom');
    expect(row(of(doc('bottom')), 'popup_position').value, 'bottom');
    expect(NativeDashboard.fromJson(doc('middle')).popupPosition, 'bottom');
    expect(NativeDashboard.fromJson(doc(true)).popupPosition, 'bottom');
  });

  testWidgets('Dashboard settings size and style a dashboard\'s popups', (
    tester,
  ) async {
    final context = await contextOf(tester);
    final plain = <String, Object?>{
      'schema': 1,
      'id': 'd',
      'path': 'd',
      'views': [
        {'path': 'home', 'title': 'Home', 'sections': <Object?>[]},
      ],
    };
    List<SettingGroup> of(Map<String, Object?> d) =>
        dashboardSettings(context, NativeDashboard.fromJson(d));
    // What a row writes into a dashboard that had none of it.
    Map<String, Object?> set(String id, Object? value) =>
        row(of(plain), id).applyDoc!(plain, value);

    // Each group says what it is of: a dashboard has margins and an
    // appearance of its own too.
    final groups = of(plain);
    expect(
      [
        for (final g in groups)
          if (g.key.startsWith('popup')) g.title,
      ],
      ['Popup', 'Popup · Size', 'Popup · Margins', 'Popup · Appearance'],
    );

    // A width and a maximum height in pixels or as a percent. Pixels are
    // kept as a number, a percent as text, and what is neither is not
    // kept at all.
    expect(row(groups, 'popup_width').value, '');
    expect(row(groups, 'popup_width').placeholder, '760');
    expect(set('popup_width', '860')['popup_width'], 860);
    expect(set('popup_width', ' 70 % ')['popup_width'], '70%');
    expect(set('popup_width', '860px')['popup_width'], 860);
    expect(set('popup_width', 'wide'), plain);
    expect(set('popup_width', '0'), plain);
    final wide = set('popup_width', '70%');
    expect(row(of(wide), 'popup_width').value, '70%');
    expect(row(of(wide), 'popup_width').applyDoc!(wide, ''), plain);
    expect(row(groups, 'popup_max_height').placeholder, '88%');
    expect(set('popup_max_height', '92%')['popup_max_height'], '92%');

    // A height: as tall as its cards until it says, its maximum, or one
    // of its own, which starts at half the screen and shows a field.
    final height = row(groups, 'popup_height');
    expect(height.value, 'content');
    expect(height.options, [
      ('content', 'Fit to content'),
      ('full', 'Maximum height'),
      ('own', 'Custom'),
    ]);
    expect(
      groups.expand((g) => g.rows).map((r) => r.id),
      isNot(contains('popup_height_value')),
    );
    expect(set('popup_height', 'full')['popup_height'], 'full');
    expect(row(of(set('popup_height', 'full')), 'popup_height').value, 'full');
    final own = set('popup_height', 'own');
    expect(own['popup_height'], '50%');
    expect(row(of(own), 'popup_height').value, 'own');
    final typed = row(of(own), 'popup_height_value');
    expect(typed.value, '50%');
    expect(typed.parent, 'popup_height');
    expect(typed.applyDoc!(own, '420')['popup_height'], 420);
    // What does not read as a height leaves the one it had.
    expect(typed.applyDoc!(own, 'tall')['popup_height'], '50%');
    expect(row(of(own), 'popup_height').applyDoc!(own, 'content'), plain);

    // The room kept from each edge, each side on its own. The object
    // goes with its last side.
    expect(row(groups, 'popup_margin_top').placeholder, 'Auto');
    final top = set('popup_margin_top', '56');
    expect(top['popup_margins'], {'top': 56});
    final two = row(of(top), 'popup_margin_bottom').applyDoc!(top, '96');
    expect(two['popup_margins'], {'top': 56, 'bottom': 96});
    expect(row(of(two), 'popup_margin_top').value, '56');
    final one = row(of(two), 'popup_margin_top').applyDoc!(two, '');
    expect(one['popup_margins'], {'bottom': 96});
    expect(row(of(one), 'popup_margin_bottom').applyDoc!(one, ''), plain);
    // 0 is a margin: against the edge.
    expect(set('popup_margin_left', '0')['popup_margins'], {'left': 0});

    // Its corners, its color and the page behind it. The dim is typed as
    // a percent and kept as a share of 1.
    expect(set('popup_radius', '32')['popup_radius'], 32);
    expect(set('popup_radius', '500')['popup_radius'], 64);
    expect(
      set('popup_background_color', '#141415')['popup_background_color'],
      '#141415',
    );
    expect(row(groups, 'popup_background_color').kind, 'color');
    final dim = set('popup_backdrop_dim', '60%');
    expect(dim['popup_backdrop'], {'dim': 0.6});
    expect(row(of(dim), 'popup_backdrop_dim').value, '60%');
    expect(set('popup_backdrop_dim', '250')['popup_backdrop'], {'dim': 1});
    final blurred = row(of(dim), 'popup_backdrop_blur').applyDoc!(dim, '8');
    expect(blurred['popup_backdrop'], {'dim': 0.6, 'blur': 8});
    expect(row(of(blurred), 'popup_backdrop_dim').applyDoc!(blurred, ''), {
      ...plain,
      'popup_backdrop': {'blur': 8},
    });

    // A close button wherever a popup has no handle until it says, and a
    // tap outside closes a popup until it says.
    final close = row(groups, 'popup_close_button');
    expect(close.value, '');
    expect(close.options, [('', 'Auto'), ('true', 'On'), ('false', 'Off')]);
    expect(set('popup_close_button', 'true')['popup_close_button'], true);
    expect(set('popup_close_button', 'false')['popup_close_button'], false);
    expect(set('popup_close_button', ''), plain);
    final outside = row(groups, 'popup_close_on_backdrop');
    expect(outside.kind, 'switch');
    expect(outside.value, isTrue);
    final kept = set('popup_close_on_backdrop', false);
    expect(kept['popup_close_on_backdrop'], false);
    expect(row(of(kept), 'popup_close_on_backdrop').value, isFalse);
    expect(
      row(of(kept), 'popup_close_on_backdrop').applyDoc!(kept, true),
      plain,
    );
  });

  testWidgets('Dashboard settings pick the view a dashboard goes back to '
      'when idle and how long it waits', (tester) async {
    final context = await contextOf(tester);
    Map<String, Object?> doc([Map<String, Object?>? back]) => {
      'schema': 1,
      'id': 'd',
      'path': 'd',
      'views': [
        for (final p in ['home', 'lights', 'energy'])
          {'path': p, 'title': p.toUpperCase(), 'sections': <Object?>[]},
      ],
      'idle_return': ?back,
    };
    List<SettingGroup> of(Map<String, Object?> d) =>
        dashboardSettings(context, NativeDashboard.fromJson(d));

    // Off until asked: the switch and its hint alone.
    final off = of(doc());
    expect(row(off, 'idle_return').value, isFalse);
    expect(off.expand((g) => g.rows).map((r) => r.id), [
      'view_order',
      'idle_return',
      'idle_return_note',
      'close_button',
      'close_button_note',
      'short_names',
      'short_names_note',
      'popup_position',
      'popup_close_button',
      'popup_close_on_backdrop',
      'popup_width',
      'popup_height',
      'popup_max_height',
      'popup_size_note',
      'popup_margin_top',
      'popup_margin_bottom',
      'popup_margin_left',
      'popup_margin_right',
      'popup_radius',
      'popup_background_color',
      'popup_backdrop_dim',
      'popup_backdrop_blur',
      'popup_backdrop_note',
      'spacing:cards',
      'spacing:sections',
      'skin',
      'background',
    ]);
    // On starts with the kiosk's default view and two minutes.
    final on = row(off, 'idle_return').applyDoc!(doc(), true);
    expect(on['idle_return'], {'seconds': 120});

    final groups = of(on);
    expect(row(groups, 'idle_return').value, isTrue);
    final view = row(groups, 'idle_return_view');
    expect(view.kind, 'select');
    expect(view.parent, 'idle_return');
    expect(view.value, '');
    expect(view.options, [
      ('', 'Default view'),
      ('home', 'HOME'),
      ('lights', 'LIGHTS'),
      ('energy', 'ENERGY'),
    ]);
    // Another time on Default view omits the view key too.
    expect(
      row(groups, 'idle_return_seconds').applyDoc!(on, 180)['idle_return'],
      {'seconds': 180},
    );
    // Removing a view while set to Default view keeps idle_return.
    expect(removeView(on, 0)!['idle_return'], {'seconds': 120});
    // Another view keeps the time, and another time keeps the view.
    final lights = view.applyDoc!(on, 'lights');
    expect(lights['idle_return'], {'view': 'lights', 'seconds': 120});
    final seconds = row(of(lights), 'idle_return_seconds');
    expect(seconds.value, 120);
    expect(seconds.shown, '120 s');
    expect((seconds.least, seconds.most, seconds.step), (10, 86400, 10));
    expect(seconds.applyDoc!(lights, seconds.cleaned(300))['idle_return'], {
      'view': 'lights',
      'seconds': 300,
    });
    // A number typed under the least becomes the least.
    expect(seconds.cleaned(3), 10);
    // Off again leaves nothing behind.
    expect(
      row(of(lights), 'idle_return').applyDoc!(lights, false),
      isNot(contains('idle_return')),
    );

    // The view is kept by its path: the views changing places keeps it.
    final moved = orderViews(lights, ['energy', 'lights', 'home']);
    expect(NativeDashboard.fromJson(moved).idleReturn?.view, 'lights');
    // Removing another view keeps it, and removing the view itself turns
    // the return off rather than picking another.
    final without = removeView(moved, 0)!;
    expect(NativeDashboard.fromJson(without).idleReturn?.view, 'lights');
    expect(removeView(without, 0), isNot(contains('idle_return')));
    // A view that is not there, as in a file changed by hand, is no view to
    // go back to.
    expect(
      NativeDashboard.fromJson(doc({'view': 'gone', 'seconds': 60})).idleReturn,
      isNull,
    );
    // No time, or one out of range, reads as the usual and the bounds.
    final none = NativeDashboard.fromJson(doc({'view': 'home'})).idleReturn;
    expect(none?.seconds, 120);
    final short = NativeDashboard.fromJson(
      doc({'view': 'home', 'seconds': 1}),
    ).idleReturn;
    expect(short?.seconds, 10);
  });

  testWidgets('a Mini graph turns min, max and average on under Show', (
    tester,
  ) async {
    final context = await contextOf(tester);
    final card = <String, Object?>{
      'type': 'mini-graph',
      'entities': [
        {'entity': 'sensor.grid'},
      ],
    };
    final show = row(cardSettings(context, card, h24: false), 'show');
    // On by default but these two, as in mini-graph-card.
    expect(show.value, ['name', 'icon', 'state', 'legend', 'fill']);
    final on = show.apply!([
      'name',
      'icon',
      'state',
      'legend',
      'fill',
      'extrema',
      'average',
    ]);
    expect(on['show'], {'extrema': true, 'average': true});
    final again = row(cardSettings(context, on, h24: false), 'show');
    expect(again.value, contains('extrema'));
    // Name off and min and max off again: only what differs is kept.
    final off = again.apply!(['icon', 'state', 'legend', 'fill', 'average']);
    expect(off['show'], {'name': false, 'average': true});
    // The axes, off by default: mini-graph-card's labels for the values
    // and the kiosk's own time_labels (#1776).
    expect(
      show.options.map((o) => o.$1),
      containsAll(['labels', 'time_labels']),
    );
    final axes = row(cardSettings(context, off, h24: false), 'show').apply!([
      'icon',
      'state',
      'legend',
      'fill',
      'labels',
      'time_labels',
    ]);
    expect(axes['show'], {'name': false, 'labels': true, 'time_labels': true});
    expect(
      row(cardSettings(context, axes, h24: false), 'show').value,
      containsAll(['labels', 'time_labels']),
    );
    // Its look: line color, colors by value, points, state size.
    final groups = cardSettings(context, card, h24: false);
    expect(
      row(groups, 'line_color').apply!('#ff9800')['line_color'],
      '#ff9800',
    );
    final colored = row(groups, 'color_thresholds').apply!([
      {'value': 2800, 'color': '#4caf50'},
      {'value': 0, 'color': '#95a5a6'},
    ]);
    expect(colored['color_thresholds'], [
      {'value': 2800, 'color': '#4caf50'},
      {'value': 0, 'color': '#95a5a6'},
    ]);
    expect(
      row(
        groups,
        'color_thresholds',
      ).apply!(<Object?>[]).containsKey('color_thresholds'),
      isFalse,
    );
    expect(row(groups, 'points_per_hour').value, '0.5');
    expect(row(groups, 'points_per_hour').apply!('30')['points_per_hour'], 30);
    expect(
      row(
        groups,
        'points_per_hour',
      ).apply!('0.5').containsKey('points_per_hour'),
      isFalse,
    );
    expect(row(groups, 'aggregate_func').value, 'avg');
    expect(
      row(groups, 'aggregate_func').apply!('max')['aggregate_func'],
      'max',
    );
    expect(row(groups, 'font_size').apply!(130)['font_size'], 130);
    expect(
      row(groups, 'font_size').apply!(100).containsKey('font_size'),
      isFalse,
    );
  });

  testWidgets('a camera takes an aspect ratio and a Navigation card an icon '
      'size', (tester) async {
    final context = await contextOf(tester);
    final camera = row(
      cardSettings(context, {'type': 'picture-entity'}, h24: false),
      'aspect_ratio',
    );
    expect(camera.value, 'auto');
    expect(camera.apply!('4:3')['aspect_ratio'], '4:3');
    expect(camera.apply!('auto').containsKey('aspect_ratio'), isFalse);
    final nav = row(
      cardSettings(context, {'type': 'navigation'}, h24: false),
      'icon_size',
    );
    expect(nav.value, 24);
    expect(nav.apply!(32)['icon_size'], 32);
    expect(nav.apply!(24).containsKey('icon_size'), isFalse);
  });

  testWidgets('a stack sets its layout, its frame and its cards', (
    tester,
  ) async {
    final context = await contextOf(tester);
    final card = <String, Object?>{
      'type': 'vertical-stack',
      'cards': [
        {'type': 'tile', 'entity': 'light.desk', 'name': 'Desk'},
      ],
    };
    final groups = cardSettings(context, card, h24: false);
    expect(groups.map((g) => g.key), contains('cards'));
    expect(groups.map((g) => g.key), [
      'general',
      'cards',
      'colors',
      'visibility',
      'size',
    ]);
    expect(groups.expand((g) => g.rows).any((r) => r.id == 'entity'), isFalse);
    expect(
      row(groups, 'stack_layout').apply!('horizontal')['type'],
      'horizontal-stack',
    );
    expect(row(groups, 'frame').apply!(true)['frame'], true);
    expect(row(groups, 'frame').apply!(false).containsKey('frame'), isFalse);
    // Scroll is for a card with a height of its own (#2180).
    bool has(List<SettingGroup> groups, String id) =>
        groups.expand((g) => g.rows).any((r) => r.id == id);
    expect(has(groups, 'scroll'), isFalse);
    for (final type in holderCardTypes) {
      final fixed = <String, Object?>{
        'type': type,
        'cards': <Object?>[],
        'grid_options': {'columns': 12, 'rows': 4},
      };
      final sized = cardSettings(context, fixed, h24: false);
      expect(has(sized, 'scroll'), type != 'popup', reason: type);
      if (type == 'popup') continue;
      final scroll = row(sized, 'scroll');
      expect(scroll.value, isFalse);
      expect(scroll.apply!(true)['scroll'], isTrue);
      expect(scroll.apply!(false).containsKey('scroll'), isFalse);
    }
    expect(
      has(
        cardSettings(context, {
          'type': 'tile',
          'grid_options': {'columns': 12, 'rows': 4},
        }, h24: false),
        'scroll',
      ),
      isFalse,
    );
    final cards = row(groups, 'cards');
    expect(cards.options.single.$2, 'Tile · Desk');
    // A card added by its kind alone starts as Add card starts it.
    final added = cards.apply!([
      ...card['cards'] as List,
      {'type': 'thermostat'},
    ]);
    expect((added['cards'] as List).last, newCard('thermostat'));
  });

  testWidgets('a gauge sets its style, needle, range, unit and segments', (
    tester,
  ) async {
    final context = await contextOf(tester);
    final card = <String, Object?>{
      'type': 'gauge',
      'entity': 'sensor.power',
      'severity': {'green': 0, 'yellow': 40, 'red': 80},
    };
    final groups = cardSettings(context, card, h24: false);
    expect(groups.map((g) => g.key), contains('actions'));
    expect(row(groups, 'entity').domains, contains('sensor'));
    final style = row(groups, 'gauge_style');
    expect(style.value, 'classic');
    expect(style.apply!('ring')['gauge_style'], 'ring');
    expect(style.apply!('classic').containsKey('gauge_style'), isFalse);
    expect(row(groups, 'needle').apply!(true)['needle'], true);
    expect(row(groups, 'needle').apply!(false).containsKey('needle'), isFalse);
    expect(row(groups, 'min').apply!('-20')['min'], -20);
    expect(row(groups, 'max').value, '');
    expect(row(groups, 'max').apply!('1.5')['max'], 1.5);
    // What is not a number leaves the default.
    expect(row(groups, 'max').apply!('-').containsKey('max'), isFalse);
    expect(row(groups, 'unit').apply!(' kWh ')['unit'], 'kWh');
    expect(row(groups, 'unit').apply!(' ').containsKey('unit'), isFalse);
    // An older severity shows as segments, and turns into them once changed.
    final segments = row(groups, 'segments');
    expect(segments.value, [
      {'value': 0, 'color': 'green'},
      {'value': 40, 'color': 'amber'},
      {'value': 80, 'color': 'red'},
    ]);
    final next = segments.apply!([
      ...segments.value! as List,
      {'value': 95, 'color': 'purple', 'label': 'Peak'},
    ]);
    expect(next.containsKey('severity'), isFalse);
    expect(next['segments'], [
      {'from': 0, 'color': 'green'},
      {'from': 40, 'color': 'amber'},
      {'from': 80, 'color': 'red'},
      {'from': 95, 'color': 'purple', 'label': 'Peak'},
    ]);
    expect(segments.apply!(const []).containsKey('segments'), isFalse);
    // The remote admin draws a named color's swatch from its RGB.
    final rgbs = segments.toJson()['rgbs'] as Map?;
    expect(rgbs?.keys, unorderedEquals(['green', 'amber', 'red']));
    expect(rgbs?['red'], matches(RegExp(r'^\d+,\d+,\d+$')));
  });

  testWidgets('a separator, a Pill card and a popup set their settings', (
    tester,
  ) async {
    final context = await contextOf(tester);
    // Separator: a line by default, its title and look, or a space.
    var groups = cardSettings(context, {'type': 'separator'}, h24: false);
    expect(groups.expand((g) => g.rows).any((r) => r.id == 'entity'), isFalse);
    expect(row(groups, 'separator_style').value, 'line');
    expect(row(groups, 'line_style').apply!('dotted')['line_style'], 'dotted');
    expect(row(groups, 'thickness').apply!(3)['thickness'], 3);
    expect(row(groups, 'spacing').apply!(8).containsKey('spacing'), isFalse);
    expect(
      groups.expand((g) => g.rows).any((r) => r.id == 'background_color'),
      isFalse,
    );
    groups = cardSettings(context, {
      'type': 'separator',
      'separator_style': 'space',
    }, h24: false);
    expect(row(groups, 'height').value, 24);
    expect(
      groups.expand((g) => g.rows).any((r) => r.id == 'line_style'),
      isFalse,
    );

    // Pill: its type, what shows, a slider's range and its sub-buttons.
    final pill = <String, Object?>{
      'type': 'pill',
      'entity': 'input_number.volume',
      'button_type': 'slider',
      'sub_button': [
        {'entity': 'light.desk'},
      ],
    };
    groups = cardSettings(context, pill, h24: false);
    expect(groups.map((g) => g.key), containsAll(['sub_buttons', 'actions']));
    expect(row(groups, 'button_type').value, 'slider');
    expect(
      row(groups, 'button_type').apply!('switch').containsKey('button_type'),
      isFalse,
    );
    expect(row(groups, 'min_value').apply!('5')['min_value'], 5);
    // A media player's volume takes a range too, in percent, and a light's
    // brightness does not.
    var volume = cardSettings(context, {
      ...pill,
      'entity': 'media_player.den',
      'max_value': 50,
    }, h24: false);
    expect(row(volume, 'max_value').value, '50');
    expect(row(volume, 'max_value').placeholder, '100');
    expect(row(volume, 'min_value').placeholder, '0');
    expect(row(volume, 'max_value').apply!('').containsKey('max_value'), false);
    volume = cardSettings(context, {
      ...pill,
      'entity': 'light.desk',
    }, h24: false);
    expect(volume.expand((g) => g.rows).any((r) => r.id == 'max_value'), false);
    expect(row(groups, 'pill_show').value, ['name', 'icon', 'state']);
    final shown = row(groups, 'pill_show').apply!(['name', 'last_changed']);
    expect(shown['show_icon'], false);
    expect(shown['show_state'], false);
    expect(shown['show_last_changed'], true);
    expect(
      (row(groups, 'sub_names').apply!(true)['sub_button'] as List).single,
      {'entity': 'light.desk', 'show_name': true},
    );

    // Popup: its link, how long it stays open and its cards. It takes no
    // room in its section, so its size is its sheet's, with no columns or
    // rows, and it has no visibility of its own.
    final popup = <String, Object?>{
      'type': 'popup',
      'name': 'Kitchen',
      'cards': [
        {'type': 'tile', 'entity': 'light.desk'},
      ],
    };
    groups = cardSettings(context, popup, h24: false);
    expect(
      groups.expand((g) => g.rows).map((r) => r.id),
      isNot(anyOf(contains('columns'), contains('rows'))),
    );
    expect(groups.map((g) => g.key), isNot(contains('visibility')));
    expect(groups.map((g) => g.key), contains('cards'));
    expect(row(groups, 'hash').value, '#Kitchen');
    expect(row(groups, 'hash').apply!('#back yard')['hash'], 'back-yard');
    expect(row(groups, 'auto_close').apply!(30)['auto_close'], 30000);
    expect(
      row(groups, 'auto_close').apply!(0).containsKey('auto_close'),
      isFalse,
    );
    // Its own position: the dashboard's until it has one, and the
    // dashboard's again leaves nothing behind.
    final position = row(groups, 'position');
    expect(position.kind, 'select');
    expect(position.title, 'Position');
    expect(position.value, 'default');
    expect(position.options, [
      ('default', 'Dashboard default'),
      ('bottom', 'Bottom'),
      ('center', 'Center'),
      ('top', 'Top'),
      ('left', 'Left'),
      ('right', 'Right'),
      ('top-left', 'Top left'),
      ('top-right', 'Top right'),
      ('bottom-left', 'Bottom left'),
      ('bottom-right', 'Bottom right'),
    ]);
    expect(DashboardCard.fromJson(popup, 'p').popupPosition, isNull);
    for (final (value, _) in position.options.skip(1)) {
      final own = position.apply!(value);
      expect(own['position'], value);
      expect(DashboardCard.fromJson(own, 'p').popupPosition, value);
      final again = row(cardSettings(context, own, h24: false), 'position');
      expect(again.value, value);
      expect(again.apply!('default'), popup);
    }
    // Anything else in a file changed by hand is no position of its own.
    expect(
      DashboardCard.fromJson({
        ...popup,
        'position': 'middle',
      }, 'p').popupPosition,
      isNull,
    );
    expect(
      row(
        cardSettings(context, {...popup, 'position': 7}, h24: false),
        'position',
      ).value,
      'default',
    );

    // Its header, its size, the room around it and its look, each in a
    // group of its own after its cards.
    expect(groups.map((g) => g.key), [
      'general',
      'cards',
      'header',
      'size',
      'margins',
      'appearance',
    ]);
    List<SettingGroup> of(Map<String, Object?> card) =>
        cardSettings(context, card, h24: false);
    // Next to the card touched to open it.
    expect(row(groups, 'anchor').value, isFalse);
    final atTap = row(groups, 'anchor').apply!(true);
    expect(atTap['anchor'], 'tap');
    expect(row(of(atTap), 'anchor').apply!(false), popup);
    // The header: off hides its subtitle and its sub-buttons, which have
    // nowhere to show.
    expect(row(groups, 'show_header').value, isTrue);
    final bare = row(groups, 'show_header').apply!(false);
    expect(bare['show_header'], false);
    expect(of(bare).expand((g) => g.rows).map((r) => r.id), [
      'entity',
      'name',
      'icon',
      'hash',
      'auto_close',
      'position',
      'anchor',
      'cards',
      'show_header',
      'close_button',
      'close_on_backdrop',
      'width',
      'height',
      'max_height',
      'size_note',
      'margin_top',
      'margin_bottom',
      'margin_left',
      'margin_right',
      'radius',
      'background_color',
      'backdrop_dim',
      'backdrop_blur',
      'backdrop_note',
    ]);
    expect(row(of(bare), 'show_header').apply!(true), popup);
    final subtitle = row(groups, 'subtitle');
    expect(subtitle.kind, 'template');
    expect(
      subtitle.apply!("{{ states('sensor.t') }}")['subtitle'],
      "{{ states('sensor.t') }}",
    );
    expect(subtitle.apply!('  '), popup);
    // Its sub-buttons, as a Pill card's.
    final buttons = row(groups, 'sub_button');
    expect(buttons.kind, 'entities');
    expect(
      buttons.apply!([
        {'entity': 'light.desk'},
      ])['sub_button'],
      [
        {'entity': 'light.desk'},
      ],
    );
    // Each of the look's rows names the dashboard for a value of none of
    // its own.
    for (final id in ['width', 'max_height', 'margin_top', 'radius']) {
      expect(row(groups, id).placeholder, 'Dashboard default', reason: id);
    }
    expect(row(groups, 'width').apply!('70%')['width'], '70%');
    expect(row(groups, 'width').apply!('320')['width'], 320);
    expect(row(groups, 'height').value, 'default');
    expect(row(groups, 'height').options.first, (
      'default',
      'Dashboard default',
    ));
    // As tall as its cards is written on a card, since its dashboard may
    // say otherwise.
    expect(row(groups, 'height').apply!('content')['height'], 'content');
    expect(row(groups, 'height').apply!('full')['height'], 'full');
    expect(row(groups, 'height').apply!('default'), popup);
    expect(row(groups, 'margin_bottom').apply!('96')['margins'], {
      'bottom': 96,
    });
    expect(row(groups, 'radius').apply!('32')['radius'], 32);
    expect(
      row(groups, 'background_color').apply!('#141415')['background_color'],
      '#141415',
    );
    expect(row(groups, 'backdrop_dim').apply!('20')['backdrop'], {'dim': 0.2});
    expect(row(groups, 'backdrop_blur').apply!('8')['backdrop'], {'blur': 8});
    // A close button and a tap outside: the dashboard's, on or off.
    for (final id in ['close_button', 'close_on_backdrop']) {
      final r = row(groups, id);
      expect(r.value, '', reason: id);
      expect(r.options, [
        ('', 'Dashboard default'),
        ('true', 'On'),
        ('false', 'Off'),
      ], reason: id);
      expect(r.apply!('false')[id], false, reason: id);
      expect(r.apply!('true')[id], true, reason: id);
      expect(row(of(r.apply!('false')), id).apply!(''), popup, reason: id);
    }

    // A navigate action can go to the dashboard's popups by their links.
    final view = DashboardView.fromJson({
      'path': 'main',
      'sections': [
        {
          'cards': [
            {...popup, 'hash': 'kitchen'},
          ],
        },
      ],
    }, 0);
    groups = cardSettings(
      context,
      {
        'type': 'tile',
        'entity': 'light.desk',
        'tap_action': {'action': 'navigate', 'navigation_path': '#kitchen'},
      },
      h24: false,
      views: [view],
    );
    final goto = row(groups, 'tap_action:goto');
    expect(goto.options.map((o) => o.$1), contains('#kitchen'));
    expect(goto.value, '#kitchen');
  });

  testWidgets('a Swipe and a Tabs card set their pages and tabs', (
    tester,
  ) async {
    final context = await contextOf(tester);
    var groups = cardSettings(context, {
      'type': 'swipe',
      'cards': <Object?>[],
    }, h24: false);
    expect(row(groups, 'autoplay').apply!(5)['autoplay'], 5);
    expect(row(groups, 'autoplay').apply!(0).containsKey('autoplay'), isFalse);
    // Page dots under the cards, in the heading above or off. Under the
    // cards is the default and writes nothing.
    var dots = row(groups, 'dots_position');
    expect(dots.options.map((o) => o.$1), ['below', 'heading', 'off']);
    expect(dots.value, 'below');
    expect(dots.apply!('off')['show_dots'], false);
    expect(dots.apply!('heading')['dots_position'], 'heading');
    for (final (has, noted) in [(true, false), (false, true)]) {
      groups = cardSettings(
        context,
        {'type': 'swipe', 'cards': <Object?>[], 'dots_position': 'heading'},
        h24: false,
        hasHeading: has,
      );
      dots = row(groups, 'dots_position');
      expect(dots.value, 'heading');
      expect(dots.apply!('below').containsKey('dots_position'), isFalse);
      // With no heading to go in, a note says where the dots are.
      expect(
        groups.expand((g) => g.rows).any((r) => r.id == 'dots_position_note'),
        noted,
      );
    }
    // A card saved with the switch off stays off, and picking a place
    // turns its dots on again.
    groups = cardSettings(context, {
      'type': 'swipe',
      'cards': <Object?>[],
      'show_dots': false,
    }, h24: false);
    dots = row(groups, 'dots_position');
    expect(dots.value, 'off');
    expect(dots.apply!('heading'), {
      'type': 'swipe',
      'cards': <Object?>[],
      'dots_position': 'heading',
    });
    // Loop pages is off unless it is turned on, and leaves nothing off.
    expect(row(groups, 'loop').value, false);
    expect(row(groups, 'loop').apply!(true)['loop'], true);
    expect(row(groups, 'loop').apply!(false).containsKey('loop'), isFalse);
    expect(row(groups, 'cards').holder, 'swipe');
    expect(
      groups
          .expand((g) => g.rows)
          .any((r) => r.id == 'entity' || r.id == 'name'),
      isFalse,
    );
    final tabs = <String, Object?>{
      'type': 'tabs',
      'cards': [
        {'type': 'tile', 'entity': 'light.a', 'tab_name': 'Living'},
        {'type': 'tile', 'entity': 'light.b', 'name': 'Desk'},
      ],
    };
    groups = cardSettings(context, tabs, h24: false);
    expect(groups.firstWhere((g) => g.key == 'cards').title, 'Tabs');
    final defaultTab = row(groups, 'default_tab');
    expect(defaultTab.options.map((o) => o.$2), ['Living', 'Desk']);
    expect(defaultTab.apply!('1')['default_tab'], 1);
    expect(defaultTab.apply!('0').containsKey('default_tab'), isFalse);
    // A card on a tab names its tab; the same card elsewhere does not.
    final onTab = (tabs['cards'] as List).first as Map<String, Object?>;
    groups = cardSettings(context, onTab, h24: false, holder: 'tabs');
    expect(row(groups, 'tab_name').value, 'Living');
    expect(row(groups, 'tab_icon').apply!('mdi:sofa')['tab_icon'], 'mdi:sofa');
    groups = cardSettings(context, onTab, h24: false);
    expect(groups.any((g) => g.key == 'tab'), isFalse);
  });

  testWidgets('a Markdown and a Template card set a refresh interval', (
    tester,
  ) async {
    final context = await contextOf(tester);
    for (final type in ['markdown', 'template']) {
      var groups = cardSettings(context, {'type': type}, h24: false);
      var refresh = row(groups, 'refresh_interval');
      // Auto until one is picked, and Auto leaves nothing on the card.
      expect(refresh.value, '0');
      expect(refresh.options.map((o) => o.$1), ['0', '1', '5', '10', '30']);
      expect(refresh.options.map((o) => o.$2).skip(1), [
        '1 s',
        '5 s',
        '10 s',
        '30 s',
      ]);
      expect(refresh.apply!('5')['refresh_interval'], 5);
      expect(refresh.apply!('0').containsKey('refresh_interval'), isFalse);
      // A number of seconds written by hand stays in the list.
      groups = cardSettings(context, {
        'type': type,
        'refresh_interval': 2,
      }, h24: false);
      refresh = row(groups, 'refresh_interval');
      expect(refresh.value, '2');
      expect(refresh.options.map((o) => o.$1), [
        '0',
        '1',
        '2',
        '5',
        '10',
        '30',
      ]);
    }
    // No other card has the row.
    final tile = cardSettings(context, {
      'type': 'tile',
      'entity': 'light.desk',
    }, h24: false);
    expect(
      tile.expand((g) => g.rows).any((r) => r.id == 'refresh_interval'),
      isFalse,
    );
    expect(templateRefreshSeconds({'refresh_interval': 500}), 60);
    expect(templateRefreshSeconds({'refresh_interval': 0}), 0);
    expect(templateRefreshSeconds({'refresh_interval': '5'}), 0);
    expect(templateRefreshSeconds({}), 0);
  });

  testWidgets('a number row holds a typed number to its bounds', (
    tester,
  ) async {
    final context = await contextOf(tester);
    final groups = cardSettings(context, {
      'type': 'swipe',
      'autoplay': 20,
      'cards': <Object?>[],
    }, h24: false);
    final autoplay = row(groups, 'autoplay');
    expect(autoplay.cleaned(30), 30);
    expect(autoplay.cleaned(5000), 60);
    expect(autoplay.cleaned(-4), 0);
    // A whole number, and the row's own for anything else.
    expect(autoplay.cleaned(12.6), 13);
    expect(autoplay.cleaned('45'), 20);
    expect(autoplay.cleaned(null), 20);
    expect(autoplay.cleaned(double.nan), 20);
    // Only a number row's value is touched.
    expect(row(groups, 'loop').cleaned(false), false);
    // The browser always gets the bounds, a row with none of its own too.
    SettingRow bare({int? min, int? max}) => SettingRow(
      id: 'n',
      kind: 'step',
      title: 'N',
      value: 5,
      min: min,
      max: max,
    );
    expect(bare().toJson()['min'], 0);
    expect(bare().toJson()['max'], 100);
    expect(bare().cleaned(250), 100);
    expect(bare(max: 500).cleaned(250), 250);
    expect(bare(min: -1, max: 3).cleaned(-9), -1);
    expect(
      const SettingRow(id: 't', kind: 'text', title: 'T').toJson(),
      isNot(contains('min')),
    );
  });

  testWidgets('entity lists set icon colors that can stay when off', (
    tester,
  ) async {
    final context = await contextOf(tester);
    for (final type in ['entities', 'glance', 'badges']) {
      final card = {
        'type': type,
        'entities': ['light.desk'],
      };
      final groups = cardSettings(context, card, h24: false);
      expect(row(groups, 'entities').colors, isTrue, reason: type);
      final keep = row(groups, 'color_when_off');
      expect(keep.value, isFalse);
      expect(keep.apply!(true)['color_when_off'], true);
      expect(keep.apply!(false).containsKey('color_when_off'), isFalse);
    }
    final graph = cardSettings(context, {
      'type': 'mini-graph',
      'entities': ['sensor.t'],
    }, h24: false);
    expect(
      graph.expand((g) => g.rows).where((r) => r.id == 'color_when_off'),
      isEmpty,
    );
  });

  testWidgets('a Navigation button goes to a view or opens a popup', (
    tester,
  ) async {
    final context = await contextOf(tester);
    final d = NativeDashboard.fromJson({
      'schema': 1,
      'id': 'home',
      'path': 'home',
      'title': 'Home',
      'views': [
        {
          'path': 'areas',
          'title': 'Areas',
          'sections': [
            {
              'cards': [
                {
                  'type': 'popup',
                  'name': 'Her office',
                  'hash': 'her-office',
                  'cards': <Object?>[],
                },
              ],
            },
          ],
        },
      ],
    });
    final buttons = navigationButtonsRow(context, {
      'type': 'navigation',
    }, d.views);
    expect(buttons.options, [
      ('areas', 'Areas'),
      ('#her-office', 'Popup · Her office'),
    ]);
    // An unnamed button takes the view's title or the popup's own name.
    expect(navigationTargetName('areas', 'Areas'), 'Areas');
    expect(
      navigationTargetName('#her-office', 'Popup · Her office'),
      'Her office',
    );
  });

  testWidgets('a Timers card picks its quick timers', (tester) async {
    final context = await contextOf(tester);
    final groups = cardSettings(context, {'type': 'timers'}, h24: false);
    // A bar in rows with buttons to set a new timer, until picked, and
    // only what differs is stored.
    final style = row(groups, 'style');
    expect(style.value, 'bar');
    expect(style.options.map((o) => o.$1), ['bar', 'fill', 'ring', 'flip']);
    expect(style.apply!('flip')['style'], 'flip');
    expect(style.apply!('bar').containsKey('style'), isFalse);
    final layout = row(groups, 'layout');
    expect(layout.value, 'horizontal');
    expect(layout.apply!('vertical')['layout'], 'vertical');
    expect(layout.apply!('horizontal').containsKey('layout'), isFalse);
    final input = row(groups, 'timer_input');
    expect(input.value, 'buttons');
    expect(input.apply!('keypad')['timer_input'], 'keypad');
    expect(input.apply!('buttons').containsKey('timer_input'), isFalse);
    final quick = row(groups, 'quick_timers');
    // 1, 5, 10 and 15 minutes until set, picked from a fixed list.
    expect(quick.value, ['1', '5', '10', '15']);
    expect(quick.options.map((o) => o.$2), contains('1 h'));
    expect(quick.apply!(['60', '3'])['quick_timers'], [3, 60]);
    expect(quick.apply!(<String>[])['quick_timers'], isFalse);
    // Back to the four it starts with, nothing is stored.
    expect(
      quick.apply!(['15', '1', '10', '5']).containsKey('quick_timers'),
      isFalse,
    );
    // A title of its own, and no entity or name to pick.
    final ids = groups.expand((g) => g.rows).map((r) => r.id).toSet();
    expect(ids, contains('title'));
    expect(ids.intersection({'entity', 'name'}), isEmpty);
  });

  testWidgets('a card never offers two settings with the same id', (
    tester,
  ) async {
    // The remote admin finds a setting by its id: a second row with the
    // same one would take the change meant for the first.
    final context = await contextOf(tester);
    for (final type in nativeCardTypes) {
      final card = {
        'type': type,
        'entity': 'light.desk',
        'entities': ['light.desk'],
      };
      final ids = [
        for (final g in cardSettings(context, card, h24: false))
          for (final r in g.rows) r.id,
      ];
      expect(ids.toSet().length, ids.length, reason: '$type: $ids');
    }
    // A Glance card's width sizes the card and its columns its entities.
    final glance = {
      'type': 'glance',
      'entities': ['light.desk'],
    };
    final groups = cardSettings(context, glance, h24: false);
    final narrow = row(groups, 'columns').apply!(6);
    expect((narrow['grid_options'] as Map)['columns'], 6);
    expect(narrow.containsKey('columns'), isFalse);
    expect(row(groups, 'entity_columns').apply!(3)['columns'], 3);
  });

  testWidgets('a Map card sets its style, markers and how it moves', (
    tester,
  ) async {
    final context = await contextOf(tester);
    final card = {
      'type': 'map',
      'entities': ['person.ana'],
    };
    final groups = cardSettings(context, card, h24: false);
    final ids = groups.expand((g) => g.rows).map((r) => r.id).toList();
    expect(ids, isNot(contains('entity')));
    expect(ids, isNot(contains('name')));
    expect(ids, isNot(contains('color_when_off')));
    expect(ids, containsAll(['title', 'theme_mode', 'marker_style']));
    expect(ids, isNot(contains('tile_url')));
    final entities = row(groups, 'entities');
    expect(entities.domains, ['person', 'device_tracker', 'zone']);
    expect(entities.rowIcons, isTrue);
    expect(entities.colors, isTrue);

    final style = row(groups, 'theme_mode');
    expect(style.value, 'auto');
    expect(style.apply!('gray')['theme_mode'], 'gray');
    expect(style.apply!('auto').containsKey('theme_mode'), isFalse);
    // Custom asks for its tile server's address.
    final custom = cardSettings(context, {
      ...card,
      'theme_mode': 'custom',
    }, h24: false);
    final customIds = custom.expand((g) => g.rows).map((r) => r.id);
    expect(customIds, contains('tile_url'));
    expect(
      row(custom, 'tile_url').apply!(' https://t/{z}/{x}/{y}.png ')['tile_url'],
      'https://t/{z}/{x}/{y}.png',
    );

    expect(row(groups, 'marker_style').apply!('pin')['marker_style'], 'pin');
    expect(
      row(groups, 'marker_style').apply!('picture').containsKey('marker_style'),
      isFalse,
    );
    expect(row(groups, 'default_zoom').value, 14);
    expect(row(groups, 'hours_to_show').value, 0);
    expect(row(groups, 'hours_to_show').apply!(24)['hours_to_show'], 24);
    expect(row(groups, 'interactive').apply!(false)['interactive'], false);
    expect(row(groups, 'show_fullscreen').value, isTrue);
    expect(row(groups, 'auto_fit').apply!(true)['auto_fit'], true);
  });

  testWidgets('a card background can be see-through', (tester) async {
    final context = await contextOf(tester);
    final card = {
      'type': 'tile',
      'entity': 'light.desk',
      'background_color': '#1e88e580',
    };
    final bg = row(cardSettings(context, card, h24: false), 'background_color');
    expect(bg.value, '#1e88e580');
    expect(bg.toJson()['rgb'], '30,136,229');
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
    // Where its cards stand when they leave room: down a rail, or along
    // a bar.
    expect(row(groups, 'alignment').title, 'Alignment');
    expect(row(groups, 'alignment').value, 'start');
    expect(row(groups, 'alignment').options.map((o) => o.$2), [
      'Top',
      'Center',
      'Bottom',
    ]);
    final along = dockSettings(context, bottom, ScreenClass.regular);
    expect(row(along, 'alignment').options.map((o) => o.$2), [
      'Left',
      'Center',
      'Right',
    ]);
    final centered = row(along, 'alignment').apply!('center');
    expect(centered, {'edge': 'bottom', 'alignment': 'center'});
    final back = row(
      dockSettings(context, centered, ScreenClass.regular),
      'alignment',
    );
    expect(back.value, 'center');
    expect(back.apply!('start'), {'edge': 'bottom'});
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

  testWidgets('an action shows what it performs and where it goes', (
    tester,
  ) async {
    final context = await contextOf(tester);
    final card = <String, Object?>{
      'type': 'button',
      'entity': 'script.scene_lights_max',
      'tap_action': {
        'action': 'perform-action',
        'perform_action': 'script.scene_lights_max',
      },
    };
    final views = [
      DashboardView.fromJson({'title': 'Home', 'path': 'home'}, 0),
      DashboardView.fromJson({'title': 'Lights', 'path': 'lights'}, 1),
    ];
    var groups = cardSettings(context, card, h24: false, views: views);
    expect(row(groups, 'tap_action').value, 'perform-action');
    expect(row(groups, 'tap_action:action').value, 'script.scene_lights_max');
    expect(row(groups, 'tap_action:action').parent, 'tap_action');
    // Data: an object, or none.
    var next = row(groups, 'tap_action:data').apply!({'brightness_pct': 60});
    expect((next['tap_action'] as Map)['data'], {'brightness_pct': 60});
    next = row(
      cardSettings(context, next, h24: false, views: views),
      'tap_action:data',
    ).apply!(null);
    expect((next['tap_action'] as Map).containsKey('data'), false);
    // An entity to act on, cleared again.
    next = row(groups, 'tap_action:entity').apply!('light.desk');
    expect((next['tap_action'] as Map)['target'], {'entity_id': 'light.desk'});
    next = row(
      cardSettings(context, next, h24: false, views: views),
      'tap_action:entity',
    ).apply!(null);
    expect((next['tap_action'] as Map).containsKey('target'), false);
    // The old call-service shape reads as Perform action.
    groups = cardSettings(context, {
      'type': 'button',
      'tap_action': {'action': 'call-service', 'service': 'light.turn_on'},
    }, h24: false);
    expect(row(groups, 'tap_action').value, 'perform-action');
    expect(row(groups, 'tap_action:action').value, 'light.turn_on');
    // Navigate starts at the first view, then takes a link.
    next = row(
      cardSettings(context, card, h24: false, views: views),
      'tap_action',
    ).apply!('navigate');
    expect(next['tap_action'], {
      'action': 'navigate',
      'navigation_path': 'home',
    });
    groups = cardSettings(context, next, h24: false, views: views);
    expect(row(groups, 'tap_action:goto').value, 'home');
    expect(
      groups.expand((g) => g.rows).any((r) => r.id == 'tap_action:link'),
      false,
    );
    next = row(groups, 'tap_action:goto').apply!('\u0000link');
    groups = cardSettings(context, next, h24: false, views: views);
    next = row(groups, 'tap_action:link').apply!(' ks://calendar ');
    expect((next['tap_action'] as Map)['navigation_path'], 'ks://calendar');
    // An action the editor does not build stays as it was.
    groups = cardSettings(context, {
      'type': 'button',
      'tap_action': {'action': 'url', 'url_path': 'https://example.com'},
    }, h24: false);
    expect(row(groups, 'tap_action').value, 'custom');
  });

  testWidgets('Show name on a Badges card reads what its badges draw', (
    tester,
  ) async {
    final context = await contextOf(tester);
    final rows = [
      {'entity': 'person.ana'},
      {'entity': 'person.ben'},
    ];
    Map<String, Object?> badges([Map<String, Object?> more = const {}]) => {
      'type': 'badges',
      'entities': rows,
      ...more,
    };
    bool card(Map<String, Object?> c) =>
        row(cardSettings(context, c, h24: false), 'show_name').value as bool;
    bool badge(Map<String, Object?> c, int i) =>
        row(badgeSettings(context, c, i), 'show_name').value as bool;

    // Off beside the state. With the state hidden and no name setting
    // saved the badges draw the name, so the switch is on.
    expect(card(badges()), isFalse);
    expect(card(badges({'show_state': false})), isTrue);
    expect(badge(badges({'show_state': false}), 0), isTrue);
    // Off is kept, so the name stays off with the state off too.
    var next = row(
      cardSettings(context, badges({'show_state': false}), h24: false),
      'show_name',
    ).apply!(false);
    expect(next['show_name'], isFalse);
    expect(card(next), isFalse);
    expect(badge(next, 0), isFalse);
    next = row(cardSettings(context, next, h24: false), 'show_name').apply!(
      true,
    );
    expect(next['show_name'], isTrue);

    // A badge that hides its own state reads on, and off is kept on it.
    final one = badges({
      'entities': [
        {'entity': 'person.ana', 'show_state': false},
        {'entity': 'person.ben'},
      ],
    });
    expect(badge(one, 0), isTrue);
    expect(badge(one, 1), isFalse);
    next = row(badgeSettings(context, one, 0), 'show_name').apply!(false);
    expect((next['entities'] as List)[0], {
      'entity': 'person.ana',
      'show_state': false,
      'show_name': false,
    });
    expect(next.containsKey('show_name'), isFalse);
    expect(badge(next, 0), isFalse);
    // A badge still turns its name on over a card that turned it off.
    final off = badges({'show_state': false, 'show_name': false});
    next = row(badgeSettings(context, off, 1), 'show_name').apply!(true);
    expect(((next['entities'] as List)[1] as Map)['show_name'], isTrue);
    expect(badge(next, 1), isTrue);
    expect(badge(next, 0), isFalse);
  });

  testWidgets('a badge opens settings of its own', (tester) async {
    final context = await contextOf(tester);
    final card = {
      'type': 'badges',
      'show_name': true,
      'entities': [
        {'entity': 'cover.garage'},
        {'entity': 'sensor.nws', 'name': 'Alerts'},
      ],
    };
    // The card's entities open a badge's settings, and the card takes a
    // tap and a hold action for all its badges.
    var groups = cardSettings(context, card, h24: false);
    expect(row(groups, 'entities').opens, isTrue);
    expect(row(groups, 'entities').toJson()['opens'], isTrue);
    expect(row(groups, 'tap_action').options.first.$2, contains('More info'));
    expect(row(groups, 'hold_action').options.first.$2, contains('Nothing'));

    groups = badgeSettings(context, card, 1);
    expect(groups.map((g) => g.key), [
      'general',
      'actions',
      'colors',
      'visibility',
    ]);
    expect(row(groups, 'name').value, 'Alerts');
    // Each change gives the card with that badge changed.
    var next = row(groups, 'name').apply!('NWS');
    expect((next['entities'] as List)[1], {
      'entity': 'sensor.nws',
      'name': 'NWS',
    });
    expect((next['entities'] as List)[0], {'entity': 'cover.garage'});
    expect(next['show_name'], isTrue);
    // A show switch follows the card until the badge differs from it.
    expect(row(groups, 'show_name').value, isTrue);
    next = row(groups, 'show_name').apply!(false);
    expect(((next['entities'] as List)[1] as Map)['show_name'], isFalse);
    next = row(badgeSettings(context, next, 1), 'show_name').apply!(true);
    expect(
      ((next['entities'] as List)[1] as Map).containsKey('show_name'),
      isFalse,
    );
    // Its own background color, which Default clears.
    expect(row(groups, 'background_color').kind, 'color');
    expect(row(groups, 'background_color').value, isNull);
    next = row(groups, 'background_color').apply!('#e5393580');
    expect((next['entities'] as List)[1], {
      'entity': 'sensor.nws',
      'name': 'Alerts',
      'background_color': '#e5393580',
    });
    expect((next['entities'] as List)[0], {'entity': 'cover.garage'});
    expect(next.containsKey('background_color'), isFalse);
    final colored = badgeSettings(context, next, 1);
    expect(row(colored, 'background_color').value, '#e5393580');
    next = row(colored, 'background_color').apply!(null);
    expect((next['entities'] as List)[1], {
      'entity': 'sensor.nws',
      'name': 'Alerts',
    });
    // Its own tap action, under Default, which runs the card's.
    expect(row(groups, 'tap_action').options.first.$2, contains('More info'));
    next = row(groups, 'tap_action').apply!('perform-action');
    expect(((next['entities'] as List)[1] as Map)['tap_action'], {
      'action': 'perform-action',
    });
    next = row(badgeSettings(context, next, 1), 'tap_action:action').apply!(
      'script.open_garage',
    );
    expect(((next['entities'] as List)[1] as Map)['tap_action'], {
      'action': 'perform-action',
      'perform_action': 'script.open_garage',
    });
    // Its conditions.
    final shows = [
      {'condition': 'state', 'entity': 'cover.garage', 'state': 'open'},
    ];
    next = row(badgeSettings(context, card, 0), 'visibility').apply!(shows);
    expect(((next['entities'] as List)[0] as Map)['visibility'], shows);
    // The card's own action names Default.
    final toggles = {
      ...card,
      'tap_action': {'action': 'toggle'},
    };
    expect(
      row(badgeSettings(context, toggles, 0), 'tap_action').options.first.$2,
      contains('Toggle'),
    );
    expect(() => badgeSettings(context, card, 2), throwsRangeError);
  });

  testWidgets('a Clock and weather card and an input select tile take '
      'what they need', (tester) async {
    final context = await contextOf(tester);
    var groups = cardSettings(context, {
      'type': 'clock-weather',
      'entity': 'weather.home',
    }, h24: false);
    expect(groups.map((g) => g.key), contains('actions'));
    expect(row(groups, 'tap_action').options.first.$2, contains('More info'));
    final next = row(groups, 'tap_action').apply!('navigate');
    expect((next['tap_action'] as Map)['action'], 'navigate');

    groups = cardSettings(context, {
      'type': 'tile',
      'entity': 'input_select.dishwasher_program',
    }, h24: false);
    final feature = row(groups, 'feature:select-options');
    expect(feature.title, 'Select options');
    expect(feature.apply!(true)['features'], [
      {'type': 'select-options'},
    ]);

    groups = cardSettings(context, {
      'type': 'tile',
      'entity': 'fan.bedroom',
    }, h24: false);
    final speed = row(groups, 'feature:fan-speed');
    expect(speed.title, 'Fan speed');
    expect(speed.value, isFalse);
    expect(speed.apply!(true)['features'], [
      {'type': 'fan-speed'},
    ]);
  });

  testWidgets('a tile offers the features of its entity', (tester) async {
    final context = await contextOf(tester);
    var groups = cardSettings(context, {
      'type': 'tile',
      'entity': 'climate.hall',
      'features': [
        {'type': 'target-temperature'},
      ],
    }, h24: false);
    expect(row(groups, 'feature:climate-hvac-modes').title, 'HVAC modes');
    final target = row(groups, 'feature:target-temperature');
    expect(target.title, 'Target temperature');
    expect(target.value, isTrue);
    // In the order the tile offers them, whichever was turned on last.
    final both = row(groups, 'feature:climate-hvac-modes').apply!(true);
    expect(both['features'], [
      {'type': 'climate-hvac-modes'},
      {'type': 'target-temperature'},
    ]);
    // The modes feature picks a dropdown or buttons, as the Thermostat
    // card's does.
    groups = cardSettings(context, both, h24: false);
    expect(
      row(groups, 'style:climate-hvac-modes').apply!('icons')['features'],
      [
        {'type': 'climate-hvac-modes', 'style': 'icons'},
        {'type': 'target-temperature'},
      ],
    );

    final titles = {
      'light.a': {
        'light-brightness': 'Light brightness',
        'light-color-temp': 'Light color temperature',
        'toggle': 'Toggle',
      },
      'cover.a': {
        'cover-open-close': 'Cover open and close',
        'cover-position': 'Cover position',
      },
      'lock.a': {'lock-commands': 'Lock commands'},
      'alarm_control_panel.a': {'alarm-modes': 'Alarm modes'},
      'media_player.a': {
        'media-player-volume-slider': 'Media player volume slider',
      },
      'input_number.a': {'numeric-input': 'Numeric input'},
      'input_text.a': {'text-input': 'Text input'},
    };
    for (final MapEntry(key: entity, value: features) in titles.entries) {
      final groups = cardSettings(context, {
        'type': 'tile',
        'entity': entity,
      }, h24: false);
      for (final MapEntry(key: type, value: title) in features.entries) {
        expect(row(groups, 'feature:$type').title, title, reason: entity);
      }
    }

    // Numeric input: buttons unless it is set to a slider.
    final number = {
      'type': 'tile',
      'entity': 'input_number.a',
      'features': [
        {'type': 'numeric-input'},
      ],
    };
    groups = cardSettings(context, number, h24: false);
    final style = row(groups, 'style:numeric-input');
    expect(style.value, 'buttons');
    final slider = style.apply!('slider');
    expect(slider['features'], [
      {'type': 'numeric-input', 'style': 'slider'},
    ]);
    groups = cardSettings(context, slider, h24: false);
    expect(row(groups, 'style:numeric-input').value, 'slider');
    expect(row(groups, 'style:numeric-input').apply!('buttons')['features'], [
      {'type': 'numeric-input'},
    ]);

    // Text input: a pencil only when asked for.
    final text = {
      'type': 'tile',
      'entity': 'input_text.a',
      'features': [
        {'type': 'text-input'},
      ],
    };
    groups = cardSettings(context, text, h24: false);
    // Its text is in the field, so State is no choice for under the name.
    final info = row(groups, 'secondary_info');
    expect(info.value, 'none');
    expect(info.options.map((o) => o.$1), isNot(contains('state')));
    expect(info.apply!('last_changed')['state_content'], 'last_changed');
    final pencil = row(groups, 'show_edit_icon:text-input');
    expect(pencil.value, isFalse);
    expect(pencil.apply!(true)['features'], [
      {'type': 'text-input', 'show_edit_icon': true},
    ]);
    expect(pencil.apply!(false)['features'], [
      {'type': 'text-input'},
    ]);
    // An Entities card has the same switch once a row is a text or a
    // number.
    List<SettingRow> list(List<String> ids) => cardSettings(context, {
      'type': 'entities',
      'entities': ids,
    }, h24: false).expand((g) => g.rows).toList();
    expect(list(['light.a']).any((r) => r.id == 'show_edit_icon'), isFalse);
    expect(
      list([
        'light.a',
        'number.a',
      ]).firstWhere((r) => r.id == 'show_edit_icon').apply!(true),
      {
        'type': 'entities',
        'entities': ['light.a', 'number.a'],
        'show_edit_icon': true,
      },
    );

    // Volume: Min and Max in percent under the feature, the whole range
    // while empty.
    final volume = {
      'type': 'tile',
      'entity': 'media_player.a',
      'features': [
        {'type': 'media-player-volume-slider'},
      ],
    };
    groups = cardSettings(context, volume, h24: false);
    final max = row(groups, 'max_value:media-player-volume-slider');
    expect(max.parent, 'feature:media-player-volume-slider');
    expect(max.value, '');
    expect(max.placeholder, '100');
    final capped = max.apply!('50');
    expect(capped['features'], [
      {'type': 'media-player-volume-slider', 'max_value': 50},
    ]);
    groups = cardSettings(context, capped, h24: false);
    expect(row(groups, 'max_value:media-player-volume-slider').value, '50');
    expect(
      row(groups, 'min_value:media-player-volume-slider').apply!(
        '10',
      )['features'],
      [
        {
          'type': 'media-player-volume-slider',
          'max_value': 50,
          'min_value': 10,
        },
      ],
    );
    expect(
      row(groups, 'max_value:media-player-volume-slider').apply!(
        '',
      )['features'],
      [
        {'type': 'media-player-volume-slider'},
      ],
    );
  });

  testWidgets('a person shows their photo where asked', (tester) async {
    final context = await contextOf(tester);
    final badges = {
      'type': 'badges',
      'entities': ['person.ana'],
    };
    var groups = cardSettings(context, badges, h24: false);
    expect(row(groups, 'show_entity_picture').title, 'Show entity picture');
    final on = row(groups, 'show_entity_picture').apply!(true);
    expect(on['show_entity_picture'], isTrue);
    // A badge follows the card until it sets its own.
    groups = badgeSettings(context, on, 0);
    expect(row(groups, 'show_entity_picture').value, isTrue);
    final off = row(groups, 'show_entity_picture').apply!(false);
    expect(
      ((off['entities'] as List).first as Map)['show_entity_picture'],
      isFalse,
    );
    groups = cardSettings(context, {
      'type': 'tile',
      'entity': 'person.ana',
    }, h24: false);
    expect(
      row(groups, 'show_entity_picture').apply!(true)['show_entity_picture'],
      isTrue,
    );
  });

  testWidgets('Colors by state offers the colors a card has and keeps what a '
      'rule needs', (tester) async {
    final context = await contextOf(tester);
    SettingRow rules(Map<String, Object?> card) =>
        row(cardSettings(context, card, h24: false), 'color_rules');
    List<String> colors(Map<String, Object?> card) => [
      for (final (key, _) in rules(card).options) key,
    ];
    final tile = {'type': 'tile', 'entity': 'binary_sensor.window'};
    final groups = cardSettings(context, tile, h24: false);
    // A card that draws its entity's icon takes an icon by state too.
    expect(
      groups.firstWhere((g) => g.key == 'colors').title,
      'Colors and icons by state',
    );
    final r = rules(tile);
    expect(r.kind, 'color_rules');
    expect(r.title, 'Colors and icons by state');
    expect(r.value, isEmpty);
    expect(r.options, [
      ('icon', 'Icon'),
      ('color', 'Icon color'),
      ('background_color', 'Background color'),
    ]);
    // A condition that names no entity is about the card's, and its field
    // says so.
    expect(r.shown, 'binary_sensor.window');
    expect(r.placeholder, "The card's entity");
    // A card with an icon to color, one whose icon keeps its color and
    // one with only a background, which stays Colors by state.
    for (final type in ['button', 'cover', 'vacuum', 'pill']) {
      expect(colors({'type': type}), [
        'icon',
        'color',
        'background_color',
      ], reason: type);
    }
    for (final type in ['light', 'statistic', 'mini-graph']) {
      expect(colors({'type': type}), [
        'icon',
        'background_color',
      ], reason: type);
    }
    // A thermostat draws its icon in its compact layout alone.
    expect(colors({'type': 'thermostat'}), ['background_color']);
    expect(colors({'type': 'thermostat', 'layout': 'compact'}), [
      'icon',
      'background_color',
    ]);
    for (final type in ['sensor', 'gauge', 'markdown', 'template', 'map']) {
      expect(colors({'type': type}), ['background_color'], reason: type);
      final plain = cardSettings(context, {'type': type}, h24: false);
      expect(
        plain.firstWhere((g) => g.key == 'colors').title,
        'Colors by state',
        reason: type,
      );
      expect(rules({'type': type}).title, 'Colors by state', reason: type);
    }
    // A card with no entity names one in each condition.
    final clock = rules({'type': 'clock'});
    expect(clock.shown, isNull);
    expect(clock.placeholder, isNull);
    // A card of rows: the rules are about each entity of its list, and
    // only a badge has a background of its own.
    final rows = [
      'binary_sensor.window',
      {'entity': 'binary_sensor.door'},
    ];
    final badges = rules({'type': 'badges', 'entities': rows});
    expect(badges.options.map((o) => o.$1), [
      'icon',
      'color',
      'background_color',
    ]);
    expect(badges.shown, 'binary_sensor.window');
    expect(badges.placeholder, "Each of the card's entities");
    expect(colors({'type': 'entities', 'entities': rows}), ['icon', 'color']);
    expect(colors({'type': 'glance', 'entities': rows}), ['icon', 'color']);
    // Cards with nothing to color have no such group.
    for (final type in ['heading', 'separator', 'popup']) {
      expect(
        cardSettings(context, {'type': type}, h24: false).map((g) => g.key),
        isNot(contains('colors')),
        reason: type,
      );
    }

    // What is stored: the conditions, the icon and the colors given,
    // nothing else, and no list once the last rule went.
    final stored = r.apply!([
      {
        'conditions': [
          {'condition': 'state', 'state': 'off'},
        ],
        'color': '',
        'background_color': '#00ff00',
        'icon': 'mdi:window-closed',
        'flash': 'pulse',
        'flash_speed': 'normal',
        'junk': 1,
      },
      {
        'conditions': <Object?>[],
        'color': 'red',
        'icon': '',
        'flash': 'blink',
        'flash_speed': 'fast',
      },
      {
        'color': 'amber',
        'flash': '',
        'flash_speed': 'slow',
      },
      'junk',
    ]);
    expect(stored['color_rules'], [
      {
        'conditions': [
          {'condition': 'state', 'state': 'off'},
        ],
        'icon': 'mdi:window-closed',
        'background_color': '#00ff00',
        'flash': 'pulse',
      },
      {'color': 'red', 'flash': 'blink', 'flash_speed': 'fast'},
      {'color': 'amber'},
    ]);
    expect(r.apply!(const <Object?>[]).containsKey('color_rules'), isFalse);
    // The browser gets the RGB of a color a rule names.
    final json = rules(stored).toJson();
    expect(json['shown'], 'binary_sensor.window');
    expect(json['rgbs'], {'red': '244,67,54', 'amber': '255,193,7'});
  });

  testWidgets('Navigation and vertical Tile and Template offer Fit to content '
      '(#2033)', (tester) async {
    final context = await contextOf(tester);
    // Navigation starts filling its dock (Fit to content off), and turning
    // Fit to content on writes grid_options without fixed rows.
    var nav = <String, Object?>{'type': 'navigation'};
    var groups = cardSettings(context, nav, h24: false);
    expect(row(groups, 'fit').value, isFalse);
    nav = row(groups, 'fit').apply!(true);
    expect(nav['grid_options'], {'columns': 12});
    expect(DashboardCard.fromJson(nav, 'c').autoHeight, isTrue);
    groups = cardSettings(context, nav, h24: false);
    expect(row(groups, 'fit').value, isTrue);
    expect(groups.expand((g) => g.rows).any((r) => r.id == 'rows'), isFalse);

    // A vertical Tile fits its content by default, and switching a 1-row
    // horizontal Tile to vertical drops the 1-row cap.
    final horizontal = <String, Object?>{
      'type': 'tile',
      'entity': 'input_boolean.dnd',
      'grid_options': {'columns': 12, 'rows': 1},
    };
    final vertical = row(
      cardSettings(context, horizontal, h24: false),
      'layout',
    ).apply!('vertical');
    expect(vertical['vertical'], isTrue);
    expect(vertical['grid_options'], {'columns': 12});
    expect(DashboardCard.fromJson(vertical, 'c').autoHeight, isTrue);
    final vGroups = cardSettings(context, vertical, h24: false);
    expect(row(vGroups, 'fit').value, isTrue);
    final fixedTile = row(vGroups, 'fit').apply!(false);
    expect(fixedTile['grid_options'], {'columns': 12, 'rows': 2});

    // A vertical Template fits its content too.
    final vTemplate = row(
      cardSettings(context, {'type': 'template'}, h24: false),
      'layout',
    ).apply!('vertical');
    expect(DashboardCard.fromJson(vTemplate, 'c').autoHeight, isTrue);
    expect(
      row(cardSettings(context, vTemplate, h24: false), 'fit').value,
      isTrue,
    );
  });
}
