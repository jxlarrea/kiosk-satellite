import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/locale_dates.dart';
import '../../l10n/generated/ui_strings.dart';
import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_history.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'graph_cards.dart' show GraphPainter;

/// The history of an entity in its more info dialog (#2138): a line for a
/// number, a line with its target for a thermostat, a bar with a color for
/// each state for the rest and the times of a button or an event. A touch
/// or a drag on the graph reads that moment.

/// The time the history goes by. Tests set their own.
@visibleForTesting
DateTime Function() historyClock = DateTime.now;

/// How long the moment touched stays read after the finger is lifted.
const _touchHolds = Duration(seconds: 5);

/// How often the history is read again while it is on screen, as Home
/// Assistant's own does.
const _refresh = Duration(minutes: 1);

/// How long an entity that no card shows has to say its state, which what to
/// ask for goes by, before its history is asked for without.
const _stateWait = Duration(seconds: 3);

/// The rows of the list of changes, and how many show without a scroll.
const _rowHeight = 40.0;

class MoreInfoHistory extends StatefulWidget {
  const MoreInfoHistory({
    super.key,
    required this.scope,
    required this.entityId,
    required this.state,
    required this.graphHeight,
    required this.rows,
  });

  final CardScope scope;
  final String entityId;

  /// The entity's state now, which the graph ends in.
  final EntityState? state;

  /// How tall the graph of a number is, without the times under it.
  final double graphHeight;

  /// How many changes show in the list under the bar before it scrolls.
  final int rows;

  @override
  State<MoreInfoHistory> createState() => _MoreInfoHistoryState();
}

class _MoreInfoHistoryState extends State<MoreInfoHistory> {
  HistoryRange _range = HistoryRange.day;

  /// What Home Assistant answered for each range, while the history is up.
  final _answers = <HistoryRange, HistoryAnswer>{};
  final _asking = <HistoryRange>{};
  bool _failed = false;

  /// Goes up when the answers on their way are no longer wanted.
  int _asks = 0;
  bool _shown = true;
  DateTime? _askedAt;
  late final Timer _timer;
  Timer? _wait;

  /// The moment touched, from 0 at the start of the range to 1 at now.
  final _touched = ValueNotifier<double?>(null);
  Timer? _untouch;

  static (String, DateFormat)? _hhMmCache;
  static (String, DateFormat)? _mmmdCache;

  static DateFormat _hhMmFormat() {
    final loc = Intl.getCurrentLocale();
    final c = _hhMmCache;
    if (c != null && c.$1 == loc) return c.$2;
    final fmt = DateFormat('HH:mm');
    _hhMmCache = (loc, fmt);
    return fmt;
  }

  static DateFormat _mmmdFormat() {
    final loc = Intl.getCurrentLocale();
    final c = _mmmdCache;
    if (c != null && c.$1 == loc) return c.$2;
    final fmt = DateFormat.MMMd();
    _mmmdCache = (loc, fmt);
    return fmt;
  }

  /// The color each state has, kept while the dialog is up so a state looks
  /// the same over every range.
  final _colors = <String, Color>{};

