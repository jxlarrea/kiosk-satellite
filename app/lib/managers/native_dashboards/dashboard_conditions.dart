import 'entity_store.dart';

/// What visibility conditions read besides Home Assistant's states: the
/// screen, the clock and what the kiosk itself knows.
class VisibilityInputs {
  const VisibilityInputs({
    required this.state,
    required this.width,
    required this.now,
    this.peopleAtKiosk = const {},
    this.activeUserId = 'guest',
    this.activeRoleId = 'guest',
    this.kioskId = '',
    this.kioskStates = const {},
    this.subject,
  });

  /// An entity's state, or null when Home Assistant has not given it.
  final EntityState? Function(String id) state;

  /// The dashboard's width in logical pixels, for `screen`.
  final double width;
  final DateTime now;

  /// The Ground Control people at the kiosk now, by id.
  final Set<String> peopleAtKiosk;

  /// Currently active Kiosk Satellite user id (`guest` when unauthenticated).
  final String activeUserId;

  /// Effective role id of the currently active Kiosk Satellite user.
  final String activeRoleId;

  /// This kiosk's fleet id.
  final String kioskId;

  /// What the kiosk is doing, of [kioskStateKinds].
  final Set<String> kioskStates;

  /// The entity a `state` or `numeric_state` condition that names none is
  /// about, as a card's color rules are about the card's own entity. Null
  /// for visibility conditions, which always name theirs.
  final String? subject;

  /// These inputs for conditions about [entity] where they name none. With
  /// no entity such a condition reads a state nobody has.
  VisibilityInputs about(String? entity) => VisibilityInputs(
    state: state,
    width: width,
    now: now,
    peopleAtKiosk: peopleAtKiosk,
    activeUserId: activeUserId,
    activeRoleId: activeRoleId,
    kioskId: kioskId,
    kioskStates: kioskStates,
    subject: entity ?? '',
  );
}

/// What Preview as in the edit bar puts in place of the kiosk's own
/// inputs, to see what the conditions show for someone else, another time
/// or another kiosk. A null field keeps the kiosk's own.
class VisibilityPreview {
  const VisibilityPreview({
    this.people,
    this.activeUser,
    this.activeRole,
    this.time,
    this.screen,
    this.kiosk,
    this.states,
  });

  final Set<String>? people;
  final String? activeUser;
  final String? activeRole;
  final DateTime? time;

  /// One of [screenBreakpoints]' keys.
  final String? screen;
  final String? kiosk;
  final Set<String>? states;

  bool get isEmpty =>
      people == null &&
      activeUser == null &&
      activeRole == null &&
      time == null &&
      screen == null &&
      kiosk == null &&
      states == null;

  /// A width inside each of Home Assistant's screen sizes.
  static const screenWidths = {
    'mobile': 400.0,
    'tablet': 900.0,
    'desktop': 1100.0,
    'wide': 1400.0,
  };

  VisibilityInputs apply(VisibilityInputs i) => VisibilityInputs(
    state: i.state,
    width: screenWidths[screen] ?? i.width,
    now: time ?? i.now,
    peopleAtKiosk: people ?? i.peopleAtKiosk,
    activeUserId: activeUser ?? i.activeUserId,
    activeRoleId: activeRole ?? i.activeRoleId,
    kioskId: kiosk ?? i.kioskId,
    kioskStates: states ?? i.kioskStates,
    subject: i.subject,
  );
}

/// The condition types, Home Assistant's first and then the kiosk's own.
const visibilityConditionTypes = [
  'state',
  'numeric_state',
  'screen',
  'time',
  'person_at_kiosk',
  'active_user',
  'active_role',
  'this_kiosk',
  'kiosk_state',
  'and',
  'or',
];

/// What `kiosk_state` can ask about.
const kioskStateKinds = [
  'timer_running',
  'timer_paused',
  'timer_ringing',
  'alarm_ringing',
  'ha_unreachable',
];

/// Home Assistant's screen sizes for `screen`, as its visibility editor
/// writes them into `media_query`.
const screenBreakpoints = {
  'mobile': '(max-width: 767px)',
  'tablet': '(min-width: 768px) and (max-width: 1023px)',
  'desktop': '(min-width: 1024px) and (max-width: 1279px)',
  'wide': '(min-width: 1280px)',
};

/// The days of `time`'s `weekday`, as Home Assistant names them.
const weekdayKeys = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

