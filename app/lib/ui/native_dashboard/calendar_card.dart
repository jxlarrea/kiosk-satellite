import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/locale_dates.dart';
import '../../l10n/generated/ui_strings.dart';
import '../../l10n/messages.dart';
import '../../managers/calendar/calendar_model.dart';
import '../../managers/native_dashboards/dashboard_calendar.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../calendar_overlay.dart'
    show CalendarBands, calendarStartsIn, calendarTime, calendarWhen;
import '../mdi_icon.dart';
import '../resized_image.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart' show measuredCardHeights;
import 'dashboard_theme.dart';
import 'scrolling_cards.dart';
import 'template_cards.dart' show reportCardHeight;

/// The time a Calendar card goes by. Tests set their own.
@visibleForTesting
DateTime Function() calendarCardClock = DateTime.now;

/// A Calendar card's measures, which it draws by and the layout guesses
/// its height with until it has drawn.
class CalendarSizes {
  const CalendarSizes(this.m);

  final DashboardMetrics m;

  /// The grid's rows against the usual 56, so a short panel's card is as
  /// much smaller as its grid.
  double get _k => m.rowHeight / 56;

  double get pad => m.pad;
  double get gap => 12 * _k;

  /// An Agenda's date column, and the tile today's number stands on.
  double get date => 44 * _k;
  double get tileWidth => 40 * _k;
  double get tileHeight => 36 * _k;
  double get number => m.title * 1.1;

  /// One event: its name over its time, beside its bar.
  double get event => (m.name * 1.38 + m.state * 1.38 + 2).ceilToDouble();
  double get bar => 4;
  double get label => m.state * .92;

  /// Up next's large event, and one of the lines under it.
  double get hero => (m.title * 1.3 + m.state * 1.4 + 2).ceilToDouble();
  double get line => (m.name * 1.65).ceilToDouble();
  double get avatar => 28 * _k;
  double get pill => 24 * _k;

  /// A day of the week strip: its letter, its number and its dots.
  double get dayDisc => 34 * _k;
  double get dot => 6;

  /// The height until the card has drawn: a few events of its layout.
  double estimate(String layout) => switch (layout) {
    'up-next' => 2 * pad + pill + gap + hero + 2 * gap + 1 + 2 * line + 6,
    'week' =>
      2 * pad + label * 1.4 + 8 + dayDisc + dot + 2 * gap + 1 + 2 * event + 8,
    _ => 2 * pad + 4 * event + 3 * 8 + gap,
  };
}

/// The height a Calendar card takes. Compact is one row of the grid. The
/// other layouts are as tall as what they list: what the card measured
/// once drawn, and a guess until then.
double calendarCardHeight(
  DashboardCard card,
  double width,
  DashboardMetrics m,
) {
  final layout = calendarLayoutOf(card.config);
  if (layout == 'compact') return m.rowHeight;
  return measuredCardHeights.of(card, width) ??
      CalendarSizes(m).estimate(layout);
}

/// The calendars of Settings > Calendar on a native dashboard, as an
/// agenda, the next event, a strip of the week or one row. A tap opens
/// the Calendar view. A Kiosk Satellite card, not one of Home Assistant's.
class CalendarCard extends StatefulWidget {
  const CalendarCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<CalendarCard> createState() => _CalendarCardState();
}

