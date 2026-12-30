import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/locale_dates.dart';
import '../../l10n/messages.dart';
import '../../managers/home_assistant/forecast.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'weather_glyphs.dart';
import 'weather_scene.dart';

/// The cards that draw readings over time: a Mini graph of sensors' history
/// as the mini-graph-card draws it, and a Clock and weather card with the
/// time, the weather now and the days ahead, as the clock-weather-card.

/// The colors mini-graph-card gives entities that name none, after the
/// first, which takes the theme's primary color.
const _graphColors = [
  Color(0xFF3498DB),
  Color(0xFFE74C3C),
  Color(0xFF9B59B6),
  Color(0xFFF1C40F),
  Color(0xFF2ECC71),
  Color(0xFF1ABC9C),
];

/// Those for bars beside or on ones in the color [first]: without a hue as
/// good as its own, which two lines can share but two bars cannot.
List<Color> barColors(Color first) {
  final own = HSVColor.fromColor(first);
  if (own.saturation < .2) return _graphColors;
  return [
    for (final c in _graphColors)
      if (((HSVColor.fromColor(c).hue - own.hue + 180) % 360 - 180).abs() > 25)
        c,
  ];
}

/// The same on Linen, whose first is a blue already.
const _linenGraphColors = ['red', 'green', 'amber', 'purple', 'teal'];

/// The widest a name in one line of names may be so that they all fit in
/// [room], when they are as wide as [widths]. The short ones keep their
/// width and the long ones share what is left.
double namesCap(List<double> widths, double room) {
  var left = room;
  final sorted = [...widths]..sort();
  for (final (i, w) in sorted.indexed) {
    final share = left / (sorted.length - i);
    if (w > share) return math.max(0, share);
    left -= w;
  }
  return double.infinity;
}

/// Whether each of a Mini graph's names sits under its value and not in a
/// row of its own: always with several entities that all show their value,
/// since a row could not line up with them, else with
/// `legend_position: state`.
bool graphNamesUnder(Map<String, Object?> config) =>
    graphAllValues(config) || config['legend_position'] == 'state';

/// Whether a Mini graph has several entities that all show their value.
bool graphAllValues(Map<String, Object?> config) =>
    switch (config['entities']) {
      final List rows =>
        rows.length > 1 &&
            rows.every((r) => r is! Map || r['show_state'] != false),
      _ => false,
    };

/// Whether a Mini graph's value can go beside the card's name: when it is
/// the only one, since each of several needs a name of its own, and when a
/// name or an icon shows for it to go beside (#2117).
bool graphValueCanGoBeside(Map<String, Object?> config) {
  final show = config['show'];
  if (show is Map) {
    if (show['state'] == false) return false;
    if (show['name'] == false && show['icon'] == false) return false;
  }
  final rows = config['entities'];
  if (rows is! List) return false;
  return rows
          .where(
            (r) =>
                r is String ||
                (r is Map && r['entity'] is String && r['show_state'] != false),
          )
          .length ==
      1;
}

/// Whether a Mini graph's value shows beside the card's name and not in a
/// row under it: `state_position: name`, kept but not followed while the
/// card has several values.
bool graphValueBeside(Map<String, Object?> config) =>
    config['state_position'] == 'name' && graphValueCanGoBeside(config);

/// Whether the name of a Mini graph with its value beside it starts at the
/// top of the value and not on its baseline: `align_name: top` (#2152).
bool graphNameAtTop(Map<String, Object?> config) =>
    config['align_name'] == 'top' && graphValueBeside(config);

/// Whether a Mini graph's name and value take only the room of their text
/// over the graph: `compact_header: true` (#2203), kept but not followed
/// while the value is beside the name, which is a single row already.
bool graphCompactHeader(Map<String, Object?> config) =>
    config['compact_header'] == true && !graphValueBeside(config);

/// A color as a card writes it: a named Home Assistant color or `#rrggbb`.
Color? _cardColor(DashboardTheme t, Object? value) => t.namedColor(value);

/// A Mini graph card: a name and an icon, each entity's state, a legend
/// for more than one, and their history drawn as smoothed lines over a
/// fading fill along the bottom, or as bars. Takes mini-graph-card's
/// `entities` (each with `name`, `color` and `show_state`), `name`, `icon`,
/// `hours_to_show`, `points_per_hour`, `group_by`, `aggregate_func`,
/// `decimals`, `line_width`, `line_color`, `color_thresholds`, `font_size`,
/// `align_state`, `smoothing` and `show` (`name`, `icon`, `state`,
/// `legend`, `fill`, `graph`, `extrema` and `average`). The kiosk's own are `band` (a range shaded
/// across the graph, with a name), `shade_entity` (shaded while it is on),
/// `labels_side`, `legend_position`, `state_position`, `name_size` (the
/// name's `font_size`), `align_name`, `compact_header` (less room around
/// the name and the value), `stacked` (bars on top of each other instead of
/// side by side), `show.latest` (a dot on the newest reading) and `dashed`
/// on an entity.
class MiniGraphCard extends StatefulWidget {
  const MiniGraphCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<MiniGraphCard> createState() => _MiniGraphCardState();
}

class _BucketCache {
  _BucketCache({
    required this.source,
    required this.computedAt,
    required this.span,
    required this.step,
    required this.func,
    required this.base,
    required this.range,
  });

  final List<HistoryPoint> source;
  final DateTime computedAt;
  final Duration span;
  final Duration step;
  final String func;
  final List<HistoryPoint> base;
  final double range;
  double? lastNow;
  DateTime? lastNowAt;
  List<HistoryPoint>? withNow;
}

class _BarCache {
  _BarCache({
    required this.source,
    required this.edges,
    required this.func,
    required this.base,
    required this.before,
    required this.tail,
  });

  final List<HistoryPoint> source;
  final List<DateTime> edges;
  final String func;

  /// Every bar but the last, whose readings so far are [tail], and the
  /// newest reading before it.
  final List<HistoryPoint> base;
  final double? before;
  final List<double> tail;
  double? lastNow;
  List<HistoryPoint>? shown;
}

class _ExtremaCache {
  const _ExtremaCache({
    required this.source,
    required this.computedAt,
    required this.span,
    required this.lo,
    required this.loAt,
    required this.hi,
    required this.hiAt,
    required this.sum,
    required this.count,
    required this.held,
  });

  final List<HistoryPoint> source;
  final DateTime computedAt;
  final Duration span;
  final double? lo;
  final DateTime? loAt;
  final double? hi;
  final DateTime? hiAt;
  final double sum;
  final int count;
  final double? held;
}

/// Where the bars of a Mini graph start and the last one ends, oldest
/// first: as many of [step] as [span] holds, the last with [now] in it.
/// They start on the clock, such as at whole hours, and those of a day or
/// more at midnight, so a bar keeps its readings as time goes by.
List<DateTime> graphBarEdges(DateTime now, Duration span, Duration step) {
  const day = Duration(days: 1);
  final midnight = DateTime(now.year, now.month, now.day);
  if (step >= day) {
    final days = (step.inHours / 24).round();
    final count = math.max(1, (span.inHours / (days * 24)).round());
    return [
      for (var i = count - 1; i >= -1; i--)
        DateTime(now.year, now.month, now.day + 1 - (i + 1) * days),
    ];
  }
  final ms = step.inMilliseconds;
  final last = midnight.add(
    step * (now.difference(midnight).inMilliseconds ~/ ms),
  );
  final count = math.max(1, span.inMilliseconds ~/ ms);
  return [for (var i = count - 1; i >= -1; i--) last.subtract(step * i)];
}

final _avgNumberFormats = <String?, NumberFormat>{};
final _optNumberFormats = <String?, NumberFormat>{};

class _MiniGraphCardState extends State<MiniGraphCard> {
  Map<String, List<HistoryPoint>> _history = const {};
  final _bucketCache = <String, _BucketCache>{};
  final _barCache = <String, _BarCache>{};
  final _extremaCache = <String, _ExtremaCache>{};
  Timer? _refresh;
  final _watched = <ValueNotifier<EntityState?>>[];

  /// The most points one line of a graph is cut into. A week at one a
  /// minute, the most the card's settings offer, is 10080.
  static const _maxGraphPoints = 20000;

  Map<String, Object?> get _config => widget.card.config;
  List<Map<String, Object?>> get _rows => widget.card.entityRows;
  List<String> get _ids => [for (final r in _rows) r['entity'] as String];

  Duration get _span {
    final hours = _config['hours_to_show'];
    final span = hours is num && hours.isFinite && hours > 0 ? hours : 24;
    return Duration(minutes: (span.clamp(0.1, maxHistoryHours) * 60).round());
  }

  @override
  void initState() {
    super.initState();
    // Lines fetched a moment ago draw in the first frame.
    _history = widget.scope.manager.historyNow(_ids, _span) ?? const {};
    unawaited(_load());
    // Fresh history now and then with the newest state in between. Not
    // while the card is out of sight, on a view kept built or under a
    // screensaver: it catches up when it shows again.
    _refresh = Timer.periodic(_every, (_) {
      if (_shown) unawaited(_load());
    });
    widget.scope.manager.socket.connected.addListener(_onConnected);
  }

