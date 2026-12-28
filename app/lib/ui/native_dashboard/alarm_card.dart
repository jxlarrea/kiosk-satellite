import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/locale_dates.dart';
import '../../l10n/generated/ui_strings.dart';
import '../../l10n/messages.dart';
import '../../managers/alarms/alarm_manager.dart';
import '../../managers/alarms/alarm_model.dart';
import '../../managers/native_dashboards/dashboard_alarms.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart'
    show TouchFeedback;
import '../alarms_overlay.dart'
    show AlarmWheel, alarmDayText, alarmTimeParts, alarmTimeText, alarmWhenText;
import '../clock_faces.dart' show FlipCard;
import '../mdi_icon.dart';
import '../toast.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart' show measuredCardHeights;
import 'dashboard_theme.dart';
import 'scrolling_cards.dart';
import 'template_cards.dart' show reportCardHeight;
import 'timers_card.dart' show TickDialPainter, cardTitleOf;

/// The time a Time Alarm card goes by. Tests set their own.
@visibleForTesting
DateTime Function() alarmCardClock = DateTime.now;

/// The time left a Ring's whole dial stands for.
const _dialSpan = Duration(hours: 12);

/// Past this the wait for a ring is left out: its day says it better than
/// a hundred hours do.
const _longestWait = Duration(hours: 48);

/// The most chips a day of the Week layout shows.
const _weekChips = 4;

/// A Time Alarm card's measures, which it draws by and the layout guesses
/// its height with until it has drawn.
class AlarmSizes {
  const AlarmSizes(this.m);

  final DashboardMetrics m;

  /// The grid's rows against the usual 56, so a short panel's card is as
  /// much smaller as its grid.
  double get _k => m.rowHeight / 56;

  double get pad => m.pad;
  double get gap => m.gap;
  double get header => m.disc;
  double get row => m.rowHeight;
  double get button => (m.disc * .9).roundToDouble();
  double get pill => (36 * _k).roundToDouble();
  double get badge => (26 * _k).roundToDouble();

  /// A List's times and the column they stand in.
  double get time => m.title * 1.3;
  double get column => m.title * 5.2;

  double get tileTime => m.big * .8;
  double get tile => 172 * _k;
  double get letter => 22 * _k;

  double get hero => m.big * 1.5;
  double get line => (32 * _k).roundToDouble();

  double get dial => (172 * _k).roundToDouble();
  double get flip => (100 * _k).roundToDouble();

  double get chip => (42 * _k).roundToDouble();
  double get key => (43 * _k).roundToDouble();
  double get wheel => (132 * _k).roundToDouble();

  /// The card's height in [layout] with a few alarms set. Without a title
  /// a List and Tiles have a button at their foot in the header's place.
  double estimate(String layout, {bool titled = false}) =>
      2 * pad +
      (titled
          ? header + gap
          : layout == 'list' || layout == 'tiles'
          ? pill + gap
          : 0) +
      switch (layout) {
        'tiles' => 124 * _k,
        'next' => hero * 1.1 + pill + 2 * line + 3 * gap + 1,
        'ring' => dial,
        'flip' => flip + pill + gap,
        'week' => 18 * _k + 2 * chip + pill + 4 * gap,
        _ => 3 * row,
      };
}

/// The height a Time Alarm card takes. Compact is one row of the grid. The
/// other layouts are as tall as what they show: what the card measured
/// once drawn, and a guess until then.
double alarmCardHeight(DashboardCard card, double width, DashboardMetrics m) {
  final layout = alarmLayoutOf(card.config);
  if (layout == 'compact') return m.rowHeight;
  return measuredCardHeights.of(card, width) ??
      AlarmSizes(
        m,
      ).estimate(layout, titled: cardTitleOf(card.config).isNotEmpty);
}

/// The kiosk's alarms on a native dashboard: all of them in rows or tiles,
/// the next one large, on a dial or on flip cards, the week ahead, or one
/// row. The plus sets an alarm on the card itself, Skip leaves the next
/// ring out with an Undo until its time is past, and a tap on an alarm
/// opens its details. A Kiosk Satellite card, not one of Home Assistant's.
class AlarmCard extends StatefulWidget {
  const AlarmCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<AlarmCard> createState() => _AlarmCardState();
}

class _AlarmCardState extends State<AlarmCard> with ViewportSightMixin {
  DashboardAlarms? get _source => widget.scope.manager.alarms;
  Listenable? _listened;
  Timer? _tick;

  /// The new alarm being set on the card, while [_composing]: its time
  /// from the wheel, or the digits typed and AM or PM.
  bool _composing = false;
  int _hour = 7, _minute = 0;
  String _digits = '';
  bool _pm = false;
  List<int> _days = const [];

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void onSightChanged() {
    _follow();
    if (cardInSight && _hasActiveTimersOrAlarms) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(AlarmCard old) {
    super.didUpdateWidget(old);
    _listen();
    _follow();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _listened?.removeListener(_changed);
    super.dispose();
  }

  void _listen() {
    final changes = _source?.changes;
    if (identical(changes, _listened)) return;
    _listened?.removeListener(_changed);
    _listened = changes;
    changes?.addListener(_changed);
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _follow();
  }

  bool get _hasActiveTimersOrAlarms {
    final s = _source;
    if (s == null) return false;
    final editing =
        widget.scope.preview || widget.scope.manager.editor.value != null;
    return _composing ||
        editing ||
        s.alarms.isNotEmpty ||
        s.status.phase == AlarmPhase.snoozed;
  }

  /// A redraw at each minute's turn while the card shows, so the time left
  /// counts down and a ring that is past gives way to the next.
  void _follow() {
    _tick?.cancel();
    _tick = null;
    if (!cardInSight || !_hasActiveTimersOrAlarms) return;
    final now = alarmCardClock();
    _tick = Timer(
      Duration(seconds: 60 - now.second, milliseconds: 5 - now.millisecond),
      () {
        if (!mounted) return;
        setState(() {});
        _follow();
      },
    );
  }

  void _compose() => setState(() {
    final now = alarmCardClock();
    _composing = !_composing;
    _hour = (now.hour + 1) % 24;
    _minute = 0;
    _digits = '';
    _pm = _hour >= 12;
    _days = const [];
  });

  void _picked(int hour, int minute) => setState(() {
    _hour = hour;
    _minute = minute;
  });

  void _half(bool pm) => setState(() => _pm = pm);

  void _toggleDay(int day) => setState(
    () => _days = [
      for (var d = 0; d < 7; d++)
        if (_days.contains(d) != (d == day)) d,
    ],
  );

  /// Takes [key] in from the right, or the last digit out for null. A key
  /// with no room left for its digits does nothing.
  void _type(String? key) => setState(() {
    if (key == null) {
      if (_digits.isEmpty) return;
      _digits = _digits.substring(0, _digits.length - 1);
    } else if (_digits.length + key.length <= 4) {
      _digits += key;
    }
  });

  Future<void> _set(BuildContext context, int hour, int minute) async {
    final source = _source;
    if (source == null) return;
    final days = _days;
    setState(() => _composing = false);
    final (:alarm, :existed) = await source.set(hour, minute, days);
    if (!mounted || !context.mounted) return;
    final l = l10n(context);
    final now = alarmCardClock();
    final at = source.upcoming(
      source.alarms.where((a) => a.id == alarm.id).firstOrNull ?? alarm,
      now,
    );
    showToast(
      context,
      source: 'alarms',
      title: existed
          ? l.alarmsDuplicate(
              alarmTimeText(context, DateTime(2000, 1, 1, hour, minute)),
            )
          : l.alarmsSetToast,
      message: at == null ? null : l.alarmsRingsIn(_span(l, at, now)),
      kind: existed ? ToastKind.warning : ToastKind.success,
      actionLabel: l.commonEdit,
      onAction: () => source.open(alarm.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final theme = widget.scope.theme;
    // The card's own accent color, in place of the skin's.
    final accent = theme.namedColor(card.config['color']);
    final scope = accent == null
        ? widget.scope
        : widget.scope.withTheme(theme.withAccent(accent));
    final source = _source;
    final layout = alarmLayoutOf(card.config);
    // Times follow Settings > Alarms' clock, as in the Alarms view.
    final ambient24h = MediaQuery.alwaysUse24HourFormatOf(context);
    final want24h = source?.clock24h ?? ambient24h;
    Widget inner = LayoutBuilder(
      builder: (context, box) => _AlarmBody(
        state: this,
        card: card,
        scope: scope,
        source: source,
        layout: layout,
        now: alarmCardClock(),
        width: box.maxWidth,
      ).build(context),
    );
    if (want24h != ambient24h) {
      inner = MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: want24h),
        child: inner,
      );
    }
    final body = Material(
      type: MaterialType.transparency,
      child: inner,
    );
    return CardShell(
      scope: scope,
      // As tall as what it shows: it measures itself once drawn and the
      // view lays out around it, again as alarms come and go.
      child: layout == 'compact' ? body : reportCardHeight(card, body),
    );
  }
}

/// "50 min" or "3 h 20 min" until [at], rounded up so it never reads 0.
String _span(UiStrings l, DateTime at, DateTime now) {
  final minutes = (at.difference(now).inSeconds / 60).ceil().clamp(1, 1 << 30);
  final h = minutes ~/ 60, min = minutes % 60;
  return h == 0
      ? l.alarmsDurationMinutes('$min')
      : min == 0
      ? l.alarmsDurationHours('$h')
      : l.alarmsDurationHoursMinutes('$h', '$min');
}

/// What the card is about: the alarm that is snoozed, else the next ring,
/// and every alarm set to that minute.
typedef _Coming = ({List<Alarm> alarms, DateTime at, bool snoozed});

/// One drawing of the card.
class _AlarmBody {
  _AlarmBody({
    required this.state,
    required this.card,
    required this.scope,
    required this.source,
    required this.layout,
    required this.now,
    required this.width,
  });

