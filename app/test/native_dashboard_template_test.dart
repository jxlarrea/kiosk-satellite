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
    String? category,
    DateTime? changed,
  }) => (
    id: id,
    state: state,
    attributes: a ?? {'friendly_name': id},
    area: area,
    category: category,
    changed: changed,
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
    e('scene.movie', '2026-12-06T10:00:00+00:00'),
    e(
      'script.dim',
      'off',
      a: {
        'friendly_name': 'Dim',
        'last_triggered': '2026-12-06T12:00:00+00:00',
      },
    ),
    for (var i = 0; i < 4; i++) e('light.kitchen_$i', 'off', area: 'Kitchen'),
    for (var i = 0; i < 3; i++) e('light.bed_$i', 'on', area: 'Bedroom'),
    e('light.porch', 'off'),
    e('light.gone', 'unavailable', area: 'Kitchen'),
    // A kiosk's own screen, which Home Assistant can show as a light.
    e('light.kiosk_screen', 'on', area: 'Hall'),
    e('cover.curtains', 'closed'),
    e('camera.attic', 'idle'),
    e('camera.front_door', 'idle'),
    e('lock.front', 'locked'),
    e('person.ana', 'home'),
    e('person.leo', 'not_home'),
    e('fan.ceiling', 'off'),
  ];

  final templates = {
    'tablet': tabletTemplate,
    'small': smallTemplate,
    'extra-small': extraSmallTemplate,
  };

  NativeDashboard fill(
    Map<String, Object?> template, [
    List<TemplateEntity>? from,
  ]) => NativeDashboard.fromJson(
    fillDashboardTemplate(
      template,
      title: 'Living room',
      path: 'living-room',
      entities: from ?? entities,
      screen: templateScreen(template)!,
    ),
  );

  test('each template has an Overview, Lights and Climate, in English', () {
    for (final template in templates.values) {
      final d = fill(template);
      expect(d.views.map((v) => v.title), ['Overview', 'Lights', 'Climate']);
      expect(d.docks.single.cards.single.type, 'navigation');
    }
    // The Echo Show 5's little height goes to cards, the navigation beside
    // them.
    expect(fill(extraSmallTemplate).docks.single.edge, 'left');
    expect(templateScreen(tabletTemplate), const Size(1280, 720));
    expect(templateScreen(smallTemplate), const Size(961, 601));
    expect(templateScreen(extraSmallTemplate), const Size(788, 394));
  });

  test('every view fits the screen its template is made for', () {
    for (final MapEntry(key: name, value: template) in templates.entries) {
      final screen = templateScreen(template)!;
      final d = fill(template);
      final m = DashboardMetrics.of(screenClassOf(screen));
      final room = layoutDocks(d.docks, screen, screenClassOf(screen), m).free;
      for (final view in d.views) {
        expect(
          layoutView(view, room.width, m).height,
          lessThanOrEqualTo(room.height),
          reason: '$name ${view.path}',
        );
      }
    }
  });

  test('one camera, at a door, on the tablet Overview only', () {
    List<String> cameras(NativeDashboard d, [String? view]) => [
      for (final v in d.views)
        if (view == null || v.path == view)
          for (final s in v.sections)
            for (final c in s.cards)
              if (c.type == 'picture-entity') c.entity!,
    ];
    final tablet = fill(tabletTemplate);
    expect(cameras(tablet), ['camera.front_door']);
    expect(cameras(tablet, 'overview'), ['camera.front_door']);
    expect(cameras(fill(smallTemplate)), isEmpty);
    expect(cameras(fill(extraSmallTemplate)), isEmpty);
  });

  test('the tablet Overview has people and a temperature in its header', () {
    final badges = fill(tabletTemplate).views.first.header!.cards.single;
    expect(badges.entityIds, {'person.ana', 'person.leo', 'sensor.inside'});
  });

  test('scenes used last come first, screens are not lights', () {
    final d = fill(tabletTemplate);
    final scenes = [
      for (final c in d.views.first.sections.expand((s) => s.cards))
        if (c.type == 'button') c.entity,
    ];
    expect(scenes.take(2), ['script.dim', 'scene.movie']);
    final lights = {
      for (final v in templates.values)
        for (final view in fill(v).views)
          for (final s in view.sections)
            for (final c in s.cards)
              if (c.entity?.startsWith('light.') ?? false) c.entity,
    };
    expect(lights, isNot(contains('light.kiosk_screen')));
  });

  test('tablet Lights groups lights by area, those without one last', () {
    final lights = fill(tabletTemplate).view('lights');
    final headings = [
      for (final s in lights.sections) s.cards.first.config['heading'],
    ];
    expect(headings, ['Bedroom', 'Kitchen', 'Other']);
    // The unreachable light is left out.
    expect(lights.sections[1].cards.length, 1 + 4);
    expect(lights.sections[2].cards.last.entity, 'light.porch');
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
    // In a room first, room by room: the Hall's, then the Office's.
    expect((card.single as Map)['entities'], ['light.zebra', 'light.desk']);
  });

  test('Climate has a thermostat for each climate and the sensors', () {
    final climate = fill(tabletTemplate).view('climate');
    final cards = [for (final s in climate.sections) ...s.cards];
    expect(cards.where((c) => c.type == 'thermostat'), hasLength(2));
    // Usable temperatures only, the preferred first.
    expect(
      [
        for (final c in cards)
          if (c.type == 'sensor') c.entity,
      ],
      ['sensor.inside', 'sensor.outside', 'sensor.damp'],
    );
  });

  test('what a home does not have leaves no empty parts', () {
    final d = fill(tabletTemplate, [e('light.desk', 'on', area: 'Office')]);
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

  testWidgets('the wizard picks a template, a name and the default', (
    tester,
  ) async {
    TemplatePlan? plan;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => plan = await showDialog<TemplatePlan>(
              context: context,
              builder: (_) => TemplateWizard(
                choices: [
                  (
                    id: 'tablet',
                    name: 'Tablet (1920x1080)',
                    description: 'Overview.',
                    preview: null,
                    skin: null,
                    template: tabletTemplate,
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
                ],
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // Step 1: the templates under their headings, plugins named.
    expect(find.text('Step 1 of 3'), findsOneWidget);
    expect(find.text('Built-in'), findsOneWidget);
    expect(find.text('Plugins'), findsOneWidget);
    expect(find.text('From Skin Lab'), findsOneWidget);
    final y = (String t) => tester.getTopLeft(find.text(t)).dy;
    expect(y('Built-in'), lessThan(y('Tablet (1920x1080)')));
    expect(y('Plugins'), lessThan(y('Neon Panel')));
    await tester.tap(find.text('Neon Panel'));
    await tester.pumpAndSettle();
    // Step 2: a name before Next.
    expect(find.text('Step 2 of 3'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField), 'Wall');
    await tester.pump();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    // Step 3: set as default, on by default.
    expect(find.text('After creating the dashboard:'), findsOneWidget);
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isTrue,
    );
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(plan, (
      template: 'plugin:skin-lab/neon-panel',
      name: 'Wall',
      setDefault: true,
    ));
  });

  test('a slot matches words, prefers states and opts in to diagnostics', () {
    List<String> picked(Map<String, Object?> slot, List<TemplateEntity> from) {
      final d = fill({
        'screen': [1280, 800],
        'slots': {'s': slot},
        'views': [
          {
            'path': 'one',
            'title': 'One',
            'sections': [
              {
                'cards': [
                  {'for_each': 's', 'type': 'tile', 'entity': '@item'},
                ],
              },
            ],
          },
        ],
      }, from);
      return [
        for (final v in d.views)
          for (final s in v.sections)
            for (final c in s.cards) '${c.config['entity']}',
      ];
    }

    final sensors = [
      e('sensor.lux', '2', area: 'Hall'),
      e('sensor.processor_use', '4', category: 'diagnostic'),
    ];
    // Diagnostics stay out unless the slot asks for them.
    expect(
      picked({'domain': 'sensor', 'match': 'processor'}, sensors),
      isEmpty,
    );
    expect(
      picked({
        'domain': 'sensor',
        'match': ['processor'],
        'diagnostic': true,
      }, sensors),
      ['sensor.processor_use'],
    );
    // A preferred state puts the player that plays first.
    expect(
      picked(
        {
          'domain': 'media_player',
          'prefer': ['playing'],
        },
        [
          e('media_player.a_tv', 'off', area: 'Hall'),
          e('media_player.shield', 'playing'),
        ],
      ),
      ['media_player.shield'],
    );
  });

  test('@name leaves out the area the card sits under', () {
    expect(shortName('Balcony Main Light', 'Balcony'), 'Main Light');
    expect(shortName('Shelly Dining Room Rail', 'Dining Room'), 'Shelly Rail');
    expect(shortName('Balcony', 'Balcony'), 'Balcony');
    expect(shortName('Desk', null), 'Desk');
    final d = fill(
      {
        'screen': [1280, 800],
        'slots': {
          'lights': {'domain': 'light', 'count': 2},
        },
        'views': [
          {
            'path': 'one',
            'title': 'One',
            'sections': [
              {
                'for_each': 'lights',
                'by': 'area',
                'cards': [
                  {'type': 'heading', 'heading': '@area'},
                  {
                    'for_each': '@group',
                    'type': 'tile',
                    'entity': '@item',
                    'name': '@name',
                  },
                ],
              },
            ],
          },
        ],
      },
      [
        e(
          'light.a',
          'on',
          a: {'friendly_name': 'Balcony Main Light'},
          area: 'Balcony',
        ),
        e('light.b', 'off', a: {'friendly_name': 'Hall Lamp'}, area: 'Hall'),
      ],
    );
    expect(
      [
        for (final s in d.views.single.sections)
          for (final c in s.cards)
            if (c.type == 'tile') c.config['name'],
      ],
      ['Main Light', 'Lamp'],
    );
  });

  test('an entity out of reach for a moment is picked after the others', () {
    final now = DateTime(2026, 12, 6, 15, 0);
    List<String> cameras(List<TemplateEntity> from) {
      final doc = fillDashboardTemplate(
        {
          'slots': {
            'cameras': {'domain': 'camera', 'count': 3},
          },
          'views': [
            {
              'path': 'one',
              'title': 'One',
              'sections': [
                {
                  'cards': [
                    {
                      'for_each': 'cameras',
                      'type': 'picture-entity',
                      'entity': '@item',
                    },
                  ],
                },
              ],
            },
          ],
        },
        title: 'Test',
        path: 'test',
        entities: from,
        screen: const Size(1280, 800),
        now: now,
      );
      final sections = (doc['views'] as List).single['sections'] as List;
      return [
        for (final s in sections)
          for (final c in (s as Map)['cards'] as List)
            '${(c as Map)['entity']}',
      ];
    }

    expect(
      cameras([
        // Reconnecting: out of reach for two minutes.
        e(
          'camera.door',
          'unavailable',
          area: 'Entry',
          changed: now.subtract(const Duration(minutes: 2)),
        ),
        // Gone for a day.
        e(
          'camera.old',
          'unavailable',
          area: 'Attic',
          changed: now.subtract(const Duration(days: 1)),
        ),
        e(
          'camera.yard',
          'idle',
          changed: now.subtract(const Duration(days: 3)),
        ),
      ]),
      ['camera.yard', 'camera.door'],
    );
  });
}
