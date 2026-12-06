import 'package:flutter/foundation.dart';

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
    this.defaultValue,
    this.placeholder,
    this.options = const [],
    this.domains,
    this.min,
    this.max,
    this.step = 1,
  });

  final String key;

  /// `text`, `number`, `switch`, `entity`, `entities`, `select`, `color`,
  /// `icon` or `template`.
  final String type;
  final String name;
  final Object? defaultValue;
  final String? placeholder;

  /// A select's choices, by value and label.
  final List<(String, String)> options;

  /// The entity domains an entity setting offers.
  final List<String>? domains;
  final int? min;
  final int? max;
  final int step;

  static PluginCardSetting? fromJson(Object? json) {
    if (json is! Map) return null;
    final key = json['key'], type = json['type'], name = json['name'];
    if (key is! String || type is! String || name is! String) return null;
    int? whole(Object? v) => v is int ? v : null;
    return PluginCardSetting(
      key: key,
      type: type,
      name: name,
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
    this.settings = const [],
    this.asset,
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
  final List<PluginCardSetting> settings;

  /// The registry key of an image under the plugin's assets.
  final String Function(String name)? asset;

  /// The card's settings with each one it leaves out at its default.
  Map<String, Object?> withDefaults(Map<String, Object?> config) => {
    for (final s in settings)
      if (s.defaultValue != null) s.key: s.defaultValue,
    ...config,
  };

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
      settings: [
        for (final s in (json['settings'] as List? ?? const []))
          ?PluginCardSetting.fromJson(s),
      ],
      asset: asset,
    );
  }
}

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