/// Whether a part with the `visibility` list [conditions] shows: when
/// every condition in it is met, as Home Assistant's. No list, or an empty
/// one, always shows.
bool visibilityMet(Object? conditions, VisibilityInputs inputs) {
  if (conditions is! List) return true;
  for (final c in conditions) {
    if (c is Map && !conditionMet(c.cast<String, Object?>(), inputs)) {
      return false;
    }
  }
  return true;
}

/// Whether one condition is met. A condition of a type this app does not
/// know, such as Home Assistant's `user`, is met, so the part still shows.
bool conditionMet(Map<String, Object?> c, VisibilityInputs inputs) {
  switch (c['condition']) {
    case 'state':
      final id = _entityOf(c, inputs.subject);
      if (id == null) return true;
      final state = inputs.state(id)?.state;
      if (c.containsKey('state')) return _matches(state, c['state']);
      if (c.containsKey('state_not')) return !_matches(state, c['state_not']);
      return true;
    case 'numeric_state':
      final id = _entityOf(c, inputs.subject);
      if (id == null) return true;
      final s = inputs.state(id);
      final value = double.tryParse(s?.state ?? '');
      if (value == null) return false;
      final above = _number(c['above'], inputs);
      final below = _number(c['below'], inputs);
      if (c['above'] != null && (above == null || value <= above)) {
        return false;
      }
      if (c['below'] != null && (below == null || value >= below)) {
        return false;
      }
      return true;
    case 'screen':
      final query = c['media_query'];
      return query is! String || mediaQueryMet(query, inputs.width);
    case 'time':
      return _timeMet(c, inputs.now);
    case 'person_at_kiosk':
      final people = _strings(c['people']);
      return people.isEmpty
          ? inputs.peopleAtKiosk.isNotEmpty
          : people.any(inputs.peopleAtKiosk.contains);
    case 'active_user':
      final users = _strings(c['users']);
      return users.isEmpty || users.contains(inputs.activeUserId);
    case 'active_role':
      final roles = _strings(c['roles']);
      return roles.isEmpty || roles.contains(inputs.activeRoleId);
    case 'this_kiosk':
      return _strings(c['kiosks']).contains(inputs.kioskId);
    case 'kiosk_state':
      final kinds = _strings(c['state']);
      return kinds.isEmpty || kinds.any(inputs.kioskStates.contains);
    case 'and':
      return visibilityMet(c['conditions'], inputs);
    case 'or':
      final list = c['conditions'];
      if (list is! List || list.isEmpty) return true;
      return list.any(
        (x) => x is Map && conditionMet(x.cast<String, Object?>(), inputs),
      );
  }
  return true;
}

/// Every entity [conditions] read, nested ones too, for the state
/// subscription and to re-check when one changes. [subject] is the entity
/// a condition that names none is about, when there is one.
Set<String> conditionEntities(Object? conditions, {String? subject}) => {
  if (conditions is List)
    for (final c in conditions)
      if (c is Map) ...[
        if (c['condition'] == 'state' || c['condition'] == 'numeric_state')
          ?_entityOf(c, subject)
        else if (c['entity'] case final String id)
          id,
        if (c['above'] case final String id when id.contains('.')) id,
        if (c['below'] case final String id when id.contains('.')) id,
        ...conditionEntities(c['conditions'], subject: subject),
      ],
};

/// How a ruled color or icon flashes while its rule's conditions are met.
enum FlashStyle { pulse, blink }

/// A flash effect from a color rule: [style] and one full cycle's
/// [periodMs], clamped to at least [minFlashPeriodMs] so a card never
/// strobes faster than photosensitive safety allows.
typedef FlashSpec = ({FlashStyle style, int periodMs});

const int minFlashPeriodMs = 400;
const int maxFlashPeriodMs = 10000;
const int slowFlashPeriodMs = 2000;
const int normalFlashPeriodMs = 1000;
const int fastFlashPeriodMs = 500;

/// One full cycle's milliseconds from a rule's `flash_speed`: a named
/// preset (`slow`, `normal` or `fast`) or a custom millisecond number.
int flashPeriodMsOf(Object? raw) => switch (raw) {
  'slow' => slowFlashPeriodMs,
  'fast' => fastFlashPeriodMs,
  'normal' || null => normalFlashPeriodMs,
  final num n when n.isFinite => n.round().clamp(
    minFlashPeriodMs,
    maxFlashPeriodMs,
  ),
  final String s =>
    int.tryParse(s.trim())?.clamp(minFlashPeriodMs, maxFlashPeriodMs) ??
        normalFlashPeriodMs,
  _ => normalFlashPeriodMs,
};