  static const _every = Duration(minutes: 5);
  bool _shown = true;
  DateTime _loaded = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    if (shown && !_shown && DateTime.now().difference(_loaded) >= _every) {
      unawaited(_load());
    }
    _shown = shown;
  }

  @override
  void didUpdateWidget(MiniGraphCard old) {
    super.didUpdateWidget(old);
    if (old.card.config != widget.card.config) {
      _bucketCache.clear();
      _barCache.clear();
      _extremaCache.clear();
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _refresh?.cancel();
    widget.scope.manager.socket.connected.removeListener(_onConnected);
    _watched.clear();
    super.dispose();
  }

  void _onConnected() {
    if (widget.scope.manager.socket.connected.value && _history.isEmpty) {
      unawaited(_load());
    }
  }

  String? get _shadeId => switch (textOf(_config['shade_entity'])) {
    final String id when id.isNotEmpty => id,
    _ => null,
  };

  /// When the entity the graph is shaded for was on, oldest first, the
  /// last with no end while it still is.
  List<({DateTime from, DateTime? to})> _shade = const [];

  Future<void> _loadShade() async {
    final id = _shadeId;
    if (id == null) {
      if (_shade.isNotEmpty) setState(() => _shade = const []);
      return;
    }
    final states = await widget.scope.manager.stateHistory(id, _span);
    if (!mounted || _shadeId != id) return;
    final spans = <({DateTime from, DateTime? to})>[];
    DateTime? from;
    for (final s in states) {
      final on = entityIsActive(EntityState(entityId: id, state: s.state));
      if (on) {
        from ??= s.at;
      } else if (from != null) {
        spans.add((from: from, to: s.at));
        from = null;
      }
    }
    if (from != null) spans.add((from: from, to: null));
    if (listEquals(spans, _shade)) return;
    setState(() => _shade = spans);
  }

  Future<void> _load() async {
    unawaited(_loadShade());
    if (_ids.isEmpty) return;
    _loaded = DateTime.now();
    final data = await widget.scope.manager.history(_ids, _span);
    if (mounted && data.isNotEmpty) {
      setState(() {
        _bucketCache.clear();
        _barCache.clear();
        _extremaCache.clear();
        _history = data;
      });
    }
  }

  /// The time one point or bar covers: an hour or a day with
  /// mini-graph-card's `group_by`, else from its `points_per_hour`.
  Duration get _step {
    final perHour = _config['points_per_hour'];
    // From one point over the longest span to one a second.
    final pph = perHour is num && perHour.isFinite && perHour > 0
        ? perHour.toDouble().clamp(1 / maxHistoryHours, 3600.0)
        : 0.5;
    final step = switch (_config['group_by']) {
      'date' => const Duration(days: 1),
      'hour' => const Duration(hours: 1),
      // A share of an hour written to a few places, such as 0.0417 for one
      // a day, is the whole hours it stands for.
      _ when ((1 / pph).round() * pph - 1).abs() < .02 => Duration(
        hours: (1 / pph).round(),
      ),
      _ => Duration(seconds: (3600 / pph).round()),
    };
    // More points than any graph shows would only cost memory: past that
    // the points are spaced to fit.
    return _span.inSeconds ~/ step.inSeconds > _maxGraphPoints
        ? Duration(seconds: (_span.inSeconds / _maxGraphPoints).ceil())
        : step;
  }

  static double _aggregate(String func, List<double> b) => switch (func) {
    'max' => b.reduce(math.max),
    'min' => b.reduce(math.min),
    'last' => b.last,
    'first' => b.first,
    _ => b.reduce((a, c) => a + c) / b.length,
  };

  /// Where the bars stand, the same list while they stay where they are.
  List<DateTime> _edges = const [];

  List<DateTime> _barEdges() {
    final edges = graphBarEdges(DateTime.now(), _span, _step);
    return listEquals(edges, _edges) ? _edges : _edges = edges;
  }

  /// [points] as a bar for each stretch between [edges], each the average,
  /// the max or the min of its readings, or the reading before it when it
  /// has none. The newest state [now] counts to the last bar.
  List<HistoryPoint> _barred(
    String id,
    List<HistoryPoint> points,
    double? now,
    List<DateTime> edges,
  ) {
    final func = '${_config['aggregate_func'] ?? 'avg'}';
    final count = edges.length - 1;
    var cached = _barCache[id];
    if (cached == null ||
        !identical(cached.source, points) ||
        !identical(cached.edges, edges) ||
        cached.func != func) {
      final buckets = List<List<double>>.generate(count, (_) => []);
      double? before;
      var i = 0;
      for (final p in points) {
        if (p.at.isBefore(edges.first)) {
          before = p.value;
          continue;
        }
        while (i > 0 && p.at.isBefore(edges[i])) {
          i--;
        }
        while (i < count - 1 && !p.at.isBefore(edges[i + 1])) {
          i++;
        }
        buckets[i].add(p.value);
      }
      final base = <HistoryPoint>[];
      for (var i = 0; i < count - 1; i++) {
        final b = buckets[i];
        final value = b.isEmpty ? before : _aggregate(func, b);
        if (value != null) base.add((at: edges[i], value: value));
        // What a sensor last read is what it still reads in the next bar.
        if (b.isNotEmpty) before = b.last;
      }
      cached = _barCache[id] = _BarCache(
        source: points,
        edges: edges,
        func: func,
        base: base,
        before: before,
        tail: buckets.last,
      );
    }
    final shown = cached.shown;
    if (shown != null && cached.lastNow == now) return shown;
    final tail = [
      ...cached.tail,
      // The history may have the state already.
      if (now != null && cached.tail.lastOrNull != now) now,
    ];
    final value = tail.isEmpty ? cached.before : _aggregate(func, tail);
    cached.lastNow = now;
    return cached.shown = List.unmodifiable([
      ...cached.base,
      if (value != null) (at: edges[count - 1], value: value),
    ]);
  }

  /// [points] in buckets of mini-graph-card's `points_per_hour` (0.5 by
  /// default, one each two hours), each the average, the max or the min of
  /// its readings, carried forward through buckets without one, and the
  /// newest state [now] at the end.
  List<HistoryPoint> _bucketed(
    String id,
    List<HistoryPoint> points,
    double? now,
  ) {
    final end = DateTime.now();
    final span = _span;
    final step = _step;
    final count = math.max(2, span.inSeconds ~/ step.inSeconds);
    final func = '${_config['aggregate_func'] ?? 'avg'}';
    final maxAge = step < const Duration(seconds: 15)
        ? step
        : const Duration(seconds: 15);
    var cached = _bucketCache[id];
    if (cached == null ||
        !identical(cached.source, points) ||
        cached.span != span ||
        cached.step != step ||
        cached.func != func ||
        end.difference(cached.computedAt) >= maxAge) {
      final start = end.subtract(span);
      final buckets = List<List<double>>.generate(count, (_) => []);
      double? before;
      for (final p in points) {
        if (p.at.isBefore(start)) {
          before = p.value;
          continue;
        }
        final i = (p.at.difference(start).inSeconds / step.inSeconds)
            .floor()
            .clamp(0, count - 1);
        buckets[i].add(p.value);
      }
      final base = <HistoryPoint>[];
      double? last = before;
      for (var i = 0; i < count; i++) {
        final b = buckets[i];
        if (b.isNotEmpty) {
          last = _aggregate(func, b);
        }
        if (last != null) {
          base.add((at: start.add(step * i), value: last));
        }
      }
      var minVal = double.infinity, maxVal = -double.infinity;
      for (final p in base) {
        if (p.value < minVal) minVal = p.value;
        if (p.value > maxVal) maxVal = p.value;
      }
      cached = _bucketCache[id] = _BucketCache(
        source: points,
        computedAt: end,
        span: span,
        step: step,
        func: func,
        base: List.unmodifiable(base),
        range: maxVal > minVal ? maxVal - minVal : 1.0,
      );
    }
    if (now == null) return cached.base;
    if (cached.lastNow != null &&
        cached.withNow != null &&
        cached.lastNowAt != null &&
        end.difference(cached.lastNowAt!) < const Duration(seconds: 10) &&
        (now - cached.lastNow!).abs() <= cached.range * .003) {
      return cached.withNow!;
    }
    final out = List<HistoryPoint>.unmodifiable([
      ...cached.base,
      (at: end, value: now),
    ]);
    cached
      ..lastNow = now
      ..lastNowAt = end
      ..withNow = out;
    return out;
  }

  /// The lowest and highest reading of [points] over the hours shown, each
  /// with when it was read, and the mean of the readings, as
  /// mini-graph-card's extrema and average. [now] is the state at present.
  /// Null without a reading.
  ({double min, DateTime minAt, double max, DateTime maxAt, double avg})?
  _extrema(String id, List<HistoryPoint> points, double? now) {
    final end = DateTime.now();
    final span = _span;
    var cached = _extremaCache[id];
    if (cached == null ||
        !identical(cached.source, points) ||
        cached.span != span ||
        end.difference(cached.computedAt) >= const Duration(seconds: 15)) {
      final start = end.subtract(span);
      var ordered = true;
      for (var i = 1; i < points.length; i++) {
        if (points[i].at.isBefore(points[i - 1].at)) {
          ordered = false;
          break;
        }
      }
      final sorted = ordered
          ? points
          : ([...points]..sort((a, b) => a.at.compareTo(b.at)));
      double? held;
      var sum = 0.0;
      var count = 0;
      double? lo, hi;
      DateTime? loAt, hiAt;
      for (final p in sorted) {
        if (p.at.isBefore(start)) continue;
        if (lo == null || p.value < lo) (lo, loAt) = (p.value, p.at);
        if (hi == null || p.value > hi) (hi, hiAt) = (p.value, p.at);
        sum += p.value;
        count++;
        held = p.value;
      }
      cached = _extremaCache[id] = _ExtremaCache(
        source: points,
        computedAt: end,
        span: span,
        lo: lo,
        loAt: loAt,
        hi: hi,
        hiAt: hiAt,
        sum: sum,
        count: count,
        held: held,
      );
    }
    var lo = cached.lo, hi = cached.hi, held = cached.held;
    var loAt = cached.loAt, hiAt = cached.hiAt;
    if (now != null) {
      if (lo == null || now < lo) (lo, loAt) = (now, end);
      if (hi == null || now > hi) (hi, hiAt) = (now, end);
      held ??= now;
    }
    if (lo == null || hi == null || held == null) return null;
    return (
      min: lo,
      minAt: loAt!,
      max: hi,
      maxAt: hiAt!,
      avg: cached.count > 0 ? cached.sum / cached.count : held,
    );
  }

  /// A state's value and unit, over its line's [name] when it has one.
  static Widget _overName(
    Widget? name,
    CrossAxisAlignment align,
    List<Widget> value,
  ) {
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: value,
    );
    if (name == null) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: align,
      children: [row, name],
    );
  }

  /// A value on the graph's axis: to the card's `decimals` when set, else
  /// to as many places as the step between the values needs.
  static String _axisNumber(double v, double step, int? decimals) {
    final places =
        decimals ??
        (step >= 1 ? 0 : (-math.log(step) / math.ln10).ceil().clamp(0, 4));
    return formatDecimal(v, places);
  }

  /// The unit every line shares, for the axis, or null when they differ.
  static String? _sharedUnit(List<EntityState?> states) {
    final units = {
      for (final s in states) '${s?.attributes['unit_of_measurement'] ?? ''}',
    };
    return units.length == 1 && units.first.isNotEmpty ? units.first : null;
  }

  /// A time on the graph's axis: the hour in the kiosk's 12 or 24 hour
  /// clock, or the day when the labels are days apart.
  static String Function(DateTime, Duration) _axisTime(BuildContext context) {
    final clock = MediaQuery.alwaysUse24HourFormatOf(context)
        ? DateFormat('HH:mm')
        : twelveHourFormat(short: true);
    return (at, step) => step.inHours >= 24
        ? (step.inHours >= 168 ? DateFormat.MMMd() : DateFormat.E()).format(at)
        : clock.format(at);
  }

  /// mini-graph-card's info row under the state: Min, Avg and Max, each
  /// as it is shown, min and max with the time they were read.
  List<Widget> _info(BuildContext context, MiniGraphSizes z, int? decimals) {
    final scope = widget.scope, t = scope.theme;
    final l = l10n(context);
    // A graph with no entity yet has nothing to read.
    final id = _ids.firstOrNull;
    final s = id == null ? null : scope.manager.entities[id];
    final read = id == null
        ? null
        : _extrema(
            id,
            _history[id] ?? const [],
            double.tryParse(s?.state ?? ''),
          );
    if (read == null) return [SizedBox(height: z.infoRow)];
    final unit = '${s?.attributes['unit_of_measurement'] ?? ''}';
    // As mini-graph-card writes them: its `decimals` when set, else the
    // readings as they came and the average to two places.
    String number(double v, {bool average = false}) {
      final String text;
      if (decimals != null) {
        text = formatDecimal(v, decimals);
      } else {
        final key = Intl.defaultLocale;
        final map = average ? _avgNumberFormats : _optNumberFormats;
        final fmt = map[key] ??= NumberFormat(
          average ? '#,##0.00' : '#,##0.##',
        );
        if (map.length > 16) {
          map
            ..clear()
            ..[key] = fmt;
        }
        text = fmt.format(v);
      }
      return unit.isEmpty ? text : '$text $unit';
    }

    final clock = MediaQuery.alwaysUse24HourFormatOf(context)
        ? DateFormat('HH:mm')
        : twelveHourFormat();
    final label = TextStyle(
      fontSize: z.infoFont,
      fontWeight: FontWeight.w600,
      color: t.text,
      height: z.infoLine,
    );
    final value = TextStyle(
      fontSize: z.infoFont,
      color: t.text.withValues(alpha: .8),
      height: z.infoLine,
    );
    final when = TextStyle(
      fontSize: z.infoFont,
      color: t.muted,
      height: z.infoLine,
    );
    // Min at the left, Avg in the middle and Max at the right, each
    // smaller rather than cut on a narrow card.
    Widget item(String name, String v, DateTime? at, CrossAxisAlignment a) =>
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: switch (a) {
              CrossAxisAlignment.end => Alignment.topRight,
              CrossAxisAlignment.center => Alignment.topCenter,
              _ => Alignment.topLeft,
            },
            child: Column(
              crossAxisAlignment: a,
              children: [
                Text(name, style: label, maxLines: 1),
                Text(v, style: value, maxLines: 1),
                if (at != null)
                  Text(clock.format(at), style: when, maxLines: 1),
              ],
            ),
          ),
        );
    final show = _config['show'] as Map? ?? const {};
    return [
      SizedBox(
        height: z.infoRow,
        child: Padding(
          padding: EdgeInsets.fromLTRB(z.side, z.m.gap, z.side, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (show['extrema'] == true)
                item(
                  l.nativeDashboardsGraphMin,
                  number(read.min),
                  read.minAt,
                  CrossAxisAlignment.start,
                )
              else
                const Spacer(),
              if (show['average'] == true)
                item(
                  l.nativeDashboardsGraphAverage,
                  number(read.avg, average: true),
                  null,
                  CrossAxisAlignment.center,
                )
              else
                const Spacer(),
              if (show['extrema'] == true)
                item(
                  l.nativeDashboardsGraphMax,
                  number(read.max),
                  read.maxAt,
                  CrossAxisAlignment.end,
                ),
            ],
          ),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, t = scope.theme, m = scope.metrics;
    final store = scope.manager.entities;
    return ListenableBuilder(
      listenable: Listenable.merge([
        for (final id in {..._ids, ?_shadeId}) store.watch(id),
      ]),
      builder: (context, _) {
        final show = _config['show'] is Map
            ? (_config['show'] as Map).cast<String, Object?>()
            : const <String, Object?>{};
        bool shows(String key, {bool fallback = true}) =>
            show[key] is bool ? show[key] as bool : fallback;
        final states = [for (final id in _ids) store[id]];
        final first = states.isEmpty ? null : states.first;
        // Each entity's color: its own, the card's line color, mini-graph's
        // palette, or for a single entity the color its value falls in.
        final lineColor = _config['line_color'];
        final bars = show['graph'] == 'bar';
        late final List<Color> palette;
        Color colorOf(int i) {
          final own = _cardColor(t, _rows[i]['color']);
          if (own != null) return own;
          if (i == 0) {
            final thresholds = _config['color_thresholds'];
            final v = double.tryParse(first?.state ?? '');
            if (thresholds is List && v != null) {
              Color? hit;
              num best = -double.infinity;
              for (final th in thresholds) {
                if (th is Map && th['value'] is num) {
                  final at = th['value'] as num;
                  if (v >= at && at >= best) {
                    best = at;
                    hit = _cardColor(t, th['color']);
                  }
                }
              }
              if (hit != null) return hit;
            }
            final line = lineColor is List && lineColor.isNotEmpty
                ? _cardColor(t, lineColor.first)
                : _cardColor(t, lineColor);
            return line ?? t.primary;
          }
          if (lineColor is List && i < lineColor.length) {
            final line = _cardColor(t, lineColor[i]);
            if (line != null) return line;
          }
          return t.linen
              ? t.namedColor(
                  _linenGraphColors[(i - 1) % _linenGraphColors.length],
                )!
              : palette[(i - 1) % palette.length];
        }

        palette = bars && !t.linen && _rows.isNotEmpty
            ? barColors(colorOf(0))
            : _graphColors;
        final decimals = switch (_config['decimals']) {
          final int n => n.clamp(0, 10),
          _ => null,
        };
        String value(EntityState? s) {
          if (s == null || s.unavailable) return '–';
          return stateNumber(scope, s, decimals: decimals);
        }

        final name = textOf(_config['name']) ?? scope.nameOf(first) ?? '';
        final icon = textOf(_config['icon']) ?? domainIcon(first);
        final align = switch (_config['align_state']) {
          'center' => MainAxisAlignment.center,
          'right' => MainAxisAlignment.end,
          _ => MainAxisAlignment.start,
        };
        final shown = [
          for (var i = 0; i < _rows.length; i++)
            if (_rows[i]['show_state'] != false) i,
        ];
        // mini-graph-card's color_thresholds color the line itself by
        // value, for the first entity when it has no color of its own.
        final thresholds = <(double, Color)>[
          if (_config['color_thresholds'] case final List list)
            for (final th in list)
              if (th case {'value': final num v, 'color': final Object c})
                if (_cardColor(t, c) case final color?) (v.toDouble(), color),
        ]..sort((a, b) => a.$1.compareTo(b.$1));
        final edges = bars ? _barEdges() : null;
        List<HistoryPoint> pointsOf(int i) {
          final points = _history[_ids[i]] ?? const <HistoryPoint>[];
          final now = double.tryParse(states[i]?.state ?? '');
          return edges == null
              ? _bucketed(_ids[i], points, now)
              : _barred(_ids[i], points, now, edges);
        }

        final lines = [
          for (var i = 0; i < _ids.length; i++)
            (
              color: colorOf(i),
              points: pointsOf(i),
              thresholds: i == 0 && _cardColor(t, _rows[0]['color']) == null
                  ? thresholds
                  : const <(double, Color)>[],
              dashed: _rows[i]['dashed'] == true,
            ),
        ];
        final z = MiniGraphSizes(widget.card, m);
        final legend = z.legendShown;
        // The entity the graph is shaded for, as it was and as it is now:
        // the history came minutes ago and it may have gone on or off since.
        final shadeId = _shadeId;
        final shadeState = shadeId == null ? null : store[shadeId];
        final shadeColor = shadeId == null
            ? null
            : t.domainColor(shadeState).withValues(alpha: t.dark ? .22 : .18);
        final shade = [
          for (final (i, s) in _shade.indexed)
            if (i == _shade.length - 1 &&
                s.to == null &&
                shadeState?.lastChanged != null &&
                !entityIsActive(shadeState))
              (from: s.from, to: shadeState!.lastChanged)
            else
              s,
          if (entityIsActive(shadeState) &&
              shadeState?.lastChanged != null &&
              (_shade.isEmpty || _shade.last.to != null) &&
              !(_shade.lastOrNull?.to?.isAfter(shadeState!.lastChanged!) ??
                  false))
            (from: shadeState!.lastChanged!, to: null),
        ];
        final legendText = TextStyle(
          fontSize: z.legendFont,
          fontWeight: t.linen ? FontWeight.w500 : null,
          color: t.text.withValues(alpha: .8),
        );
        // A line of its own look is named by a piece of it, others by a dot.
        final strokes =
            !bars && (z.legendUnder || _rows.any((r) => r['dashed'] == true));
        final sample = strokes ? 18.0 : 10.0;
        String lineName(int i) =>
            textOf(_rows[i]['name']) ?? scope.nameOf(states[i]) ?? _ids[i];
        Widget words(String name, double cap) => ConstrainedBox(
          constraints: BoxConstraints(maxWidth: cap),
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: legendText,
          ),
        );
        Widget named(int i, double cap) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (strokes)
              CustomPaint(
                size: Size(sample, 4),
                painter: _LineSample(
                  color: lines[i].color,
                  dashed: lines[i].dashed,
                ),
              )
            else
              Container(
                width: sample,
                height: sample,
                decoration: BoxDecoration(
                  color: lines[i].color,
                  shape: BoxShape.circle,
                ),
              ),
            const SizedBox(width: 7),
            words(lineName(i), cap),
          ],
        );
        final shadeName = shadeColor == null || !z.shadeNamed
            ? null
            : scope.nameOf(shadeState) ?? shadeId!;
        Widget shaded(double cap) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: shadeColor!.withValues(alpha: .4),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 7),
            words(shadeName!, cap),
          ],
        );
        final side = switch (align) {
          MainAxisAlignment.center => 0.0,
          MainAxisAlignment.end => 1.0,
          _ => -1.0,
        };
        final valueText = TextStyle(
          fontSize: z.valueFont,
          // Inter, a thinner light than the app's Rubik, close to the
          // Roboto Light Home Assistant draws these in.
          fontFamily: t.fontFamily ?? 'Inter',
          fontWeight: t.linen ? FontWeight.w700 : FontWeight.w300,
          fontVariations: t.linen ? null : const [FontVariation.weight(250)],
          color: t.text.withValues(alpha: t.linen ? 1 : .78),
          height: 1.15,
        );
        final unitText = TextStyle(
          fontSize: z.unitFont,
          fontFamily: t.fontFamily ?? 'Inter',
          fontWeight: t.linen ? FontWeight.w600 : FontWeight.w300,
          color: t.muted,
        );
        final nameText = TextStyle(
          fontSize: z.titleFont,
          fontWeight: FontWeight.w500,
          color: t.muted,
          height: z.compact ? MiniGraphSizes.nameLine : null,
        );
        final mark = FlashSlot(
          spec: widget.card.ruled?.iconFlash,
          preview: scope.preview,
          child: MdiIcon(
            name: icon,
            size: z.iconSize,
            color: t.haColors ? t.domainColor(first) : t.muted,
            fallback: Icons.show_chart,
          ),
        );
        // Home Assistant keeps the unit of a sensor that is unavailable.
        String unitOf(int i) => states[i]?.unavailable ?? true
            ? ''
            : '${states[i]?.attributes['unit_of_measurement'] ?? ''}';
        // How wide a name may be for those of the lines [named] and of the
        // shading to fit in [room], and no less than a few letters. With
        // [over] each is under its value and may be as wide as that.
        double Function(int i) capIn(
          double room,
          Iterable<int> named, {
          bool over = false,
        }) {
          final painter = TextPainter(
            maxLines: 1,
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          );
          final base = DefaultTextStyle.of(context).style.merge(legendText);
          double wide(String text, [TextStyle? style]) {
            painter
              ..text = TextSpan(
                text: text,
                style: style == null ? base : base.merge(style),
              )
              ..layout();
            return painter.width.ceilToDouble();
          }

          final names = {for (final i in named) i: wide(lineName(i))};
          final values = {
            if (over)
              for (final i in named)
                i:
                    wide(value(states[i]), valueText) +
                    3 +
                    wide(unitOf(i), unitText),
          };
          final shadeWide = shadeName == null ? null : wide(shadeName);
          painter.dispose();
          final before = sample + 7;
          final least = z.legendFont * 4;
          final gaps =
              math.max(0, names.length + (shadeWide == null ? 0 : 1) - 1) *
              z.valueFont *
              1.1;
          // The columns their values make wider than their names, which
          // leave the others that much less.
          final byValue = <int>{};
          double cap;
          while (true) {
            final rest = names.keys.where((i) => !byValue.contains(i)).toList();
            cap = math.max(
              least,
              namesCap(
                [for (final i in rest) names[i]!, ?shadeWide],
                room -
                    gaps -
                    byValue.fold(0.0, (sum, i) => sum + values[i]!) -
                    rest.length * before -
                    (shadeWide == null ? 0 : 19),
              ),
            );
            final wider = rest
                .where(
                  (i) => (values[i] ?? 0) > before + math.min(names[i]!, cap),
                )
                .toList();
            if (wider.isEmpty) break;
            byValue.addAll(wider);
          }
          return (i) => math.max(cap, (values[i] ?? 0) - before);
        }

        return CardShell(
          scope: scope,
          // With no card the lines run on to the page's edges.
          clip: !widget.card.bare,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: z.top),
              // The name in the secondary color, the icon at the right, or
              // in front of the name with the value at the right.
              SizedBox(
                height: z.titleRow,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: z.side),
                  child: z.valueBeside
                      ? _NameAndValue(
                          name: shows('name') ? name : null,
                          nameStyle: nameText,
                          icon: shows('icon') ? mark : null,
                          iconSize: z.iconSize,
                          value: value(states[shown.single]),
                          valueStyle: valueText,
                          unit: unitOf(shown.single),
                          unitStyle: unitText,
                          height: z.titleRow,
                          top: graphNameAtTop(_config),
                        )
                      : Row(
                          children: [
                            if (shows('name'))
                              Expanded(
                                child: Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: nameText,
                                  // A row no taller than its text has no
                                  // room for the system's larger font, as
                                  // the value's has none.
                                  textScaler: z.compact
                                      ? MediaQuery.textScalerOf(
                                          context,
                                        ).clamp(maxScaleFactor: 1)
                                      : null,
                                ),
                              )
                            else
                              const Spacer(),
                            if (shows('icon')) mark,
                          ],
                        ),
                ),
              ),
              if (z.beforeValue > 0) SizedBox(height: z.beforeValue),
              if (shows('state') && !z.valueBeside)
                SizedBox(
                  height: z.stateRow,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: z.side),
                    // Smaller rather than cut when the values outgrow the
                    // card.
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final cap = z.legendUnder
                            ? capIn(box.maxWidth, shown, over: true)
                            : (int _) => double.infinity;
                        return FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment(side, z.compact ? -1 : .9),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final (n, i) in shown.indexed) ...[
                                if (n > 0) SizedBox(width: z.valueFont * 1.1),
                                // The value, its unit smaller beside its top.
                                _overName(
                                  z.legendUnder ? named(i, cap(i)) : null,
                                  switch (align) {
                                    MainAxisAlignment.center =>
                                      CrossAxisAlignment.center,
                                    MainAxisAlignment.end =>
                                      CrossAxisAlignment.end,
                                    _ => CrossAxisAlignment.start,
                                  },
                                  [
                                    Text(value(states[i]), style: valueText),
                                    Padding(
                                      padding: EdgeInsets.only(
                                        left: 3,
                                        top: z.valueFont * .2,
                                      ),
                                      child: Text(unitOf(i), style: unitText),
                                    ),
                                  ],
                                ),
                              ],
                              if (z.legendUnder && shadeName != null) ...[
                                SizedBox(width: z.valueFont * 1.1),
                                Padding(
                                  padding: EdgeInsets.only(
                                    top: z.valueFont * 1.15,
                                  ),
                                  child: shaded(cap(-1)),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              // A legend names the lines when there are several.
              if (legend)
                SizedBox(
                  height: z.legendRow,
                  // A name too long for the card is cut, and only a card
                  // too narrow for a few letters of each has them smaller.
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: z.side),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final all = _ids.length > 1
                            ? [for (var i = 0; i < _ids.length; i++) i]
                            : const <int>[];
                        final cap = capIn(box.maxWidth, all);
                        // Starts where the values do.
                        return FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment(side, 0),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final i in all) ...[
                                if (i > 0) SizedBox(width: z.valueFont * 1.1),
                                named(i, cap(i)),
                              ],
                              if (shadeName != null) ...[
                                if (all.isNotEmpty)
                                  SizedBox(width: z.valueFont * 1.1),
                                shaded(cap(-1)),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              if (z.infoShown) ..._info(context, z, decimals),
              SizedBox(height: z.beforeGraph),
              if (show['graph'] != false)
                Expanded(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: GraphPainter(
                        lines: lines,
                        barEdges: edges,
                        stacked: _config['stacked'] == true,
                        inset: widget.card.bare ? 0 : z.side,
                        latest: !bars && show['latest'] == true,
                        labelsRight: _config['labels_side'] == 'right',
                        shade: shadeColor == null ? const [] : shade,
                        shadeColor: shadeColor,
                        band: graphBand(_config['band']),
                        bandColor: t.text.withValues(alpha: t.dark ? .10 : .07),
                        width:
                            (_config['line_width'] is num
                                    ? (_config['line_width'] as num).toDouble()
                                    : 5.0)
                                .clamp(1.0, 10.0),
                        smooth: _config['smoothing'] != false,
                        fill: shows('fill'),
                        valueLabel: z.valueAxis
                            ? (v, step) => _axisNumber(v, step, decimals)
                            : null,
                        unit: _sharedUnit(states),
                        timeLabel: z.timeAxis ? _axisTime(context) : null,
                        timeRow: z.timeRow,
                        valueRow: z.valueRow,
                        labelStyle: TextStyle(
                          fontSize: z.axisFont,
                          fontFamily: t.fontFamily,
                          color: t.muted,
                          // A soft halo keeps a label legible over a line.
                          shadows: [
                            Shadow(
                              color: (t.dark ? Colors.black : Colors.white)
                                  .withValues(alpha: .75),
                              blurRadius: 3,
                            ),
                          ],
                        ),
                        gridColor: t.muted.withValues(alpha: .18),
                        lowerBound: graphBound(_config['lower_bound']),
                        upperBound: graphBound(_config['upper_bound']),
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// A Mini graph's name and its only value on one line (#2117): the icon and
/// the name at the left, the value at the right, on one baseline or with
/// [top] from one height down (#2152). Where they do not fit the icon goes
/// first, then the value is drawn smaller, and then the name is cut.
class _NameAndValue extends StatelessWidget {
  const _NameAndValue({
    required this.name,
    required this.nameStyle,
    required this.icon,
    required this.iconSize,
    required this.value,
    required this.valueStyle,
    required this.unit,
    required this.unitStyle,
    required this.height,
    required this.top,
  });

  final String? name;
  final TextStyle nameStyle;
  final Widget? icon;
  final double iconSize;
  final String value;
  final TextStyle valueStyle;
  final String unit;
  final TextStyle unitStyle;
  final double height;

  /// Whether the tops of the name and of the value are level, and not what
  /// they stand on.
  final bool top;

  /// How tall a capital or a digit is in each font a skin draws these in,
  /// for its size.
  static double _capOf(String? font) => switch (font) {
    'Inter' => .727,
    'Montserrat' => .7,
    'PatrickHand' => .661,
    _ => .716,
  };

  static const _gap = 10.0;
  static const _iconGap = 8.0;
  static const _unitGap = 3.0;

  /// The smallest the value is drawn for the sake of the name.
  static const _smallest = .65;

  /// The smallest text it is drawn in at all, before it is cut: only a
  /// state made of words comes to that.
  static const _leastText = 11.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final painter = TextPainter(
        maxLines: 1,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      );
      final base = DefaultTextStyle.of(context).style;
      ({double width, double height, double baseline}) size(
        String text,
        TextStyle style,
      ) {
        painter
          ..text = TextSpan(text: text, style: base.merge(style))
          ..layout();
        return (
          width: painter.width.ceilToDouble(),
          height: painter.height,
          baseline: painter.computeDistanceToActualBaseline(
            TextBaseline.alphabetic,
          ),
        );
      }

      final words = name == null ? null : size(name!, nameStyle);
      final number = size(value, valueStyle);
      final measure = size(unit, unitStyle);
      final unitGap = unit.isEmpty ? 0.0 : _unitGap;
      final valueWide = number.width + measure.width;
      final em = nameStyle.fontSize!;
      final wide = words?.width ?? 0;
      // The room of the name and of the value, without what is around them.
      final all = box.maxWidth - (words == null ? 0 : _gap) - unitGap;
      final forIcon = iconSize + _iconGap;
      // A name is owed a word or so before the rest gives way to it, and a
      // few letters after that.
      final word = math.min(wide, em * 7);
      final withIcon =
          icon != null && (words == null || forIcon + word + valueWide <= all);
      final room = math.max(1.0, all - (withIcon ? forIcon : 0));
      final letters = math.min(
        math.min(wide, em * 4),
        // Less on a very narrow card, where a number needs it more.
        math.max(room / 3, room - valueWide / 2),
      );
      final least = math.min(_smallest, _leastText / valueStyle.fontSize!);
      var scale = valueWide <= 0
          ? 1.0
          : math
                .min(
                  math.max(_smallest, (room - word) / valueWide),
                  (room - letters) / valueWide,
                )
                .clamp(least, 1.0);
      var drawn = number, drawnUnit = measure;
      if (scale < 1) {
        // Text at a smaller size is not narrower by quite as much, so what
        // it takes is measured and a little more taken off.
        final kept = room - word >= valueWide * _smallest ? word : letters;
        for (var i = 0; i < 4; i++) {
          drawn = size(value, valueStyle.apply(fontSizeFactor: scale));
          drawnUnit = size(unit, unitStyle.apply(fontSizeFactor: scale));
          final over = drawn.width + drawnUnit.width - (room - kept);
          if (over <= 0 || scale <= least) break;
          scale = math.max(least, scale * (1 - (over + .5) / valueWide));
        }
      }
      painter.dispose();
      double capOf(TextStyle style, [double by = 1]) {
        final own = base.merge(style);
        return own.fontSize! * by * _capOf(own.fontFamily);
      }

      // What is level sits where the value has it at its full size, so the
      // names of cards side by side line up whatever their values take. A
      // name larger than the value moves it as far as it needs to fit.
      final full = (height - number.height) / 2 + number.baseline;
      final numberCap = top ? capOf(valueStyle) : 0.0;
      final wordsCap = top ? capOf(nameStyle) : 0.0;
      final level = words == null
          ? full - numberCap
          : math.max(
              math.max(number.baseline - numberCap, words.baseline - wordsCap),
              math.min(
                full - numberCap,
                height - (words.height - words.baseline + wordsCap),
              ),
            );
      final valueTop =
          level + (top ? capOf(valueStyle, scale) : 0) - drawn.baseline;
      final nameTop = words == null ? 0.0 : level + wordsCap - words.baseline;
      // The middle of the name, or of where one would be.
      final middle = words == null ? height / 2 : nameTop + words.height / 2;
      Widget at(double top, Widget child) => Padding(
        padding: EdgeInsets.only(top: math.max(0, top)),
        child: child,
      );
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (withIcon) ...[
            at(math.min(middle - iconSize / 2, height - iconSize), icon!),
            const SizedBox(width: _iconGap),
          ],
          Expanded(
            child: words == null
                ? const SizedBox.shrink()
                : at(
                    nameTop,
                    Text(
                      name!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: nameStyle,
                    ),
                  ),
          ),
          if (words != null) const SizedBox(width: _gap),
          at(
            valueTop,
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: math.max(0, room - letters - drawnUnit.width),
              ),
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: valueStyle.apply(fontSizeFactor: scale),
              ),
            ),
          ),
          if (unit.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(
                left: _unitGap,
                top: math.max(0, valueTop + valueStyle.fontSize! * scale * .2),
              ),
              child: Text(
                unit,
                maxLines: 1,
                softWrap: false,
                style: unitStyle.apply(fontSizeFactor: scale),
              ),
            ),
        ],
      );
    },
  );
}