class _CalendarCardState extends State<CalendarCard> with ViewportSightMixin {
  DashboardCalendar? get _source => widget.scope.manager.calendar;
  DashboardCalendar? _listened;
  Timer? _tick;
  bool _dirtyOffstage = false;
  int _drawnMinute = -1;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void onSightChanged() {
    _follow();
    if (!sightInitialized) return;
    if (cardStageShown && _dirtyOffstage) {
      _dirtyOffstage = false;
      setState(() {});
      return;
    }
    if (cardInSight &&
        calendarCardClock().millisecondsSinceEpoch ~/ 60000 != _drawnMinute) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(CalendarCard old) {
    super.didUpdateWidget(old);
    _listen();
    _follow();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _listened?.changes.removeListener(_changed);
    _listened?.unwatch(this);
    super.dispose();
  }

  void _listen() {
    final source = _source;
    if (identical(source, _listened)) return;
    _listened?.changes.removeListener(_changed);
    _listened?.unwatch(this);
    _listened = source;
    source?.changes.addListener(_changed);
  }

  void _changed() {
    if (!mounted) return;
    if (!cardStageShown) {
      _dirtyOffstage = true;
      return;
    }
    setState(() {});
  }

  /// While the card shows it keeps its days' events coming and redraws at
  /// each minute's turn, so times count down and what is over drops out.
  /// Offstage it lets the events go.
  void _follow() {
    final source = _listened;
    _tick?.cancel();
    _tick = null;
    if (source == null) return;
    if (!cardStageShown) {
      source.unwatch(this);
      return;
    }
    final now = calendarCardClock();
    final today = dateOnly(now);
    final days = calendarLayoutOf(widget.card.config) == 'agenda'
        ? calendarDaysOf(widget.card.config)
        : calendarLookAhead;
    source.watch(this, today, addDays(today, days));
    if (!cardInSight) return;
    _tick = Timer(
      Duration(seconds: 60 - now.second, milliseconds: 5 - now.millisecond),
      () {
        if (!mounted) return;
        setState(() {});
        _follow();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, card = widget.card;
    final source = _source;
    final layout = calendarLayoutOf(card.config);
    final now = calendarCardClock();
    _drawnMinute = now.millisecondsSinceEpoch ~/ 60000;
    final ambient24h = MediaQuery.alwaysUse24HourFormatOf(context);
    final want24h = source?.clock24h ?? ambient24h;
    Widget inner = _CalendarBody(
      card: card,
      scope: scope,
      source: source,
      layout: layout,
      now: now,
    );
    if (want24h != ambient24h) {
      inner = MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: want24h),
        child: Builder(
          builder: (context) => _CalendarBody(
            card: card,
            scope: scope,
            source: source,
            layout: layout,
            now: now,
          ),
        ),
      );
    }
    final body = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: runCardAction(scope, tapAction(card, null), null),
        onLongPress: runCardAction(scope, holdAction(card, null), null),
        // Times follow Settings > Calendar's clock, as in the Calendar
        // view.
        child: inner,
      ),
    );
    return CardShell(
      scope: scope,
      // As tall as what it lists: it measures itself once drawn and the
      // view lays out around it, again as events come and go.
      child: layout == 'compact' ? body : reportCardHeight(card, body),
    );
  }
}

class _CalendarBody extends StatelessWidget {
  _CalendarBody({
    required this.card,
    required this.scope,
    required this.source,
    required this.layout,
    required this.now,
  });

  final DashboardCard card;
  final CardScope scope;
  final DashboardCalendar? source;
  final String layout;
  final DateTime now;
  final _colorCache = <String, Color>{};

  DashboardTheme get t => scope.theme;
  DashboardMetrics get m => scope.metrics;
  CalendarSizes get z => CalendarSizes(m);

  CalendarSource? _calendar(String entity) {
    for (final c in source?.calendars ?? const <CalendarSource>[]) {
      if (c.entity == entity) return c;
    }
    return null;
  }

  /// A calendar's color, lifted a step on a dark card as the Calendar
  /// view lifts it.
  Color _color(String entity) => _colorCache.putIfAbsent(entity, () {
    final rgb = parseRgb(_calendar(entity)?.color ?? '');
    final color = rgb == null
        ? t.primary
        : Color.fromARGB(255, rgb.$1, rgb.$2, rgb.$3);
    return t.dark ? Color.lerp(color, Colors.white, .3)! : color;
  });

  List<Color> _colors(CalendarEvent e) => [
    for (final id in e.calendars) _color(id),
  ];

  TextStyle get _label => TextStyle(
    fontSize: z.label,
    fontWeight: FontWeight.w600,
    letterSpacing: .8,
    height: 1.4,
    color: t.muted,
  );