/// The flash effect [rule] configures, or null when Flash is off.
FlashSpec? flashSpecOf(Map<Object?, Object?> rule) => switch (rule['flash']) {
  'pulse' => (
    style: FlashStyle.pulse,
    periodMs: flashPeriodMsOf(rule['flash_speed']),
  ),
  'blink' => (
    style: FlashStyle.blink,
    periodMs: flashPeriodMsOf(rule['flash_speed']),
  ),
  _ => null,
};

/// What a card's color rules give it: its icon's color, its background's,
/// its icon and any flash on the icon or background. Null for one no rule
/// gives.
typedef RuledColors = ({
  String? color,
  String? background,
  String? icon,
  FlashSpec? iconFlash,
  FlashSpec? backgroundFlash,
});

/// What a card with no color rules is given, and one whose rules are not
/// met.
const RuledColors unruled = (
  color: null,
  background: null,
  icon: null,
  iconFlash: null,
  backgroundFlash: null,
);

/// A card's `color_rules`: each a `conditions` list, as `visibility`
/// takes, with the `color`, the `background_color`, the `icon` and the
/// `flash` applied while they are met.
List<Map<String, Object?>> colorRulesOf(Object? rules) => [
  if (rules is List)
    for (final r in rules)
      if (r is Map) r.cast<String, Object?>(),
];

/// The colors, icon and flash [rules] give a card or a row about [entity]:
/// each slot from the first rule that sets it and whose conditions are met.
/// A rule with no conditions is always met, so it applies when no rule
/// before it does. A rule with `flash` alone flashes the icon when
/// [hasIcon] is true and the background otherwise.
RuledColors ruledColors(
  List<Map<String, Object?>> rules,
  String? entity,
  VisibilityInputs inputs, {
  bool hasIcon = true,
}) {
  if (rules.isEmpty) return unruled;
  String? color, background, icon;
  FlashSpec? iconFlash, backgroundFlash;
  var iconFlashSet = false, bgFlashSet = false;
  final about = inputs.about(entity);
  for (final rule in rules) {
    final c = _colorName(rule['color']);
    final b = _colorName(rule['background_color']);
    final g = _iconName(rule['icon']);
    final f = flashSpecOf(rule);
    final bareFlash = c == null && b == null && g == null && f != null;
    final wantsColor = color == null && c != null;
    final wantsBg = background == null && b != null;
    final wantsIcon = icon == null && g != null;
    final wantsIconFlashFromIcon =
        b == null && g != null && f != null && !iconFlashSet && color == null;
    final wantsBareIcon =
        bareFlash && hasIcon && !iconFlashSet && color == null;
    final wantsBareBg =
        bareFlash && !hasIcon && !bgFlashSet && background == null;
    if (!wantsColor &&
        !wantsBg &&
        !wantsIcon &&
        !wantsIconFlashFromIcon &&
        !wantsBareIcon &&
        !wantsBareBg) {
      continue;
    }
    if (!visibilityMet(rule['conditions'], about)) continue;
    if (wantsIcon) icon = g;
    if (wantsColor) {
      color = c;
      if (!iconFlashSet) {
        iconFlash = f;
        iconFlashSet = true;
      }
    } else if (wantsIconFlashFromIcon || wantsBareIcon) {
      iconFlash = f;
      iconFlashSet = true;
    }
    if (wantsBg) {
      background = b;
      if (!bgFlashSet) {
        backgroundFlash = f;
        bgFlashSet = true;
      }
    } else if (wantsBareBg) {
      backgroundFlash = f;
      bgFlashSet = true;
    }
    if (color != null &&
        background != null &&
        icon != null &&
        iconFlashSet &&
        bgFlashSet) {
      break;
    }
  }
  return (
    color: color,
    background: background,
    icon: icon,
    iconFlash: iconFlash,
    backgroundFlash: backgroundFlash,
  );
}

