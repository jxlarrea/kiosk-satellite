import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'entity_store.dart';

/// The history of one entity as the more info dialog shows it: what Home
/// Assistant is asked for and what its answer comes to. Nothing here draws.

/// How far back the history goes. [month] is only for an entity with long
/// term statistics: Home Assistant deletes states after ten days unless it
/// is told otherwise.
enum HistoryRange {
  day(Duration(hours: 24)),
  week(Duration(days: 7)),
  month(Duration(days: 30));

  const HistoryRange(this.span);

  final Duration span;

  /// When the range up to [now] starts. A month is in averages of a day
  /// each, so it starts with a whole one.
  DateTime start(DateTime now) {
    final at = now.subtract(span);
    return this == month ? DateTime(at.year, at.month, at.day) : at;
  }
}

/// How the history of an entity is drawn, by what its states are.
enum HistoryKind {
  /// A line of readings, with the lowest, the average and the highest.
  number,

  /// A line of a reading whose average says nothing: a meter, which only
  /// climbs, or an angle.
  meter,

  /// What a thermostat, a humidifier or a water heater measured, its
  /// target and when it ran.
  climate,

  /// Moments: a button pressed, an event that fired or a scene that ran.
  events,

  /// Anything else: a bar with a color for each state.
  states,
}

/// The device classes of a sensor that Home Assistant takes for numbers
/// though they may come with no unit.
const _numberClasses = {
  'aqi',
  'battery',
  'humidity',
  'monetary',
  'ph',
  'power_factor',
};

/// The domains whose state is the moment they last ran.
const _momentDomains = {'button', 'input_button', 'event', 'scene'};

/// The domains whose number is set and holds until it is set again, so
/// their line goes in steps.
const _setDomains = {'input_number', 'number', 'counter', 'zone'};

/// How the history of [id] is drawn, going by its state now, [s].
HistoryKind historyKindOf(String id, EntityState? s) {
  final domain = id.split('.').first;
  if (_momentDomains.contains(domain)) return HistoryKind.events;
  if (const {'climate', 'humidifier', 'water_heater'}.contains(domain)) {
    return HistoryKind.climate;
  }
  final a = s?.attributes ?? const <String, Object?>{};
  final stateClass = a['state_class'];
  if (const {
    'total',
    'total_increasing',
    'measurement_angle',
  }.contains(stateClass)) {
    return HistoryKind.meter;
  }
  if (_setDomains.contains(domain) ||
      stateClass != null ||
      a['unit_of_measurement'] != null ||
      domain == 'sensor' && _numberClasses.contains(a['device_class'])) {
    return HistoryKind.number;
  }
  return HistoryKind.states;
}

/// Whether the line of [id] goes in steps from one number to the next.
bool historySteps(String id) => _setDomains.contains(id.split('.').first);

/// Whether Home Assistant keeps statistics of [s], and so has more than ten
/// days of it.
bool historyKeepsStatistics(EntityState? s) =>
    s?.domain == 'sensor' && s?.attributes['state_class'] != null;

/// One state in Home Assistant's history and when it began.
typedef HistoryRow = ({
  DateTime at,
  String state,
  Map<String, Object?> attributes,
});

/// One row of Home Assistant's statistics. [min] and [max] are its [value]
/// for a sensor that has none.
typedef HistoryStat = ({
  DateTime from,
  DateTime to,
  double value,
  double min,
  double max,
});

/// What Home Assistant answered for one entity over one [HistoryRange]:
/// its states or, for a sensor it keeps statistics of, those.
@immutable
class HistoryAnswer {
  const HistoryAnswer({
    this.rows = const [],
    this.stats = const [],
    this.longTerm = false,
  });

  final List<HistoryRow> rows;
  final List<HistoryStat> stats;

  /// Whether Home Assistant has statistics of it, which [HistoryRange.month]
  /// is drawn from.
  final bool longTerm;

  /// The states in the `result` of a `history/history_during_period`.
  static List<HistoryRow> rowsOf(Object? list) => [
    if (list is List)
      for (final row in list)
        if (row case {'s': final Object s, 'lu': final num at})
          (
            at: DateTime.fromMillisecondsSinceEpoch((at * 1000).round()),
            state: '$s',
            attributes: switch (row['a']) {
              final Map a => a.cast<String, Object?>(),
              _ => const {},
            },
          ),
  ];