/// A Mini graph's `band`: a range of values shaded across the graph, with
/// a name inside it, such as a room's good temperatures. Null without both
/// of its ends.
({double from, double to, String name})? graphBand(Object? raw) =>
    switch (raw) {
      {'from': final num from, 'to': final num to} when from != to => (
        from: math.min(from, to).toDouble(),
        to: math.max(from, to).toDouble(),
        name: textOf(raw['name'])?.trim() ?? '',
      ),
      _ => null,
    };

/// A short piece of a graph's line, as its legend names it.
class _LineSample extends CustomPainter {
  const _LineSample({required this.color, required this.dashed});

  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    if (!dashed) {
      canvas.drawLine(Offset(1.5, y), Offset(size.width - 1.5, y), paint);
      return;
    }
    for (var x = 1.5; x < size.width; x += 7) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + 2, size.width - 1.5), y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_LineSample old) =>
      old.color != color || old.dashed != dashed;
}

/// A Mini graph's measures, which its card draws by and the layout sizes
/// it with: the name row, the states, the legend for several entities and
/// the graph under them, whose height is mini-graph-card's `height` (150
/// by default) at the card's width, as its 500 wide drawing scales.
class MiniGraphSizes {
  /// The room the name's row has over and under its icon, half of it
  /// each.
  static const _titleAround = 12.0;

