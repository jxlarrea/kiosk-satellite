import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_code.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_yaml.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';

/// The remote admin's code editor: the code a dashboard, a view or a card
/// opens with, and what typed code becomes.
Map<String, Object?> _doc() => {
  'schema': 1,
  'id': 'home',
  'path': 'home',
  'title': 'Home',
  'views': [
    {
      'path': 'main',
      'title': 'Main',
      'sections': [
        {
          'cards': [
            {'type': 'heading', 'heading': 'Lights'},
            {'type': 'tile', 'entity': 'light.a'},
            {
              'type': 'tabs',
              'cards': [
                {'type': 'tile', 'entity': 'light.b', 'tab_name': 'One'},
                {
                  'type': 'vertical-stack',
                  'cards': [
                    {'type': 'clock'},
                  ],
                },
              ],
            },
          ],
        },
      ],
      'header': {
        'cards': [
          {'type': 'clock'},
        ],
      },
    },
    {'path': 'energy', 'title': 'Energy', 'sections': <Object?>[]},
  ],
  'docks': [
    {
      'id': 'dock1',
      'edge': 'left',
      'cards': [
        {'type': 'navigation'},
      ],
    },
  ],
};

const _tile = CodeTarget.card((view: 0, section: 0, card: 1));

CodeDraft _draft(
  CodeTarget target,
  String yaml, {
  Map<String, Object?>? doc,
  Set<String>? entities,
}) => draftDashboardCode(
  doc ?? _doc(),
  target,
  yaml,
  upToDate: upToDateDashboard,
  entities: entities,
);

Object? _in(Object? value, List<Object> path) {
  for (final step in path) {
    value = step is int ? (value as List)[step] : (value as Map)[step];
  }
  return value;
}

