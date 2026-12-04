import 'entity_store.dart';

/// What visibility conditions read besides Home Assistant's states: the
/// screen, the clock and what the kiosk itself knows.
class VisibilityInputs {
  const VisibilityInputs({
    required this.state,
    required this.width,
    required this.now,
    this.peopleAtKiosk = const {},
    this.kioskId = '',
    this.kioskStates = const {},
  });

  /// An entity's state, or null when Home Assistant has not given it.
  final EntityState? Function(String id) state;

  /// The dashboard's width in logical pixels, for `screen`.
  final double width;
  final DateTime now;

  /// The Ground Control people at the kiosk now, by id.
  final Set<String> peopleAtKiosk;

  /// This kiosk's fleet id.
  final String kioskId;

  /// What the kiosk is doing, of [kioskStateKinds].
  final Set<String> kioskStates;
}

/// What Preview as in the edit bar puts in place of the kiosk's own
/// inputs, to see what the conditions show for someone else, another time
/// or another kiosk. A null field keeps the kiosk's own.
class VisibilityPreview {
  const VisibilityPreview({
    this.people,
    this.time,
    this.screen,
    this.kiosk,
    this.states,
  });

  final Set<String>? people;
  final DateTime? time;

  /// One of [screenBreakpoints]' keys.
  final String? screen;
  final String? kiosk;
  final Set<String>? states;

  bool get isEmpty =>
      people == null &&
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
    kioskId: kiosk ?? i.kioskId,
    kioskStates: states ?? i.kioskStates,
  );
}

/// The condition types, Home Assistant's first and then the kiosk's own.
const visibilityConditionTypes = [
  'state',
  'numeric_state',
  'screen',
  'time',
  'person_at_kiosk',
  'this_kiosk',
  'kiosk_state',
  'and',
  'or',
];

/// What `kiosk_state` can ask about.
const kioskStateKinds = ['timer_running', 'alarm_ringing', 'ha_unreachable'];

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
      final id = c['entity'];
      if (id is! String) return true;
      final state = inputs.state(id)?.state;
      if (c.containsKey('state')) return _matches(state, c['state']);
      if (c.containsKey('state_not')) return !_matches(state, c['state_not']);
      return true;
    case 'numeric_state':
      final id = c['entity'];
      if (id is! String) return true;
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
/// subscription and to re-check when one changes.
Set<String> conditionEntities(Object? conditions) => {
  if (conditions is List)
    for (final c in conditions)
      if (c is Map) ...[
        if (c['entity'] case final String id) id,
        if (c['above'] case final String id when id.contains('.')) id,
        if (c['below'] case final String id when id.contains('.')) id,
        ...conditionEntities(c['conditions']),
      ],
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

/// Whether a CSS media query on width holds at [width]: comma separated
/// alternatives, each `and` joined `(min-width: Npx)` and
/// `(max-width: Npx)` parts, as Home Assistant's screen condition writes
/// them. A part about something else holds.
bool mediaQueryMet(String query, double width) {
  final part = RegExp(r'\(\s*(min|max)-width\s*:\s*([\d.]+)px\s*\)');
  for (final alternative in query.split(',')) {
    var ok = true;
    for (final m in part.allMatches(alternative)) {
      final px = double.parse(m.group(2)!);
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