  /// The rows in the `result` of a `recorder/statistics_during_period`.
  static List<HistoryStat> statsOf(Object? list) {
    double? number(Object? v) => v is num && v.isFinite ? v.toDouble() : null;
    final out = <HistoryStat>[];
    if (list is! List) return out;
    for (final row in list) {
      if (row case {'start': final num start, 'end': final num end}) {
        final value = number(row['mean']) ?? number(row['state']);
        if (value == null) continue;
        out.add((
          from: DateTime.fromMillisecondsSinceEpoch(start.round()),
          to: DateTime.fromMillisecondsSinceEpoch(end.round()),
          value: value,
          min: number(row['min']) ?? value,
          max: number(row['max']) ?? value,
        ));
      }
    }
    return out;
  }
}

/// A stretch of time.
typedef HistorySpan = ({DateTime from, DateTime to});

/// A point of a line of averages: the average and how far the readings
/// behind it went.
typedef HistoryAverage = ({DateTime at, double value, double min, double max});

/// The state an entity was in from [from] to [to]. [known] is false for the
/// one the range starts in the middle of, whose start is not in it.
typedef HistoryState = ({DateTime from, DateTime to, String state, bool known});

/// A moment in the history of an event or a button, with the event's type.
typedef HistoryMoment = ({DateTime at, String? type});

/// A history ready to draw from [from] to [to], which is now.
@immutable
class HistoryView {
  const HistoryView({
    required this.kind,
    required this.from,
    required this.to,
    this.line = const [],
    this.steps = false,
    this.averaged = false,
    this.gaps = const [],
    this.lowest,
    this.highest,
    this.average,
    this.decimals = 0,
    this.targets = const [],
    this.running = const [],
    this.states = const [],
    this.moments = const [],
  });

  final HistoryKind kind;
  final DateTime from;
  final DateTime to;

  /// The line, in a piece for each stretch without a gap.
  final List<List<HistoryAverage>> line;

  /// Whether the line goes in steps.
  final bool steps;

  /// Whether the line is of averages, with a band from the lowest to the
  /// highest reading behind each.
  final bool averaged;

  /// When there was nothing to read.
  final List<HistorySpan> gaps;

  final HistoryPoint? lowest;
  final HistoryPoint? highest;
  final double? average;

  /// How many decimals the readings came with.
  final int decimals;

  /// A thermostat's targets, each in steps and in pieces: one, or the two
  /// ends of a range.
  final List<List<HistoryPoint>> targets;

  /// When a thermostat heated or cooled, by its action in Home Assistant's
  /// word for it, or the state it ran in where it says no action.
  final List<({DateTime from, DateTime to, String action})> running;

  final List<HistoryState> states;

  /// Oldest first.
  final List<HistoryMoment> moments;

  bool get isEmpty =>
      line.isEmpty && states.isEmpty && moments.isEmpty && targets.isEmpty;

  /// How long [action] ran.
  Duration ran(String action) => running
      .where((r) => r.action == action)
      .fold(Duration.zero, (sum, r) => sum + r.to.difference(r.from));

  /// [answer] for [id] over [range] up to [now], ending with the state it
  /// has now, [live], which Home Assistant's history is a few seconds
  /// behind of and its statistics up to an hour.
  static HistoryView of(
    String id,
    HistoryAnswer answer,
    HistoryRange range, {
    required DateTime now,
    EntityState? live,
  }) {
    final from = range.start(now);
    final kind = historyKindOf(id, live);
    final rows = _upToNow(answer.rows, live, now);
    switch (kind) {
      case HistoryKind.events:
        return HistoryView(
          kind: kind,
          from: from,
          to: now,
          moments: _momentsOf(rows, from, now),
        );
      case HistoryKind.states:
        return HistoryView(
          kind: kind,
          from: from,
          to: now,
          states: _statesOf(rows, live, from, now),
        );
      case HistoryKind.climate:
        return _climate(id, rows, live, from, now);
      case HistoryKind.number || HistoryKind.meter:
        return _numbers(id, kind, answer, rows, live, range, from, now);
    }
  }
}

/// [rows] with the state [live] at their end when it is newer.
List<HistoryRow> _upToNow(
  List<HistoryRow> rows,
  EntityState? live,
  DateTime now,
) {
  final past = [
    for (final r in rows)
      if (!r.at.isAfter(now)) r,
  ]..sort((a, b) => a.at.compareTo(b.at));
  if (live == null || !live.confirmed) return past;
  final last = past.lastOrNull;
  if (last != null && last.state == live.state) {
    // Attributes alone can change, as a thermostat's reading does.
    if (last.attributes.isNotEmpty) {
      past.add((at: now, state: live.state, attributes: live.attributes));
    }
    return past;
  }
  final changed = live.lastChanged;
  final at = changed == null || changed.isAfter(now) ? now : changed;
  past.add((
    at: last != null && at.isBefore(last.at) ? now : at,
    state: live.state,
    attributes: live.attributes,
  ));
  return past;
}

