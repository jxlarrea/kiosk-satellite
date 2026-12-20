import 'dart:math' as math;
import 'dart:ui';

import '../../managers/native_dashboards/dashboard_model.dart';
import 'dashboard_layout.dart';
import 'dashboard_theme.dart';

/// Start from template: a dashboard filled with the person's own entities
/// from Home Assistant, laid out for this kiosk's screen, to change from
/// there rather than build from nothing.
///
/// A template is a dashboard document with `slots`: what to pick from Home
/// Assistant, by name.
///
/// ```json
/// "slots": {
///   "weather": {"domain": "weather"},
///   "temps": {"domain": "sensor", "device_class": "temperature",
///             "numeric": true, "count": 2, "prefer": ["living", "indoor"]},
///   "lights": {"domain": "light", "count": 24}
/// }
/// ```
///
/// A slot takes `domain` (one or a list), `device_class` (one or a list),
/// `numeric` (states that are numbers), `count` (1 by default, at most 48)
/// `prefer`: words in names, ids, areas or states that put an entity first,
/// `avoid`: words in names or ids that leave one out, `match`: words of
/// which a name, id or area must hold one, `recent`: the scenes and scripts
/// used last first, `diagnostic`: entities Home Assistant files under
/// diagnostics or settings, which are left out otherwise, and `unique`:
/// none another `unique` slot took, as three light tiles from a shared
/// dashboard want three lights. Entities in an
/// area come before those in none.
///
/// Values in the document refer to slots. `"@temps"` is every entity the
/// slot picked, as a list, `"@temps.0"` the first and `"@temps.1"` the
/// second. A card or section with `for_each` repeats for each entity of a
/// slot (`skip` and `limit` take part of them), with `"@item"` the entity
/// at hand and `"@name"` its name without its area's, for a card under a
/// heading that names the area. A section with `"for_each": "lights", "by": "area"` repeats for
/// each area of the slot's entities instead, with `"@area"` its name and
/// `"@group"` its entities, for a card inside to repeat over.
///
/// What refers to nothing goes: an entity missing from a list leaves the
/// list, a card or other part missing one leaves the dashboard, then a
/// section left with headings only and a view left empty. A view with
/// `"fit": true` keeps only what fits on the screen, and `"max_columns":
/// "auto"` takes two columns up to [templateTwoColumnWidth] and three on a
/// wider screen.

/// The logical screen [template] is made for, its `screen` of `[width,
/// height]`, or null for one that fits the kiosk it is made on. A template
/// made for a 5 inch screen fits that screen whichever kiosk makes it.
Size? templateScreen(Map<String, Object?> template) =>
    switch (template['screen']) {
      [final num w, final num h]
          when w >= 240 && h >= 240 && w <= 3840 && h <= 2160 =>
        Size(w.toDouble(), h.toDouble()),
      _ => null,
    };

/// One entity Home Assistant has, as `get_states` gives it, with the name
/// of its area, its own or its device's.
typedef TemplateEntity = ({
  String id,
  String state,
  Map<String, Object?> attributes,
  String? area,

  /// `diagnostic` or `config` for an entity Home Assistant files under
  /// diagnostics or settings, null for any other.
  String? category,

  /// When its state last changed, as Home Assistant's `last_changed`.
  DateTime? changed,
});

/// The width up to which a template takes two columns: the Echo Show 8's
/// screen (961 by 600) and smaller. Wider screens take three.
const templateTwoColumnWidth = 1024.0;

/// What refers to nothing, while a template is filled.
const _missing = Object();

/// The heading of the area for entities that have none.
const _noArea = 'Other';

