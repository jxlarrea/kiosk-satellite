import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_template.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboards_settings.dart';
import 'package:kiosk_satellite/ui/native_dashboard/home_template.dart';

void main() {
  TemplateEntity e(
    String id,
    String state, {
    Map<String, Object?>? a,
    String? area,
  }) => (
    id: id,
    state: state,
    attributes: a ?? {'friendly_name': id},
    area: area,
  );

  final entities = [
    e('weather.home', 'cloudy'),
    e('climate.living', 'cool'),
    e('climate.dining', 'off'),
    e('sensor.bath', '26', a: {'device_class': 'temperature'}),
    e('sensor.inside', '24.5', a: {'device_class': 'temperature'}),
    e('sensor.outside', '28.1', a: {'device_class': 'temperature'}),
    e('sensor.broken', 'unknown', a: {'device_class': 'temperature'}),
    e('sensor.damp', '61', a: {'device_class': 'humidity'}),
    // Scenes never run are `unknown` until then, and still count.
    for (var i = 0; i < 3; i++) e('scene.s$i', 'unknown'),
    for (var i = 0; i < 4; i++) e('light.kitchen_$i', 'off', area: 'Kitchen'),
    for (var i = 0; i < 3; i++) e('light.bed_$i', 'on', area: 'Bedroom'),
    e('light.porch', 'off'),
    e('light.gone', 'unavailable', area: 'Kitchen'),
    e('cover.curtains', 'closed'),
    e('camera.door', 'idle'),
    e('lock.front', 'locked'),
    e('person.ana', 'home'),
    e('person.leo', 'not_home'),
    e('fan.ceiling', 'off'),
  ];

  Map<String, Object?> home(Size screen, [List<TemplateEntity>? from]) =>
      fillDashboardTemplate(
        homeTemplate,
        title: 'Living room',
        path: 'living-room',
        entities: from ?? entities,
        screen: screen,
      );

  test('Home has an Overview, Lights and Climate, in English', () {
    final d = NativeDashboard.fromJson(home(const Size(1280, 800)));
    expect(d.views.map((v) => v.title), ['Overview', 'Lights', 'Climate']);
    expect(d.docks.single.cards.single.type, 'navigation');
    final badges = d.views.first.header!.cards.single;
    expect(badges.entityIds, {'person.ana', 'person.leo', 'sensor.inside'});
  });

  test('a small screen takes two columns and a tablet three', () {
    int columns(Size s) =>
        NativeDashboard.fromJson(home(s)).views.first.maxColumns;
    expect(columns(const Size(961, 600)), 2);
    expect(columns(const Size(1280, 800)), 3);
  });

  test('the Overview keeps only what fits on the screen', () {
    for (final screen in const [Size(961, 600), Size(1280, 800)]) {
      final doc = home(screen);
      final d = NativeDashboard.fromJson(doc);
      final m = DashboardMetrics.of(screenClassOf(screen));
      final room = layoutDocks(d.docks, screen, screenClassOf(screen), m).free;
      expect(
        layoutView(d.views.first, room.width, m).height,
        lessThanOrEqualTo(room.height),
      );
    }
  });

  test('Lights groups lights by area, those without one last', () {
    final d = NativeDashboard.fromJson(home(const Size(1280, 800)));
    final lights = d.view('lights');
    final headings = [
      for (final s in lights.sections) s.cards.first.config['heading'],
    ];
    expect(headings, ['Scenes', 'Bedroom', 'Kitchen', 'Other']);
    // The unreachable light is left out.
    expect(lights.sections[2].cards.length, 1 + 4);
    expect(lights.sections[3].cards.last.entity, 'light.porch');
  });

  test('lights in a room come before those in none', () {
    final doc = fillDashboardTemplate(
      {
        'slots': {
          'lights': {'domain': 'light', 'count': 2},
        },
        'views': [
          {
            'path': 'one',
            'sections': [
              {
                'cards': [
                  {'type': 'glance', 'entities': '@lights'},
                ],
              },
            ],
          },
        ],
      },
      title: 'Test',
      path: 'test',
      entities: [
        e('light.asus_rgb', 'on'),
        e('light.desk', 'on', area: 'Office'),
        e('light.zebra', 'off', area: 'Hall'),
      ],
      screen: const Size(1280, 800),
    );
    final view = (doc['views'] as List).single as Map;
    final card = ((view['sections'] as List).single as Map)['cards'] as List;
    expect((card.single as Map)['entities'], ['light.desk', 'light.zebra']);
  });

  test('Climate has a thermostat for each climate and the sensors', () {
    final d = NativeDashboard.fromJson(home(const Size(1280, 800)));
    final climate = d.view('climate');
    final types = [
      for (final s in climate.sections)
        for (final c in s.cards) c.type,
    ];
    expect(types.where((t) => t == 'thermostat'), hasLength(2));
    final graph = climate.sections
        .expand((s) => s.cards)
        .firstWhere((c) => c.type == 'mini-graph');
    // Usable temperatures only, the preferred first.
    expect(graph.entityIds, {'sensor.inside', 'sensor.outside', 'sensor.bath'});
  });

  test('what a home does not have leaves no empty parts', () {
    final d = NativeDashboard.fromJson(
      home(const Size(1280, 800), [e('light.desk', 'on', area: 'Office')]),
    );
    expect(d.views.map((v) => v.path), ['overview', 'lights']);
    // The Overview keeps the player, which needs no entity.
    expect(
      d.views.first.sections.single.cards.single.type,
      'mini-media-player',
    );
    expect(d.views.first.header, isNull);
  });

  test('slots, references and repeats', () {
    final doc = fillDashboardTemplate(
      {
        'slots': {
          'lights': {
            'domain': 'light',
            'count': 8,
            'prefer': ['bed'],
          },
          'none': {'domain': 'vacuum'},
        },
        'views': [
          {
            'path': 'one',
            'title': 'One',
            'sections': [
              {
                'cards': [
                  {'type': 'heading', 'heading': 'Lights'},
                  {'type': 'plugin:neon/hero', 'entity': '@lights.0'},
                  {'type': 'glance', 'entities': '@lights'},
                  {
                    'for_each': 'lights',
                    'skip': 1,
                    'limit': 2,
                    'type': 'tile',
                    'entity': '@item',
                    'name': 'Light @ home',
                  },
                  {'type': 'tile', 'entity': '@none.0'},
                  {
                    'type': 'entities',
                    'entities': [
                      {'entity': '@none.0'},
                      {'entity': '@lights.1'},
                    ],
                  },
                ],
              },
              {
                'cards': [
                  {'type': 'heading', 'heading': 'Nothing'},
                  {'type': 'tile', 'entity': '@none.0'},
                ],
              },
            ],
          },
          {
            'path': 'two',
            'title': 'Two',
            'sections': [
              {
                'cards': [
                  {'type': 'tile', 'entity': '@none.0'},
                ],
              },
            ],
          },
        ],
      },
      title: 'Test',
      path: 'test',
      entities: entities,
      screen: const Size(1280, 800),
    );
    final views = doc['views'] as List;
    // A view left empty goes, as does a section with headings only.
    expect(views, hasLength(1));
    final sections = (views.single as Map)['sections'] as List;
    expect(sections, hasLength(1));
    final cards = ((sections.single as Map)['cards'] as List).cast<Map>();
    expect(cards.map((c) => c['type']), [
      'heading',
      'plugin:neon/hero',
      'glance',
      'tile',
      'tile',
      'entities',
    ]);
    // The preferred first, then by name.
    expect(cards[1]['entity'], 'light.bed_0');
    expect((cards[2]['entities'] as List).first, 'light.bed_0');
    expect((cards[2]['entities'] as List), hasLength(8));
    expect(cards[3]['entity'], 'light.bed_1');
    expect(cards[4]['entity'], 'light.bed_2');
    // Text that names no slot stays as written, and the repeat keys go.
    expect(cards[3]['name'], 'Light @ home');
    expect(cards[3].containsKey('for_each'), isFalse);
    // A list keeps what it found.
    expect(cards[5]['entities'], [
      {'entity': 'light.bed_1'},
    ]);
  });

  testWidgets('the picker puts Built-in and Plugins apart and names plugins', (
    tester,
  ) async {
    String? picked = 'none';
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                picked = await pickDashboardTemplate(context, [
                  (
                    id: 'home',
                    name: 'Home',
                    description: 'Overview, lights by room and climate.',
                    preview: null,
                    skin: null,
                    template: homeTemplate,
                    plugin: null,
                  ),
                  (
                    id: 'plugin:skin-lab/neon-panel',
                    name: 'Neon Panel',
                    description: 'Rings.',
                    preview: null,
                    skin: 'plugin:skin-lab/neon',
                    template: const {},
                    plugin: 'Skin Lab',
                  ),
                ]),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Built-in'), findsOneWidget);
    expect(find.text('Plugins'), findsOneWidget);
    expect(find.text('From Skin Lab'), findsOneWidget);
    // Headings sit over their own templates.
    final y = (String t) => tester.getTopLeft(find.text(t)).dy;
    expect(y('Built-in'), lessThan(y('Home')));
    expect(y('Home'), lessThan(y('Plugins')));
    expect(y('Plugins'), lessThan(y('Neon Panel')));
    await tester.tap(find.text('Neon Panel'));
    await tester.pumpAndSettle();
    expect(picked, 'plugin:skin-lab/neon-panel');
  });
}
