/// Native dashboards as files to share: Export as file writes one, Import
/// from file reads it back.
///
/// A file holds the dashboard and a header: the format, the app that wrote
/// it, the skin it was made with, the plugins its cards and skin need and
/// whether it carries entity IDs. With them it comes back as it was, for
/// the same home or a backup. Without them each entity is a slot that says
/// what kind of entity the card needs, and the importing home fills it as
/// Start from template does. Slots are `unique`, so three light tiles get
/// three lights, and one entity on two cards stays one slot.
///
/// Without entity IDs, what only means something in the exporting home
/// goes too: the Kiosk visibility condition, which names kiosks,
/// the entities picked per kiosk and Camera cards on a kiosk camera view,
/// which name this kiosk's cameras.
library;

import 'dashboard_kiosks.dart' show kioskEntitiesKey;

/// The `format` of a dashboard file, and the newest `version` this app
/// reads.
const dashboardFileFormat = 'kiosk-satellite-dashboard';
const dashboardFileVersion = 1;

/// Home Assistant domains whose IDs a dashboard names. A string such as
/// `light.desk` is an entity only with one of these, so `climate.set_hvac_mode`
/// under an action, `mdi:fan` or `1.5` never is.
const _entityDomains = {
  'air_quality',
  'alarm_control_panel',
  'automation',
  'binary_sensor',
  'button',
  'calendar',
  'camera',
  'climate',
  'counter',
  'cover',
  'date',
  'datetime',
  'device_tracker',
  'event',
  'fan',
  'group',
  'humidifier',
  'image',
  'input_boolean',
  'input_button',
  'input_datetime',
  'input_number',
  'input_select',
  'input_text',
  'lawn_mower',
  'light',
  'lock',
  'media_player',
  'number',
  'person',
  'remote',
  'scene',
  'schedule',
  'script',
  'select',
  'sensor',
  'siren',
  'sun',
  'switch',
  'text',
  'time',
  'timer',
  'todo',
  'update',
  'vacuum',
  'valve',
  'water_heater',
  'weather',
  'zone',
};

/// Keys whose values name an action or a place, never an entity.
const _notEntityKeys = {
  'perform_action',
  'service',
  'action',
  'type',
  'icon',
  'navigation_path',
  'url',
  'url_path',
  'path',
};

final _entityPattern = RegExp(r'^([a-z_]+)\.[a-z0-9_]+$');

/// Whether [v] is an entity ID a dashboard could name.
bool looksLikeEntity(String v) {
  final m = _entityPattern.firstMatch(v);
  return m != null && _entityDomains.contains(m.group(1));
}

/// What a slot asks for, from an entity the exporting home has: its
/// domain, device class and whether its state is a number.
typedef EntityKind = ({String? deviceClass, bool numeric});

/// A dashboard file read back: the dashboard, whether it carries entity
/// IDs, the plugins it needs and the skin it was made with.
typedef DashboardFile = ({
  Map<String, Object?> dashboard,
  bool entityIds,
  List<String> plugins,
  String? skin,
  Map<String, EntityKind> kinds,
});

/// The file for [doc], as Export as file writes it. With [entityIds] off
/// its entities become slots, described by [kinds] where the home knows
/// them, else by their domain alone.
Map<String, Object?> exportDashboard(
  Map<String, Object?> doc, {
  required bool entityIds,
  required String appVersion,
  String? skin,
  Map<String, EntityKind> kinds = const {},
}) {
  final copy = _copy(doc) as Map<String, Object?>
    ..remove('id')
    ..remove('path')
    ..remove('created_on');
  final plugins = {
    ..._pluginsOf(copy),
    if (skin != null && skin.startsWith('plugin:')) _pluginOfType(skin),
  }.whereType<String>().toList()..sort();
  final used = <String>{};
  _collect(copy, used);
  return {
    'format': dashboardFileFormat,
    'version': dashboardFileVersion,
    'app': appVersion,
    'entities': entityIds,
    'skin': ?skin,
    'plugins': plugins,
    if (entityIds)
      // How each entity is described, so an importer that picks from its
      // own home finds the same kinds.
      'kinds': {
        for (final id in used.toList()..sort())
          if (kinds[id] case final k?)
            id: {
              'device_class': ?k.deviceClass,
              if (k.numeric) 'numeric': true,
            },
      },
    'dashboard': entityIds ? copy : asTemplate(copy, kinds),
  };
}

/// [doc] with each entity a slot, as a template Start from template could
/// fill, and what only means something in the exporting home left out.
Map<String, Object?> asTemplate(
  Map<String, Object?> doc,
  Map<String, EntityKind> kinds,
) {
  final copy =
      _scriptsAsTargets(_stripHomeOnly(_copy(doc))) as Map<String, Object?>;
  final slotOf = <String, String>{};
  final slots = <String, Object?>{};
  Object? swap(Object? v, String? key) {
    if (v is String && !_notEntityKeys.contains(key) && looksLikeEntity(v)) {
      final slot = slotOf.putIfAbsent(v, () {
        final name = 'e${slotOf.length + 1}';
        final kind = kinds[v];
        final domain = v.split('.').first;
        slots[name] = {
          'domain': domain,
          'device_class': ?kind?.deviceClass,
          if (kind?.numeric ?? false) 'numeric': true,
          // A kiosk's screen is a light in Home Assistant too, and never
          // the light a card was about, as in the built-in templates.
          if (domain == 'light') 'avoid': ['screen', 'display', 'backlight'],
          'unique': true,
        };
        return name;
      });
      return '@$slot.0';
    }
    if (v is Map) {
      return {for (final e in v.entries) '${e.key}': swap(e.value, '${e.key}')};
    }
    if (v is List) return [for (final i in v) swap(i, key)];
    return v;
  }

  final out = swap(copy, null) as Map<String, Object?>;
  return {...out, 'slots': slots};
}

