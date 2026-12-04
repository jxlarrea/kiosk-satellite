import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_editing.dart';

void main() {
  Map<String, Object?> doc() => {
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
            ],
          },
        ],
      },
    ],
  };

  List<Object?> cards(Map<String, Object?> d, [int section = 0]) =>
      ((((d['views'] as List).first as Map)['sections'] as List)[section]
              as Map)['cards']
          as List;

  test('the remote edits change the document as the editor does', () {
    const at = {'view': 0, 'section': 0, 'card': 1};
    var r = applyDashboardOp(doc(), 'card.duplicate', {'at': at});
    expect(cards(r.doc).length, 3);
    expect(r.landed['at'], {'view': 0, 'section': 0, 'card': 2});
    r = applyDashboardOp(r.doc, 'card.move', {'at': at, 'by': -1});
    expect((cards(r.doc).first as Map)['type'], 'tile');
    r = applyDashboardOp(r.doc, 'card.set', {
      'at': {'view': 0, 'section': 0, 'card': 0},
      'card': {'type': 'tile', 'entity': 'light.b'},
    });
    expect((cards(r.doc).first as Map)['entity'], 'light.b');
    r = applyDashboardOp(r.doc, 'section.add', {'view': 0});
    expect(r.landed['section'], 1);
    r = applyDashboardOp(r.doc, 'card.add', {
      'view': 0,
      'section': 1,
      'type': 'heading',
    });
    expect(cards(r.doc, 1).length, 1);
    r = applyDashboardOp(r.doc, 'section.span', {
      'view': 0,
      'section': 1,
      'span': 2,
    });
    r = applyDashboardOp(r.doc, 'view.add', {'title': 'Living'});
    expect(r.landed['path'], 'living');
    r = applyDashboardOp(r.doc, 'view.remove', {'view': 1});
    expect((r.doc['views'] as List).length, 1);
  });

  test('an edit that does not apply is refused', () {
    expect(
      () => applyDashboardOp(doc(), 'card.remove', {
        'at': {'view': 0, 'section': 3, 'card': 0},
      }),
      throwsFormatException,
    );
    expect(
      () => applyDashboardOp(doc(), 'card.add', {'view': 0, 'type': 'nope'}),
      throwsFormatException,
    );
    expect(
      () => applyDashboardOp(doc(), 'view.remove', {'view': 0}),
      throwsFormatException,
    );
    expect(() => applyDashboardOp(doc(), 'explode', {}), throwsFormatException);
  });
}