void main() {
  group('the code a part opens with', () {
    test('a dashboard, without the keys the app sets', () {
      final yaml = dashboardCodeOf(_doc(), const CodeTarget.dashboard())!;
      expect(yaml, startsWith('title: Home\nviews:\n  - path: main\n'));
      expect(yaml, isNot(contains('schema')));
      expect(RegExp(r'^(id|path):', multiLine: true).hasMatch(yaml), isFalse);
      expect(yaml, contains('docks:\n  - id: dock1\n'));
    });

    test('a view', () {
      expect(
        dashboardCodeOf(_doc(), const CodeTarget.view(1)),
        'path: energy\ntitle: Energy\nsections: []\n',
      );
      expect(dashboardCodeOf(_doc(), const CodeTarget.view(2)), isNull);
    });

    test('a card, in a section, a header, a dock or another card', () {
      expect(dashboardCodeOf(_doc(), _tile), 'type: tile\nentity: light.a\n');
      expect(
        dashboardCodeOf(
          _doc(),
          const CodeTarget.card((view: 0, section: -1, card: 0)),
        ),
        'type: clock\n',
      );
      expect(
        dashboardCodeOf(
          _doc(),
          const CodeTarget.card((view: 0, section: -10, card: 0)),
        ),
        'type: navigation\n',
      );
      expect(
        dashboardCodeOf(
          _doc(),
          const CodeTarget.card((view: 0, section: 0, card: 2), [1, 0]),
        ),
        'type: clock\n',
      );
      expect(
        dashboardCodeOf(
          _doc(),
          const CodeTarget.card((view: 0, section: 0, card: 9)),
        ),
        isNull,
      );
      expect(
        dashboardCodeOf(
          _doc(),
          const CodeTarget.card((view: 0, section: 0, card: 2), [5]),
        ),
        isNull,
      );
    });

    test('what a command names', () {
      expect(CodeTarget.of({'scope': 'dashboard'})!.scope.name, 'dashboard');
      expect(CodeTarget.of({'scope': 'view', 'view': 1})!.view, 1);
      final card = CodeTarget.of({
        'scope': 'card',
        'at': {'view': 0, 'section': -10, 'card': 2},
        'child': [1, 0],
      })!;
      expect(card.at, (view: 0, section: -10, card: 2));
      expect(card.child, [1, 0]);
      expect(CodeTarget.of({'scope': 'card', 'at': 5}), isNull);
      expect(CodeTarget.of({'scope': 'view'}), isNull);
      expect(CodeTarget.of({'scope': 'section'}), isNull);
      expect(
        CodeTarget.of({
          'scope': 'card',
          'at': {'view': 0, 'section': 0, 'card': 0},
          'child': 'x',
        }),
        isNull,
      );
    });
  });

  group('typed code', () {
    test('a card takes the place of the card it was opened on', () {
      final draft = _draft(
        _tile,
        'type: tile\nentity: light.desk\nname: Desk\n',
      );
      expect(draft.errors, isEmpty);
      expect(_in(draft.doc, ['views', 0, 'sections', 0, 'cards', 1]), {
        'type': 'tile',
        'entity': 'light.desk',
        'name': 'Desk',
      });
      // The rest is as it was.
      expect(_in(draft.doc, ['views', 0, 'sections', 0, 'cards', 0]), {
        'type': 'heading',
        'heading': 'Lights',
      });
      expect(draft.doc!['id'], 'home');
    });

    test('a card inside another goes back inside it', () {
      final draft = _draft(
        const CodeTarget.card((view: 0, section: 0, card: 2), [1, 0]),
        'type: clock\nshow_date: true\n',
      );
      expect(draft.errors, isEmpty);
      expect(
        _in(draft.doc, [
          'views', 0, 'sections', 0, 'cards', 2, 'cards', 1, 'cards', 0, //
        ]),
        {'type': 'clock', 'show_date': true},
      );
    });

    test('what a card cannot hold is refused by where it stands', () {
      // A stack on a tab takes no card that holds cards itself.
      final draft = _draft(
        const CodeTarget.card((view: 0, section: 0, card: 2), [1, 0]),
        'type: swipe\ncards: []\n',
      );
      expect(draft.errors.single.code, 'cannotHold');
      expect(draft.doc, isNull);
      // The same card on a tab is fine.
      expect(
        _draft(
          const CodeTarget.card((view: 0, section: 0, card: 2), [0]),
          'type: swipe\ncards: []\n',
        ).errors,
        isEmpty,
      );
    });

    test('a view, and a path another view has', () {
      final draft = _draft(
        const CodeTarget.view(1),
        'path: power\ntitle: Power\nsections:\n  - cards:\n      - type: clock\n',
      );
      expect(draft.errors, isEmpty);
      expect(_in(draft.doc, ['views', 1, 'path']), 'power');
      expect(_in(draft.doc, ['views', 0, 'path']), 'main');
      // What opens the view from outside the dashboard is not followed.
      final gone = draft.warnings.single;
      expect(
        (gone.code, gone.args['path'], gone.line),
        ('linksStop', 'energy', 1),
      );
      final clash = _draft(const CodeTarget.view(1), 'path: main\n');
      expect(clash.errors.single.code, 'repeatedViewPath');
      expect(clash.errors.single.line, 1);
    });

    test('a dashboard keeps the keys the app sets', () {
      final yaml = dashboardCodeOf(_doc(), const CodeTarget.dashboard())!;
      final draft = _draft(
        const CodeTarget.dashboard(),
        yaml.replaceFirst('title: Home', 'title: House'),
      );
      expect(draft.errors, isEmpty);
      expect(draft.doc!.keys.take(3), ['schema', 'id', 'path']);
      expect(draft.doc!['id'], 'home');
      expect(draft.doc!['path'], 'home');
      expect(draft.doc!['title'], 'House');
      // Typed, they are refused and never reach the document: the path
      // is what every link to the dashboard carries.
      final own = _draft(
        const CodeTarget.dashboard(),
        'id: other\npath: elsewhere\n$yaml',
      );
      expect(
        [for (final e in own.errors) (e.code, e.args['key'], e.line)],
        [('readOnlyKey', 'id', 1), ('readOnlyKey', 'path', 2)],
      );
      expect(own.doc, isNull);
    });

    test('code as it opened saves the document as it was', () {
      for (final target in [
        const CodeTarget.dashboard(),
        const CodeTarget.view(0),
        _tile,
        const CodeTarget.card((view: 0, section: 0, card: 2), [1]),
      ]) {
        final draft = _draft(target, dashboardCodeOf(_doc(), target)!);
        expect(draft.errors, isEmpty);
        expect(draft.warnings, isEmpty);
        expect(sameJson(draft.doc, _doc()), isTrue);
      }
    });

    test('what does not read or does not pass says its line', () {
      final syntax = _draft(_tile, 'type: tile\nentity: [light.a\n');
      expect(syntax.errors.single.code, 'syntax');
      expect(syntax.errors.single.line, isNotNull);
      expect(syntax.doc, isNull);
      final key = _draft(_tile, 'type: tile\nentitiy: light.a\n');
      expect(key.errors.single.line, 2);
      expect(key.doc, isNull);
      expect(_draft(_tile, '- a\n').errors.single.code, 'rootNotMap');
    });

    test('what the dashboard itself refuses is an error', () {
      final none = _draft(
        const CodeTarget.dashboard(),
        'title: Home\nviews: []\n',
      );
      expect(none.errors.single.code, 'model');
      expect(none.errors.single.message, 'Views missing.');
      expect(none.doc, isNull);
    });

    test('a key a later version retired is left out, with a word', () {
      final draft = _draft(
        _tile,
        'type: tile\nentity: light.a\nper_kiosk: true\nkiosk_values:\n  a: 1\n',
      );
      expect(draft.errors, isEmpty);
      expect(
        [for (final w in draft.warnings) (w.code, w.args['key'], w.line)],
        [('retiredKey', 'per_kiosk', 3), ('retiredKey', 'kiosk_values', 4)],
      );
      expect(_in(draft.doc, ['views', 0, 'sections', 0, 'cards', 1]), {
        'type': 'tile',
        'entity': 'light.a',
      });
    });

    test('a return to a view the dashboard does not have is refused', () {
      final yaml = dashboardCodeOf(_doc(), const CodeTarget.dashboard())!;
      final draft = _draft(
        const CodeTarget.dashboard(),
        '${yaml}idle_return:\n  view: nowhere\n  seconds: 60\n',
      );
      final error = draft.errors.single;
      expect((error.code, error.args['path']), ('unknownView', 'nowhere'));
      expect(error.line, yaml.split('\n').length + 1);
      expect(draft.doc, isNull);
      final kept = _draft(
        const CodeTarget.dashboard(),
        '${yaml}idle_return:\n  view: energy\n  seconds: 60\n',
      );
      expect(kept.errors, isEmpty);
      expect(kept.warnings, isEmpty);
      expect(kept.doc!['idle_return'], {'view': 'energy', 'seconds': 60});
    });

    test('a view the rest of the dashboard goes to keeps its path', () {
      final doc = {
        ..._doc(),
        'idle_return': {'view': 'energy', 'seconds': 60},
        'docks': [
          {
            'id': 'dock1',
            'edge': 'left',
            'cards': [
              {
                'type': 'navigation',
                'buttons': [
                  {'icon': 'mdi:flash', 'navigation_path': 'energy'},
                ],
              },
            ],
          },
        ],
      };
      // Typed anew in the view's own code, the dock's button and the
      // return when idle would go nowhere.
      final draft = _draft(
        const CodeTarget.view(1),
        'path: power\ntitle: Energy\nsections: []\n',
        doc: doc,
      );
      final error = draft.errors.single;
      expect(
        (error.code, error.args['target'], error.line),
        ('stillUsed', 'energy', 1),
      );
      expect(draft.doc, isNull);
      // The view as it is, with another title, changes nothing else.
      final same = _draft(
        const CodeTarget.view(1),
        'path: energy\ntitle: Power\nsections: []\n',
        doc: doc,
      );
      expect(same.errors, isEmpty);
      expect(same.warnings, isEmpty);
      expect(same.doc!['idle_return'], {'view': 'energy', 'seconds': 60});
      // In the dashboard's code the path and what goes to it change
      // together.
      final whole = dashboardCodeOf(doc, const CodeTarget.dashboard())!;
      final renamed = _draft(
        const CodeTarget.dashboard(),
        whole
            .replaceAll('path: energy', 'path: power')
            .replaceAll('view: energy', 'view: power'),
        doc: doc,
      );
      expect(renamed.errors, isEmpty);
      expect(renamed.warnings.single.code, 'linksStop');
      expect(renamed.doc!['idle_return'], {'view': 'power', 'seconds': 60});
      // Half done, it says which line still goes to the old path.
      final half = _draft(
        const CodeTarget.dashboard(),
        whole.replaceFirst('  - path: energy', '  - path: power'),
        doc: doc,
      );
      expect(
        [for (final e in half.errors) (e.code, e.args['path'])],
        [('unknownView', 'energy'), ('unknownView', 'energy')],
      );
      expect(half.errors.every((e) => e.line != null), isTrue);
    });

    test('a button to a view or a popup the dashboard does not have', () {
      const tabs = CodeTarget.card((view: 0, section: 0, card: 0));
      final draft = _draft(
        tabs,
        'type: navigation\nbuttons:\n  - navigation_path: energy\n'
        '  - navigation_path: enrgy\n  - navigation_path: "#lights"\n',
      );
      expect(
        [for (final e in draft.errors) (e.code, e.line)],
        [('unknownView', 4), ('unknownPopup', 5)],
      );
      // A popup anywhere in the dashboard opens with its hash.
      final doc = _doc();
      (_in(doc, ['views', 1, 'sections']) as List).add({
        'cards': [
          {'type': 'popup', 'hash': 'lights', 'cards': <Object?>[]},
        ],
      });
      expect(
        _draft(
          tabs,
          'type: navigation\nbuttons:\n  - navigation_path: "#lights"\n',
          doc: doc,
        ).errors,
        isEmpty,
      );
      // A popup whose hash is typed anew takes the buttons that open it.
      (_in(doc, ['views', 0, 'sections', 0, 'cards']) as List)[0] = {
        'type': 'button',
        'tap_action': {'action': 'navigate', 'navigation_path': '#lights'},
      };
      final popup = _draft(
        const CodeTarget.card((view: 1, section: 0, card: 0)),
        'type: popup\nhash: lamps\ncards: []\n',
        doc: doc,
      );
      expect(
        (popup.errors.single.code, popup.errors.single.args['target']),
        ('stillUsed', '#lights'),
      );
    });

    test('an id another part of the dashboard has', () {
      final doc = _doc();
      (_in(doc, ['views', 0, 'sections', 0, 'cards', 0]) as Map)['id'] = 'top';
      final draft = _draft(
        _tile,
        'type: tile\nentity: light.a\nid: top\n',
        doc: doc,
      );
      expect(
        (draft.errors.single.code, draft.errors.single.line),
        ('duplicateId', 3),
      );
      // Its own id, kept, is no second one.
      expect(
        _draft(
          const CodeTarget.card((view: 0, section: 0, card: 0)),
          'type: heading\nheading: Lights\nid: top\n',
          doc: doc,
        ).errors,
        isEmpty,
      );
    });

    test('an entity the home does not have warns', () {
      final draft = _draft(
        _tile,
        'type: tile\nentity: light.gone\n',
        entities: {'light.a'},
      );
      expect(draft.errors, isEmpty);
      expect(draft.warnings.single.code, 'unknownEntity');
      expect(draft.doc, isNotNull);
    });

    test('what the stored card already held warns and stays', () {
      final doc = _doc();
      final cards = _in(doc, ['views', 0, 'sections', 0, 'cards']) as List;
      cards[1] = {'type': 'tile', 'entity': 'light.a', 'from_newer': 'x'};
      final draft = _draft(
        _tile,
        'type: tile\nentity: light.a\nname: Desk\nfrom_newer: x\n',
        doc: doc,
      );
      expect(draft.errors, isEmpty);
      expect(draft.warnings.single.args['key'], 'from_newer');
      expect(draft.warnings.single.line, 4);
      expect(_in(draft.doc, ['views', 0, 'sections', 0, 'cards', 1]), {
        'type': 'tile',
        'entity': 'light.a',
        'name': 'Desk',
        'from_newer': 'x',
      });
    });

    test('a part that is gone has no draft', () {
      final draft = _draft(
        const CodeTarget.card((view: 0, section: 0, card: 9)),
        'type: tile\n',
      );
      expect(draft.doc, isNull);
    });
  });
}