  final _AlarmCardState state;
  final DashboardCard card;
  final CardScope scope;
  final DashboardAlarms? source;
  final String layout;
  final DateTime now;
  final double width;

  DashboardTheme get t => scope.theme;
  DashboardMetrics get m => scope.metrics;
  late final z = AlarmSizes(m);

  /// A card at half a section, whose rows and buttons take less room.
  bool get narrow => width < 290 * m.rowHeight / 56;
  double get inner => width - 2 * z.pad;

  /// The four alarms a card shows while it is edited and none is set.
  /// Their controls do nothing.
  static const _sample = 'sample';
  static const _samples = [
    Alarm(id: '$_sample:1', hour: 6, minute: 30, days: [1, 2, 3, 4, 5]),
    Alarm(id: '$_sample:2', hour: 7, minute: 15, days: [1, 3, 5]),
    Alarm(id: '$_sample:3', hour: 9, minute: 0, days: [0, 6]),
    Alarm(id: '$_sample:4', hour: 13, minute: 30, on: false),
  ];

  late final bool sampling =
      (source?.alarms.isEmpty ?? true) &&
      (scope.preview || scope.manager.editor.value != null);
  late final List<Alarm> alarms = sampling
      ? _samples
      : source?.alarms ?? const [];
  late final bool manage = source?.canManage ?? false;
  late final String title = cardTitleOf(card.config);

  DateTime? _upcoming(Alarm alarm) => alarm.id.startsWith('$_sample:')
      ? nextRing(alarm, now)
      : source?.upcoming(alarm, now);

  late final List<String> snoozed =
      source != null &&
          !sampling &&
          source!.status.phase == AlarmPhase.snoozed &&
          source!.status.snoozedUntil != null
      ? source!.status.ids
      : const [];

  late final _Coming? next = () {
    if (snoozed.isNotEmpty) {
      return (
        alarms: [
          for (final a in alarms)
            if (snoozed.contains(a.id)) a,
        ],
        at: source!.status.snoozedUntil!,
        snoozed: true,
      );
    }
    DateTime? best;
    var due = <Alarm>[];
    for (final alarm in alarms) {
      final at = _upcoming(alarm);
      if (at == null || (best != null && at.isAfter(best))) continue;
      if (at != best) due = [];
      best = at;
      due.add(alarm);
    }
    return best == null ? null : (alarms: due, at: best, snoozed: false);
  }();

  late final skipped = sampling ? null : source?.skipped(now);

  // ── Colors and words ─────────────────────────────────────────────────

  Color get _amber => t.namedColor('amber') ?? const Color(0xFFFFB300);

  /// The color of the time left: amber while an alarm is snoozed.
  Color _tone(bool snoozed) => snoozed ? _amber : t.primary;

  /// [_tone] for words, which on a light card needs a darker amber.
  Color _ink(bool snoozed) => !snoozed
      ? _word
      : t.glass || t.sketch
      ? t.text
      : t.dark
      ? _amber
      : Color.lerp(_amber, Colors.black, .48)!;

  /// The accent for words. A skin's own reads on its cards. One picked for
  /// the card moves toward the text's color until it reads on its own tint.
  late final Color _word = () {
    final accent = t.primary;
    final picked = card.config['color'];
    if (t.namedColor(picked) == null || t.skinColor(picked) != null) {
      return accent;
    }
    final under = Color.alphaBlend(
      _soft(accent),
      Color.alphaBlend(t.card, t.background),
    ).computeLuminance();
    for (var k = 0.0; k < 1; k += .1) {
      final color = Color.lerp(accent, t.text, k)!;
      final own = color.computeLuminance();
      final contrast =
          (math.max(own, under) + .05) / (math.min(own, under) + .05);
      if (contrast >= 4) return color;
    }
    return t.text;
  }();

  Color _soft(Color color) => color.withValues(alpha: t.dark ? .22 : .14);

  Color _on(Color fill) =>
      ThemeData.estimateBrightnessForColor(fill) == Brightness.dark
      ? Colors.white
      : const Color(0xFF1B1B1F);

  TextStyle get _name => scope.bodyText.copyWith(fontWeight: FontWeight.w600);

  TextStyle get _second => scope.secondaryText;

  TextStyle _digits(double size, Color color, {FontWeight? weight}) =>
      TextStyle(
        fontFamily: t.fontFamily,
        fontSize: size,
        fontWeight: weight ?? FontWeight.w600,
        height: 1.1,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// 6:30 with a small AM after it. Smaller rather than cut where a longer
  /// word for AM or a larger text leaves no room.
  Widget _time(
    BuildContext context,
    int hour,
    int minute,
    double size, {
    Color? color,
    FontWeight? weight,
    double small = .5,
  }) {
    final (digits, suffix) = alarmTimeParts(context, hour, minute);
    final ink = color ?? t.text;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text.rich(
        TextSpan(
          text: digits,
          style: _digits(size, ink, weight: weight),
          children: [
            if (suffix.isNotEmpty)
              TextSpan(
                text: ' $suffix',
                style: _digits(size * small, ink, weight: FontWeight.w500),
              ),
          ],
        ),
        maxLines: 1,
        softWrap: false,
      ),
    );
  }