  /// The lines of the name and of the value in a compact header, for the
  /// size of their text, and how much of each is over its capitals or its
  /// digits.
  static const nameLine = 1.25;
  static const _nameOver = .28;
  static const _valueLine = 1.15;
  static const _valueOver = .2;

  MiniGraphSizes(DashboardCard card, this.m)
    : scale =
          (card.config['font_size'] is num
                  ? (card.config['font_size'] as num) / 100
                  : 1.0)
              .clamp(.5, 2.0)
              .toDouble(),
      nameScale =
          (card.config['name_size'] is num
                  ? (card.config['name_size'] as num) / 100
                  : 1.0)
              .clamp(.5, 2.0)
              .toDouble(),
      nameShown =
          !(card.config['show'] is Map &&
              (card.config['show'] as Map)['name'] == false),
      entities = card.entityRows.length,
      bare = card.bare,
      valueBeside = graphValueBeside(card.config),
      compact = graphCompactHeader(card.config),
      legendUnder =
          !graphValueBeside(card.config) &&
          graphNamesUnder(card.config) &&
          !(card.config['show'] is Map &&
              ((card.config['show'] as Map)['legend'] == false ||
                  (card.config['show'] as Map)['state'] == false)),
      shadeNamed =
          card.config['shade_entity'] is String &&
          !(card.config['show'] is Map &&
              (card.config['show'] as Map)['legend'] == false),
      legendShown =
          (card.entityRows.length > 1 ||
              card.config['shade_entity'] is String) &&
          !(card.config['show'] is Map &&
              (card.config['show'] as Map)['legend'] == false) &&
          !(!graphValueBeside(card.config) &&
              graphNamesUnder(card.config) &&
              !(card.config['show'] is Map &&
                  (card.config['show'] as Map)['state'] == false)),
      stateShown =
          !(card.config['show'] is Map &&
              (card.config['show'] as Map)['state'] == false),
      titleShown =
          !(card.config['show'] is Map &&
              (card.config['show'] as Map)['name'] == false &&
              (card.config['show'] as Map)['icon'] == false),
      infoShown =
          card.config['show'] is Map &&
          ((card.config['show'] as Map)['extrema'] == true ||
              (card.config['show'] as Map)['average'] == true),
      valueAxis =
          card.config['show'] is Map &&
          (card.config['show'] as Map)['labels'] == true,
      timeAxis =
          card.config['show'] is Map &&
          (card.config['show'] as Map)['time_labels'] == true,
      graphHeight = card.config['height'] is num
          ? (card.config['height'] as num).toDouble()
          : 150;

  final DashboardMetrics m;
  final double scale;

  /// The card's `name_size`: how large its name is next to its usual size.
  final double nameScale;
  final bool nameShown;
  final int entities;

  /// Whether the card has no background: the graph then starts where the
  /// headings of the page do.
  final bool bare;

  /// Whether the legend is a row of its own.
  final bool legendShown;

  /// Each line's name under its value instead, as [graphNamesUnder] says.
  final bool legendUnder;

  /// Whether the value is in the name's row and has none of its own, as
  /// [graphValueBeside] says.
  final bool valueBeside;

  /// Whether the rows over the graph are only as tall as their text, as
  /// [graphCompactHeader] says.
  final bool compact;

  /// Whether the legend names the entity the graph is shaded for.
  final bool shadeNamed;
  final bool stateShown;

  /// Whether the name or the icon shows: without either the state starts
  /// at the top, as in mini-graph-card.
  final bool titleShown;

  /// mini-graph-card's `show.extrema` or `show.average`: a row of Min,
  /// Avg and Max under the state.
  final bool infoShown;

  /// mini-graph-card's `show.labels`: values up the graph's left edge.
  final bool valueAxis;

  /// `show.time_labels`: times in a row under the graph.
  final bool timeAxis;
  final double graphHeight;

  double get axisFont => m.name * .8;

  /// The row the time labels take under the graph's lines.
  double get timeRow => timeAxis ? axisFont * 1.9 : 0;

  /// The room the value labels take above and below the graph's lines,
  /// so the lines keep their height.
  double get valueRow => valueAxis ? axisFont * 1.5 : 0;

  double get side => bare ? 4 : m.pad;

  /// The room over the first row. The name's row is taller than its icon,
  /// so less room over it leaves the icon as far from the card's top as
  /// from its side. In a compact header it is the text itself that is.
  double get top => bare
      ? m.gap / 2
      : compact
      ? math.max(
          0,
          m.pad -
              (nameShown
                  ? titleFont * _nameOver
                  : titleShown || !stateShown
                  ? 0
                  : valueFont * _valueOver),
        )
      : titleShown
      ? m.pad - _titleAround / 2
      : m.pad;
  double get titleFont => (m.name + 1) * nameScale;
  double get iconSize =>
      compact ? math.min(m.disc * .66, titleRow) : m.disc * .66;

  /// The room a name larger than usual needs, in the font with the tallest
  /// line.
  double get _largeName => nameShown && nameScale > 1 ? titleFont * 1.4 : 0;
  double get titleRow => !titleShown
      ? 0
      : compact
      ? (nameShown ? titleFont : m.name + 1) * nameLine
      : [
          iconSize + _titleAround,
          _largeName,
          if (valueBeside) valueFont * 1.25,
        ].reduce(math.max);

  /// What keeps the value off the name where their rows have no room to
  /// spare.
  double get beforeValue =>
      compact && titleShown && stateShown ? m.gap * .3 : 0;
  double get valueFont => m.title * 1.7 * scale;
  double get unitFont => valueFont * .48;
  double get stateRow => !stateShown || valueBeside
      ? 0
      : compact
      ? valueFont * _valueLine + (legendUnder ? legendFont * 1.4 : 0)
      : legendUnder
      ? valueFont * 1.25 + legendFont * 1.6
      : valueFont * 1.6;
  double get legendFont => m.name + 1;
  double get legendRow => legendShown ? legendFont * (compact ? 2 : 2.6) : 0;
  double get beforeGraph => m.gap * (compact ? .5 : 1.5);
  double get infoFont => m.name + 1;
  double get infoLine => 1.4;

  /// Three lines: the label, the value and when it was read, with a gap
  /// over them that keeps them off the state.
  double get infoRow => infoShown ? infoFont * infoLine * 3 + m.gap * 2 : 0;

  /// The height above the graph.
  double get head =>
      top +
      titleRow +
      beforeValue +
      stateRow +
      legendRow +
      infoRow +
      beforeGraph;

  /// The graph's height at [width], with the row of time labels under it
  /// and the room of the value labels above and below its lines.
  double graph(double width) =>
      (graphHeight * width / 500).clamp(24, 400).toDouble() +
      timeRow +
      valueRow * 2;
}

