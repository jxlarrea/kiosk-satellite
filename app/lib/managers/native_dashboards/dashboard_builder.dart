import 'dashboard_model.dart';

/// Builds native dashboard documents: a blank one, one generated from Home
/// Assistant's areas, one imported from a Home Assistant dashboard, and a
/// copy of another. Pure functions over plain maps, so the rules are tested
/// without a connection.

/// A dashboard path from [title]: lower case letters, digits and dashes,
/// as `ks://dashboard/<path>` links take them. Empty for a title with
/// nothing usable.
String dashboardSlug(String title) {
  final slug = title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return slug.length > 64
      ? slug.substring(0, 64).replaceAll(RegExp(r'-+$'), '')
      : slug;
}

/// [wanted] when no stored dashboard has it, else the first free
/// `wanted-2`, `wanted-3`. [taken] holds the paths in use.
String uniqueDashboardPath(String wanted, Set<String> taken) {
  final base = dashboardPathPattern.hasMatch(wanted) ? wanted : 'dashboard';
  if (!taken.contains(base)) return base;
  for (var i = 2; ; i++) {
    final next = '$base-$i';
    if (!taken.contains(next)) return next;
  }
}

/// A dashboard with one empty view.
Map<String, Object?> blankDashboard({
  required String title,
  required String path,
}) => {
  'schema': 1,
  'id': path,
  'path': path,
  'title': title,
  'views': [
    {'path': 'main', 'title': title, 'sections': <Object?>[]},
  ],
};

/// The domains generating from areas puts on a dashboard, each as a tile.
const areaDomains = {'light', 'switch', 'climate', 'cover', 'lock', 'fan'};

/// One entity Home Assistant's registries know, for generating from areas.
typedef AreaEntity = ({String entityId, String? areaId, bool hidden});

/// The entities [areaDomains] and the sensors of each area, in Home
/// Assistant's order: the counts the New dashboard dialog shows.
Map<String, int> areaEntityCounts(List<AreaEntity> entities) {
  final counts = <String, int>{};
  for (final e in entities) {
    if (e.hidden || e.areaId == null) continue;
    final domain = e.entityId.split('.').first;
    if (!areaDomains.contains(domain) && domain != 'sensor') continue;
    counts[e.areaId!] = (counts[e.areaId!] ?? 0) + 1;
  }
  return counts;
}

/// A dashboard with a section for each area in [areas] (id and name, in the
/// order picked): a heading, then a tile for each of its lights, switches,
/// climate, covers, locks and fans. The areas' sensors go in a Sensors
/// section at the end, headed [sensorsTitle].
Map<String, Object?> areasDashboard({
  required String title,
  required String path,
  required List<({String id, String name})> areas,
  required List<AreaEntity> entities,
  required String sensorsTitle,
}) {
  final sections = <Object?>[];
  final sensors = <Object?>[];
  for (final area in areas) {
    final cards = <Object?>[];
    for (final e in entities) {
      if (e.hidden || e.areaId != area.id) continue;
      final domain = e.entityId.split('.').first;
      if (domain == 'sensor') {
        sensors.add({
          'type': 'sensor',
          'entity': e.entityId,
          'grid_options': {'columns': 6, 'rows': 2},
        });
      } else if (areaDomains.contains(domain)) {
        cards.add({
          'type': 'tile',
          'entity': e.entityId,
          if (domain == 'light')
            'features': [
              {'type': 'light-brightness'},
            ],
          if (domain == 'cover')
            'features': [
              {'type': 'cover-open-close'},
            ],
          'grid_options': {'columns': 6},
        });
      }
    }
    if (cards.isEmpty) continue;
    sections.add({
      'cards': [
        {'type': 'heading', 'heading': area.name},
        ...cards,
      ],
    });
  }
  if (sensors.isNotEmpty) {
    sections.add({
      'cards': [
        {'type': 'heading', 'heading': sensorsTitle},
        ...sensors,
      ],
    });
  }
  return {
    'schema': 1,
    'id': path,
    'path': path,
    'title': title,
    'views': [
      {'path': 'main', 'title': title, 'max_columns': 3, 'sections': sections},
    ],
  };
}

/// Card types a stack or grid holds others in: importing lays their cards
/// out in the section instead.
const _stacks = {'vertical-stack', 'horizontal-stack', 'grid'};

/// A Home Assistant dashboard's `lovelace/config` as a native dashboard, and
/// the card types it has that native dashboards do not draw yet, with how
/// many of each. Sections views keep their sections. A masonry view's cards
/// each become a section, so they still flow into columns. The cards inside
/// stacks and grids are laid out one after another. Throws a
/// [FormatException] for a dashboard that builds its own views.
({Map<String, Object?> doc, Map<String, int> unsupported}) importDashboard(
  Map<String, Object?> config, {
  required String title,
  required String path,
  Set<String> drawn = const {},
}) {
  final views = config['views'];
  if (config['strategy'] != null || views is! List || views.isEmpty) {
    throw const FormatException('builds its own views');
  }
  final unsupported = <String, int>{};
  List<Object?> flatten(Object? card) {
    if (card is! Map) return const [];
    final type = '${card['type'] ?? ''}';
    if (_stacks.contains(type)) {
      return [
        for (final c in (card['cards'] as List? ?? const [])) ...flatten(c),
      ];
    }
    if (!drawn.contains(type)) unsupported[type] = (unsupported[type] ?? 0) + 1;
    return [Map<String, Object?>.from(card)];
  }

  final out = <Object?>[];
  final usedPaths = <String>{};
  for (final (i, v) in views.indexed) {
    if (v is! Map) continue;
    var viewPath = dashboardSlug('${v['path'] ?? ''}');
    if (viewPath.isEmpty) viewPath = '$i';
    viewPath = uniqueDashboardPath(viewPath, usedPaths);
    usedPaths.add(viewPath);
    final sections = <Object?>[];
    if (v['sections'] is List) {
      for (final s in v['sections'] as List) {
        if (s is! Map) continue;
        final cards = [
          for (final c in (s['cards'] as List? ?? const [])) ...flatten(c),
        ];
        if (cards.isEmpty) continue;
        sections.add({...Map<String, Object?>.from(s), 'cards': cards});
      }
    } else if (v['cards'] is List) {
      for (final c in v['cards'] as List) {
        final cards = flatten(c);
        if (cards.isNotEmpty) sections.add({'cards': cards});
      }
    }
    out.add({
      'path': viewPath,
      'title': '${v['title'] ?? title}',
      if (v['icon'] is String) 'icon': v['icon'],
      if (v['max_columns'] is int) 'max_columns': v['max_columns'],
      if (v['subview'] == true) 'subview': true,
      'sections': sections,
    });
  }
  if (out.isEmpty) throw const FormatException('builds its own views');
  return (
    doc: {'schema': 1, 'id': path, 'path': path, 'title': title, 'views': out},
    unsupported: unsupported,
  );
}

/// A copy of [doc] under a new [path] and [title].
Map<String, Object?> duplicateDashboard(
  Map<String, Object?> doc, {
  required String path,
  required String title,
}) => {...doc, 'id': path, 'path': path, 'title': title};