  String _label(UiStrings l, Alarm alarm) =>
      alarm.label.isEmpty ? l.alarmsDefaultLabel : alarm.label;

  /// The names of the alarms set to one minute, those with one.
  String _names(UiStrings l, List<Alarm> list) {
    final names = {
      for (final a in list)
        if (a.label.isNotEmpty) a.label,
    };
    return names.isEmpty ? l.alarmsDefaultLabel : names.join(', ');
  }

  String _clock(BuildContext context, DateTime at) =>
      alarmTimeText(context, at);

  /// "in 7 h 42 min", or null for a ring days away.
  String? _wait(UiStrings l, DateTime at) => at.difference(now) > _longestWait
      ? null
      : l.calendarStartsIn(_span(l, at, now));

  /// Until when an alarm is snoozed. Beside Stop at half a section only the
  /// time left fits.
  String _snoozedText(BuildContext context, UiStrings l, DateTime at) =>
      (narrow ? _wait(l, at) : null) ??
      l.alarmsSnoozedUntil(_clock(context, at));

  Widget _text(String text, TextStyle style, {TextAlign? align}) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    textAlign: align,
    style: style,
  );

  // ── Parts ────────────────────────────────────────────────────────────

  Widget _icon(String name, double size, Color color) =>
      MdiIcon(name: name, size: size, color: color, fallback: Icons.alarm);

  VoidCallback? _open([String? id]) =>
      source == null || sampling ? null : scope.tapped(() => source!.open(id));

  /// [child] opening alarm [id]'s details, or the Alarms view.
  Widget _opens(Widget child, [String? id]) => InkWell(
    borderRadius: BorderRadius.circular(m.radius * .5),
    onTap: _open(id),
    child: child,
  );