DateTime _later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;
DateTime _earlier(DateTime a, DateTime b) => a.isBefore(b) ? a : b;

bool _missing(String state) => state == 'unavailable' || state == 'unknown';

List<HistoryState> _statesOf(
  List<HistoryRow> rows,
  EntityState? live,
  DateTime from,
  DateTime now,
) {
  final out = <HistoryState>[];
  for (final (i, r) in rows.indexed) {
    final to = i + 1 < rows.length ? rows[i + 1].at : now;
    if (!to.isAfter(from)) continue;
    if (out.isNotEmpty && out.last.state == r.state) {
      final l = out.removeLast();
      out.add((from: l.from, to: to, state: l.state, known: l.known));
      continue;
    }
    out.add((
      from: _later(r.at, from),
      to: to,
      state: r.state,
      // Home Assistant dates the state a range starts in at its start.
      known: r.at.difference(from) > const Duration(seconds: 2),
    ));
  }
  // One that has held all along says itself since when.
  if (out.length == 1 && !out.single.known) {
    final since = live?.lastChanged;
    if (since != null && live!.state == out.single.state) {
      final s = out.single;
      return [(from: since, to: s.to, state: s.state, known: true)];
    }
  }
  return out;
}

List<HistoryMoment> _momentsOf(
  List<HistoryRow> rows,
  DateTime from,
  DateTime now,
) {
  final out = <DateTime, HistoryMoment>{};
  for (final r in rows) {
    // The same moment again is an entity that came back.
    final at = DateTime.tryParse(r.state)?.toLocal();
    if (at == null || at.isBefore(from) || at.isAfter(now)) continue;
    out[at] ??= (
      at: at,
      type: switch (r.attributes['event_type']) {
        final String t => t,
        _ => null,
      },
    );
  }
  return out.values.toList()..sort((a, b) => a.at.compareTo(b.at));
}

HistoryView _climate(
  String id,
  List<HistoryRow> rows,
  EntityState? live,
  DateTime from,
  DateTime now,
) {
  double? number(HistoryRow r, String key) => switch (r.attributes[key]) {
    final num n when n.isFinite => n.toDouble(),
    _ => null,
  };
  final humid = id.startsWith('humidifier.');
  // A line for each of [key]'s stretches, holding each value to the next
  // where it goes in steps.
  List<List<HistoryPoint>> pieces(String key, {required bool hold}) {
    final out = <List<HistoryPoint>>[];
    var on = <HistoryPoint>[];
    for (final (i, r) in rows.indexed) {
      final to = i + 1 < rows.length ? rows[i + 1].at : now;
      if (to.isBefore(from)) continue;
      final v = number(r, key);
      if (v == null) {
        if (on.length > 1) out.add(on);
        on = [];
        continue;
      }
      final at = _later(r.at, from);
      if (hold && on.isNotEmpty && on.last.value == v) {
        on[on.length - 1] = (at: to, value: v);
        continue;
      }
      on.add((at: at, value: v));
      if (hold || i + 1 == rows.length || number(rows[i + 1], key) == null) {
        on.add((at: to, value: v));
      }
    }
    if (on.length > 1) out.add(on);
    return out;
  }

  final measured = pieces(
    humid ? 'current_humidity' : 'current_temperature',
    hold: false,
  );
  final targets = [
    for (final key
        in humid
            ? const ['humidity']
            : const ['temperature', 'target_temp_low', 'target_temp_high'])
      ...pieces(key, hold: true),
  ];
  // One that neither measures nor has a target has only its states.
  if (measured.isEmpty && targets.isEmpty) {
    return HistoryView(
      kind: HistoryKind.states,
      from: from,
      to: now,
      states: _statesOf(rows, live, from, now),
    );
  }
  final running = <({DateTime from, DateTime to, String action})>[];
  final gaps = <HistorySpan>[];
  for (final (i, r) in rows.indexed) {
    final to = i + 1 < rows.length ? rows[i + 1].at : now;
    final at = _later(r.at, from);
    if (!to.isAfter(at)) continue;
    if (_missing(r.state)) {
      if (gaps.isNotEmpty && gaps.last.to == at) {
        gaps.add((from: gaps.removeLast().from, to: to));
      } else {
        gaps.add((from: at, to: to));
      }
      continue;
    }
    final action = historyRunning(id, r.state, r.attributes);
    if (action == null) continue;
    if (running.isNotEmpty &&
        running.last.action == action &&
        running.last.to == at) {
      running.add((from: running.removeLast().from, to: to, action: action));
    } else {
      running.add((from: at, to: to, action: action));
    }
  }
  HistoryPoint? lowest, highest;
  for (final p in measured.expand((l) => l)) {
    if (lowest == null || p.value < lowest.value) lowest = p;
    if (highest == null || p.value > highest.value) highest = p;
  }
  return HistoryView(
    kind: HistoryKind.climate,
    from: from,
    to: now,
    line: [
      for (final l in measured)
        [
          for (final p in l)
            (at: p.at, value: p.value, min: p.value, max: p.value),
        ],
    ],
    gaps: _seen(gaps, now.difference(from)),
    targets: targets,
    running: running,
    lowest: lowest,
    highest: highest,
  );
}

