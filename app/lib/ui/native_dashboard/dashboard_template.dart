import 'dart:math' as math;
import 'dart:ui';

import '../../managers/native_dashboards/dashboard_model.dart';
import 'dashboard_layout.dart';
import 'dashboard_theme.dart';

/// Start from template: a dashboard filled with the person's own entities
/// from Home Assistant, laid out for this kiosk's screen, to change from
/// there rather than build from nothing.

/// One entity Home Assistant has, as `get_states` gives it.
typedef TemplateEntity = ({
  String id,
  String state,
  Map<String, Object?> attributes,
});

/// The words a template writes into the dashboard, in the app's language.
typedef TemplateWords = ({
  String home,
  String devices,
  String weather,
  String climate,
  String scenes,
  String lights,
  String covers,
  String entrances,
  String switches,
  String media,
  String sensors,
  String temperature,
});

/// The width up to which a template takes two columns: the Echo Show 8's
/// screen (961 by 600) and smaller. Wider screens take three.
const templateTwoColumnWidth = 1024.0;

/// A dashboard named [title] at [path] built from [entities] for a screen
/// of [screen] logical pixels, as the Home view of a living room panel
/// looks: the clock and weather, climate with a temperature graph, scenes
/// (or lights), covers, and a camera with the locks, then a Devices view
/// with lights, switches, media players and sensors. People and a
/// temperature ride in the header as badges, a Navigation card docked to
/// the left switches between the views, and each view keeps only what
/// fits on the screen.
Map<String, Object?> templateDashboard({
  required String title,
  required String path,
  required List<TemplateEntity> entities,
  required Size screen,
  required TemplateWords words,
}) {
  final usable =
      entities
          .where((e) => e.state != 'unavailable' && e.state != 'unknown')
          .toList()
        ..sort(
          (a, b) => _name(a).toLowerCase().compareTo(_name(b).toLowerCase()),
        );
  List<TemplateEntity> of(
    String domain, {
    bool Function(TemplateEntity e)? where,
  }) => [
    for (final e in usable)
      if (e.id.startsWith('$domain.') && (where == null || where(e))) e,
  ];
  bool deviceClass(TemplateEntity e, Set<String> classes) =>
      classes.contains(e.attributes['device_class']);
  // Temperatures, the ones named for the living room, indoors or outdoors
  // first, as a living room panel graphs them.
  final temperatures = of(
    'sensor',
    where: (e) =>
        deviceClass(e, {'temperature'}) && double.tryParse(e.state) != null,
  )..sort((a, b) => _roomScore(b).compareTo(_roomScore(a)));
  final weather = of('weather');
  final climates = of('climate');
  final scenes = of('scene');
  final lights = of('light');
  final covers = of('cover');
  final cameras = of('camera');
  final locks = of('lock');
  final people = of('person');
  final switches = [...of('switch'), ...of('fan'), ...of('input_boolean')];
  final players = of('media_player');
  final openings = of(
    'binary_sensor',
    where: (e) => deviceClass(e, {
      'door',
      'window',
      'garage_door',
      'opening',
      'motion',
      'occupancy',
    }),
  );
  final readings = of(
    'sensor',
    where: (e) =>
        deviceClass(e, {'humidity', 'power', 'energy', 'battery'}) &&
        double.tryParse(e.state) != null,
  );

  Map<String, Object?> heading(String text) => {
    'type': 'heading',
    'heading': text,
  };
  Map<String, Object?> tile(
    TemplateEntity e, {
    List<String> features = const [],
  }) => {
    'type': 'tile',
    'entity': e.id,
    if (features.isNotEmpty)
      'features': [
        for (final f in features) {'type': f},
      ],
  };
  Map<String, Object?> section(List<Map<String, Object?>> cards) => {
    'cards': cards,
  };

  final home = <Map<String, Object?>>[
    if (weather.isNotEmpty)
      section([
        heading(words.weather),
        {'type': 'clock-weather', 'entity': weather.first.id},
      ]),
    if (climates.isNotEmpty || temperatures.isNotEmpty)
      section([
        heading(words.climate),
        for (final c in climates.take(4)) tile(c),
        if (temperatures.isNotEmpty)
          {
            'type': 'mini-graph',
            'name': words.temperature,
            'entities': [
              for (final t in temperatures.take(2)) {'entity': t.id},
            ],
          },
      ]),
    if (scenes.isNotEmpty)
      section([
        heading(words.scenes),
        for (final (i, s) in scenes.take(5).indexed)
          {
            'type': 'button',
            'entity': s.id,
            // The first scene across the section, the others in pairs.
            'grid_options': {'columns': i == 0 ? 12 : 6},
          },
      ])
    else if (lights.isNotEmpty)
      section([
        heading(words.lights),
        for (final light in lights.take(6))
          tile(light, features: const ['light-brightness']),
      ]),
    if (covers.isNotEmpty)
      section([
        heading(words.covers),
        for (final c in covers.take(2))
          {'type': 'cover', 'entity': c.id, 'show_buttons_control': true},
      ]),
    if (cameras.isNotEmpty || locks.isNotEmpty)
      section([
        heading(words.entrances),
        if (cameras.isNotEmpty)
          {'type': 'picture-entity', 'entity': cameras.first.id},
        for (final l in locks.take(2)) tile(l),
      ]),
  ];
  final devices = <Map<String, Object?>>[
    if (scenes.isNotEmpty && lights.isNotEmpty)
      section([
        heading(words.lights),
        for (final light in lights.take(8))
          tile(light, features: const ['light-brightness']),
      ]),
    if (switches.isNotEmpty)
      section([
        heading(words.switches),
        for (final s in switches.take(8)) tile(s),
      ]),
    if (players.isNotEmpty)
      section([heading(words.media), for (final p in players.take(4)) tile(p)]),
    if (openings.isNotEmpty || readings.isNotEmpty)
      section([
        heading(words.sensors),
        if (openings.isNotEmpty)
          {
            'type': 'glance',
            'columns': 4,
            'entities': [
              for (final o in openings.take(8)) {'entity': o.id},
            ],
          },
        for (final r in readings.take(4)) {'type': 'sensor', 'entity': r.id},
      ]),
  ];
  final badges = [
    for (final p in people.take(4)) p.id,
    if (temperatures.isNotEmpty) temperatures.first.id,
  ];

  final columns = screen.width <= templateTwoColumnWidth ? 2 : 3;
  final views = <Map<String, Object?>>[
    {
      'path': 'home',
      'title': words.home,
      'icon': 'mdi:home',
      'max_columns': columns,
      if (badges.isNotEmpty)
        'header': {
          'cards': [
            {
              'type': 'badges',
              'show_name': true,
              'entities': [
                for (final b in badges) {'entity': b},
              ],
            },
          ],
        },
      'sections': home,
    },
    if (devices.isNotEmpty)
      {
        'path': 'devices',
        'title': words.devices,
        'icon': 'mdi:devices',
        'max_columns': columns,
        'sections': devices,
      },
  ];
  final doc = <String, Object?>{
    'schema': nativeDashboardSchema,
    'id': path,
    'path': path,
    'title': title,
    'views': views,
    'docks': [
      {
        'id': 'navigation',
        'edge': 'left',
        'cards': [
          {'type': 'navigation'},
        ],
      },
    ],
  };
  _fit(doc, screen);
  return doc;
}