/// The height a Mini graph takes at [width] sized to its content.
double miniGraphHeight(DashboardCard card, double width, DashboardMetrics m) {
  final z = MiniGraphSizes(card, m);
  return z.head + z.graph(width);
}

/// Lines of readings over time across the whole box, sharing one value
/// scale, each over a fill in its color that fades to the bottom. With
/// [barEdges] they are bars, side by side where there are several.
class GraphPainter extends CustomPainter {
  GraphPainter({
    required this.lines,
    required this.width,
    required this.smooth,
    required this.fill,
    this.barEdges,
    this.stacked = false,
    this.inset = 0,
    this.valueLabel,
    this.unit,
    this.timeLabel,
    this.timeRow = 0,
    this.valueRow = 0,
    this.labelStyle,
    this.gridColor,
    this.lowerBound,
    this.upperBound,
    this.latest = false,
    this.labelsRight = false,
    this.shade = const [],
    this.shadeColor,
    this.band,
    this.bandColor,
  });

  /// mini-graph-card's `show.graph: bar`: where each bar starts, and where
  /// the last one ends. Null for lines. A line's points are then the bars,
  /// each at the edge it starts on.
  final List<DateTime>? barEdges;

  /// Whether the bars of several lines stand on each other, so a stack is
  /// as tall as their sum. Those under zero hang from it the same way.
  final bool stacked;

  /// The room the bars keep from the sides and the foot of the box, which
  /// lines run to: a bar would be cut by the card's round corner.
  final double inset;

  /// A dot on each line's newest reading.
  final bool latest;

  /// The values in a column of their own at the right end, each beside its
  /// line, rather than over the graph at its left.
  final bool labelsRight;

  /// The stretches of time shaded in [shadeColor] behind the lines, each
  /// to now when it has no end.
  final List<({DateTime from, DateTime? to})> shade;
  final Color? shadeColor;

  /// A range of values shaded in [bandColor] across the graph.
  final ({double from, double to, String name})? band;
  final Color? bandColor;

  /// mini-graph-card's `lower_bound` and `upper_bound`: a fixed end of the
  /// value scale, or a soft one that a reading past it widens. Null for
  /// an end that follows the readings.
  final ({double value, bool soft})? lowerBound;
  final ({double value, bool soft})? upperBound;

  /// mini-graph-card's `show.labels`: values at even steps up the left
  /// edge over faint lines across, on a scale stretched to the steps.
  /// Null for none.
  final String Function(double value, double step)? valueLabel;

  /// The unit beside the top value, when every line shares it.
  final String? unit;

  /// `show.time_labels`: times along a row of [timeRow] under the lines,
  /// at whole hours or days, over faint lines down. Null for none.
  final String Function(DateTime at, Duration step)? timeLabel;
  final double timeRow;

  /// The room the labeled values take above and below the lines.
  final double valueRow;
  final TextStyle? labelStyle;
  final Color? gridColor;

  /// Each line's color and readings, and the color_thresholds that color
  /// it by value instead, lowest first, empty for one color.
  final List<
    ({
      Color color,
      List<HistoryPoint> points,
      List<(double, Color)> thresholds,
      bool dashed,
    })
  >
  lines;

  /// mini-graph-card's `line_width`, in its drawing's units: it draws 500
  /// wide and scales to the card, so the line grows with the card.
  final double width;
  final bool smooth;
  final bool fill;

  /// A round step near [raw]: 1, 2 or 5 times a power of ten.
  static double niceStep(double raw) {
    if (raw <= 0 || !raw.isFinite) return 1;
    // A double power: an int one overflows past 1e18.
    final power = math
        .pow(10.0, (math.log(raw) / math.ln10).floor())
        .toDouble();
    final f = raw / power;
    final n = f < 1.5
        ? 1
        : f < 3
        ? 2
        : f < 7
        ? 5
        : 10;
    return n * power;
  }

  /// The step between time labels over [span]: whole hours or days, four
  /// or so across.
  static Duration timeStep(Duration span) {
    const hours = [1, 2, 3, 4, 6, 12, 24, 48, 72, 168, 336];
    for (final h in hours) {
      if (span.inMinutes / (h * 60) <= 5) return Duration(hours: h);
    }
    return Duration(hours: hours.last);
  }

  /// The times on [step] between [from] and [to], at whole hours of the
  /// day or local midnights.
  static List<DateTime> timeTicks(DateTime from, DateTime to, Duration step) {
    final hours = step.inHours;
    var at = DateTime(from.year, from.month, from.day);
    final out = <DateTime>[];
    while (!at.isAfter(to)) {
      if (at.isAfter(from)) out.add(at);
      at = hours < 24
          ? DateTime(at.year, at.month, at.day, at.hour + hours)
          : DateTime(at.year, at.month, at.day + hours ~/ 24);
    }
    return out;
  }

  /// [src] in [maxPoints] or so, keeping the lowest and the highest of each
  /// stretch, so no peak is lost.
  static List<HistoryPoint> thinPoints(List<HistoryPoint> src, int maxPoints) {
    if (src.length <= maxPoints || maxPoints < 4) return src;
    final out = <HistoryPoint>[src.first];
    final interior = src.length - 2;
    final buckets = (maxPoints - 2) ~/ 2;
    if (buckets <= 0) return [src.first, src.last];
    for (var b = 0; b < buckets; b++) {
      final start = 1 + (b * interior) ~/ buckets;
      final end = 1 + ((b + 1) * interior) ~/ buckets;
      if (start >= end) continue;
      var lo = src[start], hi = src[start];
      var loIdx = start, hiIdx = start;
      for (var i = start + 1; i < end; i++) {
        final p = src[i];
        if (p.value < lo.value) {
          lo = p;
          loIdx = i;
        }
        if (p.value > hi.value) {
          hi = p;
          hiIdx = i;
        }
      }
      if (loIdx == hiIdx) {
        out.add(lo);
      } else if (loIdx < hiIdx) {
        out
          ..add(lo)
          ..add(hi);
      } else {
        out
          ..add(hi)
          ..add(lo);
      }
    }
    out.add(src.last);
    return out;
  }