/// A dashboard named [title] at [path] from [template], with its slots
/// filled from [entities], for a screen of [screen] logical pixels.
Map<String, Object?> fillDashboardTemplate(
  Map<String, Object?> template, {
  required String title,
  required String path,
  required List<TemplateEntity> entities,
  required Size screen,
  DateTime? now,
}) {
  final picks = <String, List<TemplateEntity>>{};
  final slots = template['slots'];
  final at = now ?? DateTime.now();
  // What `unique` slots took already, so the next one picks another.
  final taken = <String>{};
  if (slots is Map) {
    for (final MapEntry(:key, :value) in slots.entries) {
      if (key is String && value is Map) {
        final unique = value['unique'] == true;
        final picked = _pick(
          value,
          unique
              ? [
                  for (final e in entities)
                    if (!taken.contains(e.id)) e,
                ]
              : entities,
          at,
        );
        if (unique) taken.addAll(picked.map((e) => e.id));
        picks[key] = picked;
      }
    }
  }
  final fill = _Filler(picks);
  final columns = screen.width <= templateTwoColumnWidth ? 2 : 3;
  final fitted = <String>{};
  final views = <Map<String, Object?>>[];
  for (final raw in (template['views'] as List? ?? const [])) {
    if (raw is! Map) continue;
    final view = <String, Object?>{};
    for (final MapEntry(:key, :value) in raw.entries) {
      if (key == 'sections' || key == 'header' || key == 'footer') continue;
      if (key == 'fit') continue;
      final v = fill.value(value, const _Ctx());
      if (!identical(v, _missing)) view['$key'] = v;
    }
    if (raw['max_columns'] == 'auto') view['max_columns'] = columns;
    final sections = fill.sections(raw['sections'], const _Ctx());
    for (final band in const ['header', 'footer']) {
      final part = raw[band];
      if (part is Map) {
        final cards = fill.cards(part['cards'], const _Ctx());
        if (cards.isNotEmpty) view[band] = {...part, 'cards': cards};
      }
    }
    if (sections.isEmpty && !view.containsKey('header')) continue;
    view['sections'] = sections;
    if (raw['fit'] == true && view['path'] is String) {
      fitted.add(view['path'] as String);
    }
    views.add(view);
  }
  final docks = [
    for (final dock in (template['docks'] as List? ?? const []))
      if (dock is Map)
        {
          ...dock.cast<String, Object?>(),
          'cards': fill.cards(dock['cards'], const _Ctx()),
        },
  ];
  final doc = <String, Object?>{
    'schema': nativeDashboardSchema,
    'id': path,
    'path': path,
    'title': title,
    if (template['icon'] is String) 'icon': template['icon'],
    'views': views.isEmpty
        ? [
            {'path': 'home', 'title': 'Home', 'sections': <Object?>[]},
          ]
        : views,
    if (docks.isNotEmpty) 'docks': docks,
  };
  _fit(doc, screen, fitted);
  return doc;
}

/// The entities [slot] asks for: those that can be reached first, then
/// any out of reach for [templateBlip] or less. Each lot puts the
/// preferred first, then those in an area, then by area and name.
List<TemplateEntity> _pick(
  Map slot,
  List<TemplateEntity> entities,
  DateTime now,
) {
  Set<String> words(Object? v) => {
    if (v is String) v,
    if (v is List) ...v.whereType<String>(),
  };
  final domains = words(slot['domain']);
  final classes = words(slot['device_class']);
  final prefer = [for (final w in words(slot['prefer'])) w.toLowerCase()];
  final avoid = [for (final w in words(slot['avoid'])) w.toLowerCase()];
  final match = [for (final w in words(slot['match'])) w.toLowerCase()];
  final diagnostic = slot['diagnostic'] == true;
  final count = (slot['count'] is int ? slot['count'] as int : 1).clamp(1, 48);
  final found = [
    for (final e in entities)
      if ((_usable(e) || _blip(e, now)) &&
          domains.contains(e.id.split('.').first) &&
          (classes.isEmpty || classes.contains(e.attributes['device_class'])) &&
          (slot['numeric'] != true || double.tryParse(e.state) != null) &&
          (e.category == null || diagnostic) &&
          !avoid.any('${e.id} ${_name(e)}'.toLowerCase().contains) &&
          (match.isEmpty ||
              match.any(
                '${e.id} ${_name(e)} ${e.area ?? ''}'.toLowerCase().contains,
              )))
        e,
  ];
  final recent = slot['recent'] == true;
  // A preferred word first, then entities in a room, which are what the
  // home is made of, over those in none, such as a computer's lights.
  int score(TemplateEntity e) {
    final text = '${e.id} ${_name(e)} ${e.area ?? ''} ${e.state}'.toLowerCase();
    final room = e.area == null ? 0 : 1;
    for (final (i, w) in prefer.indexed) {
      if (text.contains(w)) return (prefer.length - i) * 2 + room;
    }
    return room;
  }

  // Then by room and by name in it, so what a handful takes reads room by
  // room, as a light named Channel 1 in each of two rooms would not.
  found.sort((a, b) {
    // One that dropped out a moment ago fills a place only after those
    // that can be reached.
    final u = (_usable(a) ? 0 : 1).compareTo(_usable(b) ? 0 : 1);
    if (u != 0) return u;
    final s = score(b).compareTo(score(a));
    if (s != 0) return s;
    if (recent) {
      final u = _lastUsed(b).compareTo(_lastUsed(a));
      if (u != 0) return u;
    }
    final r = (a.area ?? '').toLowerCase().compareTo(
      (b.area ?? '').toLowerCase(),
    );
    return r != 0
        ? r
        : _name(a).toLowerCase().compareTo(_name(b).toLowerCase());
  });
  return found.take(count).toList();
}

