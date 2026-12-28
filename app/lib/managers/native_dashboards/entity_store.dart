import 'package:flutter/foundation.dart';

/// One reading from an entity's history: when, and the number it read.
typedef HistoryPoint = ({DateTime at, double value});

/// One entity's state as a native dashboard card reads it.
@immutable
class EntityState {
  const EntityState({
    required this.entityId,
    required this.state,
    this.attributes = const {},
    this.lastChanged,
    this.confirmed = true,
    this.ownName,
  });

  final String entityId;
  final String state;
  final Map<String, Object?> attributes;
  final DateTime? lastChanged;

  /// False for a state painted from the disk cache that Home Assistant has
  /// not confirmed since the app started.
  final bool confirmed;

  /// The entity's own name in Home Assistant's entity registry: "Power"
  /// for the entity whose `friendly_name` is "Freezer Power". Null for an
  /// entity with no name of its own, and until Home Assistant has said.
  final String? ownName;

  String get domain {
    final dot = entityId.indexOf('.');
    return dot < 0 ? entityId : entityId.substring(0, dot);
  }

  /// Whether the entity has no state to show. A text that never had one is
  /// `unknown` in Home Assistant and takes a text all the same. So does a
  /// select with none of its options picked, such as a WLED light's preset
  /// while the light is on no saved preset, which still takes a pick, and
  /// a scene that never ran, which still runs.
  bool get unavailable =>
      state == 'unavailable' ||
      (state == 'unknown' && !_usableUnknown.contains(domain));

  static const _usableUnknown = {
    'input_text',
    'text',
    'input_select',
    'select',
    'scene',
  };

  /// The option an input select or a select has picked, null while it has
  /// none: its state is then `unknown`, or `unavailable`.
  String? get pickedOption =>
      state == 'unknown' || state == 'unavailable' ? null : state;

  /// Home Assistant's full name for the entity, its device's name and its
  /// own together: "Freezer Power".
  String get friendlyName => switch (attributes['friendly_name']) {
    final String n when n.isNotEmpty => n,
    _ => entityId,
  };

  /// The entity's own name, for a dashboard with Short entity names on:
  /// "Power". An entity with none, as a device's main entity, goes by its
  /// [friendlyName], which is then its device's name.
  String get shortName => switch (ownName) {
    final String n when n.isNotEmpty => n,
    _ => friendlyName,
  };
  String? get icon => switch (attributes['icon']) {
    final String i when i.isNotEmpty => i,
    _ => null,
  };

  String? get deviceClass => switch (attributes['device_class']) {
    final String c when c.isNotEmpty => c,
    _ => null,
  };

  String? get unit => switch (attributes['unit_of_measurement']) {
    final String u => u,
    _ => null,
  };

  String? get entityPicture => switch (attributes['entity_picture']) {
    final String p when p.isNotEmpty => p,
    _ => null,
  };

  int? get supportedFeatures => switch (attributes['supported_features']) {
    final num n => n.toInt(),
    _ => null,
  };

  EntityState copyWith({
    String? state,
    Map<String, Object?>? attributes,
    DateTime? lastChanged,
    bool? confirmed,
  }) => EntityState(
    entityId: entityId,
    state: state ?? this.state,
    attributes: attributes ?? this.attributes,
    lastChanged: lastChanged ?? this.lastChanged,
    confirmed: confirmed ?? this.confirmed,
    ownName: ownName,
  );

  /// This state under another name of its own.
  EntityState named(String? name) => EntityState(
    entityId: entityId,
    state: state,
    attributes: attributes,
    lastChanged: lastChanged,
    confirmed: confirmed,
    ownName: name,
  );

  Map<String, Object?> toJson() => {
    's': state,
    'a': attributes,
    if (lastChanged != null) 'lc': lastChanged!.millisecondsSinceEpoch / 1000,
  };

  static EntityState? fromCompressed(
    String id,
    Object? raw, {
    bool confirmed = true,
    String? ownName,
  }) {
    if (raw is! Map || raw['s'] is! String) return null;
    return EntityState(
      entityId: id,
      state: raw['s'] as String,
      attributes: raw['a'] is Map
          ? Map.unmodifiable((raw['a'] as Map).cast<String, Object?>())
          : const {},
      lastChanged: _time(raw['lc']),
      confirmed: confirmed,
      ownName: ownName,
    );
  }
}

DateTime? _time(Object? seconds) => seconds is num
    ? DateTime.fromMillisecondsSinceEpoch((seconds * 1000).round())
    : null;

bool _sameAttrValue(Object? a, Object? b) {
  if (identical(a, b) || a == b) return true;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameAttrValue(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (!b.containsKey(e.key) || !_sameAttrValue(e.value, b[e.key])) {
        return false;
      }
    }
    return true;
  }
  return false;
}

/// Every entity a native dashboard shows, one listenable each, so a state
/// change rebuilds only the cards that read that entity.
class EntityStore {
  final _notifiers = <String, ValueNotifier<EntityState?>>{};

  /// When Home Assistant last wrote each entity, kept apart from its state
  /// so an update that changes nothing else redraws only what shows it.
  final _updated = <String, ValueNotifier<DateTime?>>{};

  /// Each entity's own name from Home Assistant's entity registry.
  final _names = <String, String>{};

