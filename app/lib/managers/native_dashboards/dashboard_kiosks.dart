/// Per kiosk entities: a card on a dashboard the fleet shares can show a
/// different entity on each kiosk, picked with the Per kiosk switch beside
/// an Entity setting.
///
/// The picks stand beside the entity they replace, in `kiosk_entities` of
/// the card or of the entry of its list, by the setting's key and then by
/// the kiosk's fleet id:
///
/// ```yaml
/// type: tile
/// entity: sensor.kitchen_temperature
/// kiosk_entities:
///   entity:
///     3f2a9c: sensor.bedroom_temperature
///     others: false
/// ```
///
/// `entity` is what every kiosk with no pick of its own shows. `others:
/// false` says those kiosks show nothing, and `entity` then only stands in
/// for the picks where one entity is needed, such as for the features the
/// card's settings offer. An app from before this shows `entity`.
///
/// The document keeps every kiosk's pick. Only a parsed card is resolved
/// for one kiosk ([cardForKiosk]), so saving a dashboard never writes one
/// kiosk's entity over the others'.
library;

/// The key of a card, or of an entry of its list, that holds the picks.
const kioskEntitiesKey = 'kiosk_entities';

/// The key among the picks that says the kiosks with none show nothing.
const kioskOthersKey = 'others';

/// The fleet id of this kiosk, which cards are read for unless they are
/// read for another. Set by the native dashboards manager.
String dashboardKioskId = '';

/// The condition of a card hidden on the kiosk it is read for: no kiosk
/// meets it. The editor shows such a card dimmed, as any hidden one.
const _hidden = <String, Object?>{
  'condition': 'this_kiosk',
  'kiosks': <Object?>[],
};

/// The picks of [part] for its setting [key], and the entity the kiosks
/// with none show, null when they show nothing. Null when the setting has
/// one entity for every kiosk. An empty pick is the choice that stands for
/// no entity, such as This kiosk's player.
({Map<String, String> picks, String? others})? kioskEntitiesOf(
  Map<String, Object?> part,
  String key,
) {
  final all = part[kioskEntitiesKey];
  final own = all is Map ? all[key] : null;
  if (own is! Map) return null;
  final entity = part[key];
  return (
    picks: {
      for (final MapEntry(key: id, :value) in own.entries)
        if (id != kioskOthersKey && value is String) '$id': value,
    },
    others: own[kioskOthersKey] == false || entity is! String || entity.isEmpty
        ? null
        : entity,
  );
}

/// The entity that stands in the setting itself while the kiosks have
/// [picks]: [others], what the kiosks with none show, else [current] while
/// a kiosk still shows it, else the first pick.
String? standingEntity(
  Map<String, String> picks,
  String? others,
  String? current,
) {
  if (others != null && others.isNotEmpty) return others;
  final shown = picks.values.where((id) => id.isNotEmpty);
  return shown.contains(current) ? current : shown.firstOrNull;
}

/// [part], whose setting [key] already holds its [standingEntity], with
/// [picks] for it, or with one entity for every kiosk when [picks] is
/// null. [others] says whether the kiosks with no pick show that entity.
Map<String, Object?> withKioskEntities(
  Map<String, Object?> part,
  String key,
  Map<String, String>? picks, {
  bool others = true,
}) {
  final all = {
    if (part[kioskEntitiesKey] case final Map m) ...m.cast<String, Object?>(),
  }..remove(key);
  if (picks != null) {
    all[key] = {...picks, if (!others) kioskOthersKey: false};
  }
  final next = {...part}..remove(kioskEntitiesKey);
  if (all.isNotEmpty) next[kioskEntitiesKey] = all;
  return next;
}

/// What the Per kiosk switch and its rows give a setting: every kiosk's
/// pick by fleet id, or null [picks] to turn the switch off and leave
/// [others] as the one entity. [others] is what the kiosks with no pick
/// show, null for nothing.
class KioskPick {
  const KioskPick(this.picks, this.others);

  final Map<String, String>? picks;
  final String? others;

  /// The pick in [value] as the kiosk's own editor gives it, or as the
  /// remote admin sends it. Null for a plain entity.
  static KioskPick? of(Object? value) {
    if (value is KioskPick) return value;
    if (value is! Map || !value.containsKey('picks')) return null;
    final picks = value['picks'], others = value['others'];
    return KioskPick(
      picks is Map
          ? {
              for (final e in picks.entries)
                if (e.value case final String id) '${e.key}': id,
            }
          : null,
      others is String && others.isNotEmpty ? others : null,
    );
  }

