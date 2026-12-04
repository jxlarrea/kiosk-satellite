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
  });

  final String entityId;
  final String state;
  final Map<String, Object?> attributes;
  final DateTime? lastChanged;

  /// False for a state painted from the disk cache that Home Assistant has
  /// not confirmed since the app started.
  final bool confirmed;

  String get domain => entityId.split('.').first;
  bool get unavailable => state == 'unavailable' || state == 'unknown';
  String get friendlyName => switch (attributes['friendly_name']) {
    final String n when n.isNotEmpty => n,
    _ => entityId,
  };
  String? get icon => switch (attributes['icon']) {
    final String i when i.isNotEmpty => i,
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
    );
  }
}

DateTime? _time(Object? seconds) => seconds is num
    ? DateTime.fromMillisecondsSinceEpoch((seconds * 1000).round())
    : null;

/// Every entity a native dashboard shows, one listenable each, so a state
/// change rebuilds only the cards that read that entity.
class EntityStore {
  final _notifiers = <String, ValueNotifier<EntityState?>>{};

  /// The listenable for [entityId], made on first ask.
  ValueListenable<EntityState?> watch(String entityId) =>
      _notifiers.putIfAbsent(entityId, () => ValueNotifier(null));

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
        final state = EntityState.fromCompressed('$key', value);
        if (state != null) _set('$key', state);
      }
    }
    final changed = event['c'];
    if (changed is Map) {
      for (final MapEntry(:key, :value) in changed.entries) {
        final id = '$key';
        final current = this[id];
        if (current == null || value is! Map) continue;
        var next = current.copyWith(confirmed: true);
        final plus = value['+'];
        if (plus is Map) {
          final attrs = Map<String, Object?>.of(next.attributes);
          if (plus['a'] is Map) {
            attrs.addAll((plus['a'] as Map).cast<String, Object?>());
          }
          next = next.copyWith(
            state: plus['s'] is String ? plus['s'] as String : null,
            attributes: attrs,
            lastChanged: _time(plus['lc']),
          );
        }
        final minus = value['-'];
        if (minus is Map && minus['a'] is List) {
          final attrs = Map<String, Object?>.of(next.attributes)
            ..removeWhere((k, _) => (minus['a'] as List).contains(k));
          next = next.copyWith(attributes: attrs);
        }
        _set(id, next);
      }
    }
    final removed = event['r'];
    if (removed is List) {
      for (final id in removed) {
        _set('$id', null);
      }
    }
  }

  /// States painted from the disk cache before Home Assistant answers.
  /// A state the socket already confirmed is never replaced.
  void seed(Map<String, Object?> cached) {
    for (final MapEntry(:key, :value) in cached.entries) {
      if (this[key]?.confirmed ?? false) continue;
      final state = EntityState.fromCompressed(key, value, confirmed: false);
      if (state != null) _set(key, state);
    }
  }

  /// What the disk cache keeps: the confirmed states of [ids].
  Map<String, Object?> snapshot(Iterable<String> ids) => {
    for (final id in ids)
      if (this[id] case final EntityState s when s.confirmed) id: s.toJson(),
  };

  void dispose() {
    for (final n in _notifiers.values) {
      n.dispose();
    }
    _notifiers.clear();
  }
}
