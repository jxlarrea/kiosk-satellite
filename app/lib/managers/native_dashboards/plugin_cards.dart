import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Whether [type] is a card a plugin brings: `plugin:<plugin id>/<key>`.
bool isPluginCardType(String type) => type.startsWith('plugin:');

/// One setting of a plugin card, as its manifest describes it: what the
/// card editors draw for it and the value it stores under [key] on the
/// card.
@immutable
class PluginCardSetting {
  const PluginCardSetting({
    required this.key,
    required this.type,
    required this.name,
    this.group,
    this.defaultValue,
    this.placeholder,
    this.options = const [],
    this.domains,
    this.min,
    this.max,
    this.step = 1,
    this.list,
  });

  final String key;

  /// `text`, `number`, `switch`, `entity`, `entities`, `select`, `color`,
  /// `icon`, `template` or `list`.
  final String type;
  final String name;

  /// The title of the group of the card's settings it is in, or null for
  /// the one named after the card.
  final String? group;
  final Object? defaultValue;
  final String? placeholder;

  /// A select's choices, by value and label.
  final List<(String, String)> options;

  /// The entity domains an entity setting offers.
  final List<String>? domains;
  final int? min;
  final int? max;
  final int step;

  /// A `list` setting as the list editors take it, the same as a plugin's
  /// own list setting: its `fields`, `row`, `addTitle`, `maxItems`,
  /// `minItems` and `duplicate`, with the setting's name as its `title`.
  final Map<String, Object?>? list;

  /// [rows] as a `list` setting keeps them on the card: maps holding only
  /// its fields' keys, no more of them than `maxItems`. Null when empty.
  List<Map<String, Object?>>? cleanRows(Object? rows) {
    final spec = list;
    if (spec == null || rows is! List) return null;
    final keys = {
      for (final f in (spec['fields'] as List? ?? const []))
        if (f is Map) '${f['key']}',
    };
    final most = spec['maxItems'] is int ? spec['maxItems'] as int : 32;
    final out = [
      for (final row in rows.whereType<Map>().take(most))
        {
          for (final e in row.entries)
            if (keys.contains(e.key)) '${e.key}': e.value,
        },
    ];
    return out.isEmpty ? null : out;
  }

  static PluginCardSetting? fromJson(Object? json) {
    if (json is! Map) return null;
    final key = json['key'], type = json['type'], name = json['name'];
    if (key is! String || type is! String || name is! String) return null;
    int? whole(Object? v) => v is int ? v : null;
    return PluginCardSetting(
      key: key,
      type: type,
      name: name,
      group: switch (json['group']) {
        final String g when g.trim().isNotEmpty => g.trim(),
        _ => null,
      },
      defaultValue: json['default'],
      placeholder: json['placeholder'] as String?,
      options: [
        for (final o in (json['options'] as List? ?? const []))
          if (o is Map && o['value'] is String && o['label'] is String)
            (o['value'] as String, o['label'] as String),
      ],
      domains: (json['domains'] as List?)?.whereType<String>().toList(),
      min: whole(json['min']),
      max: whole(json['max']),
      step: whole(json['step']) ?? 1,
      list: type == 'list' && json['fields'] is List
          ? {
              'key': key,
              'type': 'list',
              'title': name,
              for (final k in const [
                'fields',
                'row',
                'addTitle',
                'maxItems',
                'minItems',
                'duplicate',
              ])
                if (json[k] != null) k: json[k],
            }
          : null,
    );
  }
}

/// A card a plugin brings: its name and description for the Add card
/// picker, the template the app draws it from and its settings.
@immutable
class PluginCard {
  const PluginCard({
    required this.type,
    required this.name,
    required this.template,
    this.description = '',
    this.icon,
    this.group = 'information',
    this.columns,
    this.rows,
    this.autoRows = false,
    this.settings = const [],
    this.asset,
    this.popup,
  });

  /// `plugin:<plugin id>/<key>`, the card's `type` on a dashboard.
  final String type;
  final String name;
  final String description;

  /// An `mdi:` icon for the picker.
  final String? icon;

  /// `controls`, `information` or `layout`: where the picker lists it.
  final String group;
  final Map<String, Object?> template;

  /// Its size on a section's 12 column grid when added.
  final int? columns;
  final int? rows;

  /// Its manifest sets `rows` to `auto`: the card is as tall as what its
  /// template draws, unless a dashboard gives it rows.
  final bool autoRows;
  final List<PluginCardSetting> settings;

  /// The registry key of an image under the plugin's assets.
  final String Function(String name)? asset;

  /// The card's own popup, opened by the `popup` action: a second template
  /// drawn in a sheet with the card's settings. Null when it brings none.
  final PluginCardPopup? popup;

  /// The card's settings with each one it leaves out at its default.
  Map<String, Object?> withDefaults(Map<String, Object?> config) => {
    for (final s in settings)
      if (s.defaultValue != null) s.key: s.defaultValue,
    ...config,
  };