/// Reads a dashboard file. Throws [FormatException] for anything else, or
/// for a file from a newer app than this one.
DashboardFile readDashboardFile(Object? raw) {
  if (raw is! Map || raw['format'] != dashboardFileFormat) {
    throw const FormatException('not a dashboard file');
  }
  final version = raw['version'];
  if (version is! int || version < 1) {
    throw const FormatException('not a dashboard file');
  }
  if (version > dashboardFileVersion) {
    throw const FormatException('newer dashboard file');
  }
  final dashboard = raw['dashboard'];
  if (dashboard is! Map || dashboard['views'] is! List) {
    throw const FormatException('not a dashboard file');
  }
  final kinds = <String, EntityKind>{};
  if (raw['kinds'] case final Map k) {
    for (final e in k.entries) {
      if (e.value is! Map) continue;
      final v = e.value as Map;
      kinds['${e.key}'] = (
        deviceClass: v['device_class'] is String
            ? v['device_class'] as String
            : null,
        numeric: v['numeric'] == true,
      );
    }
  }
  return (
    dashboard: (_copy(dashboard) as Map).cast<String, Object?>(),
    entityIds: raw['entities'] == true,
    plugins: [if (raw['plugins'] case final List p) ...p.whereType<String>()],
    skin: raw['skin'] is String ? raw['skin'] as String : null,
    kinds: kinds,
  );
}

/// The template an import fills from this home: the file's own slots, or
/// its entity IDs made slots when it carries them.
Map<String, Object?> templateOf(DashboardFile file) =>
    file.entityIds ? asTemplate(file.dashboard, file.kinds) : file.dashboard;

// ── Helpers ────────────────────────────────────────────────────────

/// The services a script has of its own. Any other `script.<name>` called
/// as an action is that script run, an entity of the home.
const _scriptServices = {'turn_on', 'turn_off', 'toggle', 'reload'};

/// [v] with each script run as an action, `script.<name>`, written as
/// Home Assistant's equivalent `script.turn_on` aimed at it, so the script
/// is an entity a slot can stand for rather than an action name.
Object? _scriptsAsTargets(Object? v) {
  if (v is List) return [for (final i in v) _scriptsAsTargets(i)];
  if (v is! Map) return v;
  final out = {
    for (final e in v.entries) '${e.key}': _scriptsAsTargets(e.value),
  };
  for (final key in const ['perform_action', 'service']) {
    final name = out[key];
    if (name is! String || !name.startsWith('script.')) continue;
    if (_scriptServices.contains(name.substring('script.'.length))) continue;
    if (!looksLikeEntity(name)) continue;
    final target = out['target'];
    out[key] = 'script.turn_on';
    out['target'] = {
      if (target is Map) ...target.cast<String, Object?>(),
      'entity_id': name,
    };
  }
  return out;
}

Object? _copy(Object? v) => switch (v) {
  final Map m => {for (final e in m.entries) '${e.key}': _copy(e.value)},
  final List l => [for (final i in l) _copy(i)],
  _ => v,
};

void _collect(Object? v, Set<String> into, [String? key]) {
  if (v is String && !_notEntityKeys.contains(key) && looksLikeEntity(v)) {
    into.add(v);
  } else if (v is Map) {
    for (final e in v.entries) {
      _collect(e.value, into, '${e.key}');
    }
  } else if (v is List) {
    for (final i in v) {
      _collect(i, into, key);
    }
  }
}

String? _pluginOfType(String type) {
  if (!type.startsWith('plugin:')) return null;
  final rest = type.substring('plugin:'.length);
  final slash = rest.indexOf('/');
  return slash <= 0 ? null : rest.substring(0, slash);
}

Set<String> _pluginsOf(Object? v) {
  final out = <String>{};
  void walk(Object? x) {
    if (x is Map) {
      final t = x['type'];
      if (t is String) {
        final id = _pluginOfType(t);
        if (id != null) out.add(id);
      }
      x.values.forEach(walk);
    } else if (x is List) {
      x.forEach(walk);
    }
  }

  walk(v);
  return out;
}

/// [v] without the Kiosk visibility condition and the entities picked per
/// kiosk, which name kiosks, and Camera cards on a kiosk camera view, which name this kiosk's cameras.
Object? _stripHomeOnly(Object? v) {
  bool homeOnly(Object? i) =>
      i is Map &&
      (i['condition'] == 'this_kiosk' ||
          (i['type'] == 'picture-entity' && i['camera'] is String));
  if (v is List) {
    return [
      for (final i in v)
        if (!homeOnly(i)) _stripHomeOnly(i),
    ];
  }
  if (v is Map) {
    return {
      for (final e in v.entries)
        if (e.key != kioskEntitiesKey) '${e.key}': _stripHomeOnly(e.value),
    };
  }
  return v;
}