  /// [part] with this pick for its setting [key]. [set] gives the part
  /// with another entity. [pinned] for a setting whose empty value is a
  /// choice of its own, which the other kiosks then show.
  Map<String, Object?> applyTo(
    Map<String, Object?> part,
    String key, {
    required Map<String, Object?> Function(String? entity) set,
    bool pinned = false,
  }) {
    final picks = this.picks;
    if (picks == null) return withKioskEntities(set(others), key, null);
    final current = part[key];
    final next = set(
      pinned
          ? others
          : standingEntity(picks, others, current is String ? current : null),
    );
    final stands = next[key];
    return withKioskEntities(
      next,
      key,
      picks,
      others: pinned || others != null || stands is! String || stands.isEmpty,
    );
  }
}

/// [entry] of a card's list with [value], an entity or a [KioskPick], as
/// its entity. An entry is its entity: with none it keeps the one it had.
Map<String, Object?> withEntryEntity(
  Map<String, Object?> entry,
  Object? value,
) {
  Map<String, Object?> set(String? id) =>
      id == null || id.isEmpty ? entry : {...entry, 'entity': id};
  final pick = KioskPick.of(value);
  return pick == null
      ? set(value is String ? value : null)
      : pick.applyTo(entry, 'entity', set: set);
}

/// The one entity a setting goes back to when Per kiosk is turned off:
/// what the other kiosks show, else what [kiosk] shows, else the first
/// pick.
String? sharedEntity(Map<String, String> picks, String? others, String kiosk) =>
    [
      others,
      picks[kiosk],
      ...picks.values,
    ].whereType<String>().where((id) => id.isNotEmpty).firstOrNull;

/// The entity an entry of a card's list shows on [kiosk], for the editors
/// to name it by: its pick, else the other kiosks', else the first pick.
String entryEntity(Map<String, Object?> entry, String kiosk) {
  final own = kioskEntitiesOf(entry, 'entity');
  final entity = entry['entity'];
  final shared = entity is String ? entity : '';
  if (own == null) return shared;
  final mine = own.picks[kiosk];
  if (mine != null && mine.isNotEmpty) return mine;
  return own.others ?? own.picks.values.firstOrNull ?? shared;
}

/// Whether [card] is hidden on a kiosk its Entity gives nothing for. A
/// popup, a picture, a kiosk camera and a Pill card that is only a name
/// draw without one.
bool hidesWithoutEntity(Map<String, Object?> card) => switch (card['type']) {
  'popup' || 'picture' || 'mini-media-player' => false,
  'pill' => card['button_type'] != 'name',
  'picture-entity' => card['camera'] is! String,
  _ => true,
};

/// [card] as [kiosk] draws it, this kiosk unless another is named: each
/// entity picked per kiosk is that kiosk's, an entry of a list with none
/// for it is left out and a card with none for it is hidden. The same map
/// when nothing in it is per kiosk.
Map<String, Object?> cardForKiosk(Map<String, Object?> card, [String? kiosk]) =>
    _hasPicks(card) ? _card(card, kiosk ?? dashboardKioskId) : card;

bool _hasPicks(Object? node) => switch (node) {
  final Map m => m.containsKey(kioskEntitiesKey) || m.values.any(_hasPicks),
  final List l => l.any(_hasPicks),
  _ => false,
};

Map<String, Object?> _card(Map<String, Object?> card, String kiosk) {
  final (part: out, :unset) = _part(card, kiosk);
  // Badges stay in their places: each has conditions of its own.
  final badges = card['type'] == 'badges';
  var emptied = false;
  for (final MapEntry(:key, :value) in card.entries) {
    if (value is! List || !_hasPicks(value)) continue;
    if (key == 'cards') {
      out[key] = [
        for (final c in value)
          if (c is Map) _card(c.cast<String, Object?>(), kiosk) else c,
      ];
      continue;
    }
    final rows = <Object?>[];
    var shown = 0;
    for (final row in value) {
      if (row is! Map) {
        rows.add(row);
        shown++;
        continue;
      }
      final (part: own, unset: none) = _part(
        row.cast<String, Object?>(),
        kiosk,
      );
      if (!none.contains('entity')) {
        rows.add(own);
        shown++;
      } else if (badges) {
        rows.add(_hide(own));
      }
    }
    out[key] = rows;
    // A card that is only its list has nothing left to show. A heading
    // still has its text.
    if (key == 'entities' &&
        shown == 0 &&
        card['entity'] == null &&
        card['type'] != 'heading') {
      emptied = true;
    }
  }
  if (!unset.contains('entity')) return emptied ? _hide(out) : out;
  // The entity stays, so the editor draws the hidden card with it.
  return hidesWithoutEntity(card) ? _hide(out) : (out..remove('entity'));
}