/// How much a temperature sensor's name sounds like the living room,
/// indoors or outdoors, in a few languages: higher first.
int _roomScore(TemplateEntity e) {
  final text = '${e.id} ${_name(e)}'.toLowerCase();
  const room = [
    'living',
    'indoor',
    'inside',
    'interior',
    'sala',
    'wohnzimmer',
    'salon',
    'woonkamer',
    'soggiorno',
  ];
  const out = ['outdoor', 'outside', 'exterior', 'aussen', 'buiten', 'esterno'];
  if (room.any(text.contains)) return 2;
  if (out.any(text.contains)) return 1;
  return 0;
}

String _name(TemplateEntity e) => switch (e.attributes['friendly_name']) {
  final String n when n.isNotEmpty => n,
  _ => e.id,
};

/// Takes cards away from each view of [doc] until it fits on [screen]
/// without scrolling: the last card of the section reaching lowest, or
/// that whole section once only its heading and one card are left.
void _fit(Map<String, Object?> doc, Size screen) {
  final m = DashboardMetrics.of(screenClassOf(screen));
  final docks = layoutDocks(
    NativeDashboard.fromJson(doc).docks,
    screen,
    screenClassOf(screen),
    m,
  );
  final room = docks.free;
  for (final raw in (doc['views'] as List).cast<Map<String, Object?>>()) {
    final sections = (raw['sections'] as List).cast<Map<String, Object?>>();
    for (var guard = 0; guard < 200 && sections.isNotEmpty; guard++) {
      final view = NativeDashboard.fromJson(doc).view(raw['path'] as String?);
      final layout = layoutView(view, room.width, m);
      if (layout.height <= room.height) break;
      // The section reaching lowest gives up its last card.
      var lowest = 0;
      for (var i = 1; i < layout.sections.length; i++) {
        if (layout.sections[i].bottom > layout.sections[lowest].bottom) {
          lowest = i;
        }
      }
      lowest = math.min(lowest, sections.length - 1);
      final cards = (sections[lowest]['cards'] as List);
      if (cards.length > 2) {
        cards.removeLast();
      } else {
        sections.removeAt(lowest);
      }
    }
  }
}