  CardScope get scope => widget.scope;
  DashboardTheme get t => widget.scope.theme;
  ValueNotifier<bool> get _connected => scope.manager.socket.connected;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_refresh, (_) {
      if (_shown) unawaited(_ask());
    });
    _connected.addListener(_onConnected);
    if (widget.state == null) {
      _wait = Timer(_stateWait, () => unawaited(_ask()));
    } else {
      unawaited(_ask());
    }
  }

  @override
  void didUpdateWidget(MoreInfoHistory old) {
    super.didUpdateWidget(old);
    if (widget.state == null) return;
    (HistoryKind, bool) asks(EntityState? s) =>
        (historyKindOf(widget.entityId, s), historyKeepsStatistics(s));
    final first = old.state == null;
    if (!first && asks(old.state) == asks(widget.state)) return;
    // What was asked for was for another kind of entity.
    _wait?.cancel();
    _answers.clear();
    _asks++;
    _asking.clear();
    unawaited(_ask());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    final back = shown && !_shown;
    _shown = shown;
    // Out from under the screensaver: catch up.
    final asked = _askedAt;
    if (back && asked != null && historyClock().difference(asked) > _refresh) {
      unawaited(_ask());
    }
  }

  @override
  void dispose() {
    _connected.removeListener(_onConnected);
    _timer.cancel();
    _wait?.cancel();
    _untouch?.cancel();
    _touched.dispose();
    super.dispose();
  }

  void _onConnected() {
    if (_connected.value && _failed) _retry();
  }

  void _retry() {
    setState(() => _failed = false);
    unawaited(_ask());
  }

  Future<void> _ask() async {
    final range = _range;
    if (!_asking.add(range)) return;
    _askedAt = historyClock();
    final asks = _asks;
    HistoryAnswer? answer;
    try {
      answer = await scope.manager.entityHistory(widget.entityId, range);
    } catch (_) {
      // Said below, as no answer is.
    }
    if (!mounted || asks != _asks) return;
    _asking.remove(range);
    setState(() {
      // A graph on screen stays when Home Assistant is gone for a moment.
      if (answer != null) _answers[range] = answer;
      if (range == _range) _failed = answer == null && _answers[range] == null;
    });
  }

  void _pick(HistoryRange range) {
    if (range == _range) return;
    _untouch?.cancel();
    _touched.value = null;
    setState(() {
      _range = range;
      _failed = false;
    });
    unawaited(_ask());
  }

  void _touch(double at) {
    _untouch?.cancel();
    _touched.value = at.clamp(0.0, 1.0);
  }

  void _lift() {
    _untouch?.cancel();
    _untouch = Timer(_touchHolds, () {
      if (mounted) _touched.value = null;
    });
  }

  /// The ranges to pick from: 30 days only with long term statistics.
  List<HistoryRange> get _ranges => [
    HistoryRange.day,
    HistoryRange.week,
    if (historyKeepsStatistics(widget.state) &&
        _answers.values.every((a) => a.longTerm))
      HistoryRange.month,
  ];

  // The view, made again only when what it is made of changed.
  HistoryView? _view;
  (HistoryAnswer, EntityState?, HistoryRange, int)? _madeOf;

  HistoryView _viewOf(HistoryAnswer answer) {
    final now = historyClock();
    final of = (
      answer,
      widget.state,
      _range,
      now.millisecondsSinceEpoch ~/ 30000,
    );
    final kept = _view;
    if (kept != null && of == _madeOf) return kept;
    _madeOf = of;
    return _view = HistoryView.of(
      widget.entityId,
      answer,
      _range,
      now: now,
      live: widget.state,
    );
  }

  // Words and numbers.

  /// Notebook's handwriting is small for its size.
  double _font(double size) => t.sketch ? size * 1.15 : size;

  String _clock(DateTime at) => MediaQuery.alwaysUse24HourFormatOf(context)
      ? _hhMmFormat().format(at)
      : twelveHourFormat().format(at);

  /// [at] as the range on screen needs it: the time over a day, the weekday
  /// too over a week and the date over a month.
  String _when(DateTime at) => switch (_range) {
    HistoryRange.day => _clock(at),
    HistoryRange.week => '${shortWeekdayName(at)} ${_clock(at)}',
    HistoryRange.month => _mmmdFormat().format(at),
  };

  String _span(Duration d) {
    final l = l10n(context);
    if (d.inSeconds < 60) return l.cameraStreamsSeconds('${d.inSeconds}');
    var min = (d.inSeconds / 60).round();
    if (min < 60) return l.alarmsDurationMinutes('$min');
    var h = min ~/ 60;
    min %= 60;
    if (h < 24) {
      return min == 0
          ? l.alarmsDurationHours('$h')
          : l.alarmsDurationHoursMinutes('$h', '$min');
    }
    final days = h ~/ 24;
    h %= 24;
    return h == 0
        ? l.nativeDashboardsHistoryDays('$days')
        : l.nativeDashboardsHistoryDaysHours('$days', '$h');
  }

  /// How many decimals the numbers have: the entity's own, or those its
  /// readings came with.
  int _decimals(HistoryView view) {
    if (view.kind == HistoryKind.climate) {
      return widget.entityId.startsWith('humidifier.') ? 0 : 1;
    }
    return scope.manager.precisions.value[widget.entityId] ?? view.decimals;
  }

  String _number(HistoryView view, double v) {
    final n = formatDecimal(v, _decimals(view));
    final unit = _unit(view);
    return unit.isEmpty || view.kind == HistoryKind.climate
        ? '$n$unit'
        : '$n $unit';
  }

  String _unit(HistoryView view) {
    if (view.kind != HistoryKind.climate) {
      return '${widget.state?.attributes['unit_of_measurement'] ?? ''}';
    }
    // A degree alone, as the dial has it: a thermostat does not say its unit.
    return widget.entityId.startsWith('humidifier.') ? '%' : '°';
  }

  /// [state] in Home Assistant's words, as the entity's card shows it.
  String _word(String state) {
    final s = widget.state;
    final at = DateTime.tryParse(state);
    if (s?.attributes['device_class'] == 'timestamp' && at != null) {
      return '${shortDate(at.toLocal())} ${_clock(at.toLocal())}';
    }
    return scope.manager.stateWord(
      widget.entityId.split('.').first,
      state,
      deviceClass: s?.deviceClass,
    );
  }

  String _momentWord(HistoryMoment m) {
    final l = l10n(context);
    if (m.type case final type?) {
      return scope.manager.attributeWord('event', 'event_type', type);
    }
    return widget.entityId.startsWith('scene.')
        ? l.nativeDashboardsHistoryActivated
        : l.nativeDashboardsHistoryPressed;
  }

  /// Home Assistant's word for what a thermostat or a humidifier does.
  String _action(String action) => widget.entityId.startsWith('humidifier.')
      ? scope.manager.attributeWord('humidifier', 'action', action)
      : scope.manager.attributeWord('climate', 'hvac_action', action);

  // Colors.

  Color get _idle => t.wood
      ? t.text.withValues(alpha: t.daylight ? .22 : .2)
      : t.text.withValues(alpha: t.dark ? .22 : .15);

  /// The color of [state] on the bar and in the list: neutral when nothing
  /// is going on, the color the entity's icon has in that state, or one of
  /// the skin's, a different one for each.
  Color _stateColor(String state) {
    if (state == 'unavailable' || state == 'unknown') return _idle;
    if (_isQuiet(state)) return _idle;
    return _colors[state] ??= () {
      if (_wrong.contains(state.toLowerCase())) return t.namedColor('red')!;
      final id = widget.entityId;
      final own = EntityState(
        entityId: id,
        state: state,
        attributes: widget.state?.attributes ?? const {},
      );
      if (_ownColor.contains(own.domain) && (state != 'paused') ||
          own.domain == 'person' && state == 'home' ||
          own.domain == 'device_tracker' && state == 'home') {
        return t.domainColor(own);
      }
      // A sensor with a list of its states has a color for each place in
      // it, so none depends on what was seen first.
      final colors = t.historyColors;
      final options = widget.state?.attributes['options'];
      if (options is List && options.contains(state)) {
        return colors[options.indexOf(state) % colors.length];
      }
      final used = _colors.values.toSet();
      return colors.firstWhere(
        (c) => !used.contains(c),
        orElse: () => colors[_colors.length % colors.length],
      );
    }();
  }

  /// What a thermostat's [action] is drawn in.
  Color _actionColor(String action) => widget.entityId.startsWith('humidifier.')
      ? t.domainColor(const EntityState(entityId: 'humidifier.a', state: 'on'))
      : t.domainColor(
          EntityState(
            entityId: 'climate.a',
            state: switch (action) {
              'cooling' => 'cool',
              'drying' => 'dry',
              _ => 'heat',
            },
          ),
        );

  /// The color of the line. A thermostat's is another where the skin's own
  /// is the blue its target has while it cools.
  Color _lineColor(HistoryView view) {
    if (view.kind != HistoryKind.climate || !t.haColors) return t.primary;
    final a = HSVColor.fromColor(t.primary).hue;
    final b = HSVColor.fromColor(_targetColor(view)).hue;
    return ((a - b + 180) % 360 - 180).abs() < 25
        ? t.namedColor('orange') ?? t.primary
        : t.primary;
  }

  Color _targetColor(HistoryView view) => _actionColor(
    view.running.lastOrNull?.action ??
        switch (widget.state?.state) {
          'cool' => 'cooling',
          'dry' => 'drying',
          _ => 'heating',
        },
  );

  @override
  Widget build(BuildContext context) {
    final answer = _answers[_range];
    final view = answer == null ? null : _viewOf(answer);
    final body = view == null
        ? _message(context, loading: !_failed)
        : view.isEmpty
        ? _message(context, loading: false)
        : switch (view.kind) {
            HistoryKind.states || HistoryKind.events => _bar(context, view),
            _ => _graph(context, view),
          };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 12),
        _headline(context, view),
        const SizedBox(height: 12),
        body,
      ],
    );
  }

  Widget _headline(BuildContext context, HistoryView? view) => Row(
    children: [
      Expanded(
        child: ValueListenableBuilder<double?>(
          valueListenable: _touched,
          builder: (context, _, _) {
            final (value, sub) = _reads(context, view);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 24,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: t.text,
                  ),
                ),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: _font(13),
                    height: 1.4,
                    color: t.muted,
                  ),
                ),
              ],
            );
          },
        ),
      ),
      const SizedBox(width: 12),
      _RangePicker(
        scope: scope,
        ranges: _ranges,
        picked: _range,
        label: (r) => r == HistoryRange.day
            ? l10n(context).alarmsDurationHours('24')
            : l10n(context).nativeDashboardsHistoryDays('${r.span.inDays}'),
        fontSize: _font(14),
        onPick: _pick,
      ),
    ],
  );

  /// The value over the graph and the line under it: the entity now, or at
  /// the moment touched.
  (String, String) _reads(BuildContext context, HistoryView? view) {
    final l = l10n(context);
    final s = widget.state;
    final touched = _touched.value;
    if (view != null && touched != null && !view.isEmpty) {
      final at = view.from.add(view.to.difference(view.from) * touched);
      return switch (view.kind) {
        HistoryKind.states => _readsState(l, view, touched),
        HistoryKind.events => switch (_nearestMoment(view, at)) {
          final m => (_momentWord(m), _when(m.at)),
        },
        HistoryKind.climate => _readsClimate(l, view, at),
        _ => switch (historyPointAt(view, at)) {
          null => (_word('unavailable'), _when(at)),
          final p => (_number(view, p.value), _when(p.at)),
        },
      };
    }
    if (s == null) return ('', '');
    final kind = view?.kind ?? historyKindOf(widget.entityId, s);
    final since = s.lastChanged;
    final held = since == null
        ? ''
        : l.nativeDashboardsHistoryFor(
            _span(
              historyClock().isBefore(since)
                  ? Duration.zero
                  : historyClock().difference(since),
            ),
          );
    if (kind == HistoryKind.events) {
      if (view == null) return ('', '');
      final moments = view.moments;
      final last = DateTime.tryParse(s.state)?.toLocal();
      return (
        switch (moments.length) {
          0 when last != null => shortDate(last),
          0 => _word(s.state),
          1 => l.nativeDashboardsHistoryEventOnce,
          final n => l.nativeDashboardsHistoryEvents('$n'),
        },
        moments.isEmpty
            ? (last == null ? '' : _clock(last))
            : l.nativeDashboardsHistoryLastAt(_when(moments.last.at)),
      );
    }
    if (s.state == 'unavailable') return (_word(s.state), held);
    if (kind == HistoryKind.climate) {
      final now = view?.line.lastOrNull?.lastOrNull;
      final doing = _doing(s.state, s.attributes);
      double? target(String key) => switch (s.attributes[key]) {
        final num n => n.toDouble(),
        _ => null,
      };
      final humid = widget.entityId.startsWith('humidifier.');
      return (
        view == null || now == null ? _word(s.state) : _number(view, now.value),
        view == null
            ? doing
            : _setTo(l, view, doing, [
                for (final key
                    in humid
                        ? const ['humidity']
                        : const [
                            'temperature',
                            'target_temp_low',
                            'target_temp_high',
                          ])
                  ?target(key),
              ]),
      );
    }
    if (kind == HistoryKind.states) return (stateText(scope, s), held);
    return (stateText(scope, s), l.nativeDashboardsEnergyPeriodNow);
  }

  /// What a thermostat in [state] does, in Home Assistant's words: its
  /// action, or its mode when it names none.
  String _doing(String state, Map<String, Object?> attributes) {
    final humid = widget.entityId.startsWith('humidifier.');
    final action = attributes[humid ? 'action' : 'hvac_action'];
    return action is String && action.isNotEmpty
        ? _action(action)
        : _word(state);
  }

  String _setTo(
    UiStrings l,
    HistoryView view,
    String doing,
    List<double> targets,
  ) => switch (targets) {
    [] => doing,
    [final one] => l.nativeDashboardsHistorySetTo(doing, _number(view, one)),
    [final low, final high, ...] => l.nativeDashboardsHistorySetBetween(
      doing,
      _number(view, low),
      _number(view, high),
    ),
  };

  (String, String) _readsClimate(UiStrings l, HistoryView view, DateTime at) {
    final p = historyPointAt(view, at);
    if (p == null && view.line.isNotEmpty) {
      return (_word('unavailable'), _when(at));
    }
    final time = p?.at ?? at;
    final targets = [
      for (final piece in view.targets)
        ?piece
            .lastWhereOrNull(
              (q) => !q.at.isAfter(time) && !piece.last.at.isBefore(time),
            )
            ?.value,
    ]..sort();
    return (
      p == null
          ? _number(view, targets.firstOrNull ?? 0)
          : _number(view, p.value),
      _setTo(l, view, _when(time), targets),
    );
  }

  (String, String) _readsState(UiStrings l, HistoryView view, double touched) {
    final s = _stateAt(view, touched);
    final now = !s.to.isBefore(view.to);
    return (
      _word(s.state),
      switch ((s.known, now)) {
        (true, false) => l.nativeDashboardsHistoryFromTo(
          _when(s.from),
          _when(s.to),
        ),
        (true, true) => l.nativeDashboardsHistorySince(_when(s.from)),
        (false, false) => l.nativeDashboardsHistoryUntil(_when(s.to)),
        (false, true) => l.nativeDashboardsEnergyPeriodNow,
      },
    );
  }

  /// The state at [touched] of the bar, or a short one right beside it,
  /// which a finger would otherwise miss.
  HistoryState _stateAt(HistoryView view, double touched) {
    final span = view.to.difference(view.from);
    final at = view.from.add(span * touched);
    final near = span * .015;
    HistoryState? hit;
    for (final s in view.states) {
      if (!s.from.isAfter(at) && !s.to.isBefore(at)) hit = s;
    }
    for (final s in view.states) {
      if (s.to.difference(s.from) > near) continue;
      if (_isQuiet(s.state)) continue;
      final off = s.from.isAfter(at)
          ? s.from.difference(at)
          : at.difference(s.to);
      if (off < near) return s;
    }
    return hit ?? view.states.last;
  }

  HistoryMoment _nearestMoment(HistoryView view, DateTime at) =>
      view.moments.reduce(
        (a, b) =>
            a.at.difference(at).abs() <= b.at.difference(at).abs() ? a : b,
      );

  // The parts.

  Widget _message(BuildContext context, {required bool loading}) {
    final l = l10n(context);
    // As tall as the graph and what is under it, so the dialog stays put
    // when the answer comes.
    final height = widget.graphHeight + 24 + 14 + 74;
    if (loading) {
      return SizedBox(
        height: height,
        child: Center(
          child: SizedBox.square(
            dimension: 36,
            child: CircularProgressIndicator(strokeWidth: 3, color: t.primary),
          ),
        ),
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          MdiIcon(
            name: _failed ? 'mdi:lan-disconnect' : 'mdi:chart-line-variant',
            fallback: Icons.show_chart,
            size: 32,
            color: t.muted,
          ),
          const SizedBox(height: 8),
          Text(
            _failed
                ? l.nativeDashboardsHistoryOffline
                : l.nativeDashboardsHistoryEmpty,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: _font(15), height: 1.45, color: t.muted),
          ),
          if (_failed) ...[
            const SizedBox(height: 12),
            Material(
              color: t.soft(t.primary),
              borderRadius: BorderRadius.circular(22),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: scope.tapped(_retry),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      l.dashboardPickerTryAgain,
                      style: TextStyle(
                        fontSize: _font(15),
                        fontWeight: FontWeight.w600,
                        color: t.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  TextStyle get _axis => TextStyle(
    fontSize: _font(12),
    fontFamily: t.fontFamily,
    fontFeatures: const [FontFeature.tabularFigures()],
    color: t.muted,
  );

  /// The times under a graph, each with where it stands, from 0 to 1.
  List<(double, String)> _times(HistoryView view) {
    final step = switch (_range) {
      HistoryRange.day => const Duration(hours: 6),
      HistoryRange.week => const Duration(days: 1),
      HistoryRange.month => const Duration(days: 7),
    };
    final clock = MediaQuery.alwaysUse24HourFormatOf(context)
        ? _hhMmFormat()
        : twelveHourFormat(short: true);
    final mmmd = _mmmdFormat();
    final span = view.to.difference(view.from).inMilliseconds;
    return [
      for (final at in GraphPainter.timeTicks(view.from, view.to, step))
        (
          at.difference(view.from).inMilliseconds / span,
          switch (_range) {
            HistoryRange.day => clock.format(at),
            HistoryRange.week => shortWeekdayName(at),
            HistoryRange.month => mmmd.format(at),
          },
        ),
    ];
  }

  /// [child] with a touch or a drag across it reading a moment. [wide] is
  /// how much of its width the time takes.
  Widget _touchable(double wide, Widget child) => GestureDetector(
    // Takes a drag across, so nothing under the dialog does. One up or
    // down still scrolls the dialog where it is taller than the screen.
    onHorizontalDragUpdate: (_) {},
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) => _touch(e.localPosition.dx / wide),
      onPointerMove: (e) => _touch(e.localPosition.dx / wide),
      onPointerUp: (_) => _lift(),
      onPointerCancel: (_) => _lift(),
      child: child,
    ),
  );

  Widget _graph(BuildContext context, HistoryView view) {
    final l = l10n(context);
    final climate = view.kind == HistoryKind.climate;
    final scale = HistoryScale.of(view);
    final target = climate ? _targetColor(view) : t.primary;
    final color = _lineColor(view);
    final doing = {for (final r in view.running) r.action};
    final m = scope.manager;
    final domain = widget.entityId.split('.').first;
    final humid = domain == 'humidifier';
    final legend = [
      if (climate) ...[
        if (view.line.isNotEmpty)
          (
            m.attributeName(
              domain,
              humid ? 'current_humidity' : 'current_temperature',
              humid ? 'Current humidity' : 'Current temperature',
            ),
            color,
            _Mark.line,
          ),
        if (view.targets.isNotEmpty)
          (
            m.attributeName(
              domain,
              humid ? 'humidity' : 'temperature',
              humid ? 'Target humidity' : 'Target temperature',
            ),
            target,
            _Mark.dashes,
          ),
        for (final a in doing) (_action(a), _actionColor(a), _Mark.area),
      ],
      if (view.averaged) ...[
        (l.nativeDashboardsGraphAverageShown, t.primary, _Mark.line),
        (l.nativeDashboardsHistoryMinToMax, t.primary, _Mark.area),
      ],
      if (view.gaps.isNotEmpty) (_word('unavailable'), t.muted, _Mark.area),
    ];
    final low = view.lowest, high = view.highest;
    final stats = [
      if (view.kind != HistoryKind.meter) ...[
        if (low != null)
          (l.nativeDashboardsGraphMin, _number(view, low.value), _when(low.at)),
        if (view.average case final v? when !climate)
          (l.nativeDashboardsGraphAverageShown, _number(view, v), ''),
        if (high != null)
          (
            l.nativeDashboardsGraphMax,
            _number(view, high.value),
            _when(high.at),
          ),
        for (final a in doing) (_action(a), _span(view.ran(a)), ''),
      ],
    ];
    final scaler = MediaQuery.textScalerOf(context);
    final timeRow = math.max(24.0, scaler.scale(_font(12)) * 1.4 + 8);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final style = DefaultTextStyle.of(context).style.merge(_axis);
            final column = scale.column(style, scaler);
            final wide = math.max(1.0, box.maxWidth - column);
            final chartSize = Size(box.maxWidth, widget.graphHeight + timeRow);
            final cursorColor = t.text.withValues(alpha: .55);
            final dotRim = (t.dialog ?? t.card).withValues(alpha: 1);
            return _touchable(
              wide,
              Semantics(
                label: l.nativeDashboardsHistory,
                child: Stack(
                  children: [
                    RepaintBoundary(
                      child: CustomPaint(
                        size: chartSize,
                        painter: HistoryGraphPainter(
                          view: view,
                          scale: scale,
                          times: _times(view),
                          column: column,
                          timeRow: timeRow,
                          touched: null,
                          style: style,
                          scaler: scaler,
                          color: color,
                          targetColor: target,
                          runningColors: {
                            for (final a in doing) a: _actionColor(a),
                          },
                          gapColor: t.muted.withValues(alpha: .16),
                          gridColor: t.text.withValues(alpha: .1),
                          cursorColor: cursorColor,
                          dotRim: dotRim,
                        ),
                      ),
                    ),
                    RepaintBoundary(
                      child: IgnorePointer(
                        child: CustomPaint(
                          size: chartSize,
                          painter: _HistoryGraphCursorPainter(
                            touched: _touched,
                            view: view,
                            scale: scale,
                            column: column,
                            timeRow: timeRow,
                            color: color,
                            cursorColor: cursorColor,
                            dotRim: dotRim,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        if (legend.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              for (final (name, color, mark) in legend)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CustomPaint(
                      size: const Size(14, 12),
                      painter: _MarkPainter(color, mark),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: _font(13), color: t.muted),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
        if (stats.isNotEmpty) ...[
          const SizedBox(height: 14),
          Divider(height: 1, thickness: 1, color: _rule),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, (name, value, time)) in stats.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: _font(13),
                          height: 1.4,
                          color: t.muted,
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          value,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: _font(16),
                            height: 1.35,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: t.text,
                          ),
                        ),
                      ),
                      Text(
                        time,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: _font(13),
                          height: 1.4,
                          color: t.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  /// A faint line, as the one over the state in the dialog's controls.
  Color get _rule => t.text.withValues(alpha: .1);

  Widget _bar(BuildContext context, HistoryView view) {
    final l = l10n(context);
    final span = view.to.difference(view.from).inMilliseconds;
    double x(DateTime at) =>
        (at.difference(view.from).inMilliseconds / span).clamp(0.0, 1.0);
    final events = view.kind == HistoryKind.events;
    final scaler = MediaQuery.textScalerOf(context);
    final timeRow = math.max(24.0, scaler.scale(_font(12)) * 1.4 + 8);
    // How often and how long it was on, for what is on or off.
    final on = [
      for (final s in view.states)
        if (s.state == 'on') s,
    ];
    final total = _span(
      on.fold(
        Duration.zero,
        (sum, s) =>
            sum +
            s.to.difference(s.from.isBefore(view.from) ? view.from : s.from),
      ),
    );
    final summary = on.isEmpty
        ? null
        : on.length == 1
        ? l.nativeDashboardsHistoryOnce(_word('on'), total)
        : l.nativeDashboardsHistoryTimes(_word('on'), '${on.length}', total);
    // Newest first.
    final rows = events
        ? [
            for (final m in view.moments.reversed)
              (_momentWord(m), t.primary, false, '', _when(m.at)),
          ]
        : [
            for (final s in view.states.reversed)
              (
                _word(s.state),
                // As it is on the bar.
                Color.alphaBlend(_stateColor(s.state), t.controls.track),
                s.state == 'unavailable',
                s.known ? _span(s.to.difference(s.from)) : '',
                s.known
                    ? s.from.isBefore(view.from)
                          ? shortDate(s.from)
                          : _when(s.from)
                    : '',
              ),
          ];
    final rowHeight = math.max(_rowHeight, scaler.scale(_font(15)) * 1.4 + 14);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final barSize = Size(box.maxWidth, 44 + timeRow);
            final rim = t.sketch ? t.cardBorder : null;
            return _touchable(
              box.maxWidth,
              Semantics(
                label: l.nativeDashboardsHistory,
                child: Stack(
                  children: [
                    RepaintBoundary(
                      child: CustomPaint(
                        size: barSize,
                        painter: HistoryBarPainter(
                          spans: [
                            if (events)
                              for (final m in view.moments)
                                (from: x(m.at), to: x(m.at), color: t.primary)
                            else
                              for (final s in view.states)
                                if (s.state != 'unavailable')
                                  (
                                    from: x(s.from),
                                    to: x(s.to),
                                    color: _stateColor(s.state),
                                  ),
                          ],
                          marks: events,
                          gaps: [
                            for (final s in view.states)
                              if (s.state == 'unavailable')
                                (x(s.from), x(s.to)),
                          ],
                          idle: _idle,
                          ground: t.controls.track,
                          rim: rim,
                          times: _times(view),
                          timeRow: timeRow,
                          touched: null,
                          style: DefaultTextStyle.of(context).style.merge(
                            _axis,
                          ),
                          scaler: scaler,
                          cursorColor: t.text,
                        ),
                      ),
                    ),
                    RepaintBoundary(
                      child: IgnorePointer(
                        child: CustomPaint(
                          size: barSize,
                          painter: _HistoryBarCursorPainter(
                            touched: _touched,
                            timeRow: timeRow,
                            rim: rim,
                            cursorColor: t.text,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        if (summary != null) ...[
          const SizedBox(height: 12),
          Text(
            summary,
            style: TextStyle(fontSize: _font(13), height: 1.5, color: t.muted),
          ),
        ],
        const SizedBox(height: 6),
        Divider(height: 1, thickness: 1, color: _rule),
        SizedBox(
          height: rowHeight * math.min(rows.length, widget.rows),
          child: ListView.builder(
            key: ValueKey(_range),
            padding: EdgeInsets.zero,
            itemExtent: rowHeight,
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final (word, color, away, held, at) = rows[i];
              return Container(
                decoration: i == 0
                    ? null
                    : BoxDecoration(
                        border: Border(top: BorderSide(color: _rule)),
                      ),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: away ? null : color,
                        border: away
                            ? Border.all(color: t.muted, width: 1.5)
                            : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        word,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: _font(15), color: t.text),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      held,
                      maxLines: 1,
                      style: TextStyle(fontSize: _font(13), color: t.muted),
                    ),
                    const SizedBox(width: 12),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: _range == HistoryRange.day ? 72 : 102,
                      ),
                      child: Text(
                        at,
                        maxLines: 1,
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: _font(15),
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: t.text,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The states in which nothing goes on, in a neutral color.
const _quiet = {
  'off',
  'closed',
  'not_home',
  'idle',
  'standby',
  'docked',
  'disarmed',
  'below_horizon',
  'none',
  '',
};

/// Whether nothing goes on in [state], which a sensor may write its own way.
bool _isQuiet(String state) => _quiet.contains(state.toLowerCase());

/// The states of something wrong.
const _wrong = {'triggered', 'error', 'jammed', 'problem'};

/// The domains whose icon has a color for each of their states.
const _ownColor = {
  'light',
  'switch',
  'input_boolean',
  'binary_sensor',
  'cover',
  'valve',
  'fan',
  'lock',
  'media_player',
  'siren',
  'update',
};

extension<T> on List<T> {
  T? lastWhereOrNull(bool Function(T) test) {
    for (final v in reversed) {
      if (test(v)) return v;
    }
    return null;
  }
}

/// The reading of [view]'s line at [at]: the nearest one, or the one that
/// held where the line goes in steps. Null in a gap.
HistoryPoint? historyPointAt(HistoryView view, DateTime at) {
  for (final piece in view.line) {
    if (piece.isEmpty) continue;
    // A finger at the very end of a piece still reads it.
    final slack = view.to.difference(view.from) ~/ 100;
    if (at.isBefore(piece.first.at.subtract(slack)) ||
        at.isAfter(piece.last.at.add(slack))) {
      continue;
    }
    var lo = 0, hi = piece.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (piece[mid].at.isAfter(at)) {
        hi = mid - 1;
      } else {
        lo = mid;
      }
    }
    final before = piece[lo];
    if (view.steps) {
      return (at: before.at.isAfter(at) ? before.at : at, value: before.value);
    }
    final after = piece[math.min(lo + 1, piece.length - 1)];
    final p = at.difference(before.at).abs() <= after.at.difference(at).abs()
        ? before
        : after;
    return (at: p.at, value: p.value);
  }
  return null;
}

/// The values up the side of a history: round steps across what it read.
@immutable
class HistoryScale {
  const HistoryScale(this.low, this.high, this.ticks, this.labels);

  factory HistoryScale.of(HistoryView view) {
    var lo = double.infinity, hi = -double.infinity;
    for (final p in view.line.expand((l) => l)) {
      lo = math.min(lo, p.min);
      hi = math.max(hi, p.max);
    }
    for (final p in view.targets.expand((l) => l)) {
      lo = math.min(lo, p.value);
      hi = math.max(hi, p.value);
    }
    if (hi - lo < 1e-6) {
      // One that never moved, with no room under a zero.
      lo = lo >= 0 ? math.max(0, lo - 1) : lo - 1;
      hi += 1;
    }
    // At least two values, so the graph can be read.
    var parts = 3;
    late double step;
    var ticks = <double>[];
    while (ticks.length < 2 && parts < 12) {
      step = GraphPainter.niceStep((hi - lo) / parts++);
      final from = (lo / step - 1e-9).ceil(), to = (hi / step + 1e-9).floor();
      ticks = [for (var n = from; n <= to; n++) n * step];
    }
    final places = step >= 1
        ? 0
        : (-math.log(step) / math.ln10 - 1e-9).ceil().clamp(0, 4);
    return HistoryScale(lo, hi, ticks, [
      for (final v in ticks) formatDecimal(v, places),
    ]);
  }

  final double low;
  final double high;
  final List<double> ticks;
  final List<String> labels;

  /// How wide the column of values is.
  double column(TextStyle style, TextScaler scaler) {
    var wide = 0.0;
    for (final l in labels) {
      final p = _text(l, style, scaler);
      wide = math.max(wide, p.width);
      p.dispose();
    }
    return math.max(30, wide.ceilToDouble() + 10);
  }
}

TextPainter _text(String s, TextStyle style, TextScaler scaler) => TextPainter(
  text: TextSpan(text: s, style: style),
  textDirection: ui.TextDirection.ltr,
  textScaler: scaler,
  maxLines: 1,
)..layout();

/// Writes [times] in the row of [height] under a graph [wide] across, all
/// but those an edge or the one before would cut.
void _paintTimes(
  Canvas canvas,
  List<(double, String)> times,
  double wide,
  double top,
  double height,
  TextStyle style,
  TextScaler scaler,
) {
  var end = double.negativeInfinity;
  for (final (at, label) in times) {
    final p = _text(label, style, scaler);
    final x = at * wide - p.width / 2;
    if (x >= 0 && x + p.width <= wide && x > end + 6) {
      p.paint(canvas, Offset(x, top + height - p.height));
      end = x + p.width;
    }
    p.dispose();
  }
}

/// The history of a number: its line over a soft fill, or over a band from
/// the lowest to the highest reading, with a thermostat's target and when
/// it ran, the values in a column at the right and the times underneath.
class HistoryGraphPainter extends CustomPainter {
  HistoryGraphPainter({
    required this.view,
    required this.scale,
    required this.times,
    required this.column,
    required this.timeRow,
    required this.touched,
    required this.style,
    required this.scaler,
    required this.color,
    required this.targetColor,
    required this.runningColors,
    required this.gapColor,
    required this.gridColor,
    required this.cursorColor,
    required this.dotRim,
  });

  final HistoryView view;
  final HistoryScale scale;
  final List<(double, String)> times;
  final double column;
  final double timeRow;
  final double? touched;
  final TextStyle style;
  final TextScaler scaler;
  final Color color;
  final Color targetColor;
  final Map<String, Color> runningColors;
  final Color gapColor;
  final Color gridColor;
  final Color cursorColor;
  final Color dotRim;

  @override
  void paint(Canvas canvas, Size size) {
    final wide = math.max(1.0, size.width - column);
    final tall = math.max(1.0, size.height - timeRow);
    final span = math.max(1, view.to.difference(view.from).inMilliseconds);
    double x(DateTime at) =>
        (at.difference(view.from).inMilliseconds / span).clamp(0.0, 1.0) * wide;
    double y(double v) =>
        8 + (1 - (v - scale.low) / (scale.high - scale.low)) * (tall - 22);
    void stretch(DateTime from, DateTime to, Color color) {
      final a = x(from), b = math.max(x(to), a + 2);
      canvas.drawRRect(
        RRect.fromLTRBR(
          a,
          0,
          b,
          tall,
          Radius.circular(math.min(4, (b - a) / 2)),
        ),
        Paint()..color = color,
      );
    }

    for (final r in view.running) {
      stretch(
        r.from,
        r.to,
        (runningColors[r.action] ?? targetColor).withValues(alpha: .2),
      );
    }
    for (final g in view.gaps) {
      stretch(g.from, g.to, gapColor);
    }
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final (i, v) in scale.ticks.indexed) {
      canvas.drawLine(Offset(0, y(v)), Offset(wide, y(v)), grid);
      final p = _text(scale.labels[i], style, scaler);
      p.paint(canvas, Offset(size.width - p.width, y(v) - p.height / 2));
      p.dispose();
    }
    _paintTimes(canvas, times, wide, tall, timeRow, style, scaler);

    // No more points than there is room for.
    final most = math.max(120, wide.ceil());
    List<Offset> along(List<HistoryPoint> points) => [
      for (final p in GraphPainter.thinPoints(points, most))
        Offset(x(p.at), y(p.value)),
    ];
    Path trace(List<Offset> pts, {bool steps = false, bool smooth = false}) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        final a = pts[i - 1], b = pts[i];
        if (steps) {
          path
            ..lineTo(b.dx, a.dy)
            ..lineTo(b.dx, b.dy);
        } else if (smooth) {
          // Level at each point, so a curve never goes past a reading.
          final m = (a.dx + b.dx) / 2;
          path.cubicTo(m, a.dy, m, b.dy, b.dx, b.dy);
        } else {
          path.lineTo(b.dx, b.dy);
        }
      }
      return path;
    }

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final lines = <Path>[];
    for (final piece in view.line) {
      if (piece.isEmpty) continue;
      final pts = along([for (final p in piece) (at: p.at, value: p.value)]);
      final line = trace(pts, steps: view.steps, smooth: view.averaged);
      lines.add(line);
      if (view.averaged) {
        final band =
            trace(
              along([for (final p in piece) (at: p.at, value: p.max)]),
              smooth: true,
            )..extendWithPath(
              trace(
                along([
                  for (final p in piece) (at: p.at, value: p.min),
                ]).reversed.toList(),
                smooth: true,
              ),
              Offset.zero,
            );
        canvas.drawPath(
          band..close(),
          Paint()..color = color.withValues(alpha: .22),
        );
      } else if (view.kind != HistoryKind.climate) {
        canvas.drawPath(
          Path.from(line)
            ..lineTo(pts.last.dx, tall)
            ..lineTo(pts.first.dx, tall)
            ..close(),
          Paint()..color = color.withValues(alpha: .13),
        );
      }
    }
    for (final piece in view.targets) {
      if (piece.isEmpty) continue;
      canvas.drawPath(
        _dashed(trace([for (final p in piece) Offset(x(p.at), y(p.value))])),
        Paint()
          ..color = targetColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    for (final line in lines) {
      canvas.drawPath(line, stroke);
    }

    final at = touched;
    if (at == null) return;
    final p = historyPointAt(
      view,
      view.from.add(view.to.difference(view.from) * at),
    );
    final cx = p == null ? at * wide : x(p.at);
    canvas.drawLine(
      Offset(cx, 0),
      Offset(cx, tall),
      Paint()
        ..color = cursorColor
        ..strokeWidth = 1.5,
    );
    if (p == null) return;
    canvas
      ..drawCircle(Offset(cx, y(p.value)), 7.25, Paint()..color = dotRim)
      ..drawCircle(Offset(cx, y(p.value)), 4.75, Paint()..color = color);
  }

  static Path _dashed(Path path) {
    final out = Path();
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 9) {
        out.addPath(m.extractPath(d, math.min(d + 5, m.length)), Offset.zero);
      }
    }
    return out;
  }

  @override
  bool shouldRepaint(HistoryGraphPainter old) =>
      !identical(view, old.view) ||
      touched != old.touched ||
      column != old.column ||
      timeRow != old.timeRow ||
      style != old.style ||
      scaler != old.scaler ||
      color != old.color ||
      targetColor != old.targetColor ||
      !mapEquals(runningColors, old.runningColors) ||
      gapColor != old.gapColor ||
      gridColor != old.gridColor ||
      dotRim != old.dotRim ||
      !listEquals(times, old.times);
}

/// The history of a state: one bar across the range in the color of each
/// state, or with a mark at each moment something happened.
class HistoryBarPainter extends CustomPainter {
  HistoryBarPainter({
    required this.spans,
    required this.marks,
    required this.gaps,
    required this.idle,
    required this.ground,
    required this.rim,
    required this.times,
    required this.timeRow,
    required this.touched,
    required this.style,
    required this.scaler,
    required this.cursorColor,
  });

  /// Where each state begins and ends, from 0 to 1.
  final List<({double from, double to, Color color})> spans;

  /// Whether the spans are moments, with a mark each.
  final bool marks;

  /// When the entity was unavailable.
  final List<(double, double)> gaps;
  final Color idle;

  /// What shows where there is no state.
  final Color ground;

  /// A line around the bar, drawn by hand on Notebook.
  final Color? rim;
  final List<(double, String)> times;
  final double timeRow;
  final double? touched;
  final TextStyle style;
  final TextScaler scaler;
  final Color cursorColor;

  @override
  void paint(Canvas canvas, Size size) {
    final tall = size.height - timeRow;
    final box = Offset.zero & Size(size.width, tall);
    final shape = RRect.fromRectAndRadius(
      box,
      Radius.circular(rim == null ? 12 : 7),
    );
    canvas
      ..save()
      ..clipRRect(shape)
      ..drawRect(box, Paint()..color = ground);
    void draw(({double from, double to, Color color}) s) {
      final a = s.from * size.width, b = s.to * size.width;
      final wide = math.max(b - a, marks ? 4.0 : 2.0);
      canvas.drawRect(
        Rect.fromLTWH(
          (marks ? a - 2 : a).clamp(0.0, math.max(0.0, size.width - wide)),
          0,
          wide,
          tall,
        ),
        Paint()..color = s.color,
      );
    }

    // A short state is wider than its time, so the neutral ones go first
    // for it to lie over them.
    for (final s in spans) {
      if (s.color == idle) draw(s);
    }
    for (final (from, to) in gaps) {
      final a = from * size.width, b = math.max(to * size.width, a + 2);
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(a, 0, b, tall));
      final line = Paint()
        ..color = idle
        ..strokeWidth = 2.5;
      for (var x = a - tall; x < b; x += 8) {
        canvas.drawLine(Offset(x, tall), Offset(x + tall, 0), line);
      }
      canvas.restore();
    }
    for (final s in spans) {
      if (s.color != idle) draw(s);
    }
    if (touched case final at?) {
      canvas.drawRect(
        Rect.fromLTWH(
          (at * size.width - 1).clamp(0.0, size.width - 2),
          0,
          2,
          tall,
        ),
        Paint()..color = cursorColor,
      );
    }
    canvas.restore();
    if (rim case final color?) {
      canvas.drawRRect(
        shape.deflate(.7),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
    }
    _paintTimes(canvas, times, size.width, tall, timeRow, style, scaler);
  }

  @override
  bool shouldRepaint(HistoryBarPainter old) =>
      touched != old.touched ||
      !listEquals(spans, old.spans) ||
      !listEquals(gaps, old.gaps) ||
      !listEquals(times, old.times) ||
      idle != old.idle ||
      ground != old.ground ||
      rim != old.rim ||
      timeRow != old.timeRow ||
      style != old.style ||
      scaler != old.scaler ||
      cursorColor != old.cursorColor;
}

/// Scrubbing cursor painted in its own layer over [HistoryGraphPainter] so
/// finger drags never re-rasterize the static chart or axis labels.
class _HistoryGraphCursorPainter extends CustomPainter {
  _HistoryGraphCursorPainter({
    required this.touched,
    required this.view,
    required this.scale,
    required this.column,
    required this.timeRow,
    required this.color,
    required this.cursorColor,
    required this.dotRim,
  }) : super(repaint: touched);

  final ValueListenable<double?> touched;
  final HistoryView view;
  final HistoryScale scale;
  final double column;
  final double timeRow;
  final Color color;
  final Color cursorColor;
  final Color dotRim;

  @override
  void paint(Canvas canvas, Size size) {
    final at = touched.value;
    if (at == null) return;
    final wide = math.max(1.0, size.width - column);
    final tall = math.max(1.0, size.height - timeRow);
    final span = math.max(1, view.to.difference(view.from).inMilliseconds);
    double x(DateTime t) =>
        (t.difference(view.from).inMilliseconds / span).clamp(0.0, 1.0) * wide;
    double y(double v) =>
        8 + (1 - (v - scale.low) / (scale.high - scale.low)) * (tall - 22);
    final p = historyPointAt(
      view,
      view.from.add(view.to.difference(view.from) * at),
    );
    final cx = p == null ? at * wide : x(p.at);
    canvas.drawLine(
      Offset(cx, 0),
      Offset(cx, tall),
      Paint()
        ..color = cursorColor
        ..strokeWidth = 1.5,
    );
    if (p == null) return;
    final cy = y(p.value);
    canvas
      ..drawCircle(Offset(cx, cy), 7.25, Paint()..color = dotRim)
      ..drawCircle(Offset(cx, cy), 4.75, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_HistoryGraphCursorPainter old) =>
      !identical(touched, old.touched) ||
      !identical(view, old.view) ||
      scale != old.scale ||
      column != old.column ||
      timeRow != old.timeRow ||
      color != old.color ||
      cursorColor != old.cursorColor ||
      dotRim != old.dotRim;
}

/// Scrubbing cursor painted in its own layer over [HistoryBarPainter].
class _HistoryBarCursorPainter extends CustomPainter {
  _HistoryBarCursorPainter({
    required this.touched,
    required this.timeRow,
    required this.rim,
    required this.cursorColor,
  }) : super(repaint: touched);

  final ValueListenable<double?> touched;
  final double timeRow;
  final Color? rim;
  final Color cursorColor;

  @override
  void paint(Canvas canvas, Size size) {
    final at = touched.value;
    if (at == null) return;
    final tall = size.height - timeRow;
    final box = Offset.zero & Size(size.width, tall);
    final shape = RRect.fromRectAndRadius(
      box,
      Radius.circular(rim == null ? 12 : 7),
    );
    canvas
      ..save()
      ..clipRRect(shape)
      ..drawRect(
        Rect.fromLTWH(
          (at * size.width - 1).clamp(0.0, size.width - 2),
          0,
          2,
          tall,
        ),
        Paint()..color = cursorColor,
      )
      ..restore();
    if (rim case final color?) {
      canvas.drawRRect(
        shape.deflate(.7),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
    }
  }

  @override
  bool shouldRepaint(_HistoryBarCursorPainter old) =>
      !identical(touched, old.touched) ||
      timeRow != old.timeRow ||
      rim != old.rim ||
      cursorColor != old.cursorColor;
}

/// How a line of the legend shows its color: as a line, dashed, or as the
/// shaded area it stands for.
enum _Mark { line, dashes, area }

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.color, this.mark);

  final Color color;
  final _Mark mark;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    if (mark == _Mark.area) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(3)),
        Paint()..color = color.withValues(alpha: .35),
      );
      return;
    }
    final line = Rect.fromLTWH(0, size.height / 2 - 2, size.width, 4);
    for (final part
        in mark == _Mark.line
            ? [line]
            : [
                Rect.fromLTWH(0, line.top, 5, 4),
                Rect.fromLTWH(size.width - 5, line.top, 5, 4),
              ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(part, const Radius.circular(2)),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      color != old.color || mark != old.mark;
}

/// The fill of the history button and of the range picked, and what is
/// written on it: a tint of the skin's color, or on Wood an inlay, as its
/// buttons are.
(Color, Color) historyPicked(DashboardTheme t) => t.wood
    ? (t.controls.onFill(t.primary), t.controls.onIcon(t.primary))
    : t.sketch
    // Its paper is not the color of its cards.
    ? (t.primary.withValues(alpha: t.dark ? .24 : .14), t.primary)
    : (t.soft(t.primary), t.primary);

/// 24 hours, 7 days or 30 days, beside the value.
class _RangePicker extends StatelessWidget {
  const _RangePicker({
    required this.scope,
    required this.ranges,
    required this.picked,
    required this.label,
    required this.fontSize,
    required this.onPick,
  });

  final CardScope scope;
  final List<HistoryRange> ranges;
  final HistoryRange picked;
  final String Function(HistoryRange) label;
  final double fontSize;
  final ValueChanged<HistoryRange> onPick;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, ctl = t.controls;
    final (fill, ink) = historyPicked(t);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: t.sketch ? null : ctl.fill,
        borderRadius: BorderRadius.circular(13),
        border: t.sketch || t.wood ? Border.all(color: t.cardBorder) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final r in ranges)
            Semantics(
              button: true,
              selected: r == picked,
              child: Material(
                color: r == picked ? fill : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: scope.tapped(() => onPick(r)),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 50,
                      minHeight: 38,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: Text(
                          label(r),
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: fontSize,
                            fontWeight: FontWeight.w600,
                            color: r == picked ? ink : t.muted,
                            shadows: r == picked && t.wood ? const [] : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