/// [conditions] with each `state` condition that has no state yet under
/// the state its entity has now, [subject]'s where it names none. A color
/// rule an editor adds starts so, and the color picked next shows at once.
List<Object?> withStartStates(
  List<Object?> conditions,
  String? subject,
  EntityState? Function(String id) state,
) => [
  for (final c in conditions)
    if (c is! Map)
      c
    else if (c['conditions'] case final List inner)
      {...c, 'conditions': withStartStates(inner, subject, state)}
    else if (c['condition'] == 'state' &&
        !c.containsKey('state') &&
        !c.containsKey('state_not'))
      {
        ...c,
        'state': ?switch (_entityOf(c, subject)) {
          final String id => state(id)?.state,
          null => null,
        },
      }
    else
      c,
];

String? _colorName(Object? v) => v is String && v.isNotEmpty ? v : null;

String? _iconName(Object? v) => switch (v) {
  final String name when name.trim().isNotEmpty => name.trim(),
  _ => null,
};

/// The entity the condition [c] reads: its own, else [subject]. With no
/// subject an empty name is still its own, as before there were subjects.
String? _entityOf(Map<Object?, Object?> c, String? subject) =>
    switch (c['entity']) {
      final String id when id.isNotEmpty || subject == null => id,
      _ => subject,
    };

/// The condition types [conditions] use, nested ones too, so the
/// dashboard knows which kiosk inputs to watch.
Set<String> conditionTypes(Object? conditions) => {
  if (conditions is List)
    for (final c in conditions)
      if (c is Map) ...[
        if (c['condition'] case final String t) t,
        ...conditionTypes(c['conditions']),
      ],
};

final _mediaQueryPart = RegExp(r'\(\s*(min|max)-width\s*:\s*([\d.]+)px\s*\)');

/// Whether a CSS media query on width holds at [width]: comma separated
/// alternatives, each `and` joined `(min-width: Npx)` and
/// `(max-width: Npx)` parts, as Home Assistant's screen condition writes
/// them. A part about something else holds.
bool mediaQueryMet(String query, double width) {
  for (final alternative in query.split(',')) {
    var ok = true;
    for (final m in _mediaQueryPart.allMatches(alternative)) {
      // A size that is no number, as `1.2.3px`, is a part about nothing.
      final px = double.tryParse(m.group(2)!);
      if (px == null) continue;
      if (m.group(1) == 'min' ? width < px : width > px) ok = false;
    }
    if (ok) return true;
  }
  return false;
}

/// The breakpoints a `media_query` names, when it is one Home Assistant's
/// editor wrote.
Set<String> screenBreakpointsOf(String? query) {
  if (query == null) return {};
  final parts = query.split(',').map((p) => p.trim()).toSet();
  return {
    for (final e in screenBreakpoints.entries)
      if (parts.contains(e.value)) e.key,
  };
}

/// The `media_query` of [breakpoints], in Home Assistant's order.
String mediaQueryOf(Set<String> breakpoints) => [
  for (final e in screenBreakpoints.entries)
    if (breakpoints.contains(e.key)) e.value,
].join(', ');

bool _matches(String? state, Object? want) => switch (want) {
  final List list => list.any((w) => '$w' == state),
  null => false,
  _ => '$want' == state,
};

double? _number(Object? v, VisibilityInputs inputs) => switch (v) {
  final num n => n.toDouble(),
  final String s when s.contains('.') => double.tryParse(
    inputs.state(s)?.state ?? '',
  ),
  final String s => double.tryParse(s),
  _ => null,
};

List<String> _strings(Object? v) => switch (v) {
  final List list => [for (final x in list) '$x'],
  final String s => [s],
  _ => const [],
};

/// Minutes since midnight of "HH:MM" or "HH:MM:SS".
int? _minutes(Object? v) {
  if (v is! String) return null;
  final parts = v.split(':');
  if (parts.length < 2) return null;
  final h = int.tryParse(parts[0]), m = int.tryParse(parts[1]);
  if (h == null || m == null) return null;
  return h * 60 + m;
}

/// Home Assistant's time condition: `after` and `before` as clock times,
/// a span past midnight when `after` is later than `before`, and the days
/// in `weekday`.
bool _timeMet(Map<String, Object?> c, DateTime now) {
  final days = _strings(c['weekday']);
  if (days.isNotEmpty && !days.contains(weekdayKeys[now.weekday - 1])) {
    return false;
  }
  final after = _minutes(c['after']), before = _minutes(c['before']);
  final t = now.hour * 60 + now.minute;
  if (after != null && before != null && after > before) {
    return t >= after || t < before;
  }
  if (after != null && t < after) return false;
  if (before != null && t >= before) return false;
  return true;
}