  @override
  void paint(Canvas canvas, Size full) {
    var totalPoints = 0;
    var lo = double.infinity, hi = -double.infinity;
    var t0 = 0x7fffffffffffffff, t1 = -0x8000000000000000;
    for (final l in lines) {
      totalPoints += l.points.length;
      for (final p in l.points) {
        if (p.value < lo) lo = p.value;
        if (p.value > hi) hi = p.value;
        final ms = p.at.millisecondsSinceEpoch;
        if (ms < t0) t0 = ms;
        if (ms > t1) t1 = ms;
      }
    }
    final edges = barEdges;
    final bars = edges != null;
    if (totalPoints < (bars ? 1 : 2)) return;
    if (bars) {
      t0 = edges.first.millisecondsSinceEpoch;
      t1 = edges.last.millisecondsSinceEpoch;
      if (_stacks) {
        // To the tallest stack, and always from zero: a stack cut short
        // would only shorten what is at its foot.
        final up = <DateTime, double>{}, down = <DateTime, double>{};
        for (final l in lines) {
          for (final p in l.points) {
            final sums = p.value < 0 ? down : up;
            sums[p.at] = (sums[p.at] ?? 0) + p.value;
          }
        }
        hi = up.values.fold(0, math.max);
        lo = down.values.fold(0, math.min);
      }
      // A bar's length is its value, so the scale starts at zero, unless
      // the readings are all so far from it that they would look the same.
      if (lo > 0 && (lo <= hi * .5 || hi - lo < 1e-6)) lo = 0;
      if (hi < 0 && (hi >= lo * .5 || hi - lo < 1e-6)) hi = 0;
      if (lo == 0 && hi == 0) hi = 1;
    }
    // The time labels take a row under the lines, and values at the right
    // a column beside them, once it is known how wide they are.
    final side = bars ? inset : 0.0;
    var size = Size(
      math.max(1, full.width - side * 2),
      math.max(1, full.height - timeRow - (timeRow > 0 ? 0 : side)),
    );
    // The bounds, as mini-graph-card takes them: a fixed one is the end,
    // a soft one the end unless a reading goes past it. Bounds that leave
    // no room between them are left out.
    final lower = lowerBound, upper = upperBound;
    final least = switch (lower) {
      null => lo,
      (value: final v, soft: true) => math.min(v, lo),
      (value: final v, soft: false) => v,
    };
    final most = switch (upper) {
      null => hi,
      (value: final v, soft: true) => math.max(v, hi),
      (value: final v, soft: false) => v,
    };
    final bounded =
        (lower != null || upper != null) &&
        most - least >= 1e-6 &&
        (most - least).isFinite;
    if (bounded) {
      (lo, hi) = (least, most);
    } else if (hi - lo < 1e-6) {
      lo -= 1;
      hi += 1;
    }
    final style = labelStyle ?? const TextStyle(fontSize: 11);
    TextPainter text(String s) =>
        TextPainter(
            text: TextSpan(text: s, style: style),
            maxLines: 1,
          )
          ..textDirection = ui.TextDirection.ltr
          ..layout();
    // Room for the stroke at the top and a little under the lowest value,
    // with [valueRow] more at each end for the labeled values, so the
    // lines keep their height: the highest label stands over its line
    // and the lowest hangs under its own.
    // Bars have their values beside them, so half a label over the top one
    // is all the room those take.
    final stroke = bars ? 0.0 : math.max(1.0, width * size.width / 500);
    final above = bars ? valueRow / 2 : valueRow;
    final below = bars ? 0.0 : valueRow;
    final inner = math.max(1.0, size.height - above - below);
    final top = above + stroke + 2;
    final zero = lo <= 0 && hi >= 0;
    // A lower bound is the bottom itself, so 15 out of 100 stands at 15%
    // of the height. So is the zero that bars stand on.
    final bottom = bounded && lower != null || bars && zero
        ? below + stroke / 2
        : below + inner * .12;
    // Labeled values, on the scale the lines have without them: round
    // steps inside the readings' range, as many as have room, else the
    // highest and lowest readings at the top and bottom, as
    // mini-graph-card's labels.
    var valueStep = 0.0;
    var valueTicks = <double>[];
    if (valueLabel != null) {
      final room = math.max(1.0, size.height - top - bottom);
      // A label's height and some air between lines: each label but the
      // lowest stands over its line.
      final gap = text('0').height * 1.4;
      valueStep = niceStep((hi - lo) / 3);
      while (valueStep.isFinite && valueStep / (hi - lo) * room < gap) {
        valueStep = niceStep(valueStep * 2);
      }
      for (
        var v = (lo / valueStep).ceil() * valueStep;
        v <= hi + valueStep * 1e-6;
        v += valueStep
      ) {
        valueTicks.add(v);
      }
      if (valueTicks.length < 2) {
        valueTicks = [lo, hi];
        valueStep = (hi - lo) < 10 ? .1 : 1;
      }
    }
    // Values written over bars would be hard to read, so those at the left
    // have a column of their own too.
    final beside = labelsRight || bars;
    var column = 0.0;
    if (valueLabel case final label? when beside) {
      for (final v in valueTicks) {
        final t = text(_valueText(label, v, valueStep, v == valueTicks.last));
        column = math.max(column, t.width);
        t.dispose();
      }
      column += bars ? 8 : 14;
      size = Size(math.max(1, size.width - column), size.height);
    } else if (latest) {
      // Room for the dot on the newest reading.
      size = Size(math.max(1, full.width - stroke * 2.2), size.height);
    }
    final span = math.max(1, t1 - t0);
    Offset at(HistoryPoint p) => Offset(
      (p.at.millisecondsSinceEpoch - t0) / span * size.width,
      top + (1 - (p.value - lo) / (hi - lo)) * (size.height - top - bottom),
    );
    // A line colored by value: each threshold's color at the height its
    // value stands on the graph, blending between them, the lowest below
    // and the highest above, as mini-graph-card's smooth transition.
    Shader? byValue(
      List<(double, Color)> thresholds, {
      double alpha = 1,
      bool fadeBottom = false,
    }) {
      if (thresholds.isEmpty) return null;
      final usable = size.height - top - bottom;
      double fromBottom(double v) =>
          ((size.height - (top + (1 - (v - lo) / (hi - lo)) * usable)) /
                  size.height)
              .clamp(0.0, 1.0);
      final stops = [for (final (v, _) in thresholds) fromBottom(v)];
      for (var i = 1; i < stops.length; i++) {
        if (stops[i] < stops[i - 1]) stops[i] = stops[i - 1];
      }
      if (!fadeBottom) {
        return ui.Gradient.linear(Offset(0, size.height), Offset.zero, [
          for (final (_, c) in thresholds) c.withValues(alpha: alpha),
        ], stops);
      }
      // Bake the top-to-bottom alpha fade directly into the vertical
      // threshold stops so the fill paints in one pass without saveLayer.
      double fadeAt(double s) => alpha * ((34 / 255) + (221 / 255) * s);
      final fadedStops = <double>[];
      final fadedColors = <Color>[];
      void push(double s, Color c) {
        fadedStops.add(s);
        fadedColors.add(c.withValues(alpha: fadeAt(s)));
      }

      if (stops.first > 0) push(0, thresholds.first.$2);
      for (var i = 0; i < stops.length; i++) {
        push(stops[i], thresholds[i].$2);
        if (i + 1 < stops.length) {
          final s0 = stops[i], s1 = stops[i + 1];
          final c0 = thresholds[i].$2, c1 = thresholds[i + 1].$2;
          if (c0 != c1 && s1 - s0 > .15) {
            for (var k = 1; k <= 3; k++) {
              final t = k / 4;
              push(s0 + (s1 - s0) * t, Color.lerp(c0, c1, t)!);
            }
          }
        }
      }
      if (stops.last < 1) push(1, thresholds.last.$2);
      return ui.Gradient.linear(
        Offset(0, size.height),
        Offset.zero,
        fadedColors,
        fadedStops,
      );
    }

    canvas
      ..save()
      ..translate(side + (labelsRight ? 0 : column), 0);
    // What is shaded lies behind everything else.
    if (band case final b?) {
      final usable = size.height - top - bottom;
      double y(double v) => (top + (1 - (v - lo) / (hi - lo)) * usable)
          .clamp(0.0, size.height)
          .toDouble();
      final box = Rect.fromLTRB(0, y(b.to), size.width, y(b.from));
      if (box.height > 1) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(box, const Radius.circular(4)),
          Paint()..color = bandColor ?? const Color(0x14808080),
        );
        if (b.name.isNotEmpty) {
          final t = text(b.name);
          if (t.height + 4 <= box.height) {
            // Clear of values written over the graph at its left.
            t.paint(
              canvas,
              Offset(
                valueLabel != null && !beside
                    ? math.max(8, size.width - t.width - 8)
                    : 8,
                box.top + 3,
              ),
            );
          }
          t.dispose();
        }
      }
    }
    if (shadeColor case final color?) {
      final paint = Paint()..color = color;
      for (final s in shade) {
        double x(int ms) => ((ms - t0) / span).clamp(0.0, 1.0) * size.width;
        final from = x(s.from.millisecondsSinceEpoch);
        // The last bar ends later than now.
        final to = x(
          s.to?.millisecondsSinceEpoch ??
              math.min(t1, DateTime.now().millisecondsSinceEpoch),
        );
        if (to - from < .5) continue;
        canvas.drawRRect(
          RRect.fromLTRBR(from, 0, to, size.height, const Radius.circular(4)),
          paint,
        );
      }
    }
    final grid = Paint()
      ..color = gridColor ?? const Color(0x22FFFFFF)
      ..strokeWidth = 1;
    final labels = <(TextPainter, Offset)>[];
    if (valueLabel case final label?) {
      final usable = size.height - top - bottom;
      for (final (i, v) in valueTicks.indexed) {
        final y = top + (1 - (v - lo) / (hi - lo)) * usable;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
        final t = text(
          _valueText(label, v, valueStep, i == valueTicks.length - 1),
        );
        if (beside) {
          final x = labelsRight ? size.width + column - t.width : -8 - t.width;
          labels.add((t, Offset(x, y - t.height / 2)));
          continue;
        }
        // The lowest under its line and the others over theirs, away from
        // the room between them.
        final ty = i == 0 ? y + 1 : y - t.height - 1;
        labels.add((t, Offset(4, ty)));
      }
    }
    if (timeLabel case final label? when bars) {
      for (final (t, x) in _barTimes(label, edges, size.width, text)) {
        labels.add((
          t,
          Offset(x - t.width / 2, size.height + (timeRow - t.height) / 2),
        ));
      }
    } else if (timeLabel case final label?) {
      final from = DateTime.fromMillisecondsSinceEpoch(t0);
      final to = DateTime.fromMillisecondsSinceEpoch(t1);
      final step = timeStep(to.difference(from));
      for (final at in timeTicks(from, to, step)) {
        final x = (at.millisecondsSinceEpoch - t0) / span * size.width;
        final t = text(label(at, step));
        // A label cut by an edge is left out, its line with it.
        if (x - t.width / 2 < 2 || x + t.width / 2 > size.width - 2) continue;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
        labels.add((
          t,
          Offset(x - t.width / 2, size.height + (timeRow - t.height) / 2),
        ));
      }
    }

    // Readings past a fixed bound stay inside the graph.
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    if (bars) {
      final usable = size.height - top - bottom;
      double y(double v) => top + (1 - (v - lo) / (hi - lo)) * usable;
      if (_stacks) {
        _paintStacks(canvas, size, edges, y);
      } else {
        _paintBars(canvas, size, edges, y, zero ? y(0) : size.height);
      }
    }
    // Fills first, so every line draws over them.
    final maxPts = math.max(120, (size.width * .8).ceil());
    final paths = <(Color, Shader?, Path, bool)>[];
    final ends = <(Color, Offset)>[];
    for (final l in lines) {
      if (bars || l.points.length < 2) continue;
      final sampled = thinPoints(l.points, maxPts);
      final pts = [for (final p in sampled) at(p)];
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        if (!smooth) {
          path.lineTo(pts[i].dx, pts[i].dy);
          continue;
        }
        // A cubic through each point, its handles from the neighbors.
        final p0 = pts[math.max(0, i - 2)], p1 = pts[i - 1], p2 = pts[i];
        final p3 = pts[math.min(pts.length - 1, i + 1)];
        path.cubicTo(
          p1.dx + (p2.dx - p0.dx) / 6,
          p1.dy + (p2.dy - p0.dy) / 6,
          p2.dx - (p3.dx - p1.dx) / 6,
          p2.dy - (p3.dy - p1.dy) / 6,
          p2.dx,
          p2.dy,
        );
      }
      paths.add((l.color, byValue(l.thresholds), path, l.dashed));
      if (latest) {
        // In the color its value has, where values have colors.
        ends.add((
          l.thresholds.isEmpty
              ? l.color
              : blendStops(l.points.last.value, l.thresholds),
          pts.last,
        ));
      }
      // A dashed line is one to compare with, so nothing is filled under it.
      if (fill && !l.dashed) {
        final area = Path.from(path)
          ..lineTo(pts.last.dx, size.height)
          ..lineTo(pts.first.dx, size.height)
          ..close();
        final colored = byValue(l.thresholds, alpha: .3, fadeBottom: true);
        if (colored != null) {
          canvas.drawPath(area, Paint()..shader = colored);
          continue;
        }
        canvas.drawPath(
          area,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                l.color.withValues(alpha: .28),
                l.color.withValues(alpha: .04),
              ],
            ).createShader(Offset.zero & size),
        );
      }
    }
    for (final (color, shader, path, dashed) in paths) {
      canvas.drawPath(
        dashed ? _dashes(path, stroke) : path,
        Paint()
          ..color = color
          ..shader = shader
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    canvas.restore();
    for (final (color, end) in ends) {
      canvas.drawCircle(
        Offset(end.dx, end.dy.clamp(0.0, size.height).toDouble()),
        stroke * 1.8,
        Paint()..color = color,
      );
    }
    for (final (t, at) in labels) {
      t.paint(canvas, at);
      t.dispose();
    }
    canvas.restore();
  }

  /// The bars, those of one stretch of time side by side, from [base] to
  /// where [y] has their value.
  void _paintBars(
    Canvas canvas,
    Size size,
    List<DateTime> edges,
    double Function(double value) y,
    double base,
  ) {
    final slot = size.width / (edges.length - 1);
    final gap = slot < 3 ? 0.0 : (slot * .24).clamp(1.0, 10.0).toDouble();
    final group = slot - gap;
    final between = lines.length > 1 && group / lines.length >= 4 ? 1.5 : 0.0;
    final wide = math.max(
      .5,
      (group - between * (lines.length - 1)) / lines.length,
    );
    final round = Radius.circular(math.min(wide * .3, 5));
    for (final (n, l) in lines.indexed) {
      final path = Path();
      var i = 0;
      for (final p in l.points) {
        while (i < edges.length - 2 && edges[i].isBefore(p.at)) {
          i++;
        }
        if (p.value == 0) continue;
        final left = i * slot + gap / 2 + n * (wide + between);
        final end = y(p.value);
        // One too small to see is a sliver.
        final up = end <= base;
        final tall = math.max(1.5, (base - end).abs());
        final bar = RRect.fromRectAndCorners(
          Rect.fromLTWH(left, up ? base - tall : base, wide, tall),
          topLeft: up ? round : Radius.zero,
          topRight: up ? round : Radius.zero,
          bottomLeft: up ? Radius.zero : round,
          bottomRight: up ? Radius.zero : round,
        );
        if (l.thresholds.isEmpty) {
          path.addRRect(bar);
        } else {
          // In the color its value has.
          canvas.drawRRect(
            bar,
            Paint()..color = blendStops(p.value, l.thresholds),
          );
        }
      }
      if (l.thresholds.isEmpty) canvas.drawPath(path, Paint()..color = l.color);
    }
  }

  bool get _stacks => stacked && lines.length > 1;

  /// The bars of one stretch of time on each other, the first line's at
  /// zero, with a hair of room between them.
  void _paintStacks(
    Canvas canvas,
    Size size,
    List<DateTime> edges,
    double Function(double value) y,
  ) {
    final slot = size.width / (edges.length - 1);
    final gap = slot < 3 ? 0.0 : (slot * .24).clamp(1.0, 10.0).toDouble();
    final wide = math.max(.5, slot - gap);
    final round = Radius.circular(math.min(wide * .3, 5));
    // The line at each end of a stack, which has its round corners.
    final top = <DateTime, int>{}, foot = <DateTime, int>{};
    for (final (n, l) in lines.indexed) {
      for (final p in l.points) {
        if (p.value > 0) top[p.at] = n;
        if (p.value < 0) foot[p.at] = n;
      }
    }
    final up = <DateTime, double>{}, down = <DateTime, double>{};
    for (final (n, l) in lines.indexed) {
      final path = Path();
      var i = 0;
      for (final p in l.points) {
        while (i < edges.length - 2 && edges[i].isBefore(p.at)) {
          i++;
        }
        if (p.value == 0) continue;
        final over = p.value > 0;
        final sums = over ? up : down;
        final from = sums[p.at] ?? 0;
        final to = sums[p.at] = from + p.value;
        var near = y(from);
        final far = y(to);
        if (from != 0 && (far - near).abs() > 3) near += over ? -1 : 1;
        final last = (over ? top : foot)[p.at] == n;
        final bar = RRect.fromRectAndCorners(
          Rect.fromLTRB(
            i * slot + gap / 2,
            math.min(near, far),
            i * slot + gap / 2 + wide,
            math.max(near, far),
          ),
          topLeft: last && over ? round : Radius.zero,
          topRight: last && over ? round : Radius.zero,
          bottomLeft: last && !over ? round : Radius.zero,
          bottomRight: last && !over ? round : Radius.zero,
        );
        if (l.thresholds.isEmpty) {
          path.addRRect(bar);
        } else {
          canvas.drawRRect(
            bar,
            Paint()..color = blendStops(p.value, l.thresholds),
          );
        }
      }
      if (l.thresholds.isEmpty) canvas.drawPath(path, Paint()..color = l.color);
    }
  }

  /// The times under the bars, each under the bar that starts then: days
  /// where the bars or the labels are a day apart, as many as have room.
  List<(TextPainter, double)> _barTimes(
    String Function(DateTime at, Duration step) label,
    List<DateTime> edges,
    double width,
    TextPainter Function(String) text,
  ) {
    final count = edges.length - 1;
    final slot = width / count;
    final span = edges.last.difference(edges.first);
    final today = DateTime.utc(
      edges[count - 1].year,
      edges[count - 1].month,
      edges[count - 1].day,
    );
    for (final hours in const [1, 2, 3, 4, 6, 12, 24, 48, 72, 168, 336, 720]) {
      // Four or so times of a day are plenty.
      if (hours < 24 && span.inMinutes / (hours * 60) > 5) continue;
      final out = <(TextPainter, double)>[];
      var fits = true;
      var end = double.negativeInfinity;
      for (var i = 0; i < count; i++) {
        final at = edges[i];
        if (at.minute != 0 || at.second != 0) continue;
        if (hours < 24) {
          if (at.hour % hours != 0) continue;
        } else {
          final days = today
              .difference(DateTime.utc(at.year, at.month, at.day))
              .inDays;
          if (at.hour != 0 || days % (hours ~/ 24) != 0) continue;
        }
        // A weekday says which day only within a week.
        final step = hours >= 24 && span.inDays > 7
            ? const Duration(days: 7)
            : Duration(hours: hours);
        final t = text(label(at, step));
        final x = (i + .5) * slot;
        if (x - t.width / 2 < end + 6) fits = false;
        // One that is wider than its bar at an edge is left out.
        if (x - t.width / 2 < -2 || x + t.width / 2 > width + 2) {
          t.dispose();
          continue;
        }
        end = x + t.width / 2;
        out.add((t, x));
      }
      if (fits && out.isNotEmpty) return out;
      for (final (t, _) in out) {
        t.dispose();
      }
    }
    return const [];
  }

  String _valueText(
    String Function(double value, double step) label,
    double v,
    double step,
    bool top,
  ) {
    final u = unit;
    if (labelsRight && u != null && u.startsWith('°')) {
      return '${label(v, step)}°';
    }
    return top && u != null && u.isNotEmpty
        ? '${label(v, step)} $u'
        : label(v, step);
  }

  /// [path] in dashes with gaps between them as long as they look, for a
  /// line [stroke] thick with round ends.
  static Path _dashes(Path path, double stroke) {
    final on = stroke * 2, off = stroke * 2.4;
    final out = Path();
    for (final metric in path.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += on + off) {
        out.addPath(
          metric.extractPath(at, math.min(at + on, metric.length)),
          Offset.zero,
        );
      }
    }
    return out;
  }

  @override
  bool shouldRepaint(GraphPainter old) {
    if (width != old.width ||
        latest != old.latest ||
        labelsRight != old.labelsRight ||
        inset != old.inset ||
        stacked != old.stacked ||
        !listEquals(barEdges, old.barEdges) ||
        band != old.band ||
        bandColor != old.bandColor ||
        shadeColor != old.shadeColor ||
        !listEquals(shade, old.shade) ||
        smooth != old.smooth ||
        fill != old.fill ||
        unit != old.unit ||
        timeRow != old.timeRow ||
        valueRow != old.valueRow ||
        gridColor != old.gridColor ||
        labelStyle != old.labelStyle ||
        lowerBound != old.lowerBound ||
        upperBound != old.upperBound ||
        (valueLabel == null) != (old.valueLabel == null) ||
        (timeLabel == null) != (old.timeLabel == null) ||
        lines.length != old.lines.length) {
      return true;
    }
    for (var i = 0; i < lines.length; i++) {
      final a = lines[i], b = old.lines[i];
      if (a.color != b.color ||
          a.dashed != b.dashed ||
          !listEquals(a.thresholds, b.thresholds)) {
        return true;
      }
      if (!identical(a.points, b.points)) {
        if (a.points.length != b.points.length ||
            a.points.firstOrNull != b.points.firstOrNull ||
            a.points.lastOrNull != b.points.lastOrNull) {
          return true;
        }
        for (var j = 0; j < a.points.length; j++) {
          if (a.points[j] != b.points[j]) return true;
        }
      }
    }
    return false;
  }
}