  TextStyle get _name => scope.bodyText.copyWith(height: 1.38);
  TextStyle get _second => scope.secondaryText.copyWith(height: 1.38);

  /// "50 min" or "3 h 20 min", rounded up so it never reads 0.
  String _span(UiStrings l, Duration d) {
    final minutes = (d.inSeconds / 60).ceil().clamp(1, 1 << 30);
    final h = minutes ~/ 60, min = minutes % 60;
    return h == 0
        ? l.alarmsDurationMinutes('$min')
        : min == 0
        ? l.alarmsDurationHours('$h')
        : l.alarmsDurationHoursMinutes('$h', '$min');
  }

  /// The bar beside an event: its calendar's color, or one stretch for
  /// each calendar it is on.
  Widget _bar(CalendarEvent e) => ClipRRect(
    borderRadius: BorderRadius.circular(z.bar / 2),
    child: SizedBox(
      width: z.bar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final c in _colors(e)) Expanded(child: ColoredBox(color: c)),
        ],
      ),
    ),
  );

  Widget _dot(CalendarEvent e, double size) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(painter: CalendarBands(_colors(e), circle: true)),
  );

  /// An event's second line: Now when it is on, its time, and where it is.
  InlineSpan _when(
    BuildContext context,
    CalendarEvent e, {
    DateTime? on,
    bool where = true,
  }) {
    final l = l10n(context);
    final place =
        where && calendarShowsLocation(card.config) && e.location.isNotEmpty
        ? ' · ${e.location}'
        : '';
    return TextSpan(
      children: [
        if (calendarEventIsOn(e, now))
          TextSpan(
            text: '${l.calendarHappeningNow} · ',
            style: TextStyle(fontWeight: FontWeight.w600, color: t.primary),
          ),
        TextSpan(text: '${calendarWhen(context, e, on: on)}$place'),
      ],
    );
  }

  /// One event as an Agenda and a week strip list it.
  Widget _event(BuildContext context, CalendarEvent e, {DateTime? on}) =>
      SizedBox(
        height: z.event,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _bar(e),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _name,
                  ),
                  Text.rich(
                    _when(context, e, on: on),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _second,
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _events(
    BuildContext context,
    List<CalendarEvent> list, {
    DateTime? on,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, e) in list.indexed) ...[
        if (i > 0) const SizedBox(height: 8),
        _event(context, e, on: on),
      ],
    ],
  );

  Widget _quiet(String text) => SizedBox(
    height: z.event,
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: _second,
      ),
    ),
  );

  Widget _more(BuildContext context, int count, double indent) => Padding(
    padding: EdgeInsetsDirectional.only(start: indent),
    child: Text(
      l10n(context).calendarMore('$count'),
      maxLines: 1,
      style: _second,
    ),
  );

  Widget _title(String title) => Padding(
    padding: EdgeInsets.only(bottom: z.gap),
    child: Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: scope.titleText,
    ),
  );

  /// Nothing to list: the card says so, or with no calendar set where to
  /// add one.
  Widget _empty(BuildContext context, {required bool setup}) {
    final l = l10n(context);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: z.pad * 1.5,
        vertical: z.pad * 1.6,
      ),
      child: Column(
        children: [
          MdiIcon(
            name: 'mdi:calendar-blank',
            size: m.disc * .9,
            color: t.muted,
            fallback: Icons.calendar_today_outlined,
          ),
          const SizedBox(height: 8),
          Text(
            setup ? l.calendarEmptyTitle : l.calendarNothingPlanned,
            textAlign: TextAlign.center,
            style: scope.bodyText.copyWith(fontSize: m.name * 1.1),
          ),
          if (setup) ...[
            const SizedBox(height: 4),
            Text(
              l.calendarEmptyHint,
              textAlign: TextAlign.center,
              style: scope.secondaryText.copyWith(height: 1.4),
            ),
          ],
        ],
      ),
    );
  }

  /// A calendar's person, or its initial on its color.
  Widget _avatar(BuildContext context, String entity) {
    final size = z.avatar;
    final base = _color(entity);
    final initial = Text(
      _calendar(entity)?.initial ?? '?',
      style: TextStyle(
        fontSize: size * .46,
        fontWeight: FontWeight.w700,
        height: 1,
        color: t.dark ? const Color(0xFF1A1B1E) : Colors.white,
      ),
    );
    final picture = source?.picture(entity);
    final px = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: t.dark ? base : Color.lerp(base, Colors.black, .18),
      ),
      child: picture == null
          ? initial
          : ClipOval(
              child: Image(
                image: SizedImage.network(
                  picture.url,
                  headers: picture.headers,
                  width: px,
                  height: px,
                ),
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Center(child: initial),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final source = this.source;
    final setup = source == null || source.calendars.isEmpty;
    final events = setup
        ? const <CalendarEvent>[]
        : calendarCardEvents(
            source.events,
            pick: calendarPickOf(card.config),
            hidden: source.hidden,
          );
    final title = '${card.config['title'] ?? ''}'.trim();
    if (layout == 'compact') return _compact(context, events, setup);
    final content = setup
        ? null
        : switch (layout) {
            'up-next' => _upNext(context, events),
            'week' => _week(context, events),
            _ => _agenda(context, events),
          };
    return Padding(
      padding: EdgeInsets.all(z.pad),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title.isNotEmpty) _title(title),
          content ?? _empty(context, setup: setup),
        ],
      ),
    );
  }

  /// Days down the card, the date beside each day's events.
  Widget? _agenda(BuildContext context, List<CalendarEvent> events) {
    final agenda = calendarAgenda(
      events,
      now,
      days: calendarDaysOf(card.config),
      limit: calendarEventsOf(card.config),
    );
    if (agenda.days.every((d) => d.events.isEmpty)) return null;
    final today = dateOnly(now);
    final l = l10n(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, d) in agenda.days.indexed) ...[
          if (i > 0) SizedBox(height: z.gap + 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: z.date,
                child: Column(
                  children: [
                    Text(
                      shortWeekdayName(d.day).toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      softWrap: false,
                      style: d.day == today
                          ? _label.copyWith(color: t.primary)
                          : _label,
                    ),
                    const SizedBox(height: 2),
                    Container(
                      width: z.tileWidth,
                      height: z.tileHeight,
                      alignment: Alignment.center,
                      decoration: d.day == today
                          ? BoxDecoration(
                              color: t.primary.withValues(
                                alpha: t.dark ? .22 : .14,
                              ),
                              borderRadius: BorderRadius.circular(12),
                            )
                          : null,
                      child: Text(
                        '${d.day.day}',
                        style: TextStyle(
                          fontSize: z.number,
                          fontWeight: FontWeight.w500,
                          height: 1,
                          color: d.day == today ? t.primary : t.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: z.gap),
              Expanded(
                child: d.events.isEmpty
                    ? _quiet(l.calendarNothingElseToday)
                    : _events(context, d.events, on: d.day),
              ),
            ],
          ),
        ],
        if (agenda.more > 0) ...[
          SizedBox(height: z.gap),
          _more(context, agenda.more, z.date + z.gap + z.bar + 10),
        ],
      ],
    );
  }

  /// The next event large, and the ones after it a line each.
  Widget? _upNext(BuildContext context, List<CalendarEvent> events) {
    final coming = calendarComing(events, now);
    if (coming.isEmpty) return null;
    final l = l10n(context);
    final next = coming.first;
    final rest = coming.skip(1).take(calendarEventsOf(card.config) - 1);
    final today = dateOnly(now);
    final on = calendarEventIsOn(next, now);
    final day = dateOnly(next.start).isAfter(today)
        ? dateOnly(next.start)
        : today;
    final heading = on
        ? l.calendarHappeningNow
        : day == today
        ? l.calendarUpNext
        : day == addDays(today, 1)
        ? l.calendarTomorrow
        : weekdayName(day);
    // How long until it starts, or how much of it is left.
    final badge = next.allDay
        ? null
        : on
        ? l.nativeDashboardsCalendarTimeLeft(_span(l, next.end.difference(now)))
        : calendarStartsIn(context, next.start, now);
    final place = calendarShowsLocation(card.config) && next.location.isNotEmpty
        ? ' · ${next.location}'
        : '';
    final length = next.end.difference(next.start).inSeconds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: z.pill,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  heading.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _label,
                ),
              ),
              if (badge != null)
                Container(
                  height: z.pill,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: t.primary.withValues(alpha: t.dark ? .22 : .14),
                    borderRadius: BorderRadius.circular(z.pill / 2),
                  ),
                  child: Text(
                    badge,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: m.state * .96,
                      fontWeight: FontWeight.w600,
                      height: 1.1,
                      color: t.primary,
                    ),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: z.gap),
        SizedBox(
          height: z.hero,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _bar(next),
              SizedBox(width: z.gap),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      next.summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: m.title * .95,
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                        color: t.text,
                      ),
                    ),
                    Text(
                      '${calendarWhen(context, next, on: day)}$place',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: scope.secondaryText.copyWith(height: 1.4),
                    ),
                  ],
                ),
              ),
              for (final id in next.calendars.take(3)) ...[
                const SizedBox(width: 4),
                Center(child: _avatar(context, id)),
              ],
            ],
          ),
        ),
        if (on && length > 0) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: SizedBox(
              height: 4,
              child: ColoredBox(
                color: t.box,
                child: FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: (now.difference(next.start).inSeconds / length)
                      .clamp(0.0, 1.0),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: _color(next.calendars.first),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        if (rest.isNotEmpty) ...[
          SizedBox(height: z.gap),
          ColoredBox(
            color: t.text.withValues(alpha: .1),
            child: const SizedBox(height: 1),
          ),
          SizedBox(height: z.gap - 2),
          for (final (i, e) in rest.indexed) ...[
            if (i > 0) const SizedBox(height: 4),
            SizedBox(
              height: z.line,
              child: Row(
                children: [
                  _dot(e, 8),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      e.summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: scope.bodyText.copyWith(
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _lineWhen(context, e),
                    maxLines: 1,
                    style: scope.secondaryText.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }

  /// When a coming event is, in a few words: its time today, Now while it
  /// is on, and its day before its time on a later day.
  String _lineWhen(BuildContext context, CalendarEvent e) {
    final l = l10n(context);
    final today = dateOnly(now);
    final day = dateOnly(e.start);
    if (!day.isAfter(today)) {
      return e.allDay
          ? l.calendarAllDay
          : calendarEventIsOn(e, now)
          ? l.calendarHappeningNow
          : calendarTime(context, e.start);
    }
    final tomorrow = day == addDays(today, 1);
    if (e.allDay) return tomorrow ? l.calendarTomorrow : weekdayName(day);
    return '${shortWeekdayName(day)} ${calendarTime(context, e.start)}';
  }

  /// Today and the six days after it, a dot for each calendar with
  /// something that day, over what is left of today.
  Widget _week(BuildContext context, List<CalendarEvent> events) {
    final today = dateOnly(now);
    final l = l10n(context);
    final list = calendarDayEvents(events, today, now);
    final limit = calendarEventsOf(card.config);
    final shown = list.take(limit).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(child: _weekDay(events, addDays(today, i), i == 0)),
          ],
        ),
        SizedBox(height: z.gap),
        ColoredBox(
          color: t.text.withValues(alpha: .1),
          child: const SizedBox(height: 1),
        ),
        SizedBox(height: z.gap),
        if (shown.isEmpty)
          _quiet(l.calendarNothingElseToday)
        else
          _events(context, shown, on: today),
        if (list.length > shown.length) ...[
          SizedBox(height: z.gap - 2),
          _more(context, list.length - shown.length, z.bar + 10),
        ],
      ],
    );
  }

  Widget _weekDay(List<CalendarEvent> events, DateTime day, bool today) {
    final dots = calendarsOn(events, day).take(4).toList();
    return Column(
      children: [
        Text(
          narrowWeekdayName(day).toUpperCase(),
          maxLines: 1,
          softWrap: false,
          style: today ? _label.copyWith(color: t.primary) : _label,
        ),
        const SizedBox(height: 4),
        Container(
          width: z.dayDisc,
          height: z.dayDisc,
          alignment: Alignment.center,
          decoration: today
              ? BoxDecoration(
                  shape: BoxShape.circle,
                  color: t.primary.withValues(alpha: t.dark ? .22 : .14),
                )
              : null,
          child: Text(
            '${day.day}',
            style: TextStyle(
              fontSize: m.name * 1.04,
              fontWeight: today ? FontWeight.w600 : FontWeight.w500,
              height: 1,
              color: today ? t.primary : t.text,
            ),
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: z.dot,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, id) in dots.indexed) ...[
                if (i > 0) const SizedBox(width: 3),
                Container(
                  width: z.dot,
                  height: z.dot,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _color(id),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// The next event on one row of the grid, as a Tile is: its day on its
  /// calendar's color, its name over its time, and on a card with the
  /// room how long until it starts.
  Widget _compact(
    BuildContext context,
    List<CalendarEvent> events,
    bool setup,
  ) {
    final l = l10n(context);
    final coming = calendarComing(events, now);
    final next = coming.isEmpty ? null : coming.first;
    final today = dateOnly(now);
    String? second, far;
    if (next != null) {
      final day = dateOnly(next.start).isAfter(today)
          ? dateOnly(next.start)
          : today;
      final on = calendarEventIsOn(next, now);
      final name = day == today
          ? l.calendarToday
          : day == addDays(today, 1)
          ? l.calendarTomorrow
          : shortWeekdayName(day);
      second = next.allDay
          ? (day == today ? l.calendarAllDay : name)
          : '$name ${calendarTime(context, next.start)}';
      far = next.allDay
          ? null
          : on
          ? l.nativeDashboardsCalendarTimeLeft(
              _span(l, next.end.difference(now)),
            )
          : calendarStartsIn(context, next.start, now);
      if (on) second = null;
    }
    final color = next == null ? t.muted : _color(next.calendars.first);
    final day = next == null || !dateOnly(next.start).isAfter(today)
        ? today
        : dateOnly(next.start);
    return LayoutBuilder(
      builder: (context, box) => Padding(
        // The disc keeps the card's inset, as a tile's, and the words at
        // the other end the room words keep.
        padding: EdgeInsetsDirectional.only(start: m.inset, end: m.pad),
        child: Row(
          children: [
            SizedBox(
              width: m.disc,
              height: m.disc,
              child: CustomPaint(
                painter: CalendarBands([
                  if (next == null)
                    color.withValues(alpha: .16)
                  else
                    for (final c in _colors(next)) c.withValues(alpha: .24),
                ], circle: true),
                child: Center(
                  child: Text(
                    '${day.day}',
                    style: TextStyle(
                      fontSize: m.disc * .42,
                      fontWeight: FontWeight.w600,
                      height: 1,
                      color: t.text,
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(width: m.inset),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    next?.summary ??
                        (setup
                            ? l.calendarEmptyTitle
                            : l.calendarNothingPlanned),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: scope.bodyText,
                  ),
                  if (next != null)
                    Text.rich(
                      second != null
                          ? TextSpan(text: second)
                          : far != null && box.maxWidth < 280
                          // A narrow card has no room for the times of
                          // the event that is on: how much of it is left.
                          ? TextSpan(
                              children: [
                                TextSpan(
                                  text: '${l.calendarHappeningNow} · ',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: t.primary,
                                  ),
                                ),
                                TextSpan(text: far),
                              ],
                            )
                          : _when(context, next, on: day, where: false),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: scope.secondaryText,
                    ),
                ],
              ),
            ),
            // How long until it starts, where the card has the room.
            if (far != null && box.maxWidth >= 280) ...[
              const SizedBox(width: 8),
              Text(far, maxLines: 1, style: scope.secondaryText),
            ],
          ],
        ),
      ),
    );
  }
}