/// When [e] was last used, in milliseconds since the epoch, 0 for never: a
/// scene's state is when it was last turned on, a script or automation
/// has `last_triggered`.
int _lastUsed(TemplateEntity e) {
  final at = DateTime.tryParse(
    e.id.startsWith('scene.') ? e.state : '${e.attributes['last_triggered']}',
  );
  return at?.millisecondsSinceEpoch ?? 0;
}

/// How long an entity may have been out of reach and still be picked: a
/// camera or a speaker that reconnects is gone for a moment, a device that
/// is no more for good.
const templateBlip = Duration(minutes: 15);

/// [e] could not be reached when the template was filled, but only for
/// [templateBlip] or less.
bool _blip(TemplateEntity e, DateTime now) {
  final changed = e.changed;
  return changed != null && now.difference(changed) <= templateBlip;
}

/// An entity worth showing: one that can be reached. Scenes, scripts and
/// buttons never run yet count, as their state is `unknown` until then.
bool _usable(TemplateEntity e) {
  if (e.state == 'unavailable') return false;
  if (e.state != 'unknown') return true;
  return const {
    'scene',
    'script',
    'button',
    'input_button',
  }.contains(e.id.split('.').first);
}

/// [name] without [area]'s name in it, such as Main Light for Balcony Main
/// Light in the Balcony, or [name] itself when nothing would be left.
String shortName(String name, String? area) {
  if (area == null || area.trim().isEmpty) return name;
  final short = name
      .replaceAll(
        RegExp('\\b${RegExp.escape(area.trim())}\\b', caseSensitive: false),
        ' ',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return short.isEmpty ? name : short;
}

String _name(TemplateEntity e) => switch (e.attributes['friendly_name']) {
  final String n when n.isNotEmpty => n,
  _ => e.id,
};

/// Where in a template a value is filled: the entity a `for_each` is at,
/// and the area and its entities a section by area is at.
class _Ctx {
  const _Ctx({this.item, this.area, this.group});
  final TemplateEntity? item;
  final String? area;
  final List<TemplateEntity>? group;
}

class _Filler {
  _Filler(this.picks);
  final Map<String, List<TemplateEntity>> picks;

  /// The entities a `for_each` names: a slot, or `@group`.
  List<TemplateEntity> source(Map part, _Ctx ctx) {
    final name = part['for_each'];
    final all = name == '@group'
        ? ctx.group ?? const <TemplateEntity>[]
        : picks['$name'] ?? const <TemplateEntity>[];
    final skip = part['skip'] is int ? part['skip'] as int : 0;
    final limit = part['limit'] is int ? part['limit'] as int : 48;
    return all.skip(skip).take(limit).toList();
  }

  static const _repeatKeys = {'for_each', 'skip', 'limit', 'by'};

  Map<String, Object?> _bare(Map part) => {
    for (final MapEntry(:key, :value) in part.entries)
      if (!_repeatKeys.contains(key)) '$key': value,
  };

  /// [raw] with its references filled, or [_missing].
  Object? value(Object? raw, _Ctx ctx) {
    if (raw is String) return raw.startsWith('@') ? ref(raw, ctx) : raw;
    if (raw is Map) {
      final out = <String, Object?>{};
      for (final MapEntry(:key, :value) in raw.entries) {
        final v = this.value(value, ctx);
        if (identical(v, _missing)) return _missing;
        out['$key'] = v;
      }
      return out;
    }
    if (raw is List) {
      final out = <Object?>[];
      var refs = false;
      for (final item in raw) {
        if (item is Map && item.containsKey('for_each')) {
          refs = true;
          for (final e in source(item, ctx)) {
            final v = value(
              _bare(item),
              _Ctx(item: e, area: ctx.area, group: ctx.group),
            );
            if (!identical(v, _missing)) out.add(v);
          }
          continue;
        }
        final v = value(item, ctx);
        if (identical(v, _missing)) {
          refs = true;
          continue;
        }
        out.add(v);
      }
      return refs && out.isEmpty ? _missing : out;
    }
    return raw;
  }

  Object? ref(String raw, _Ctx ctx) {
    final name = raw.substring(1);
    switch (name) {
      case 'item':
        return ctx.item?.id ?? _missing;
      case 'name':
        final e = ctx.item;
        return e == null ? _missing : shortName(_name(e), ctx.area ?? e.area);
      case 'area':
        return ctx.area ?? _missing;
      case 'group':
        final g = ctx.group;
        return g == null || g.isEmpty ? _missing : [for (final e in g) e.id];
    }
    final dot = name.lastIndexOf('.');
    final index = dot < 0 ? null : int.tryParse(name.substring(dot + 1));
    final slot = picks[index == null ? name : name.substring(0, dot)];
    // Not a slot: the text as written, such as an `@` in a name.
    if (slot == null) return raw;
    if (index == null) {
      return slot.isEmpty ? _missing : [for (final e in slot) e.id];
    }
    return index >= 0 && index < slot.length ? slot[index].id : _missing;
  }

  /// A list of cards, filled, each one missing something left out.
  List<Object?> cards(Object? raw, _Ctx ctx) {
    final v = value(raw is List ? raw : const [], ctx);
    return identical(v, _missing) ? const [] : (v as List);
  }

  /// The sections, filled and repeated, those left with headings only left
  /// out.
  List<Map<String, Object?>> sections(Object? raw, _Ctx ctx) {
    final out = <Map<String, Object?>>[];
    void add(Map part, _Ctx at) {
      final cards = this.cards(part['cards'], at);
      if (!cards.any((c) => c is Map && c['type'] != 'heading')) return;
      final section = <String, Object?>{};
      for (final MapEntry(:key, :value) in _bare(part).entries) {
        if (key == 'cards') continue;
        final v = this.value(value, at);
        if (!identical(v, _missing)) section[key] = v;
      }
      section['cards'] = cards;
      out.add(section);
    }

    for (final part in (raw is List ? raw : const [])) {
      if (part is! Map) continue;
      if (!part.containsKey('for_each')) {
        add(part, ctx);
        continue;
      }
      final entities = source(part, ctx);
      if (part['by'] == 'area') {
        final areas = <String, List<TemplateEntity>>{};
        for (final e in entities) {
          (areas[e.area ?? _noArea] ??= []).add(e);
        }
        final names = areas.keys.toList()
          ..sort((a, b) {
            if (a == _noArea) return 1;
            if (b == _noArea) return -1;
            return a.toLowerCase().compareTo(b.toLowerCase());
          });
        for (final name in names) {
          add(part, _Ctx(area: name, group: areas[name]));
        }
      } else {
        for (final e in entities) {
          add(part, _Ctx(item: e));
        }
      }
    }
    return out;
  }
}

/// Takes cards away from each view of [doc] whose path is in [fitted]
/// until it fits on [screen] without scrolling: the last card of the
/// section reaching lowest, or that whole section once only its heading
/// and one card are left.
void _fit(Map<String, Object?> doc, Size screen, Set<String> fitted) {
  if (fitted.isEmpty) return;
  final m = DashboardMetrics.of(screenClassOf(screen));
  final parsed = NativeDashboard.fromJson(doc);
  final docks = layoutDocks(
    parsed.docks,
    screen,
    screenClassOf(screen),
    m,
    dashboard: parsed,
  );
  final room = docks.free;
  for (final raw in (doc['views'] as List).cast<Map<String, Object?>>()) {
    if (!fitted.contains(raw['path'])) continue;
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
