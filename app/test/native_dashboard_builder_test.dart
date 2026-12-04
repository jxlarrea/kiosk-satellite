import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_builder.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';

/// How native dashboards are made: blank, from Home Assistant's areas,
/// imported from a Home Assistant dashboard, and copied.
void main() {
  test('a path comes from the name and stays free', () {
    expect(dashboardSlug('Living Room!'), 'living-room');
    expect(dashboardSlug('  Café 2 '), 'caf-2');
    expect(dashboardSlug('***'), '');
    expect(uniqueDashboardPath('home', {'office'}), 'home');
    expect(uniqueDashboardPath('home', {'home', 'home-2'}), 'home-3');
    expect(uniqueDashboardPath('Not ok', {}), 'dashboard');
  });

  test('a blank dashboard is one empty view the model reads', () {
    final d = NativeDashboard.fromJson(
      blankDashboard(title: 'Hall', path: 'hall'),
    );
    expect(d.views.single.sections, isEmpty);
    expect(d.title, 'Hall');
  });

  test('areas become sections, their sensors one Sensors section', () {
    final entities = <AreaEntity>[
      (entityId: 'light.desk', areaId: 'office', hidden: false),
      (entityId: 'cover.blind', areaId: 'office', hidden: false),
      (entityId: 'sensor.office_temp', areaId: 'office', hidden: false),
      (entityId: 'switch.hidden', areaId: 'office', hidden: true),
      (entityId: 'climate.hall', areaId: 'hall', hidden: false),
      (entityId: 'automation.x', areaId: 'hall', hidden: false),
      (entityId: 'light.nowhere', areaId: null, hidden: false),
    ];
    expect(areaEntityCounts(entities), {'office': 3, 'hall': 1});
    final doc = areasDashboard(
      title: 'Home',
      path: 'home',
      areas: [(id: 'hall', name: 'Hall'), (id: 'office', name: 'Office')],
      entities: entities,
      sensorsTitle: 'Sensors',
    );
    final view = NativeDashboard.fromJson(doc).views.single;
    final headings = [
      for (final s in view.sections) s.cards.first.config['heading'],
    ];
    expect(headings, ['Hall', 'Office', 'Sensors']);
    final office = view.sections[1].cards;
    expect(
      [for (final c in office) c.entity],
      [null, 'light.desk', 'cover.blind'],
    );
    expect(office[1].features, ['light-brightness']);
    expect(office[2].features, ['cover-open-close']);
    expect(view.sections[2].cards[1].type, 'sensor');
  });

  test(
    'a sections dashboard imports with its sections and lists what it cannot draw',
    () {
      final made = importDashboard(
        {
          'views': [
            {
              'title': 'Home',
              'path': 'home',
              'type': 'sections',
              'sections': [
                {
                  'type': 'grid',
                  'cards': [
                    {'type': 'heading', 'heading': 'Lights'},
                    {'type': 'tile', 'entity': 'light.a'},
                    {
                      'type': 'vertical-stack',
                      'cards': [
                        {'type': 'tile', 'entity': 'light.b'},
                        {'type': 'custom:mushroom-card'},
                      ],
                    },
                    {'type': 'map'},
                  ],
                },
              ],
            },
            {
              'title': 'Cameras',
              'cards': [
                {'type': 'picture-entity', 'entity': 'camera.door'},
                {
                  'type': 'entities',
                  'entities': ['light.a'],
                },
              ],
            },
          ],
        },
        title: 'Imported',
        path: 'imported',
        drawn: nativeCardTypes,
      );
      final d = NativeDashboard.fromJson(made.doc);
      expect([for (final v in d.views) v.path], ['home', '1']);
      expect(d.views.first.sections.single.cards.map((c) => c.type), [
        'heading',
        'tile',
        'tile',
        'custom:mushroom-card',
        'map',
      ]);
      // A masonry view's cards each become a section.
      expect(d.views.last.sections.length, 2);
      expect(made.unsupported, {
        'custom:mushroom-card': 1,
        'map': 1,
        'picture-entity': 1,
      });
    },
  );

  test('a dashboard that builds its own views cannot be imported', () {
    expect(
      () => importDashboard(
        {
          'strategy': {'type': 'original-states'},
        },
        title: 'Overview',
        path: 'overview',
      ),
      throwsFormatException,
    );
  });

  test('a copy keeps the views under a new path and name', () {
    final copy = duplicateDashboard(
      blankDashboard(title: 'Hall', path: 'hall'),
      path: 'hall-2',
      title: 'Hall copy',
    );
    final d = NativeDashboard.fromJson(copy);
    expect((d.id, d.path, d.title), ('hall-2', 'hall-2', 'Hall copy'));
  });
}