Map<String, Object?> _hide(Map<String, Object?> part) => {
  ...part,
  'visibility': [if (part['visibility'] case final List own) ...own, _hidden],
};

/// [part] with [kiosk]'s entities, and the keys [kiosk] has none for:
/// those are gone from it, all but `entity`, which is the caller's to
/// drop. Lists of the part are left as they are.
({Map<String, Object?> part, Set<String> unset}) _part(
  Map<String, Object?> part,
  String kiosk,
) {
  final out = <String, Object?>{
    for (final MapEntry(:key, :value) in part.entries)
      if (key != kioskEntitiesKey)
        key: value is Map && _hasPicks(value) ? _nested(value, kiosk) : value,
  };
  final unset = <String>{};
  final all = part[kioskEntitiesKey];
  if (all is! Map) return (part: out, unset: unset);
  for (final key in all.keys.whereType<String>()) {
    final own = kioskEntitiesOf(part, key);
    if (own == null) continue;
    final pick = own.picks[kiosk];
    if (pick != null) {
      if (pick.isEmpty) {
        out.remove(key);
      } else {
        out[key] = pick;
      }
    } else if (own.others == null) {
      unset.add(key);
      if (key != 'entity') out.remove(key);
    }
  }
  return (part: out, unset: unset);
}

/// A part inside a card, such as the solar of an Energy flow card.
Map<String, Object?> _nested(Map value, String kiosk) {
  final (:part, :unset) = _part(value.cast<String, Object?>(), kiosk);
  return unset.contains('entity') ? (part..remove('entity')) : part;
}

/// The entity of each of [kiosks] that is to it what [entityId] is to its
/// own kiosk, by fleet id, from Home Assistant's device and entity
/// registries. Kiosk Satellite's ESPHome entities have a unique ID of the
/// kiosk's address and then the same words on every kiosk, such as
/// `/0/sensor/Battery`. Empty for an entity of no kiosk.
Map<String, String> kioskOwnEntities(
  String entityId, {
  required Object? devices,
  required Object? entities,
  required List<({String id, String name, List<String> addresses, int port})>
  kiosks,
}) {
  if (devices is! List || entities is! List) return const {};
  final own = entities.whereType<Map>().where(
    (e) => e['platform'] == 'esphome' && e['disabled_by'] == null,
  );
  final asked = own.where((e) => e['entity_id'] == entityId).firstOrNull;
  final what = _afterAddress(asked?['unique_id']);
  if (asked == null || what == null) return const {};

  // Each kiosk's device: the one Home Assistant opens at its address, else
  // the only one with its name.
  final found = <String, Object?>{};
  final all = devices
      .whereType<Map>()
      .where((d) => '${d['manufacturer']}'.toLowerCase() == 'kiosk_satellite')
      .toList();
  for (final kiosk in kiosks) {
    final at = all.where((d) {
      final url = Uri.tryParse('${d['configuration_url'] ?? ''}');
      return url != null &&
          kiosk.addresses.contains(url.host) &&
          (!url.hasPort || url.port == kiosk.port);
    }).toList();
    final named = all.where((d) => d['name'] == kiosk.name).toList();
    final device = at.length == 1
        ? at.single
        : named.length == 1
        ? named.single
        : null;
    if (device != null) found[kiosk.id] = device['id'];
  }
  if (!found.containsValue(asked['device_id'])) return const {};
  return {
    for (final MapEntry(key: id, value: device) in found.entries)
      id:
          ?own
                  .where(
                    (e) =>
                        e['device_id'] == device &&
                        _afterAddress(e['unique_id']) == what,
                  )
                  .firstOrNull?['entity_id']
              as String?,
  };
}

final _address = RegExp(r'^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}(?=.)');

/// What a unique ID says past the address of its device.
String? _afterAddress(Object? uniqueId) {
  if (uniqueId is! String) return null;
  final address = _address.stringMatch(uniqueId);
  return address == null ? null : uniqueId.substring(address.length);
}