/// The MDI icon for a Home Assistant weather condition.
String weatherConditionIcon(String? condition) => switch (condition) {
  'clear-night' => 'mdi:weather-night',
  'cloudy' => 'mdi:weather-cloudy',
  'exceptional' => 'mdi:alert-circle-outline',
  'fog' => 'mdi:weather-fog',
  'hail' => 'mdi:weather-hail',
  'lightning' => 'mdi:weather-lightning',
  'lightning-rainy' => 'mdi:weather-lightning-rainy',
  'partlycloudy' => 'mdi:weather-partly-cloudy',
  'pouring' => 'mdi:weather-pouring',
  'rainy' => 'mdi:weather-rainy',
  'snowy' => 'mdi:weather-snowy',
  'snowy-rainy' => 'mdi:weather-snowy-rainy',
  'sunny' => 'mdi:weather-sunny',
  'windy' => 'mdi:weather-windy',
  'windy-variant' => 'mdi:weather-windy-variant',
  _ => 'mdi:weather-cloudy',
};

/// The color a weather condition's icon wears: the sun warm, clouds grey,
/// rain and snow blue, a storm amber.
Color weatherConditionColor(String? condition) => switch (condition) {
  'sunny' => const Color(0xFFF9AB00),
  'clear-night' => const Color(0xFF7986CB),
  'partlycloudy' => const Color(0xFFF4B400),
  'rainy' || 'pouring' || 'hail' => const Color(0xFF4285F4),
  'snowy' || 'snowy-rainy' => const Color(0xFF81D4FA),
  'lightning' || 'lightning-rainy' => const Color(0xFFF4960B),
  _ => const Color(0xFF9AA0A6),
};

/// A clock's time, in light digits of [size]: with [seconds], they stand
/// small after the minutes with their tops on the tops of the digits, and
/// [amPm] under them. Without seconds, AM or PM follows the minutes small.
class ClockTime extends StatelessWidget {
  const ClockTime({
    super.key,
    required this.time,
    required this.size,
    required this.color,
    this.seconds,
    this.amPm,
    this.weight,
  });

  /// The digits' weight, light by default.
  final FontWeight? weight;

  final String time;
  final String? seconds;
  final String? amPm;
  final double size;
  final Color color;