  /// What the card's plugin reads of a card a dashboard keeps as [config]:
  /// the settings its manifest names, as its template reads them, without
  /// what belongs to the dashboard, such as the card's size and actions.
  Map<String, Object?> ownSettings(Map<String, Object?> config) {
    final all = withDefaults(config);
    return {
      for (final s in settings)
        if (all[s.key] != null) s.key: all[s.key],
    };
  }

  /// What the remote editor's picker shows for it.
  Map<String, Object?> toJson() => {
    'type': type,
    'name': name,
    'description': description,
    'icon': ?icon,
    'group': group,
  };

  /// [json], an entry of a plugin's `dashboard.cards`, with its [template]
  /// read. Null when it is not a card.
  static PluginCard? fromManifest(
    String pluginId,
    Object? json,
    Map<String, Object?> template, {
    String Function(String name)? asset,
    Map<String, Object?>? popupTemplate,
  }) {
    if (json is! Map || json['key'] is! String || json['name'] is! String) {
      return null;
    }
    final size = json['size'];
    int? part(String key) =>
        size is Map && size[key] is int ? size[key] as int : null;
    return PluginCard(
      type: 'plugin:$pluginId/${json['key']}',
      name: json['name'] as String,
      description: json['description'] as String? ?? '',
      icon: json['icon'] as String?,
      group: switch (json['group']) {
        final String g when const {'controls', 'layout'}.contains(g) => g,
        _ => 'information',
      },
      template: template,
      columns: part('columns'),
      rows: part('rows'),
      autoRows: size is Map && size['rows'] == 'auto',
      settings: [
        for (final s in (json['settings'] as List? ?? const []))
          ?PluginCardSetting.fromJson(s),
      ],
      asset: asset,
      popup: popupTemplate == null
          ? null
          : PluginCardPopup(
              template: popupTemplate,
              name: switch (json['popup']) {
                {'name': final String n} when n.trim().isNotEmpty => n,
                _ => json['name'] as String,
              },
              icon: switch (json['popup']) {
                {'icon': final String i} => i,
                _ => json['icon'] as String?,
              },
            ),
    );
  }
}

/// A plugin card's own popup: what its sheet draws and what its header
/// says.
@immutable
class PluginCardPopup {
  const PluginCardPopup({
    required this.template,
    required this.name,
    this.icon,
  });

  final Map<String, Object?> template;
  final String name;
  final String? icon;
}

/// The key a card carries while it is drawn in its plugin's popup, set by
/// the app alone: no setting can be named so.
const pluginPopupKey = '#popup';

/// The key of what the `popup` action that opened a card's popup gave it in
/// its `let`: plain values its popup template reads by name. Set by the app
/// alone and gone once the popup closes.
const pluginPopupLetKey = '#let';

/// The cards the enabled plugins bring, by their type.
class PluginCardRegistry extends ChangeNotifier {
  final _cards = <String, PluginCard>{};

  PluginCard? operator [](String type) => _cards[type];

  Iterable<PluginCard> get all => _cards.values;

  /// Replaces every plugin card with [cards].
  void replaceAll(Map<String, PluginCard> cards) {
    if (cards.isEmpty && _cards.isEmpty) return;
    _cards
      ..clear()
      ..addAll(cards);
    notifyListeners();
  }
}

/// The cards plugins bring.
final dashboardPluginCards = PluginCardRegistry();

/// The data each plugin publishes for its cards and skins, read in their
/// templates as `data`, by plugin id.
class PluginCardData {
  final _byPlugin = <String, ValueNotifier<Map<String, Object?>>>{};

  /// The data plugin [id] publishes, empty until it publishes some.
  ValueListenable<Map<String, Object?>> of(String id) =>
      _byPlugin[id] ??= ValueNotifier(const {});

  /// Sets what plugin [id] publishes now, or none when its session ends.
  void set(String id, Map<String, Object?> data) {
    final notifier = _byPlugin[id];
    if (notifier == null && data.isEmpty) return;
    (notifier ?? (_byPlugin[id] = ValueNotifier(const {}))).value =
        Map.unmodifiable(data);
  }
}

/// What plugins publish for their cards.
final pluginCardData = PluginCardData();

/// Where each plugin card type is on this kiosk, for plugins that pause
/// what feeds their cards while none shows: how many are on its native
/// dashboards (`placed`) and how many are on screen (`shown`), a card on a
/// view kept built out of sight, under the screensaver or in the
/// background left out.
class PluginCardPresence with WidgetsBindingObserver {
  PluginCardPresence() {
    final binding = WidgetsFlutterBinding.ensureInitialized();
    binding.addObserver(this);
    final state = binding.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
  }

  /// Each type's counts, the types with none left out.
  ValueListenable<Map<String, ({int placed, int shown})>> get state => _state;
  final _state = ValueNotifier<Map<String, ({int placed, int shown})>>(
    const {},
  );