  /// Takes the own names of the entities in [names], null for an entity
  /// that has none, and gives them to the states held.
  void applyNames(Map<String, String?> names) {
    for (final MapEntry(:key, :value) in names.entries) {
      if (value == null || value.isEmpty) {
        _names.remove(key);
      } else {
        _names[key] = value;
      }
      final current = this[key];
      if (current != null && current.ownName != _names[key]) {
        _set(key, current.named(_names[key]));
      }
    }
  }

  /// Every own name known, for the disk cache.
  Map<String, String> get names => Map.unmodifiable(_names);

  /// The listenable for [entityId], made on first ask.
  ValueListenable<EntityState?> watch(String entityId) =>
      _notifiers.putIfAbsent(entityId, () => ValueNotifier(null));

  /// The listenable for when Home Assistant last updated [entityId], its
  /// attributes included, so it moves while the state stays the same. Home
  /// Assistant updates every camera and image entity each five minutes for
  /// its access token.
  ValueListenable<DateTime?> watchUpdated(String entityId) =>
      _updatedOf(entityId);

  ValueNotifier<DateTime?> _updatedOf(String id) =>
      _updated.putIfAbsent(id, () => ValueNotifier(null));

  /// Takes the time of an update from a compressed state or a part of one.
  /// Home Assistant leaves `lu` out when it is the same as `lc`.
  void _setUpdated(String id, Object? raw) {
    if (raw is! Map) return;
    final at = _time(raw['lu']) ?? _time(raw['lc']);
    if (at != null) _updatedOf(id).value = at;
  }

  EntityState? operator [](String entityId) => _notifiers[entityId]?.value;

  Iterable<EntityState> get states =>
      _notifiers.values.map((n) => n.value).nonNulls;

  void _set(String id, EntityState? value) {
    final notifier = _notifiers.putIfAbsent(id, () => ValueNotifier(null));
    if (notifier.value != value) notifier.value = value;
  }

  /// Applies one `subscribe_entities` message: `a` adds or replaces whole
  /// states, `c` changes parts of them (`+` merges, `-` removes attribute
  /// keys) and `r` removes entities.
  void applyCompressed(Map event) {
    final added = event['a'];
    if (added is Map) {
      for (final MapEntry(:key, :value) in added.entries) {
        final state = EntityState.fromCompressed(
          '$key',
          value,
          ownName: _names['$key'],
        );
        if (state != null) {
          _setUpdated('$key', value);
          _set('$key', state);
        }
      }
    }
    final changed = event['c'];
    if (changed is Map) {
      for (final MapEntry(:key, :value) in changed.entries) {
        final id = '$key';
        final current = this[id];
        if (current == null || value is! Map) continue;
        var nextState = current.state;
        var nextAttrs = current.attributes;
        var nextLastChanged = current.lastChanged;
        Map<String, Object?>? mutableAttrs;
        final plus = value['+'];
        _setUpdated(id, plus);
        if (plus is Map) {
          if (plus['s'] is String) nextState = plus['s'] as String;
          if (plus['lc'] != null) {
            nextLastChanged = _time(plus['lc']) ?? nextLastChanged;
          }
          if (plus['a'] is Map) {
            for (final e in (plus['a'] as Map).entries) {
              final k = '${e.key}';
              final v = e.value;
              if (!nextAttrs.containsKey(k) || !_sameAttrValue(nextAttrs[k], v)) {
                (mutableAttrs ??= Map<String, Object?>.of(nextAttrs))[k] = v;
              }
            }
          }
        }
        final minus = value['-'];
        if (minus is Map && minus['a'] is List) {
          for (final k in minus['a'] as List) {
            final keyStr = '$k';
            if ((mutableAttrs ?? nextAttrs).containsKey(keyStr)) {
              (mutableAttrs ??= Map<String, Object?>.of(nextAttrs)).remove(
                keyStr,
              );
            }
          }
        }
        if (mutableAttrs != null) {
          nextAttrs = Map.unmodifiable(mutableAttrs);
        }
        if (current.confirmed &&
            nextState == current.state &&
            identical(nextAttrs, current.attributes) &&
            nextLastChanged == current.lastChanged) {
          continue;
        }
        _set(
          id,
          current.copyWith(
            state: nextState,
            attributes: nextAttrs,
            lastChanged: nextLastChanged,
            confirmed: true,
          ),
        );
      }
    }
    final removed = event['r'];
    if (removed is List) {
      for (final id in removed) {
        _updated['$id']?.value = null;
        _set('$id', null);
      }
    }
  }

  /// States painted from the disk cache before Home Assistant answers.
  /// A state the socket already confirmed is never replaced.
  void seed(Map<String, Object?> cached) {
    for (final MapEntry(:key, :value) in cached.entries) {
      if (this[key]?.confirmed ?? false) continue;
      final state = EntityState.fromCompressed(
        key,
        value,
        confirmed: false,
        ownName: _names[key],
      );
      if (state != null) {
        _setUpdated(key, value);
        _set(key, state);
      }
    }
  }

  /// What the disk cache keeps: the confirmed states of [ids].
  Map<String, Object?> snapshot(Iterable<String> ids) => {
    for (final id in ids)
      if (this[id] case final EntityState s when s.confirmed)
        id: {
          ...s.toJson(),
          if (_updated[id]?.value case final DateTime at
              when at != s.lastChanged)
            'lu': at.millisecondsSinceEpoch / 1000,
        },
  };

  void dispose() {
    for (final n in _notifiers.values) {
      n.dispose();
    }
    _notifiers.clear();
    for (final n in _updated.values) {
      n.dispose();
    }
    _updated.clear();
  }
}