  /// How tall digits stand over the baseline, for a size of 1.
  static const _digitHeight = .72;
  static final _minWidthCache = <Object, double>{};

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: size,
      fontWeight: weight ?? FontWeight.w300,
      color: color,
      height: 1,
      // Digits of one width, so the clock holds still as they change.
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final seconds = this.seconds;
    if (seconds == null) {
      return Text.rich(
        TextSpan(
          text: time,
          children: [
            if (amPm != null)
              TextSpan(
                text: ' $amPm',
                style: TextStyle(fontSize: size * .36),
              ),
          ],
        ),
        maxLines: 1,
        style: style,
      );
    }
    final small = size * .42;
    final secondsStyle = style.copyWith(fontSize: small);
    final amPmStyle = style.copyWith(
      fontSize: size * .3,
      fontWeight: weight ?? FontWeight.w400,
    );
    final scaler = MediaQuery.textScalerOf(context);
    // Measured in the style the text draws in, the inherited font included.
    final inherited = DefaultTextStyle.of(context).style;
    final dir = Directionality.of(context);
    final widthKey = (
      inherited.fontFamily,
      inherited.fontSize,
      inherited.fontWeight,
      size,
      amPm,
      weight,
      scaler,
      dir,
    );
    var minWidth = _minWidthCache[widthKey];
    if (minWidth == null) {
      double width(String? text, TextStyle s) {
        if (text == null) return 0;
        final painter = TextPainter(
          text: TextSpan(text: text, style: inherited.merge(s)),
          textDirection: dir,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final w = painter.width;
        painter.dispose();
        return w;
      }

      minWidth = [
        width(amPm, amPmStyle),
        for (var d = 0; d < 10; d++) width('$d$d', secondsStyle),
      ].reduce(math.max);
      if (_minWidthCache.length >= 64) _minWidthCache.clear();
      _minWidthCache[widthKey] = minWidth;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(time, maxLines: 1, style: style),
        SizedBox(width: size * .06),
        // On the time's baseline, then raised by the difference of the two
        // digit heights: the tops of the seconds meet the tops of the time.
        // AM or PM hangs under them and takes no height of the row, which
        // stays the time's own.
        Transform.translate(
          offset: Offset(0, -(size - small) * _digitHeight),
          // As wide as the widest two digits, or as AM or PM where that is
          // wider: the clock holds still as the seconds change, also in a
          // font whose digits differ in width.
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: minWidth),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Text(
                  seconds,
                  maxLines: 1,
                  softWrap: false,
                  style: secondsStyle,
                ),
                if (amPm != null)
                  Positioned(
                    left: 0,
                    top: small + size * .06,
                    child: Text(
                      amPm!,
                      maxLines: 1,
                      softWrap: false,
                      style: amPmStyle,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A Clock and weather card: the weather now as a big icon beside the
/// time, then a row for each day ahead with its icon, its low, a bar from
/// its low to its high on the week's scale and its high, today's marked
/// with the temperature now. Takes the weather `entity`, a
/// `temperature_sensor` for the temperature now, and `forecast_rows`.
class ClockWeatherCard extends StatefulWidget {
  const ClockWeatherCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<ClockWeatherCard> createState() => _ClockWeatherCardState();
}

class _LiveClockTime extends StatefulWidget {
  const _LiveClockTime({
    required this.showSeconds,
    required this.timeFormat,
    required this.hideAmPm,
    required this.size,
    required this.color,
    this.weight,
  });

  /// The digits' weight, light by default.
  final FontWeight? weight;

  final bool showSeconds;
  final String timeFormat;
  final bool hideAmPm;
  final double size;
  final Color color;

  @override
  State<_LiveClockTime> createState() => _LiveClockTimeState();
}

class _LiveClockTimeState extends State<_LiveClockTime> {
  Timer? _tick;
  bool _shown = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.valuesOf(context).enabled;
    _scheduleTick();
  }

  @override
  void didUpdateWidget(_LiveClockTime old) {
    super.didUpdateWidget(old);
    if (old.showSeconds != widget.showSeconds) _scheduleTick();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _scheduleTick() {
    _tick?.cancel();
    _tick = null;
    if (!_shown) return;
    final now = DateTime.now();
    final wait = widget.showSeconds
        ? Duration(milliseconds: 1000 - now.millisecond + 5)
        : Duration(
            seconds: 60 - now.second,
            milliseconds: -now.millisecond + 5,
          );
    _tick = Timer(wait, () {
      if (!mounted) return;
      setState(() {});
      _scheduleTick();
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final h24 = switch (widget.timeFormat) {
      '24' => true,
      '12' => false,
      _ => MediaQuery.alwaysUse24HourFormatOf(context),
    };
    final time = DateFormat(h24 ? 'HH:mm' : 'h:mm').format(now);
    final amPm = h24 || widget.hideAmPm ? null : DateFormat('a').format(now);
    final seconds = widget.showSeconds ? DateFormat('ss').format(now) : null;
    return RepaintBoundary(
      child: ClockTime(
        time: time,
        seconds: seconds,
        amPm: amPm,
        size: widget.size,
        color: widget.color,
        weight: widget.weight,
      ),
    );
  }
}

class _ClockWeatherCardState extends State<ClockWeatherCard> {
  String? _forecastOf;
  ValueListenable<List<Map>?>? _forecast;

  String? get _entity => widget.card.entity;

  /// Seconds after the minutes, on a card that shows its clock.
  bool get _seconds =>
      widget.card.config['show_seconds'] == true &&
      widget.card.config['hide_clock'] != true;

  @override
  void initState() {
    super.initState();
    _watch();
  }

  @override
  void didUpdateWidget(ClockWeatherCard old) {
    super.didUpdateWidget(old);
    if ((_forecasting ? _entity : null) != _forecastOf) _watch();
  }

  @override
  void dispose() {
    final was = _forecastOf;
    if (was != null) widget.scope.manager.releaseForecast(was);
    super.dispose();
  }

  /// Whether the card lists the days ahead, and so needs the forecast.
  bool get _forecasting => widget.card.config['hide_forecast_section'] != true;

  void _watch() {
    final was = _forecastOf;
    if (was != null) widget.scope.manager.releaseForecast(was);
    _forecastOf = _forecasting ? _entity : null;
    _forecast = _forecastOf == null
        ? null
        : widget.scope.manager.watchForecast(_forecastOf!);
  }

  /// The card's days in its padding, under the sky with the time and
  /// the weather now on it when the card shows one.
  Widget _underScene(
    ClockWeatherSizes z, {
    required String? condition,
    required SkyTime time,
    required String current,
    required BorderRadius sceneRadius,
    required Widget child,
  }) {
    if (!z.weatherScene) {
      return Padding(padding: EdgeInsets.all(z.pad), child: child);
    }
    final config = widget.card.config, t = widget.scope.theme;
    final shown = z.weather ? condition : null;
    // In the color that reads on this sky, which is a dark one at night on
    // a light card too.
    final ink = WeatherScene.ink(shown, time, t.dark);
    final scene = Stack(
      children: [
        Positioned.fill(
          child: WeatherScene(
            condition: shown,
            time: time,
            dark: t.dark,
            animate:
                !widget.scope.preview &&
                config['weather_scene_animation'] != false,
            borderRadius: sceneRadius,
          ),
        ),
        Positioned(
          left: z.pad + 2,
          right: z.pad,
          top: z.pad * .9,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (z.clock)
                  _LiveClockTime(
                    showSeconds: _seconds,
                    timeFormat: '${config['time_format'] ?? ''}',
                    hideAmPm: config['hide_am_pm'] == true,
                    size: z.timeFont,
                    color: ink,
                    weight: t.linen ? FontWeight.w700 : null,
                  ),
                if (current.isNotEmpty) ...[
                  if (z.clock) SizedBox(height: z.rowFont * .4),
                  Text(
                    current,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: z.clock ? z.rowFont : z.timeFont * .5,
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
    if (z.rows == 0) return scene;
    return Column(
      children: [
        SizedBox(height: z.scene, width: double.infinity, child: scene),
        Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(z.pad, z.pad * .6, z.pad, z.pad * .6),
            child: child,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, t = scope.theme, m = scope.metrics;
    final store = scope.manager.entities;
    final sensor = textOf(widget.card.config['temperature_sensor']);
    final z = ClockWeatherSizes(widget.card, m);
    final rowsWanted = z.rows;
    return ListenableBuilder(
      listenable: Listenable.merge([
        if (_entity != null) store.watch(_entity!),
        if (sensor != null) store.watch(sensor),
        store.watch('sun.sun'),
        ?_forecast,
      ]),
      builder: (context, _) {
        final weather = _entity == null ? null : store[_entity!];
        final condition = weather?.state;
        final unit = switch (weather?.attributes['temperature_unit']) {
          final String u when u.isNotEmpty => u,
          _ => '°C',
        };
        final nowTemp =
            double.tryParse(sensor == null ? '' : store[sensor]?.state ?? '') ??
            switch (weather?.attributes['temperature']) {
              final num n => n.toDouble(),
              _ => null,
            };
        // A day with a low and no high is the night left of today, from
        // an integration with a twice daily forecast.
        final days = [
          for (final f in _forecast?.value ?? const <Map>[])
            if (f['datetime'] is String &&
                (f['temperature'] is num || f['templow'] is num))
              (
                day: forecastDay(f['datetime']),
                condition: f['condition'] as String?,
                high: (f['temperature'] as num?)?.toDouble(),
                low: (f['templow'] as num?)?.toDouble(),
              ),
        ].where((d) => d.day != null).take(rowsWanted).toList();
        final config = widget.card.config;
        // The weather now in Home Assistant's words, and the temperature,
        // under the clock. A card without its clock already has both in
        // the clock's place, and its settings have no Show current weather
        // to turn a kept show_current off with (#1886).
        final current =
            z.weather &&
                z.clock &&
                config['show_current'] == true &&
                condition != null
            ? [
                scope.manager.stateWord('weather', condition),
                if (nowTemp != null) '${nowTemp.round()}$unit',
              ].join(' · ')
            : null;
        // The week's scale for the bars, with today's temperature in it.
        final temps = [
          for (final d in days) ...[?d.high, ?d.low],
          ?nowTemp,
        ];
        final lo = temps.isEmpty ? 0.0 : temps.reduce(math.min);
        final hi = temps.isEmpty ? 1.0 : temps.reduce(math.max);
        final celsius = unit.contains('F')
            ? (double f) => (f - 32) * 5 / 9
            : (double c) => c;
        String deg(double? v) => v == null ? '' : '${v.round()}$unit';
        // The weather drawn as clock-weather-card draws it: a warm sun,
        // soft clouds, blue rain. Notebook keeps its ink icons and Linen has
        // them in the color of its lettering. A partly cloudy sky shows the
        // moon while the sun is down.
        final night = store['sun.sun']?.state == 'below_horizon';
        Widget glyph(String? condition, double size, {bool night = false}) =>
            t.sketch || t.linen
            ? MdiIcon(
                name: weatherConditionIcon(condition),
                size: size,
                color: t.linen ? t.text : weatherConditionColor(condition),
                fallback: Icons.cloud_outlined,
              )
            : WeatherGlyph(
                condition: condition,
                size: size,
                night: night,
                dark: t.dark,
              );
        final style = TextStyle(
          fontSize: z.rowFont,
          fontWeight: t.linen ? FontWeight.w500 : null,
          color: t.text,
        );
        final dayLabels = [for (final d in days) shortWeekdayName(d.day!)];
        final temperatures = [
          for (final d in days) ...[deg(d.low), deg(d.high)],
        ];
        final localClip =
            !widget.card.bare &&
            !t.glass &&
            !t.wood &&
            t.skin?.material == null &&
            !t.sketch;
        final ownCorners = localClip && cardRoundsOwnCorners(context);
        final cardCorner = Radius.circular(m.radius);
        final cardRadius = ownCorners
            ? BorderRadius.all(cardCorner)
            : BorderRadius.zero;
        final sceneRadius = !ownCorners
            ? BorderRadius.zero
            : z.rows == 0
            ? cardRadius
            : BorderRadius.vertical(top: cardCorner);
        return CardShell(
          scope: scope,
          clip: !localClip,
          child: Material(
            type: MaterialType.transparency,
            // A tap and a hold run the card's actions, more info on the
            // weather by default.
            child: InkWell(
              borderRadius: ownCorners ? cardRadius : null,
              onTap: runCardAction(
                scope,
                tapAction(widget.card, _entity),
                _entity,
              ),
              onLongPress: runCardAction(
                scope,
                holdAction(widget.card, _entity),
                _entity,
              ),
              child: _underScene(
                z,
                condition: condition,
                time: skyTimeOf(
                  store['sun.sun'],
                  DateTime.now(),
                  condition: condition,
                ),
                sceneRadius: sceneRadius,
                current: [
                  if (z.weather && condition != null) ...[
                    scope.manager.stateWord('weather', condition),
                    if (nowTemp != null) '${nowTemp.round()}$unit',
                  ],
                ].join(' · '),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // The weather now beside the time, or in its place, the
                    // temperature now over the weather in words.
                    if (z.top && !z.weatherScene)
                      SizedBox(
                        height: z.header,
                        child: Row(
                          children: [
                            if (z.weather)
                              SizedBox(
                                width: z.iconSize * 1.15,
                                child: Center(
                                  child: glyph(
                                    condition,
                                    z.iconSize * 1.1,
                                    night: night,
                                  ),
                                ),
                              ),
                            Expanded(
                              // Smaller rather than cut on a narrow card.
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (!z.clock) ...[
                                      Text(
                                        deg(nowTemp),
                                        maxLines: 1,
                                        style: TextStyle(
                                          fontSize: z.timeFont,
                                          fontWeight: FontWeight.w300,
                                          color: t.text.withValues(alpha: .8),
                                          height: 1,
                                        ),
                                      ),
                                      if (condition != null) ...[
                                        SizedBox(height: z.rowFont * .45),
                                        Text(
                                          scope.manager.stateWord(
                                            'weather',
                                            condition,
                                          ),
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize: z.rowFont,
                                            color: t.muted,
                                          ),
                                        ),
                                      ],
                                    ] else
                                      _LiveClockTime(
                                        showSeconds: _seconds,
                                        timeFormat:
                                            '${config['time_format'] ?? ''}',
                                        hideAmPm: config['hide_am_pm'] == true,
                                        size: z.timeFont,
                                        color: t.text.withValues(alpha: .8),
                                      ),
                                    if (current != null) ...[
                                      SizedBox(height: z.rowFont * .45),
                                      Text(
                                        current,
                                        maxLines: 1,
                                        style: TextStyle(
                                          fontSize: z.rowFont,
                                          color: t.muted,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (z.top && !z.weatherScene && days.isNotEmpty) ...[
                      SizedBox(height: z.ruleGap),
                      Container(height: 1, color: t.cardBorder),
                      SizedBox(height: z.ruleGap),
                    ],
                    for (final (i, d) in days.indexed)
                      SizedBox(
                        height: z.row,
                        // On a narrow card the icon goes and the columns
                        // tighten, so the bar keeps room between the temperatures.
                        child: LayoutBuilder(
                          builder: (context, box) {
                            final roomy = box.maxWidth >= z.rowFont * 19;
                            final gap = z.rowFont * (roomy ? .9 : .5);
                            // The day column and the temperature columns
                            // are as wide as their widest text when one is
                            // wider than usual, as at a large system font
                            // size or in a language with long day names,
                            // so none loses its last letters.
                            final day = math.max(
                              z.rowFont * 2.6,
                              _widestDrawn(context, dayLabels, style),
                            );
                            // The temperatures only widen while the bar
                            // keeps room between them.
                            final usual = z.rowFont * (roomy ? 3.6 : 2.9);
                            final spare =
                                box.maxWidth -
                                day -
                                (roomy ? z.rowFont * 1.9 : 0) -
                                2 * gap -
                                z.rowFont * 2;
                            final temp = math.max(
                              usual,
                              math.min(
                                _widestDrawn(context, temperatures, style),
                                spare / 2,
                              ),
                            );
                            return Row(
                              children: [
                                SizedBox(
                                  width: day,
                                  child: Text(
                                    dayLabels[i],
                                    maxLines: 1,
                                    overflow: TextOverflow.clip,
                                    style: style,
                                  ),
                                ),
                                if (roomy)
                                  SizedBox(
                                    width: z.rowFont * 1.9,
                                    child: Center(
                                      child: glyph(
                                        d.condition,
                                        z.rowFont * 1.6,
                                      ),
                                    ),
                                  ),
                                SizedBox(
                                  width: temp,
                                  child: Text(
                                    deg(d.low),
                                    maxLines: 1,
                                    textAlign: TextAlign.end,
                                    style: style,
                                  ),
                                ),
                                SizedBox(width: gap),
                                Expanded(
                                  child: Builder(
                                    builder: (_) {
                                      final lowVal = (d.low ?? d.high)!;
                                      final highVal = (d.high ?? d.low)!;
                                      return CustomPaint(
                                        painter: _TemperatureBar(
                                          lo: lo,
                                          hi: hi,
                                          low: lowVal,
                                          high: highVal,
                                          lowColor: t.temperature(
                                            celsius(lowVal),
                                          ),
                                          highColor: t.temperature(
                                            celsius(highVal),
                                          ),
                                          now: i == 0 ? nowTemp : null,
                                          track: t.box,
                                          knob: t.card,
                                          knobRim: t.text,
                                          thickness: t.linen ? 8 : 14,
                                        ),
                                        child: SizedBox(height: z.row),
                                      );
                                    },
                                  ),
                                ),
                                SizedBox(width: gap),
                                SizedBox(
                                  width: temp,
                                  child: Text(
                                    deg(d.high),
                                    maxLines: 1,
                                    style: style,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The width of the widest of [texts] as a [Text] under [context] draws
/// them in [style]: in the inherited font and at the system's font size.
double _widestDrawn(BuildContext context, List<String> texts, TextStyle style) {
  if (texts.isEmpty) return 0;
  final scaler = MediaQuery.textScalerOf(context);
  final drawn = DefaultTextStyle.of(context).style.merge(style);
  final dir = Directionality.of(context);
  final key = (
    texts.join('\n'),
    drawn.fontFamily,
    drawn.fontSize,
    drawn.fontWeight,
    drawn.letterSpacing,
    scaler,
    dir,
  );
  final cached = _widestDrawnCache[key];
  if (cached != null) return cached;
  var widest = 0.0;
  for (final text in texts) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: drawn),
      textDirection: dir,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    widest = math.max(widest, painter.width);
    painter.dispose();
  }
  // A whole pixel more than measured, so rounding never wraps a label in
  // a column that is exactly its width.
  widest = widest.ceilToDouble();
  if (_widestDrawnCache.length >= 64) _widestDrawnCache.clear();
  return _widestDrawnCache[key] = widest;
}

final _widestDrawnCache = <Object, double>{};

/// A Clock and weather card's measures, which it draws by and the layout
/// sizes it with: the time and the weather now, a rule, and a row for each
/// day it lists (`forecast_rows`, 3 by default).
class ClockWeatherSizes {
  ClockWeatherSizes(DashboardCard card, this.m)
    : weatherScene =
          card.config['weather_scene'] == true &&
          !(card.config['hide_clock'] == true &&
              card.config['hide_weather'] == true),
      clock = card.config['hide_clock'] != true,
      weather = card.config['hide_weather'] != true,
      rows = card.config['hide_forecast_section'] == true
          ? 0
          : card.config['forecast_rows'] is int
          ? (card.config['forecast_rows'] as int).clamp(1, 7)
          : 3;

  final DashboardMetrics m;

  /// What it shows: the time (`hide_clock` off), the weather now
  /// (`hide_weather` off) and the days ahead, none with
  /// clock-weather-card's `hide_forecast_section`.
  final bool clock;
  final bool weather;
  final int rows;

  /// Whether the time stands over a sky across the card's top, with
  /// the weather now under it in words.
  final bool weatherScene;

  /// The sky's height.
  double get scene => m.title * 7;

  /// The time and the weather now share the top, which goes when both do.
  bool get top => clock || weather;

  double get pad => m.pad;
  double get timeFont => m.title * 2.5;
  double get header => m.title * 5.2;
  double get iconSize => header * .92;
  double get ruleGap => m.gap;
  double get rowFont => m.name + .5;
  double get row => rowFont * 2.05;

  double get height => weatherScene
      ? scene + (rows > 0 ? 1.2 * pad + rows * row : 0)
      : 2 * pad +
            (top ? header : 0) +
            (top && rows > 0 ? 2 * ruleGap + 1 : 0) +
            rows * row;
}

/// The height a Clock and weather card takes sized to its content.
double clockWeatherHeight(DashboardCard card, DashboardMetrics m) =>
    ClockWeatherSizes(card, m).height;

/// A forecast row's bar: a track across the week's range, the day's span
/// from its low to its high in the colors of those temperatures, and for
/// today a ring at the temperature now.
class _TemperatureBar extends CustomPainter {
  const _TemperatureBar({
    required this.lo,
    required this.hi,
    required this.low,
    required this.high,
    required this.lowColor,
    required this.highColor,
    required this.now,
    required this.track,
    required this.knob,
    required this.knobRim,
    this.thickness = 14,
  });

  final double thickness;
  final double lo, hi, low, high;
  final Color lowColor, highColor;
  final double? now;
  final Color track, knob, knobRim;

  @override
  void paint(Canvas canvas, Size size) {
    // A bar about as thick as clock-weather-card's, today's ring wider.
    final h = math.min(size.height * .5, thickness);
    final y = size.height / 2;
    final r = Radius.circular(h / 2);
    canvas.drawRRect(
      RRect.fromLTRBR(0, y - h / 2, size.width, y + h / 2, r),
      Paint()..color = track,
    );
    final range = math.max(1e-6, hi - lo);
    double x(double v) => ((v - lo) / range).clamp(0.0, 1.0) * size.width;
    final from = x(low), to = math.max(x(high), x(low) + h);
    final span = Rect.fromLTRB(from, y - h / 2, to, y + h / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(span, r),
      Paint()
        ..shader = LinearGradient(
          colors: [lowColor, highColor],
        ).createShader(span),
    );
    final n = now;
    if (n != null) {
      final c = Offset(x(n).clamp(h / 2, size.width - h / 2), y);
      final ring = math.max(h * .7, math.min(size.height * .3, 6.5));
      canvas.drawCircle(c, ring, Paint()..color = knob);
      canvas.drawCircle(
        c,
        ring,
        Paint()
          ..color = knobRim
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_TemperatureBar old) =>
      old.lo != lo ||
      old.hi != hi ||
      old.low != low ||
      old.high != high ||
      old.lowColor != lowColor ||
      old.highColor != highColor ||
      old.now != now ||
      old.track != track ||
      old.knob != knob ||
      old.knobRim != knobRim ||
      old.thickness != thickness;
}