  /// The plugin cards on the stored dashboards by type, each as its
  /// dashboard keeps it, for plugins that read what their cards are set
  /// to. Changes when a card is added, removed or set to something else.
  ValueListenable<Map<String, List<Map<String, Object?>>>> get cards => _cards;
  final _cards = ValueNotifier<Map<String, List<Map<String, Object?>>>>(
    const {},
  );
  String _cardsSig = '{}';

  var _placed = <String, int>{};
  final _showing = <Object, String>{};
  bool _foreground = true;

  /// The plugin cards on the stored dashboards, by type.
  void setCards(Map<String, List<Map<String, Object?>>> cards) {
    final sig = jsonEncode(cards);
    if (sig != _cardsSig) {
      _cardsSig = sig;
      _cards.value = Map.unmodifiable(cards);
    }
    final placed = {
      for (final e in cards.entries)
        if (e.value.isNotEmpty) e.key: e.value.length,
    };
    if (mapEquals(placed, _placed)) return;
    _placed = placed;
    _publish();
  }

  /// [holder], a card of [type], is on screen, or not.
  void shown(Object holder, String type, bool on) {
    final was = _showing[holder];
    if (on ? was == type : was == null) return;
    if (on) {
      _showing[holder] = type;
    } else {
      _showing.remove(holder);
    }
    _publish();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    _publish();
  }

  void _publish() {
    final shown = <String, int>{};
    if (_foreground) {
      for (final type in _showing.values) {
        shown[type] = (shown[type] ?? 0) + 1;
      }
    }
    final next = {
      for (final type in {..._placed.keys, ...shown.keys})
        type: (placed: _placed[type] ?? 0, shown: shown[type] ?? 0),
    };
    if (mapEquals(next, _state.value)) return;
    _state.value = Map.unmodifiable(next);
  }

  /// The plugin cards [doc], a dashboard's document, holds, by type: in
  /// its views, sections, docks and the cards cards hold.
  static void collect(
    Object? doc,
    Map<String, List<Map<String, Object?>>> into,
  ) {
    if (doc is Map) {
      final type = doc['type'];
      if (type is String && isPluginCardType(type)) {
        (into[type] ??= []).add(doc.cast<String, Object?>());
      }
      for (final v in doc.values) {
        collect(v, into);
      }
    } else if (doc is List) {
      for (final v in doc) {
        collect(v, into);
      }
    }
  }
}

/// Where the plugin cards are on this kiosk.
final pluginCardPresence = PluginCardPresence();

/// The plugin a card type or skin id names: `plugin:<id>/<key>`.
String? pluginOf(String type) {
  if (!type.startsWith('plugin:')) return null;
  final slash = type.indexOf('/');
  return slash < 0 ? null : type.substring(7, slash);
}

/// The renderers each plugin publishes for texture cards, by plugin id:
/// a `texture` block shows its surface while its renderer is published.
final pluginCardRenderers = ValueNotifier<Map<String, Set<String>>>(const {});

/// Sets the renderers plugin [id] publishes now, none when it stops.
void setPluginCardRenderers(String id, Iterable<String> keys) {
  final next = keys.toSet();
  final now = pluginCardRenderers.value;
  if (setEquals(now[id] ?? const {}, next)) return;
  pluginCardRenderers.value = {...now}
    ..remove(id)
    ..addAll(next.isEmpty ? const {} : {id: next});
}

/// The plugin side of texture cards: a surface for each card, which a
/// plugin's renderer draws into on Android.
abstract class CardTextureHost {
  /// A texture for renderer [key] of plugin [plugin], [width] by [height]
  /// pixels, or null when the plugin cannot show one.
  Future<int?> create(
    String plugin,
    String key,
    int width,
    int height,
    double density,
    Map<String, Object?> args,
  );
  void resize(int texture, int width, int height);
  void args(int texture, Map<String, Object?> args);
  void visible(int texture, bool visible);
  void touch(int texture, int action, double x, double y);
  void dispose(int texture);
}

/// Where texture cards get their surfaces, set by the plugins manager.
CardTextureHost? cardTextureHost;

/// A dashboard a plugin offers to start from: a template filled with the
/// person's entities, see `fillDashboardTemplate`.
@immutable
class PluginDashboardTemplate {
  const PluginDashboardTemplate({
    required this.id,
    required this.name,
    required this.template,
    this.description = '',
    this.preview,
    this.skin,
    this.plugin = '',
  });

  /// `plugin:<plugin id>/<key>`.
  final String id;

  /// The name of the plugin that offers it.
  final String plugin;
  final String name;
  final String description;
  final Map<String, Object?> template;

  /// A picture of the dashboard, as the plugin's file has it.
  final Uint8List? preview;

  /// The Skin setting's value for the plugin's skin the template is made
  /// for, `plugin:<plugin id>/<skin key>`, or null.
  final String? skin;
}

/// The templates the enabled plugins offer, by id.
final pluginDashboardTemplates =
    ValueNotifier<Map<String, PluginDashboardTemplate>>(const {});