  Widget _button({
    required String icon,
    required String label,
    required VoidCallback? onTap,
    double? size,
    double turns = 0,
    bool on = false,
  }) {
    final d = size ?? z.button;
    final ctl = t.controls;
    final shape = ctl.shape(Size.square(d));
    return Semantics(
      button: true,
      label: label,
      child: SizedBox.square(
        dimension: d,
        child: LiftedControl(
          theme: t,
          corners: ctl.corners(Size.square(d)),
          child: Material(
            color: on ? _soft(t.primary) : ctl.fill,
            shape: shape,
            child: InkWell(
              customBorder: shape,
              onTap: scope.tapped(onTap),
              child: ExcludeSemantics(
                child: Center(
                  child: AnimatedRotation(
                    turns: turns,
                    duration: const Duration(milliseconds: 200),
                    child: _icon(icon, d * .54, ctl.icon),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pill({
    required String label,
    required VoidCallback? onTap,
    String? icon,
    Color? fill,
    Color? color,
    double? height,
    double? minWidth,
  }) {
    final h = height ?? z.pill;
    final ctl = t.controls;
    final ink = color ?? ctl.icon;
    final shape = ctl.shape(Size(h * 3, h));
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: minWidth ?? 0),
        child: SizedBox(
          height: h,
          child: LiftedControl(
            theme: t,
            corners: ctl.corners(Size(h * 3, h)),
            child: Material(
              color: (fill ?? ctl.fill).withValues(
                alpha: (fill ?? ctl.fill).a * (onTap == null ? .4 : 1),
              ),
              shape: shape,
              child: InkWell(
                customBorder: shape,
                onTap: scope.tapped(onTap),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: h * .4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (icon != null) ...[
                        _icon(icon, h * .5, ink),
                        SizedBox(width: h * .14),
                      ],
                      Flexible(
                        child: _text(
                          label,
                          TextStyle(
                            fontFamily: t.fontFamily,
                            fontSize: m.name,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// How long until the next ring, on a soft pill.
  Widget _badge(String text, bool snoozed) => Container(
    height: z.badge,
    padding: EdgeInsets.symmetric(horizontal: z.badge * .42),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: _soft(_tone(snoozed)),
      borderRadius: BorderRadius.circular(z.badge / 2),
    ),
    child: Text(
      text,
      maxLines: 1,
      style: _second.copyWith(
        fontWeight: FontWeight.w600,
        height: 1.1,
        color: _ink(snoozed),
      ),
    ),
  );

  Widget _disc({bool snoozed = false, String? icon}) => Container(
    width: z.header,
    height: z.header,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: _soft(_tone(snoozed)),
    ),
    child: _icon(
      icon ?? (snoozed ? 'mdi:alarm-snooze' : 'mdi:alarm'),
      z.header * .56,
      snoozed ? _ink(true) : t.primary,
    ),
  );

  Widget _rule() => ColoredBox(
    color: t.text.withValues(alpha: t.sketch ? .3 : .1),
    child: const SizedBox(height: 1, width: double.infinity),
  );

  Widget _header(BuildContext context) {
    final l = l10n(context);
    final about = const {'next', 'ring', 'flip'}.contains(layout);
    return SizedBox(
      height: z.header,
      child: Row(
        children: [
          Expanded(
            child: _opens(
              Row(
                children: [
                  _disc(snoozed: about && (next?.snoozed ?? false)),
                  SizedBox(width: z.gap),
                  Expanded(child: _text(title, scope.titleText)),
                ],
              ),
            ),
          ),
          if (manage) ...[
            SizedBox(width: z.gap * .5),
            _button(
              icon: 'mdi:plus',
              label: state._composing ? l.commonCancel : l.alarmsSetAnAlarm,
              onTap: state._compose,
              turns: state._composing ? .125 : 0,
              on: state._composing,
            ),
          ],
        ],
      ),
    );
  }

  /// Whether the plus stands beside Skip: without a title, in the layouts
  /// of the next alarm. The rest have a button at their foot.
  bool get _plusInside =>
      manage &&
      title.isEmpty &&
      !narrow &&
      !state._composing &&
      const {'next', 'ring', 'flip', 'week'}.contains(layout);

  Widget _plus(UiStrings l) => _button(
    icon: 'mdi:plus',
    label: l.alarmsSetAnAlarm,
    onTap: state._compose,
    size: z.pill,
  );

  /// What a layout of the next alarm does with it, and the plus where the
  /// card has no header for it. Null when the card has none of them.
  /// [wraps] puts the plus under Skip where a line is too short for both.
  Widget? _action(UiStrings l, {bool wraps = false}) {
    final ring = _ringAction(l);
    if (!_plusInside) return ring;
    if (ring == null) return _plus(l);
    return wraps
        ? Wrap(spacing: z.gap, runSpacing: z.gap, children: [ring, _plus(l)])
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ring,
              SizedBox(width: z.gap),
              _plus(l),
            ],
          );
  }

  /// Skip for the next ring, or Stop while an alarm is snoozed. Null when
  /// the card has neither.
  Widget? _ringAction(UiStrings l) {
    final next = this.next;
    if (next == null) return null;
    if (next.snoozed) return _stop(l, icon: 'mdi:alarm-off');
    if (!alarmShowsSkip(card.config) || !(manage || sampling)) return null;
    final onTap = sampling ? null : () => unawaited(source!.skip());
    // The samples' button looks as it will, though it does nothing.
    return narrow
        ? _button(
            icon: 'mdi:skip-next',
            label: l.commonSkip,
            onTap: onTap ?? () {},
            size: z.pill,
          )
        : _pill(
            icon: 'mdi:skip-next',
            label: l.commonSkip,
            onTap: onTap ?? () {},
          );
  }

  Widget _stop(UiStrings l, {String? icon, Color? fill, Color? color}) => _pill(
    label: l.alarmsStop,
    icon: narrow ? null : icon,
    fill: fill,
    color: color,
    onTap: () => unawaited(source!.stop()),
  );

  /// The ring a skip took out, with Undo until its time is past.
  Widget? _undo(BuildContext context) {
    final skipped = this.skipped;
    if (skipped == null) return null;
    final l = l10n(context);
    final ctl = t.controls;
    return Material(
      color: ctl.fill,
      shape: ctl.shape(Size(z.pill * 4, z.pill)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: z.pill + 4),
        child: Row(
          children: [
            SizedBox(width: z.pill * .32),
            if (!narrow) ...[
              _icon('mdi:skip-next', z.pill * .5, t.muted),
              SizedBox(width: z.gap),
            ],
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  l.nativeDashboardsAlarmSkipped(
                    alarmDayText(context, skipped.at, now),
                    _clock(context, skipped.at),
                  ),
                  maxLines: narrow ? 3 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: _second.copyWith(color: t.text, height: 1.25),
                ),
              ),
            ),
            if (manage)
              Semantics(
                button: true,
                child: InkWell(
                  onTap: scope.tapped(() => unawaited(source!.unskip())),
                  child: Container(
                    height: z.pill + 4,
                    alignment: Alignment.center,
                    padding: EdgeInsets.symmetric(horizontal: z.pill * .38),
                    child: Text(
                      l.todoUndo,
                      maxLines: 1,
                      style: _name.copyWith(color: _word),
                    ),
                  ),
                ),
              )
            else
              SizedBox(width: z.pill * .32),
          ],
        ),
      ),
    );
  }

  // ── The card ─────────────────────────────────────────────────────────

  Widget build(BuildContext context) {
    if (layout == 'compact') return _compact(context);
    final composing = manage && state._composing;
    final titled = title.isNotEmpty;
    if (alarms.isEmpty && !composing) return _empty(context);
    return Padding(
      padding: EdgeInsets.all(z.pad),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (titled) ...[
            _header(context),
            if (composing) ...[SizedBox(height: z.gap), _composer(context)],
            if (alarms.isNotEmpty) SizedBox(height: z.gap),
          ],
          if (alarms.isNotEmpty)
            ...switch (layout) {
              'tiles' => _tiles(context),
              'next' => _next(context),
              'ring' => _ring(context),
              'flip' => _flip(context),
              'week' => _week(context),
              _ => _list(context),
            },
          // Without a header a new alarm is set at the card's foot.
          if (!titled && composing) ...[
            if (alarms.isNotEmpty) SizedBox(height: z.gap),
            _composer(context),
          ] else if (!titled && manage && !_plusInside) ...[
            SizedBox(height: z.gap),
            _pill(
              icon: 'mdi:plus',
              label: l10n(context).alarmsSetAnAlarm,
              onTap: state._compose,
            ),
          ],
        ],
      ),
    );
  }

  /// No alarm at all: the card says so and sets one.
  Widget _empty(BuildContext context) {
    final l = l10n(context);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: z.pad * 1.5,
        vertical: z.pad * 1.6,
      ),
      child: Column(
        children: [
          _icon('mdi:alarm', m.disc * .95, t.muted),
          const SizedBox(height: 6),
          Text(
            l.alarmsNone,
            textAlign: TextAlign.center,
            style: scope.bodyText.copyWith(fontSize: m.name * 1.1),
          ),
          if (manage) ...[
            const SizedBox(height: 14),
            _pill(
              icon: 'mdi:plus',
              label: l.alarmsSetAnAlarm,
              fill: _soft(t.primary),
              color: _word,
              onTap: state._compose,
            ),
          ],
        ],
      ),
    );
  }

  /// Alarms, but none that rings: the Alarms view turns one on.
  List<Widget> _noneSet(BuildContext context) {
    final l = l10n(context);
    final undo = _undo(context);
    return [
      Row(
        children: [
          Expanded(child: _text(l.alarmsNoneSet, _name)),
          SizedBox(width: z.gap),
          _pill(label: l.alarmsTitle, onTap: () => source?.open()),
          if (_plusInside) ...[SizedBox(width: z.gap), _plus(l)],
        ],
      ),
      if (undo != null) ...[SizedBox(height: z.gap), undo],
    ];
  }

  Widget _more(BuildContext context, int count) => Padding(
    padding: EdgeInsets.only(top: z.gap * .75),
    child: _text(l10n(context).calendarMore('$count'), _second),
  );

  /// The alarms a List or Tiles shows: a snoozed one stays, though a one
  /// time alarm is off once it rang.
  List<Alarm> get _listed => [
    for (final a in alarms)
      if (a.on || alarmShowsOff(card.config) || snoozed.contains(a.id)) a,
  ];

  // ── List ─────────────────────────────────────────────────────────────

  List<Widget> _list(BuildContext context) {
    final all = _listed;
    if (all.isEmpty) return _noneSet(context);
    final shown = all.take(alarmCountOf(card.config) ?? all.length).toList();
    return [
      for (final (i, alarm) in shown.indexed) ...[
        if (i > 0) _rule(),
        _row(context, alarm),
      ],
      if (all.length > shown.length) _more(context, all.length - shown.length),
    ];
  }

  Widget _row(BuildContext context, Alarm alarm) {
    final l = l10n(context);
    final out = !alarm.on && !snoozed.contains(alarm.id);
    final snooze = snoozed.contains(alarm.id);
    final next = this.next;
    final wait =
        next != null &&
            !next.snoozed &&
            next.alarms.any((a) => a.id == alarm.id)
        ? _wait(l, next.at)
        : null;
    final words = alarmWhenText(
      context,
      alarm,
      now,
      next: (a, _) => _upcoming(a),
    );
    final compact = m.rowHeight < 56;
    final strong = TextStyle(fontWeight: FontWeight.w600, color: _ink(snooze));
    final when = snooze
        ? TextSpan(text: _snoozedText(context, l, next!.at), style: strong)
        : TextSpan(
            children: [
              if (wait != null) TextSpan(text: wait, style: strong),
              if (wait == null || !compact)
                TextSpan(text: wait == null ? words : ' · $words'),
            ],
          );
    final time = _time(
      context,
      alarm.hour,
      alarm.minute,
      z.time,
      color: out ? t.muted : null,
    );
    return _opens(
      ConstrainedBox(
        constraints: BoxConstraints(minHeight: z.row),
        child: Row(
          children: [
            if (!narrow) ...[
              SizedBox(width: z.column, child: time),
              SizedBox(width: z.gap * 1.5),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (narrow)
                    time
                  else
                    _text(
                      _label(l, alarm),
                      out ? _name.copyWith(color: t.muted) : _name,
                    ),
                  // At half a section the name goes before the days.
                  Text.rich(
                    snooze || !narrow
                        ? when
                        : TextSpan(
                            text: alarm.label.isEmpty
                                ? words
                                : '${alarm.label} · $words',
                          ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _second,
                  ),
                ],
              ),
            ),
            SizedBox(width: z.gap),
            _switch(l, alarm),
          ],
        ),
      ),
      alarm.id,
    );
  }

  /// An alarm's switch, or Stop while it is snoozed.
  Widget _switch(UiStrings l, Alarm alarm) => snoozed.contains(alarm.id)
      ? _stop(l, fill: _soft(_amber), color: _ink(true))
      : Semantics(
          label: _label(l, alarm),
          child: DashboardSwitch(
            scope: scope,
            value: alarm.on,
            onChanged: sampling
                ? (_) {}
                : !manage
                ? null
                : (on) {
                    scope.feedback(TouchFeedback.tap);
                    unawaited(source!.setEnabled(alarm.id, on));
                  },
          ),
        );

  // ── Tiles ────────────────────────────────────────────────────────────

  List<Widget> _tiles(BuildContext context) {
    final all = _listed;
    if (all.isEmpty) return _noneSet(context);
    final shown = all.take(alarmCountOf(card.config) ?? all.length).toList();
    final fit = ((inner + z.gap) / (z.tile + z.gap)).floor();
    final columns = math.max(1, math.min(fit, shown.length));
    final each = (inner - z.gap * (columns - 1)) / columns;
    return [
      Wrap(
        spacing: z.gap,
        runSpacing: z.gap,
        children: [
          for (final alarm in shown)
            SizedBox(width: each, child: _tile(context, alarm)),
        ],
      ),
      if (all.length > shown.length) _more(context, all.length - shown.length),
    ];
  }

  Widget _tile(BuildContext context, Alarm alarm) {
    final l = l10n(context);
    final snooze = snoozed.contains(alarm.id);
    final on = alarm.on || snooze;
    final color = snooze ? _amber : t.primary;
    final radius = BorderRadius.circular(m.radius * .6);
    final rim = t.controls.rim;
    final shape = RoundedRectangleBorder(
      borderRadius: radius,
      side: t.sketch && rim != null
          ? BorderSide(color: rim, width: t.controls.rimWidth)
          : BorderSide.none,
    );
    return Material(
      color: t.glass
          ? Colors.white.withValues(alpha: on ? .17 : .05)
          : on
          ? color.withValues(alpha: t.dark ? .1 : .07)
          : t.controls.fill,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: _open(alarm.id),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            z.pad * .85,
            z.pad * .4,
            z.pad * .6,
            z.pad * .75,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 40,
                child: Row(
                  children: [
                    Expanded(
                      child: _text(
                        _label(l, alarm),
                        on ? _name : _name.copyWith(color: t.muted),
                      ),
                    ),
                    _switch(l, alarm),
                  ],
                ),
              ),
              _time(
                context,
                alarm.hour,
                alarm.minute,
                z.tileTime,
                color: on ? null : t.muted,
              ),
              SizedBox(height: z.gap * .6),
              SizedBox(
                height: z.letter,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: snooze
                      ? _text(
                          l.alarmsSnoozedUntil(_clock(context, next!.at)),
                          _second.copyWith(
                            fontWeight: FontWeight.w600,
                            color: _ink(true),
                          ),
                        )
                      : alarm.repeats
                      ? _letters(alarm)
                      : _text(
                          alarmWhenText(
                            context,
                            alarm,
                            now,
                            next: (a, _) => _upcoming(a),
                          ),
                          _second,
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The week's days by their first letters, the alarm's lit.
  Widget _letters(Alarm alarm) => Row(
    children: [
      for (final day in _weekDays)
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 1,
              child: Container(
                alignment: Alignment.center,
                decoration: alarm.days.contains(day)
                    ? BoxDecoration(
                        shape: BoxShape.circle,
                        color: alarm.on ? _soft(t.primary) : t.controls.track,
                      )
                    : null,
                child: Text(
                  narrowWeekdayName(_dayOfWeek(day)),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  style: TextStyle(
                    fontFamily: t.fontFamily,
                    fontSize: z.letter * .5,
                    fontWeight: FontWeight.w600,
                    height: 1.1,
                    color: alarm.on && alarm.days.contains(day)
                        ? _word
                        : t.muted,
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );

  /// The weekdays from the locale's first, 0 = Sunday.
  static List<int> get _weekDays => [
    for (var i = 0; i < 7; i++) (localeFirstWeekday() + i) % 7,
  ];

  // 2023-01-01 was a Sunday.
  static DateTime _dayOfWeek(int day) => DateTime(2023, 1, 1 + day);

  // ── The next alarm ───────────────────────────────────────────────────

  /// The day and the name of the next alarm, or until when it is snoozed.
  ({String first, String second}) _about(BuildContext context, _Coming next) {
    final l = l10n(context);
    final names = _names(l, next.alarms);
    return next.snoozed
        ? (first: names, second: l.alarmsSnoozedUntil(_clock(context, next.at)))
        : (first: alarmDayText(context, next.at, now), second: names);
  }

  /// Two lines about the next alarm with Skip or Stop after them.
  Widget _act(
    BuildContext context,
    _Coming next,
    String first,
    InlineSpan? second,
  ) {
    final action = _action(l10n(context));
    return Row(
      children: [
        Expanded(
          child: _opens(
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: z.pill),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _text(first, _name),
                  if (second != null)
                    Text.rich(
                      second,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _second,
                    ),
                ],
              ),
            ),
            next.alarms.first.id,
          ),
        ),
        if (action != null) ...[SizedBox(width: z.gap), action],
      ],
    );
  }

  /// "Tomorrow · in 7 h 42 min", for the layouts with the name above it.
  /// Half a section has room for one of the two: the wait, where there is
  /// one.
  InlineSpan _dayAndWait(BuildContext context, _Coming next) {
    final l = l10n(context);
    final wait = _wait(l, next.at);
    final both = !narrow || wait == null;
    return TextSpan(
      children: [
        if (both)
          TextSpan(
            text: next.snoozed
                ? l.alarmsSnoozedUntil(_clock(context, next.at))
                : alarmDayText(context, next.at, now),
          ),
        if (wait != null) ...[
          if (both) const TextSpan(text: ' · '),
          TextSpan(
            text: wait,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: _ink(next.snoozed),
            ),
          ),
        ],
      ],
    );
  }

  /// The next alarm large, and the ones after it a line each.
  List<Widget> _next(BuildContext context) {
    final next = this.next;
    if (next == null) return _noneSet(context);
    final l = l10n(context);
    final wait = _wait(l, next.at);
    final about = _about(context, next);
    final undo = _undo(context);
    final others = [
      for (final a in alarms)
        if (!next.alarms.contains(a))
          if (_upcoming(a) case final at?) (alarm: a, at: at),
    ]..sort((a, b) => a.at.compareTo(b.at));
    final count = alarmCountOf(card.config);
    final shown = others
        .take(count == null ? others.length : count - 1)
        .toList();
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: _opens(
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: _time(
                  context,
                  next.at.hour,
                  next.at.minute,
                  z.hero,
                  weight: FontWeight.w400,
                  small: .37,
                ),
              ),
              next.alarms.first.id,
            ),
          ),
          if (wait != null && !narrow)
            Padding(
              padding: EdgeInsets.only(bottom: z.hero * .13),
              child: _badge(wait, next.snoozed),
            ),
        ],
      ),
      SizedBox(height: z.gap),
      _act(
        context,
        next,
        about.first,
        TextSpan(
          children: [
            // At half a section the wait has no pill, so it stands here.
            if (narrow && wait != null && !next.snoozed) ...[
              TextSpan(
                text: wait,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: _ink(false),
                ),
              ),
              const TextSpan(text: ' · '),
            ],
            TextSpan(text: about.second),
          ],
        ),
      ),
      if (undo != null) ...[SizedBox(height: z.gap), undo],
      if (shown.isNotEmpty) ...[
        SizedBox(height: z.gap * 1.5),
        _rule(),
        SizedBox(height: z.gap * .75),
        for (final o in shown) _line(context, o.alarm, o.at),
      ],
      if (count != null && others.length > shown.length)
        _more(context, others.length - shown.length),
    ];
  }

  Widget _line(BuildContext context, Alarm alarm, DateTime at) => _opens(
    SizedBox(
      height: z.line,
      child: Row(
        children: [
          SizedBox(
            width: m.name * (narrow ? 4.6 : 5.2),
            child: _time(
              context,
              alarm.hour,
              alarm.minute,
              m.name * 1.04,
              small: .74,
            ),
          ),
          SizedBox(width: z.gap),
          Expanded(
            child: _text(
              _label(l10n(context), alarm),
              scope.bodyText.copyWith(fontWeight: FontWeight.w400),
            ),
          ),
          SizedBox(width: z.gap),
          Text(
            narrow ? shortWeekdayName(at) : alarmDayText(context, at, now),
            maxLines: 1,
            style: _second,
          ),
        ],
      ),
    ),
    alarm.id,
  );

  // ── Ring ─────────────────────────────────────────────────────────────

  List<Widget> _ring(BuildContext context) {
    final next = this.next;
    if (next == null) return _noneSet(context);
    final l = l10n(context);
    final wait = _wait(l, next.at);
    final undo = _undo(context);
    final tone = _tone(next.snoozed);
    final size = narrow
        ? math.min(z.dial, inner)
        : math.min(z.dial, inner - 130);
    final (digits, suffix) = alarmTimeParts(
      context,
      next.at.hour,
      next.at.minute,
    );
    final dial = _opens(
      RepaintBoundary(
        child: CustomPaint(
          size: Size.square(size),
          painter: TickDialPainter(
            share: next.at.difference(now).inSeconds / _dialSpan.inSeconds,
            color: tone,
            track: tone.withValues(alpha: t.dark ? .2 : .18),
            ticks: 60,
          ),
          child: SizedBox.square(
            dimension: size,
            child: Padding(
              padding: EdgeInsets.all(size * .19),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  children: [
                    Text(digits, style: _digits(size * .21, t.text)),
                    if (suffix.isNotEmpty)
                      Text(suffix, style: _digits(size * .082, t.muted)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      next.alarms.first.id,
    );
    if (narrow) {
      return [
        Center(child: dial),
        SizedBox(height: z.gap),
        _act(context, next, _names(l, next.alarms), _dayAndWait(context, next)),
        if (undo != null) ...[SizedBox(height: z.gap), undo],
      ];
    }
    final action = _action(l, wraps: true);
    return [
      Row(
        children: [
          dial,
          SizedBox(width: z.gap * 2.2),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _opens(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _text(
                        _names(l, next.alarms),
                        _name.copyWith(fontSize: m.title * .92),
                      ),
                      const SizedBox(height: 3),
                      _text(
                        next.snoozed
                            ? l.alarmsSnoozedUntil(_clock(context, next.at))
                            : alarmDayText(context, next.at, now),
                        _second,
                      ),
                      if (wait != null) ...[
                        const SizedBox(height: 3),
                        _text(
                          wait,
                          _second.copyWith(
                            fontWeight: FontWeight.w600,
                            color: _ink(next.snoozed),
                          ),
                        ),
                      ],
                    ],
                  ),
                  next.alarms.first.id,
                ),
                if (action != null) ...[SizedBox(height: z.gap * 1.3), action],
              ],
            ),
          ),
        ],
      ),
      if (undo != null) ...[SizedBox(height: z.gap * 1.3), undo],
    ];
  }

  // ── Flip Clock ───────────────────────────────────────────────────────

  List<Widget> _flip(BuildContext context) {
    final next = this.next;
    if (next == null) return _noneSet(context);
    final undo = _undo(context);
    return [
      _opens(
        Center(
          child: FittedBox(fit: BoxFit.scaleDown, child: _flips(context, next)),
        ),
        next.alarms.first.id,
      ),
      SizedBox(height: z.gap * 1.3),
      _act(
        context,
        next,
        _names(l10n(context), next.alarms),
        _dayAndWait(context, next),
      ),
      if (undo != null) ...[SizedBox(height: z.gap), undo],
    ];
  }

  Widget _flips(BuildContext context, _Coming next) {
    final h = z.flip;
    final (digits, suffix) = alarmTimeParts(
      context,
      next.at.hour,
      next.at.minute,
    );
    final parts = digits.split(':');
    final fill = t.controls.fill;
    final board = t.dark
        ? Color.alphaBlend(Colors.white.withValues(alpha: .07), fill)
        : Color.alphaBlend(Colors.black.withValues(alpha: .04), fill);
    final rim = t.sketch ? t.controls.rim : null;
    Widget framed(Widget child, double radius) => rim == null
        ? child
        : DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border.all(color: rim, width: t.controls.rimWidth),
              borderRadius: BorderRadius.circular(radius),
            ),
            child: child,
          );
    Widget face(String value) => framed(
      RepaintBoundary(
        child: FlipCard(
          value: value,
          width: h * 1.16,
          height: h,
          fontSize: h * .66,
          digitColor: t.text,
          cardColor: board,
          backdropColor: Colors.black.withValues(alpha: t.dark ? .45 : .14),
          fontFamily: t.fontFamily,
          weight: FontWeight.w600,
        ),
      ),
      h * .09,
    );
    final dot = h * .08;
    Widget colon() => Container(
      width: dot,
      height: dot,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: _tone(next.snoozed),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        face(parts.first),
        SizedBox(
          width: h * .26,
          height: h,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              colon(),
              SizedBox(height: dot * 1.7),
              colon(),
            ],
          ),
        ),
        face(parts.last),
        if (suffix.isNotEmpty) ...[
          SizedBox(width: h * .08),
          framed(
            Container(
              width: h * .46,
              height: h * .46,
              alignment: Alignment.center,
              padding: EdgeInsets.all(h * .05),
              decoration: BoxDecoration(
                color: board,
                borderRadius: BorderRadius.circular(h * .07),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(suffix, style: _digits(h * .17, t.text)),
              ),
            ),
            h * .07,
          ),
        ],
      ],
    );
  }

  // ── Week ─────────────────────────────────────────────────────────────

  List<Widget> _week(BuildContext context) {
    final next = this.next;
    // Half a section has room for four days that can still be read.
    final days = alarmDays(
      alarms,
      now,
      days: narrow ? 4 : 7,
      leftOut: sampling
          ? (_, _) => false
          : (id, at) => source?.leftOut(id, at) ?? false,
    );
    final undo = _undo(context);
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, rings) in days.indexed) ...[
            if (i > 0) const SizedBox(width: 5),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      shortWeekdayName(
                        DateTime(now.year, now.month, now.day + i),
                      ),
                      maxLines: 1,
                      style: _second.copyWith(
                        fontSize: m.state * .94,
                        fontWeight: FontWeight.w600,
                        color: i == 0 ? _word : t.muted,
                      ),
                    ),
                  ),
                  SizedBox(height: z.gap * .5),
                  if (rings.isEmpty)
                    SizedBox(
                      height: z.chip,
                      child: Center(
                        child: Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: t.muted.withValues(alpha: .6),
                          ),
                        ),
                      ),
                    ),
                  for (final (j, ring) in rings.take(_weekChips).indexed) ...[
                    if (j > 0) const SizedBox(height: 5),
                    _chip(
                      context,
                      ring.at,
                      skipped: ring.skipped,
                      lit: next != null && !next.snoozed && ring.at == next.at,
                    ),
                  ],
                  if (rings.length > _weekChips)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        '+${rings.length - _weekChips}',
                        textAlign: TextAlign.center,
                        style: _second,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
      SizedBox(height: z.gap * 1.5),
      _rule(),
      SizedBox(height: z.gap * 1.5),
      if (next == null)
        ..._noneSet(context)
      else ...[
        // A skipped ring takes the place of the next one until it is past.
        if (undo == null || next.snoozed)
          _act(
            context,
            next,
            _names(l10n(context), next.alarms),
            _dayAndWait(context, next),
          ),
        if (undo != null)
          _plusInside && !next.snoozed
              ? Row(
                  children: [
                    Expanded(child: undo),
                    SizedBox(width: z.gap),
                    _plus(l10n(context)),
                  ],
                )
              : undo,
      ],
    ];
  }

  Widget _chip(
    BuildContext context,
    DateTime at, {
    required bool skipped,
    required bool lit,
  }) {
    final (digits, suffix) = alarmTimeParts(context, at.hour, at.minute);
    final color = skipped
        ? t.muted
        : lit
        ? _on(t.primary)
        : _word;
    final radius = z.chip * .24;
    TextStyle style(double size, FontWeight weight) =>
        _digits(size, color, weight: weight).copyWith(
          decoration: skipped ? TextDecoration.lineThrough : null,
          decorationColor: color,
          shadows: lit ? const [] : null,
        );
    final face = Container(
      height: z.chip,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: skipped
          ? null
          : BoxDecoration(
              color: lit ? t.primary : _soft(t.primary),
              borderRadius: BorderRadius.circular(radius),
            ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          children: [
            Text(digits, style: style(m.name * .97, FontWeight.w600)),
            if (suffix.isNotEmpty)
              Text(suffix, style: style(m.name * .72, FontWeight.w500)),
          ],
        ),
      ),
    );
    return skipped
        ? CustomPaint(
            painter: _DashedPainter(color: t.muted, radius: radius),
            child: face,
          )
        : face;
  }

  // ── Compact ──────────────────────────────────────────────────────────

  /// The next alarm on one row of the grid, as a Tile is: its time over
  /// its day and its name, and on a card with the room how long until it
  /// rings.
  Widget _compact(BuildContext context) {
    final l = l10n(context);
    final next = this.next;
    final wait = next == null ? null : _wait(l, next.at);
    final names = next == null
        ? ''
        : {
            for (final a in next.alarms)
              if (a.label.isNotEmpty) a.label,
          }.join(', ');
    final (first, second) = next == null
        ? (alarms.isEmpty ? l.alarmsNone : l.alarmsNoneSet, null)
        : next.snoozed
        ? (_names(l, next.alarms), _snoozedText(context, l, next.at))
        : (
            _clock(context, next.at),
            [
              alarmDayText(context, next.at, now),
              if (names.isNotEmpty) names,
            ].join(' · '),
          );
    final Widget? end = next == null
        ? alarms.isEmpty && manage
              // One row has no room for the wheel: the Alarms view has it.
              ? narrow
                    ? _button(
                        icon: 'mdi:plus',
                        label: l.alarmsSetAnAlarm,
                        onTap: () => source?.open(),
                      )
                    : _pill(
                        icon: 'mdi:plus',
                        label: l.alarmsSetAnAlarm,
                        onTap: () => source?.open(),
                      )
              : null
        : next.snoozed
        ? _stop(l)
        : narrow || wait == null
        ? null
        : _badge(wait, false);
    // Two lines of a large Text scale are made to fit the row.
    final fit = math.min(1.0, m.rowHeight * .88 / ((m.name + m.state) * 1.3));
    return InkWell(
      onTap: _open(),
      child: Padding(
        // The disc keeps the card's inset, as a tile's, and the words at
        // the other end the room words keep.
        padding: EdgeInsetsDirectional.only(
          start: m.inset,
          end: end == null ? m.pad : m.inset,
        ),
        child: Row(
          children: [
            _disc(
              snoozed: next?.snoozed ?? false,
              icon: next == null ? 'mdi:alarm-off' : null,
            ),
            SizedBox(width: m.inset),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _text(first, _name.apply(fontSizeFactor: fit)),
                  if (second != null)
                    _text(second, _second.apply(fontSizeFactor: fit)),
                ],
              ),
            ),
            if (end != null) ...[SizedBox(width: z.gap), end],
          ],
        ),
      ),
    );
  }

  // ── A new alarm ──────────────────────────────────────────────────────

  /// The time the wheel or the keypad stands at, or null while the digits
  /// typed make none.
  (int, int)? _composed(bool h24) {
    if (!alarmKeypad(card.config)) return (state._hour, state._minute);
    if (state._digits.isEmpty) return null;
    final value = int.parse(state._digits);
    final h = value ~/ 100, min = value % 100;
    if (min > 59) return null;
    if (h24) return h > 23 ? null : (h, min);
    if (h < 1 || h > 12) return null;
    return (h % 12 + (state._pm ? 12 : 0), min);
  }

  Widget _composer(BuildContext context) {
    final l = l10n(context);
    final h24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final ctl = t.controls;
    // A hand needs no more on a wide card.
    final wide = math.min(inner, z.key * 9.5);
    final pad = narrow ? z.pad * .6 : z.pad * .85;
    // A drawn box's own line takes from the room as well.
    final rim = t.sketch && ctl.rim != null ? ctl.rimWidth : 0.0;
    final room = wide - 2 * pad - 2 * rim;
    final time = _composed(h24);
    final days = state._days;
    final draft = time == null
        ? null
        : Alarm(
            id: '',
            hour: time.$1,
            minute: time.$2,
            days: days,
            date: days.isEmpty ? onceDate(time.$1, time.$2, now) : null,
          );
    final at = draft == null ? null : nextRing(draft, now);
    final rings = at == null ? '' : l.alarmsRingsIn(_span(l, at, now));
    final words = days.isEmpty
        ? l.alarmsOnce
        : alarmWhenText(
            context,
            Alarm(id: '', hour: 0, minute: 0, days: days),
            now,
          );
    final set = _pill(
      icon: 'mdi:check',
      label: l.commonSet,
      fill: t.primary,
      color: _on(t.primary),
      height: z.pill + 4,
      minWidth: narrow ? null : 120 * m.rowHeight / 56,
      onTap: time == null
          ? null
          : () => unawaited(state._set(context, time.$1, time.$2)),
    );
    // The header's cross closes this. Without one it has its own.
    final close = title.isEmpty
        ? _button(
            icon: 'mdi:close',
            label: l.commonCancel,
            onTap: state._compose,
            size: z.pill + 4,
          )
        : null;
    return Center(
      child: Container(
        width: wide,
        padding: EdgeInsets.all(pad),
        decoration: BoxDecoration(
          color: t.primary.withValues(alpha: t.dark ? .08 : .05),
          borderRadius: BorderRadius.circular(m.radius * .6),
          border: rim > 0 ? Border.all(color: ctl.rim!, width: rim) : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (alarmKeypad(card.config))
              ..._keypad(context, h24)
            else
              _wheel(context, room),
            SizedBox(height: z.gap * 1.5),
            Row(
              children: [
                Text(l.alarmsRepeat, maxLines: 1, style: _name),
                SizedBox(width: z.gap),
                Expanded(child: _text(words, _second, align: TextAlign.end)),
              ],
            ),
            SizedBox(height: z.gap),
            _dayDiscs(room),
            SizedBox(height: z.gap * 1.5),
            if (narrow) ...[
              if (rings.isNotEmpty) ...[
                _text(rings, _second, align: TextAlign.center),
                SizedBox(height: z.gap),
              ],
              if (close == null)
                set
              else
                Row(
                  children: [
                    close,
                    SizedBox(width: z.gap),
                    Expanded(child: set),
                  ],
                ),
            ] else
              Row(
                children: [
                  Expanded(child: _text(rings, _second)),
                  SizedBox(width: z.gap),
                  if (close != null) ...[close, SizedBox(width: z.gap)],
                  set,
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// The Alarms view's wheel in the card's colors.
  Widget _wheel(BuildContext context, double room) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          surfaceContainerHighest: _soft(t.primary),
          onSurface: t.text,
        ),
      ),
      child: Center(
        child: AlarmWheel(
          hour: state._hour,
          minute: state._minute,
          compact: true,
          room: Size(room, z.wheel),
          onChanged: (h, min) => state._picked(h, min),
        ),
      ),
    );
  }

  /// The repeat days, a line of seven or two where the card is narrow.
  Widget _dayDiscs(double room) {
    final gap = z.gap * .5;
    final line = (room - 6 * gap) / 7;
    final size = line >= 28
        ? math.min(line, 40 * m.rowHeight / 56)
        : math.min((room - 3 * gap) / 4, 40.0);
    return Wrap(
      alignment: line >= 28 ? WrapAlignment.spaceBetween : WrapAlignment.center,
      spacing: line >= 28 ? 0 : gap,
      runSpacing: gap,
      children: [
        for (final day in _weekDays)
          () {
            final on = state._days.contains(day);
            return Semantics(
              button: true,
              selected: on,
              label: weekdayName(_dayOfWeek(day)),
              child: InkResponse(
                radius: size / 2,
                onTap: scope.tapped(() => state._toggleDay(day)),
                child: Container(
                  width: size,
                  height: size,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: on ? t.primary : null,
                    border: on ? null : Border.all(color: t.muted, width: 1.5),
                  ),
                  child: ExcludeSemantics(
                    child: Text(
                      narrowWeekdayName(_dayOfWeek(day)),
                      style: TextStyle(
                        fontFamily: t.fontFamily,
                        fontSize: size * .35,
                        fontWeight: FontWeight.w600,
                        color: on ? _on(t.primary) : t.text,
                        shadows: on ? const [] : null,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }(),
      ],
    );
  }

  /// The time typed on keys. Digits come in from the right, as on a
  /// microwave: 6, 4, 5 is 6:45. What is not typed yet stays faint.
  List<Widget> _keypad(BuildContext context, bool h24) {
    final l = l10n(context);
    final ctl = t.controls;
    final typed = 4 - state._digits.length;
    final d = state._digits.padLeft(4, '0');
    final big = _digits(m.big * .95, t.text);
    final faint = big.copyWith(color: t.muted.withValues(alpha: .55));
    TextSpan digit(int i) =>
        TextSpan(text: d[i], style: i < typed ? faint : big);
    Widget key(String k, {String? icon, String? label}) {
      final keyShape = ctl.shape(Size(z.key * 2, z.key));
      return Expanded(
        child: Padding(
          padding: EdgeInsets.all(z.gap * .35),
          child: Semantics(
            button: true,
            label: label ?? k,
            child: SizedBox(
              height: z.key,
              child: Material(
                color: ctl.fill,
                shape: keyShape,
                child: InkWell(
                  customBorder: keyShape,
                  onTap: scope.tapped(
                    () => state._type(icon == null ? k : null),
                  ),
                  child: ExcludeSemantics(
                    child: Center(
                      child: icon != null
                          ? _icon(icon, z.key * .46, ctl.icon)
                          : Text(k, style: _digits(z.key * .42, ctl.icon)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return [
      Row(
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text.rich(
                TextSpan(
                  children: [
                    digit(0),
                    digit(1),
                    TextSpan(text: ':', style: typed > 1 ? faint : big),
                    digit(2),
                    digit(3),
                  ],
                ),
                maxLines: 1,
              ),
            ),
          ),
          if (!h24) ...[SizedBox(width: z.gap), _halves()],
        ],
      ),
      SizedBox(height: z.gap),
      for (final keys in const [
        ['1', '2', '3'],
        ['4', '5', '6'],
        ['7', '8', '9'],
      ])
        Row(children: [for (final k in keys) key(k)]),
      Row(
        children: [
          key('', icon: 'mdi:backspace-outline', label: l.commonDelete),
          key('0'),
          key('00'),
        ],
      ),
    ];
  }

  /// AM and PM side by side.
  Widget _halves() {
    final ctl = t.controls;
    final h = z.pill;
    final amPm = DateFormat('a');
    Widget half(bool pm) {
      final on = state._pm == pm;
      final size = Size(h * (narrow ? 1.05 : 1.4), h);
      final shape = RoundedRectangleBorder(borderRadius: ctl.corners(size));
      return Semantics(
        button: true,
        selected: on,
        child: SizedBox.fromSize(
          size: size,
          child: Material(
            color: on ? _soft(t.primary) : Colors.transparent,
            shape: shape,
            child: InkWell(
              customBorder: shape,
              onTap: scope.tapped(() => state._half(pm)),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    amPm.format(DateTime(2000, 1, 1, pm ? 21 : 9)),
                    style: _name.copyWith(color: on ? _word : t.muted),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: ctl.fill,
      shape: ctl.shape(Size(h * 2, h + 6)),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [half(false), half(true)],
        ),
      ),
    );
  }
}

/// A dashed outline, for a ring that was skipped.
class _DashedPainter extends CustomPainter {
  const _DashedPainter({required this.color, required this.radius});

  static final _cache = <(Size, double), Path>{};

  final Color color;
  final double radius;

  static Path _pathFor(Size size, double radius) {
    final key = (size, radius);
    if (_cache[key] case final cached?) return cached;
    final base = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(.7),
          Radius.circular(radius),
        ),
      );
    final out = Path();
    for (final metric in base.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 7) {
        out.addPath(
          metric.extractPath(at, math.min(at + 4, metric.length)),
          Offset.zero,
        );
      }
    }
    if (_cache.length > 64) _cache.clear();
    return _cache[key] = out;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawPath(_pathFor(size, radius), paint);
  }

  @override
  bool shouldRepaint(_DashedPainter old) =>
      old.color != color || old.radius != radius;
}