/// What a thermostat or a humidifier in [state] is doing, null for idle and
/// off: `heating`, `cooling`, `humidifying` or `drying`. One that says no
/// action counts as running while it is on, as in Home Assistant's graph.
String? historyRunning(
  String id,
  String state,
  Map<String, Object?> attributes,
) {
  final domain = id.split('.').first;
  if (domain == 'water_heater') return null;
  final action = attributes[domain == 'climate' ? 'hvac_action' : 'action'];
  return switch (action ?? state) {
    'heating' || 'preheating' || 'heat' => 'heating',
    'cooling' || 'cool' => 'cooling',
    'drying' || 'dry' => 'drying',
    'humidifying' => 'humidifying',
    'on' when domain == 'humidifier' => 'humidifying',
    _ => null,
  };
}

/// Those of [gaps] wide enough to see over [span].
List<HistorySpan> _seen(List<HistorySpan> gaps, Duration span) => [
  for (final g in gaps)
    if (g.to.difference(g.from) >= span ~/ 300) g,
];

HistoryView _numbers(
  String id,
  HistoryKind kind,
  HistoryAnswer answer,
  List<HistoryRow> rows,
  EntityState? live,
  HistoryRange range,
  DateTime from,
  DateTime now,
) {
  final steps = historySteps(id);
  // The readings, each with the time it stands for, in runs with no gap
  // between them.
  final runs = <List<HistoryStat>>[];
  final gaps = <HistorySpan>[];
  final least = range.span ~/ 300;
  if (answer.stats.isNotEmpty) {
    // Statistics have a row for every five minutes or hour with a reading
    // in it. One or two missing are Home Assistant restarting.
    final first = answer.stats.first;
    final loose = first.to.difference(first.from) * 2.5;
    for (final s in answer.stats) {
      if (!s.to.isAfter(from) || s.from.isAfter(now)) continue;
      final row = (
        from: _later(s.from, from),
        to: _earlier(s.to, now),
        value: s.value,
        min: s.min,
        max: s.max,
      );
      final last = runs.lastOrNull?.last;
      if (last == null || row.from.difference(last.to) > loose) {
        if (last != null) gaps.add((from: last.to, to: row.from));
        runs.add([row]);
      } else {
        runs.last.add(row);
      }
    }
    // What came after them: the reading now, or nothing to read.
    final last = runs.lastOrNull?.last;
    if (last != null && live != null && last.to.isBefore(now)) {
      final v = double.tryParse(live.state);
      final far = now.difference(last.to) > loose;
      if (v != null && v.isFinite) {
        final row = (from: last.to, to: now, value: v, min: v, max: v);
        if (far) {
          final since = _later(live.lastChanged ?? now, last.to);
          gaps.add((from: last.to, to: since));
          runs.add([(from: since, to: now, value: v, min: v, max: v)]);
        } else {
          runs.last.add(row);
        }
      } else if (far || _missing(live.state)) {
        gaps.add((from: last.to, to: now));
      }
    }
  } else {
    var broken = true;
    for (final (i, r) in rows.indexed) {
      final to = i + 1 < rows.length ? rows[i + 1].at : now;
      final at = _later(r.at, from);
      if (to.isBefore(at)) continue;
      final v = double.tryParse(r.state);
      if (v == null || !v.isFinite) {
        // Too short to see: the reading before it holds.
        if (to.difference(at) < least && runs.isNotEmpty) continue;
        if (gaps.isNotEmpty && gaps.last.to == at) {
          gaps.add((from: gaps.removeLast().from, to: to));
        } else {
          gaps.add((from: at, to: to));
        }
        broken = true;
        continue;
      }
      final row = (from: at, to: to, value: v, min: v, max: v);
      if (broken) {
        runs.add([row]);
      } else {
        runs.last.add(row);
      }
      broken = false;
    }
  }
  // Home Assistant's statistics are not rounded as the readings were, so
  // theirs go by the reading now, with one decimal more where they need it.
  var decimals = _decimalsOf(live?.state ?? '');
  if (answer.stats.isEmpty) {
    for (final r in rows) {
      decimals = math.max(decimals, _decimalsOf(r.state));
    }
  } else if (decimals == 0 &&
      answer.stats.any((s) => (s.max - s.max.round()).abs() > 1e-6)) {
    decimals = 1;
  }
  HistoryPoint? lowest, highest;
  var sum = 0.0, time = 0.0, plain = 0.0, count = 0;
  for (final r in runs.expand((l) => l)) {
    if (lowest == null || r.min < lowest.value) {
      lowest = (at: r.from, value: r.min);
    }
    if (highest == null || r.max > highest.value) {
      highest = (at: r.from, value: r.max);
    }
    final ms = r.to.difference(r.from).inMilliseconds.toDouble();
    sum += r.value * ms;
    time += ms;
    plain += r.value;
    count++;
  }
  final averaged =
      kind == HistoryKind.number && range != HistoryRange.day && !steps;
  final fromStats = answer.stats.isNotEmpty;
  return HistoryView(
    kind: kind,
    from: from,
    to: now,
    line: [
      for (final run in runs)
        if (averaged)
          _averages(
            run,
            range == HistoryRange.week
                ? const Duration(hours: 2)
                : const Duration(days: 1),
          )
        else
          [
            for (final r in run)
              (
                // A meter's statistics hold what it read at their end.
                at: fromStats && kind == HistoryKind.meter ? r.to : r.from,
                value: r.value,
                min: r.value,
                max: r.value,
              ),
            (
              at: run.last.to,
              value: run.last.value,
              min: run.last.value,
              max: run.last.value,
            ),
          ],
    ],
    steps: steps,
    averaged: averaged,
    gaps: _seen(gaps, range.span),
    lowest: lowest,
    highest: highest,
    decimals: math.min(decimals, 3),
    average: count == 0 ? null : (time > 0 ? sum / time : plain / count),
  );
}

