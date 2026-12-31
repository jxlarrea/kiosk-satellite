import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_builder.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_editing.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_fields.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_kiosks.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_yaml.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';

/// Values to try a settings row with, by what kind of control it is.
List<Object?> _probes(SettingRow row) {
  const state = {'condition': 'state', 'entity': 'sun.sun', 'state': 'on'};
  // A row's own color only where the row's dialog offers one.
  final entityRow = {
    'entity': 'light.a',
    'name': 'A',
    'icon': 'mdi:lamp',
    if (row.colors) 'color': 'red',
  };
  return switch (row.kind) {
    'text' || 'template' => ['x', ''],
    'service' => ['light.turn_on'],
    'entity' => [
      for (final d in row.domains ?? const <String>[]) '$d.probe',
      'light.probe',
      'cover.probe',
      'climate.probe',
      'fan.probe',
      'input_select.probe',
      'sensor.probe',
      null,
      if (row.kiosks != null) ...const [
        KioskPick({'k1': 'light.probe', 'k2': 'sensor.probe'}, 'light.probe'),
        KioskPick({'k1': 'sensor.probe'}, null),
        KioskPick(null, 'light.probe'),
      ],
    ],
    'choice' || 'select' => [for (final o in row.options) o.$1],
    'switch' => [true, false],
    'step' => [row.least, row.most],
    'icon' => ['mdi:home', null],
    'color' => ['#ff0000', 'red', null],
    'chips' => [
      [for (final o in row.options) o.$1],
      [if (row.options.isNotEmpty) row.options.first.$1],
      const <Object?>[],
    ],
    'entities' => [
      [
        entityRow,
        {'entity': 'light.b'},
        withEntryEntity(const {
          'entity': 'light.c',
        }, const KioskPick({'k1': 'light.d'}, null)),
      ],
      const <Object?>[],
    ],
    'thresholds' => [
      [
        {'value': 1, 'from': 1, 'color': 'red', 'label': 'Low'},
      ],
    ],
    'buttons' => [
      [
        {
          'icon': 'mdi:home',
          'name': 'Home',
          'navigation_path': 'main',
          'icon_color': 'red',
        },
      ],
    ],
    'cards' => [
      [
        {'type': 'tile'},
        {'type': 'heading', 'heading': 'x'},
      ],
    ],
    'visibility' => [
      [
        state,
        {
          'condition': 'or',
          'conditions': [
            {'condition': 'numeric_state', 'entity': 'sensor.a', 'above': 1},
            {'condition': 'screen', 'media_query': '(min-width: 768px)'},
            {
              'condition': 'time',
              'after': '08:00',
              'weekday': ['mon'],
            },
            {
              'condition': 'person_at_kiosk',
              'people': ['a'],
            },
            {
              'condition': 'this_kiosk',
              'kiosks': ['a'],
            },
            {
              'condition': 'kiosk_state',
              'state': ['timer_running', 'timer_paused', 'timer_ringing'],
            },
          ],
        },
      ],
    ],
    'color_rules' => [
      [
        {
          'color': 'red',
          'background_color': 'blue',
          'icon': 'mdi:window-open',
          'flash': 'pulse',
          'flash_speed': 'fast',
          'conditions': [state],
        },
      ],
    ],
    'columns' => [
      [50, 50],
    ],
    'json' => [
      {'brightness_pct': 50},
    ],
    'kioskAction' => [
      {'type': 'refresh'},
    ],
    _ => const [],
  };
}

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

  /// Every part reached from [start] by changing its settings, each row
  /// tried with each of its values, two changes deep.
  Set<String> reached(
    Map<String, Object?> start,
    List<SettingGroup> Function(Map<String, Object?> part) settings,
  ) {
    final seen = <String>{jsonEncode(start)};
    var edge = [start];
    for (var depth = 0; depth < 2; depth++) {
      final next = <Map<String, Object?>>[];
      for (final part in edge) {
        final List<SettingGroup> groups;
        try {
          groups = settings(part);
        } catch (_) {
          continue;
        }
        for (final row in groups.expand((g) => g.rows)) {
          final apply = row.apply;
          if (apply == null) continue;
          for (final value in _probes(row)) {
            final Map<String, Object?> changed;
            try {
              changed = apply(row.cleaned(value));
            } catch (_) {
              continue;
            }
            if (seen.add(jsonEncode(changed)) && seen.length < 6000) {
              next.add(changed);
            }
          }
        }
      }
      edge = next;
    }
    return seen;
  }

  List<String> wrong(CodeScope scope, String part, {String? holder}) => [
    for (final i in checkDashboardCode(scope, jsonDecode(part), holder: holder))
      // A panel holds an action or a condition half made between two of
      // its rows, as Navigate before its view is picked. Typed whole, the
      // same is refused: it is the keys and their values that must agree.
      if (!i.warning && i.code != 'missingKey') '${i.message} in $part',
  ];

  test('entities picked per kiosk are checked as entities', () {
    List<String> codes(Object? picks) => [
      for (final i in checkDashboardCode(CodeScope.card, {
        'type': 'tile',
        'entity': 'light.a',
        'kiosk_entities': picks,
      }))
        i.code,
    ];
    expect(
      codes({
        'entity': {'3f2a': 'light.b', '7b': '', 'others': false},
      }),
      isEmpty,
    );
    expect(
      codes({
        'entity': {'3f2a': 'kitchen', 'others': 'no'},
      }),
      ['badEntity', 'expectFlag'],
    );
    expect(codes({'entity': 'light.b'}), hasLength(1));
    expect(codes(true), hasLength(1));
  });

  group('every key the settings panels write is known', () {
    for (final type in [...editableCardTypes, 'horizontal-stack']) {
      testWidgets('a $type card', (tester) async {
        final context = await contextOf(tester);
        final parts = reached(
          newCard(type),
          (card) => cardSettings(context, card, h24: false),
        );
        expect(parts.length, greaterThan(1));
        expect({for (final p in parts) ...wrong(CodeScope.card, p)}, isEmpty);
      });
    }

    testWidgets('a card on a tab, and a badge', (tester) async {
      final context = await contextOf(tester);
      final tabbed = reached(
        newCard('tile'),
        (card) => cardSettings(context, card, h24: false, holder: 'tabs'),
      );
      expect({
        for (final p in tabbed) ...wrong(CodeScope.card, p, holder: 'tabs'),
      }, isEmpty);
      final badges = reached({
        'type': 'badges',
        'entities': ['light.a', 'sensor.b'],
      }, (card) => badgeSettings(context, card, 0));
      expect(badges.length, greaterThan(1));
      expect({for (final p in badges) ...wrong(CodeScope.card, p)}, isEmpty);
    });

    testWidgets('a view, a section, a dock and the dashboard', (tester) async {
      final context = await contextOf(tester);
      final doc = blankDashboard(title: 'Home', path: 'home');
      final first = (doc['views'] as List).first as Map<String, Object?>;
      final views = reached(first, (raw) {
        final d = NativeDashboard.fromJson({
          ...doc,
          'views': [raw],
        });
        return viewSettings(context, d.views.first, edges: (_) => 16);
      });
      expect(views.length, greaterThan(1));
      expect({for (final p in views) ...wrong(CodeScope.view, p)}, isEmpty);

      final view = NativeDashboard.fromJson(doc).views.first;
      final sections = reached({
        'cards': <Object?>[],
      }, (raw) => sectionSettings(context, view, raw));
      expect(sections.length, greaterThan(1));
      // A section is checked as part of its view.
      expect({
        for (final p in sections)
          ...wrong(CodeScope.view, '{"path":"a","sections":[$p]}'),
      }, isEmpty);

      final docks = reached({
        'id': 'dock1',
        'edge': 'left',
        'cards': [newCard('navigation')],
      }, (raw) => dockSettings(context, raw, ScreenClass.regular));
      expect(docks.length, greaterThan(1));
      String whole(String dock) => jsonEncode({
        ...doc
          ..remove('schema')
          ..remove('id')
          ..remove('path'),
        'docks': [jsonDecode(dock)],
      });
      expect({
        for (final p in docks) ...wrong(CodeScope.dashboard, whole(p)),
      }, isEmpty);
    });

    testWidgets('the dashboard settings', (tester) async {
      final context = await contextOf(tester);
      final doc = {
        ...blankDashboard(title: 'Home', path: 'home'),
        'views': [
          {'path': 'a', 'title': 'A', 'sections': <Object?>[]},
          {'path': 'b', 'title': 'B', 'sections': <Object?>[]},
        ],
      };
      final seen = <String>{};
      final groups = dashboardSettings(context, NativeDashboard.fromJson(doc));
      for (final row in groups.expand((g) => g.rows)) {
        final apply = row.applyDoc;
        if (apply == null) continue;
        for (final value in [
          ..._probes(row),
          'a',
          'b',
          ['b', 'a'],
          30,
        ]) {
          try {
            final changed = apply(copyDashboardDoc(doc), row.cleaned(value));
            seen.add(
              jsonEncode(
                {...changed}
                  ..remove('schema')
                  ..remove('id')
                  ..remove('path'),
              ),
            );
          } catch (_) {}
        }
      }
      expect(seen.length, greaterThan(1));
      expect({for (final p in seen) ...wrong(CodeScope.dashboard, p)}, isEmpty);
    });

    test('a new card of every type, and a new dashboard', () {
      for (final type in {...nativeCardTypes, ...holderCardTypes}) {
        expect(wrong(CodeScope.card, jsonEncode(newCard(type))), isEmpty);
        expect(cardFields.containsKey(type), isTrue, reason: type);
      }
      final doc = blankDashboard(title: 'Home', path: 'home')
        ..remove('schema')
        ..remove('id')
        ..remove('path');
      expect(wrong(CodeScope.dashboard, jsonEncode(doc)), isEmpty);
    });
  });

  group('typed code', () {
    List<CodeIssue> check(
      String yaml, {
      CodeScope scope = CodeScope.card,
      Object? before,
      String? holder,
      Set<String> looseTypes = const {},
      Set<String>? entities,
      Set<String>? viewPaths,
      Set<String>? popupHashes,
      Set<String> otherIds = const {},
    }) {
      final read = readDashboardYaml(yaml);
      return checkDashboardCode(
        scope,
        read.value,
        read: read,
        before: before,
        holder: holder,
        context: CodeContext(
          looseTypes: looseTypes,
          entities: entities,
          viewPaths: viewPaths,
          popupHashes: popupHashes,
          otherIds: otherIds,
        ),
      );
    }

    /// What stops a save, each as its code, what it is about and its line.
    List<(String, String, int?)> errors(List<CodeIssue> issues) => [
      for (final i in issues)
        if (!i.warning) (i.code, i.args.values.firstOrNull ?? '', i.line),
    ];
    List<(String, String, int?)> warnings(List<CodeIssue> issues) => [
      for (final i in issues)
        if (i.warning) (i.code, i.args.values.firstOrNull ?? '', i.line),
    ];

    test('a key the app does not know is refused, with the one meant', () {
      final issues = check('type: tile\nentity: light.desk\nnmae: Desk\n');
      expect(issues, hasLength(1));
      expect(issues.single.warning, isFalse);
      expect(issues.single.code, 'unknownKeySuggest');
      expect(issues.single.args, {'key': 'nmae', 'suggestion': 'name'});
      expect(issues.single.line, 3);
      expect(check('type: clock\nzzzzzzzz: 1\n').single.code, 'unknownKey');
    });

    test('what the card already held only warns, and is marked so', () {
      const before = {'type': 'clock', 'from_a_newer_app': 1, 'show_date': 'x'};
      final issues = check(
        'type: clock\nfrom_a_newer_app: 2\nshow_date: x\ntitle: Desk\n',
        before: before,
      );
      expect(issues, hasLength(2));
      expect(issues.every((i) => i.warning && i.kept), isTrue);
      expect(issues.first.toJson()['kept'], isTrue);
      // The same key on a card of another type is new.
      expect(
        errors(check('type: heading\nfrom_a_newer_app: 2\n', before: before)),
        hasLength(1),
      );
      // A warning about what was typed is not one about what was there.
      final typed = check('type: clock\nicon: "my icon"\n').single;
      expect((typed.warning, typed.kept), (true, false));
      final there = check(
        'type: clock\nicon: "my icon"\n',
        before: {'type': 'clock', 'icon': 'my icon'},
      ).single;
      expect((there.warning, there.kept), (true, true));
    });

    test('a value of the wrong kind is refused', () {
      String? code(String yaml) => errors(check(yaml)).singleOrNull?.$1;
      expect(code('type: tile\nentity: 5'), 'expectText');
      expect(code('type: clock\nshow_date: "yes"'), 'expectFlag');
      expect(code('type: glance\ncolumns: 2.5'), 'expectWhole');
      expect(code('type: gauge\nentity: sensor.a\nmin: low'), 'expectNumber');
      expect(
        code('type: tile\nentity: light.a\nfeatures: light-brightness'),
        'expectList',
      );
      expect(
        code('type: tile\nentity: light.a\ntap_action: toggle'),
        'expectMap',
      );
      expect(
        code('type: tile\nentity: light.a\nstate_content: 5'),
        'wrongValue',
      );
      // A whole number is a number.
      expect(
        check('type: gauge\nentity: sensor.a\nmin: 1\nmax: 2.5\n'),
        isEmpty,
      );
      // A graph's kind as mini-graph-card writes it.
      expect(check('type: mini-graph\nshow:\n  graph: line\n'), isEmpty);
      expect(check('type: mini-graph\nshow:\n  graph: false\n'), isEmpty);
      // A number where text is shown is fine.
      expect(check('type: clock\ntitle: 2026\n'), isEmpty);
    });

    test('a key with no value is refused', () {
      // A line left unfinished: nothing after the colon.
      final issue = check('type: gauge\nentity: sensor.a\nunit:\n').single;
      expect(issue.code, 'emptyValue');
      expect(issue.warning, isFalse);
      expect(issue.args, {'key': 'unit'});
      expect(issue.line, 3);
      // Written out, it is no value all the same.
      expect(
        errors(check('type: clock\ntitle: null\n')).single.$1,
        'emptyValue',
      );
      expect(errors(check('type: clock\ntitle: ~\n')).single.$1, 'emptyValue');
      // A section's column, a list and an object as well.
      final view = check(
        'path: a\nsections:\n  - column:\n    cards:\nmargins:\n',
        scope: CodeScope.view,
      );
      expect(errors(view), [
        ('emptyValue', 'margins', 5),
        ('emptyValue', 'column', 3),
        ('emptyValue', 'cards', 4),
      ]);
      // A dash with nothing after it.
      final entry = check(
        'type: entities\nentities:\n  - light.a\n  -\n',
      ).single;
      expect(entry.code, 'emptyEntry');
      expect(entry.args, {'key': 'entities'});
      expect(entry.line, 4);
      // An empty list and an empty object are values.
      expect(check('type: tabs\ncards: []\nvisibility: []\n'), isEmpty);
      // A Markdown card's own keys are its author's.
      expect(check('type: markdown\nroom:\n'), isEmpty);
      // What the dashboard already held only warns.
      final kept = check(
        'type: clock\ntitle:\n',
        before: {'type': 'clock', 'title': null},
      ).single;
      expect(kept.kept, isTrue);
    });

    test('a text the key does not take is refused', () {
      final issue = check(
        'type: cover\nentity: cover.a\nopens: sideways\n',
      ).single;
      expect(issue.warning, isFalse);
      expect(issue.code, 'unknownValue');
      expect(issue.args['values'], 'left, right, both, up, down');
      expect(issue.line, 3);
      // A clock's format as text or as a number, and no other number.
      expect(check('type: clock\ntime_format: 24\n'), isEmpty);
      expect(check('type: clock\ntime_format: "12"\n'), isEmpty);
      expect(errors(check('type: clock\ntime_format: 13\n')), [
        ('unknownValue', 'time_format', 2),
      ]);
      // Or a pattern of its own, on this clock alone (#2116).
      expect(
        check('type: clock\ntime_format: custom\ntime_pattern: H:mm\n'),
        isEmpty,
      );
      expect(errors(check('type: clock-weather\ntime_format: custom\n')), [
        ('unknownValue', 'time_format', 2),
      ]);
      expect(errors(check('type: clock\ndate_format: long\n')), [
        ('unknownValue', 'date_format', 2),
      ]);
      // What a Button's light shows (#2118).
      expect(
        check('type: button\nentity: light.a\nstate_content: state\n'),
        isEmpty,
      );
      expect(
        errors(check('type: button\nentity: light.a\nstate_content: hue\n')),
        [('unknownValue', 'state_content', 3)],
      );
      // A feature the card does not draw, and a kind of condition or of
      // action there is none of.
      expect(
        errors(
          check(
            'type: tile\nentity: light.a\nfeatures:\n  - type: light-color\n'
            'tap_action:\n  action: url\n  url_path: https://x\n'
            'visibility:\n  - condition: location\n    places: [a]\n',
          ),
        ),
        [
          ('unknownValue', 'type', 4),
          ('unknownValue', 'action', 6),
          ('unknownKey', 'url_path', 7),
          ('unknownValue', 'condition', 9),
          ('unknownKey', 'places', 10),
        ],
      );
      expect(
        check(
          'type: tile\nentity: light.a\n'
          'visibility:\n'
          '  - condition: active_user\n    users: [u_maya]\n'
          '  - condition: active_role\n    roles: [admin]\n',
        ),
        isEmpty,
      );
    });

    test('a number outside what the key takes is refused', () {
      expect(
        errors(
          check(
            'type: mini-graph\nhours_to_show: 100000\ndecimals: -1\n'
            'line_width: 0\ngrid_options:\n  columns: 13\n  rows: 0\n',
          ),
        ),
        [
          ('outOfRange', 'hours_to_show', 2),
          ('outOfRange', 'decimals', 3),
          ('outOfRange', 'line_width', 4),
          ('outOfRange', 'columns', 6),
          ('outOfRange', 'rows', 7),
        ],
      );
      final range = check('type: glance\ncolumns: 9\n').single;
      expect(range.args, {'key': 'columns', 'min': '1', 'max': '8'});
      expect(range.message, '"columns" takes 1 to 8.');
      // A least alone.
      final least = check('type: tabs\ncards: []\ndefault_tab: -1\n').single;
      expect((least.code, least.args['min']), ('tooSmall', '0'));
      // The ends are in.
      expect(
        check(
          'type: mini-graph\nhours_to_show: 8784\ndecimals: 10\n'
          'grid_options:\n  columns: 12\n  rows: auto\n',
        ),
        isEmpty,
      );
      // A view's edges and columns, a section's place and a dock's size.
      expect(
        errors(
          check(
            'path: a\nmax_columns: 5\nmargins:\n  top: 900\n'
            'column_widths: [50, 0]\n'
            'sections:\n  - column: 4\n    column_span: 0\n',
            scope: CodeScope.view,
          ),
        ),
        [
          ('outOfRange', 'max_columns', 2),
          ('outOfRange', 'top', 4),
          ('tooSmall', 'column_widths', 5),
          ('outOfRange', 'column', 7),
          ('outOfRange', 'column_span', 8),
        ],
      );
    });

    test('what an entry, a condition or an action cannot do without', () {
      expect(
        errors(
          check('''
type: mini-graph
entities:
  - sensor.a
  - name: No entity
color_thresholds:
  - value: 20
  - color: red
'''),
        ),
        [
          ('missingKey', 'entity', 4),
          ('missingKey', 'color', 6),
          ('missingKey', 'value', 7),
        ],
      );
      // A condition that lacks what it asks about is always met, or never.
      expect(
        errors(
          check('''
type: clock
visibility:
  - condition: state
    state: "on"
  - condition: numeric_state
    entity: sensor.a
  - condition: screen
  - condition: this_kiosk
  - condition: or
  - entity: sun.sun
    state: "on"
  - condition: time
  - condition: person_at_kiosk
  - condition: kiosk_state
    state: [timer_running, sleeping]
'''),
        ),
        [
          ('missingKey', 'entity', 3),
          ('missingKey', 'above / below', 5),
          ('missingKey', 'media_query', 7),
          ('missingKey', 'kiosks', 8),
          ('missingKey', 'conditions', 9),
          ('missingKey', 'condition', 10),
          ('missingKey', 'after / before / weekday', 12),
          ('unknownValue', 'state', 15),
        ],
      );
      // A color rule's condition is about the card's own entity.
      expect(
        check('''
type: tile
entity: light.a
color_rules:
  - color: red
    icon: mdi:lightbulb-on
    conditions:
      - condition: state
        state: "on"
'''),
        isEmpty,
      );
      // An action with nothing to run.
      expect(
        errors(
          check('''
type: tile
entity: light.a
tap_action:
  action: navigate
hold_action:
  action: perform-action
  data:
    brightness: 5
'''),
        ),
        [
          ('missingKey', 'navigation_path', 3),
          ('missingKey', 'perform_action / service', 5),
        ],
      );
      expect(errors(check('type: tile\nentity: light.a\ntap_action: {}\n')), [
        ('missingKey', 'action', 3),
      ]);
    });

    test('a card that shows an entity and names none warns', () {
      final issue = check('type: tile\nname: Desk\n').single;
      expect(
        (issue.code, issue.warning, issue.args['keys']),
        ('missingKey', true, 'entity'),
      );
      expect(issue.line, 1);
      // A Pill that only shows a name and a Camera card on a kiosk camera
      // need none, and neither does a card that shows none.
      expect(check('type: pill\nbutton_type: name\nname: Hi\n'), isEmpty);
      expect(check('type: picture-entity\ncamera: front\n'), isEmpty);
      expect(check('type: button\nname: Hi\n'), isEmpty);
      // A Picture card with no picture.
      expect(warnings(check('type: picture\n')), [
        ('missingKey', 'image / image_entity', 1),
      ]);
      expect(check('type: picture\nimage: /local/a.png\n'), isEmpty);
    });

    test('an entity, an action, a time, a color and an icon read as one', () {
      // What is no entity ID or no action at all stops the save.
      expect(
        errors(
          check('''
type: tile
entity: Desk lamp
tap_action:
  action: perform-action
  perform_action: turn on
visibility:
  - condition: time
    after: 8am
    before: "25:00"
    weekday: [mon, funday]
  - condition: screen
    media_query: wide
'''),
        ),
        [
          ('badEntity', 'Desk lamp', 2),
          ('badService', 'turn on', 5),
          ('badTime', 'after', 8),
          ('badTime', 'before', 9),
          ('unknownValue', 'weekday', 10),
          ('badMediaQuery', 'media_query', 12),
        ],
      );
      expect(
        check('''
type: tile
entity: light.desk_2
visibility:
  - condition: time
    after: "08:30"
    before: "23:59:59"
    weekday: sat
  - condition: screen
    media_query: "(min-width: 768px) and (max-width: 1023.5px)"
'''),
        isEmpty,
      );
      // A color or an icon the app does not know draws none: a warning.
      expect(
        warnings(
          check(
            'type: clock\ncolor: redd\nbackground_color: "#12345"\n'
            'icon: hass:home\ntab_icon: My Icon\n',
          ),
        ),
        [
          ('unknownColor', 'redd', 2),
          ('unknownColor', '#12345', 3),
          ('badIcon', 'hass:home', 4),
          ('badIcon', 'My Icon', 5),
        ],
      );
      expect(
        check(
          'type: clock\ncolor: deep-orange\nbackground_color: "#11223344"\n'
          'icon: mdi:home\ntab_icon: Washing-Machine\n',
        ),
        isEmpty,
      );
      expect(isCardColor('rgb(1, 2, 3)'), isTrue);
      expect(isCardColor('10,20,30,0.5'), isTrue);
      expect(isCardColor('state'), isTrue);
      expect(isCardColor('rgb(1, 2)'), isFalse);
      // A Template card's colors and icon are templates.
      expect(
        check(
          'type: template\nprimary: x\nicon: "{{ a }}"\n'
          'icon_color: "{{ b }}"\n',
        ),
        isEmpty,
      );
    });

    test('an entity the home does not have, or of the wrong kind, warns', () {
      const home = {'light.a', 'sensor.a', 'climate.a'};
      expect(check('type: tile\nentity: light.a\n', entities: home), isEmpty);
      expect(
        warnings(
          check(
            'type: entities\nentities:\n  - light.gone\n'
            '  - entity: sensor.gone\n'
            'visibility:\n  - condition: state\n    entity: sun.gone\n'
            '    state: "on"\n',
            entities: home,
          ),
        ),
        [
          ('unknownEntity', 'light.gone', 3),
          ('unknownEntity', 'sensor.gone', 4),
          ('unknownEntity', 'sun.gone', 7),
        ],
      );
      // Not known: not said.
      expect(check('type: tile\nentity: light.gone\n'), isEmpty);
      final kind = check('type: thermostat\nentity: light.a\n').single;
      expect((kind.code, kind.warning, kind.line), ('wrongDomain', true, 2));
      expect(kind.args, {'type': 'thermostat', 'domains': 'climate'});
      expect(check('type: thermostat\nentity: climate.a\n'), isEmpty);
      // A Tile takes any.
      expect(check('type: tile\nentity: climate.a\n'), isEmpty);
    });

    test('a button goes to a view or a popup the dashboard has', () {
      const code = '''
type: navigation
buttons:
  - icon: mdi:home
    navigation_path: home
  - icon: mdi:flash
    navigation_path: enrgy
  - icon: mdi:lamp
    navigation_path: "#lights"
  - icon: mdi:fan
    navigation_path: "#fans"
  - icon: mdi:music
    navigation_path: ks://music-library
tap_action:
  action: navigate
  navigation_path: nowhere
''';
      expect(
        errors(
          check(code, viewPaths: {'home', 'energy'}, popupHashes: {'lights'}),
        ),
        [
          ('unknownView', 'enrgy', 6),
          ('unknownPopup', '#fans', 10),
          ('unknownKey', 'tap_action', 13),
        ],
      );
      // A card checked on its own does not know the views.
      expect(errors(check(code)), [('unknownKey', 'tap_action', 13)]);
    });

    test('an id is one part\'s alone', () {
      expect(
        errors(
          check(
            'type: vertical-stack\ncards:\n  - type: clock\n    id: a\n'
            '  - type: clock\n    id: a\n  - type: clock\n    id: b\n',
            otherIds: {'card:b'},
          ),
        ),
        [('duplicateId', 'a', 6), ('duplicateId', 'b', 8)],
      );
      // A section's id and a card's are apart.
      expect(
        check('type: clock\nid: a\n', otherIds: {'section:a', 'dock:a'}),
        isEmpty,
      );
    });

    test('a card type that does not exist is refused', () {
      final issue = check('type: custom:mushroom-card\n').single;
      expect(issue.code, 'unknownCardType');
      expect(issue.warning, isFalse);
      // A plugin's card whose plugin is not here may be on another kiosk.
      expect(
        check('type: plugin:acme/door\nanything: 1\n').single.warning,
        isTrue,
      );
      // No type is a tile.
      expect(check('entity: light.desk\n'), isEmpty);
      expect(check('type: 5\n').single.code, 'expectText');
      expect(check('- a\n- b\n').single.code, 'rootNotMap');
    });

    test('a card another cannot hold is refused', () {
      final issues = check('''
type: vertical-stack
cards:
  - type: clock
  - type: tabs
    cards: []
  - just text
''');
      expect(errors(issues), [
        ('cannotHold', 'vertical-stack', 4),
        ('entryNotMap', 'cards', 6),
      ]);
      expect(
        errors(check('type: popup\nhash: a\n', holder: 'tabs')).single.$1,
        'cannotHold',
      );
      expect(check('type: clock\ntab_name: One\n', holder: 'tabs'), isEmpty);
      // The cards inside are checked as any other.
      expect(
        check(
          'type: tabs\ncards:\n  - type: clock\n    titel: x\n',
        ).single.line,
        4,
      );
    });

    test('a Markdown or a Template card takes keys of its own', () {
      expect(
        check('type: markdown\ncontent: "{{ config.room }}"\nroom: x\n'),
        isEmpty,
      );
      expect(check('type: template\nprimary: hi\nmy_key: [1, 2]\n'), isEmpty);
      // What the app does read there is still checked.
      expect(check('type: markdown\ntext_only: 5\n').single.code, 'expectFlag');
    });

    test('a type a plugin skin draws warns about a key it does not know', () {
      final issue = check(
        'type: clock\nglow: true\n',
        looseTypes: {'clock'},
      ).single;
      expect(issue.warning, isTrue);
    });

    test('a view', () {
      final issues = check('''
path: Living Room
title: Living room
badges: []
max_columns: 3
margins:
  top: 8
  side: 4
sections:
  - cards:
      - type: heading
        heading: Lights
      - type: tile
        entity: light.desk
        colour: red
    column_spam: 2
header:
  cards:
    - type: clock
      show_date: 1
''', scope: CodeScope.view);
      expect(errors(issues), [
        ('unknownKey', 'badges', 3),
        ('unknownKey', 'side', 7),
        ('badPath', 'path', 1),
        ('unknownKeySuggest', 'column_spam', 15),
        ('unknownKeySuggest', 'colour', 14),
        ('expectFlag', 'show_date', 19),
      ]);
    });

    test('a view beside the others', () {
      List<CodeIssue> beside(String yaml) {
        final read = readDashboardYaml(yaml);
        return checkDashboardCode(
          CodeScope.view,
          read.value,
          read: read,
          viewIndex: 1,
          otherViewPaths: {'home'},
        );
      }

      expect(beside('path: home\n').single.code, 'repeatedViewPath');
      expect(beside('path: other\n'), isEmpty);
    });

    test('a dashboard', () {
      final issues = check('''
id: other
path: home
title: Home
subtitle: nope
views:
  - path: a
    sections:
      - id: one
        cards:
          - type: navigation
            buttons:
              - icon: mdi:home
                navigation_path: b
              - icon: mdi:flash
                navigation_path: "#fans"
              - icon: mdi:lamp
                navigation_path: "#lights"
          - type: popup
            name: lights
            cards: []
      - id: one
  - path: a
  - not a view
docks:
  - id: rail
    edge: left
    sise: 80
    cards:
      - type: navigation
        buttons:
          - icon: mdi:home
            navigation_path: a
            colour: red
  - id: rail
    edge: middle
idle_return:
  view: c
  seconds: 3
  after: 10
''', scope: CodeScope.dashboard);
      expect(errors(issues), [
        ('readOnlyKey', 'id', 1),
        ('readOnlyKey', 'path', 2),
        ('unknownKey', 'subtitle', 4),
        ('outOfRange', 'seconds', 38),
        ('unknownKey', 'after', 39),
        ('unknownView', 'c', 37),
        ('unknownView', 'b', 13),
        ('unknownPopup', '#fans', 15),
        ('duplicateId', 'one', 21),
        ('repeatedViewPath', 'a', 22),
        ('entryNotMap', 'views', 23),
        ('unknownKeySuggest', 'sise', 27),
        ('unknownKey', 'colour', 33),
        ('unknownValue', 'edge', 35),
        ('duplicateId', 'rail', 34),
      ]);
    });

    test('a dashboard names a skin the app has or a plugin brings', () {
      List<CodeIssue> skin(String value) => check(
        'title: Home\nskin: $value\nviews:\n  - path: a\n',
        scope: CodeScope.dashboard,
      );
      for (final id in ['default', 'glass', 'notebook', 'wood', 'linen']) {
        expect(skin(id), isEmpty, reason: id);
      }
      // A plugin's skin by its shape: the plugin may be on another kiosk.
      expect(skin('plugin:neon-skins/neon'), isEmpty);
      final issue = skin('woood').single;
      expect(issue.warning, isFalse);
      expect(issue.code, 'unknownValue');
      expect(issue.args, {
        'key': 'skin',
        'value': 'woood',
        'values': 'default, glass, notebook, wood, linen, plugin:id/key',
      });
      expect(issue.line, 2);
      expect(errors(skin('plugin:Neon')), [('unknownValue', 'skin', 2)]);
      expect(errors(skin('3')), [('expectText', 'skin', 2)]);
    });

    test('what a dashboard goes to and gives ids to', () {
      const doc = {
        'views': [
          {
            'path': 'a',
            'sections': [
              {
                'id': 's',
                'cards': [
                  {
                    'type': 'tabs',
                    'id': 't',
                    'cards': [
                      {'type': 'clock', 'id': 'c'},
                    ],
                  },
                  {
                    'type': 'popup',
                    'hash': '#lights',
                    'tap_action': {
                      'action': 'navigate',
                      'navigation_path': 'b',
                    },
                  },
                  {'type': 'popup', 'name': ' fans '},
                ],
              },
            ],
            'header': {
              'cards': [
                {
                  'type': 'navigation',
                  'buttons': [
                    {'navigation_path': '#lights'},
                    {'navigation_path': 'ks://music-library'},
                  ],
                },
              ],
            },
          },
          {'title': 'No path'},
        ],
        'docks': [
          {'id': 'd', 'cards': <Object?>[]},
        ],
        'idle_return': {'view': 'a'},
      };
      expect(dashboardViewPaths(doc), {'a', '1'});
      expect(dashboardPopupHashes(doc), {'lights', 'fans'});
      expect(dashboardLinks(doc), ['b', '#lights', 'a']);
      expect(dashboardIds(doc), ['section:s', 'card:t', 'card:c', 'dock:d']);
      // A view and a card on their own.
      expect(dashboardIds((doc['views']! as List).first), [
        'section:s',
        'card:t',
        'card:c',
      ]);
      expect(dashboardIds(const {'type': 'clock', 'id': 'x'}), ['card:x']);
    });

    test('the names of the colors are the ones the theme draws', () {
      expect(
        cardColorNames.difference({
          'primary',
          'accent',
          'text',
          'disabled',
          'state',
        }),
        namedCardColors.keys.toSet(),
      );
    });

    test('too many cards', () {
      final cards = List.filled(dashboardCodeMaxCards + 5, '  - type: clock');
      final issues = check(
        'type: popup\nhash: a\ncards:\n${cards.join('\n')}\n',
      );
      expect(issues.single.code, 'tooLarge');
    });
  });
}