int _decimalsOf(String state) {
  final dot = state.indexOf('.');
  return dot < 0 || double.tryParse(state) == null ? 0 : state.length - dot - 1;
}

/// [run] in averages over each [step] of the day, by how long each reading
/// held, reaching to both of its ends.
List<HistoryAverage> _averages(List<HistoryStat> run, Duration step) {
  final out = <HistoryAverage>[];
  final first = run.first.from;
  // On the clock, so the averages stay put as time moves on.
  final midnight = DateTime(first.year, first.month, first.day);
  final wide = step.inMilliseconds;
  int slot(DateTime at) => at.difference(midnight).inMilliseconds ~/ wide;
  DateTime start(int n) => midnight.add(Duration(milliseconds: n * wide));
  int? on;
  var sum = 0.0, time = 0.0;
  var lo = double.infinity, hi = -double.infinity;
  void close() {
    final n = on;
    if (n == null || time <= 0) return;
    final a = _later(start(n), first);
    final b = _earlier(start(n + 1), run.last.to);
    out.add((
      at: a.add(b.difference(a) ~/ 2),
      value: sum / time,
      min: lo,
      max: hi,
    ));
  }

  for (final r in run) {
    var at = r.from;
    while (at.isBefore(r.to)) {
      final n = slot(at);
      if (n != on) {
        close();
        (on, sum, time) = (n, 0, 0);
        (lo, hi) = (double.infinity, -double.infinity);
      }
      final to = _earlier(start(n + 1), r.to);
      final ms = to.difference(at).inMilliseconds.toDouble();
      sum += r.value * ms;
      time += ms;
      lo = math.min(lo, r.min);
      hi = math.max(hi, r.max);
      // A step of nothing would never end.
      if (!to.isAfter(at)) break;
      at = to;
    }
  }
  close();
  if (out.isEmpty) return out;
  HistoryAverage at(HistoryAverage p, DateTime at) =>
      (at: at, value: p.value, min: p.min, max: p.max);
  return [at(out.first, first), ...out, at(out.last, run.last.to)];
}
