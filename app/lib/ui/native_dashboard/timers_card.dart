import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../l10n/generated/ui_strings.dart';
import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/dashboard_timers.dart';
import '../../managers/voice_timers/voice_timer_manager.dart';
import '../clock_faces.dart' show FlipCard;
import '../mdi_icon.dart';
import '../toast.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart' show measuredCardHeights;
import 'dashboard_theme.dart';
import 'scrolling_cards.dart';
import 'template_cards.dart' show reportCardHeight;

/// The quick timers a Timers card offers until it sets its own, in
/// minutes.
const defaultQuickTimers = [1, 5, 10, 15];

/// The lengths a Timers card's Quick timers setting offers, in minutes.
const quickTimerChoices = [1, 2, 3, 5, 10, 15, 20, 30, 45, 60, 90, 120];

/// The longest timer the card starts: a second short of a day.
const _maxSeconds = 86399;

/// A Timers card's quick timers, in minutes: its `quick_timers`, else
/// [defaultQuickTimers]. `false` offers none.
List<int> quickTimersOf(DashboardCard card) {
  final own = card.config['quick_timers'];
  if (own == false) return const [];
  if (own is! List) return defaultQuickTimers;
  return [
    for (final v in own)
      if (v is num && v >= 1 && v <= 1439) v.toInt(),
  ];
}

/// A quick timer's label: minutes, or whole hours.
String quickTimerLabel(UiStrings l, int minutes) =>
    minutes >= 60 && minutes % 60 == 0
    ? l.nativeDashboardsTimerHours('${minutes ~/ 60}')
    : l.nativeDashboardsTimerMinutes('$minutes');

/// The title written over a Timers or a Time Alarm card. Blank leaves the
/// header out.
String cardTitleOf(Map<String, dynamic> card) =>
    '${card['title'] ?? ''}'.trim();

/// How a Timers card draws each timer: a bar under its time, its row or
/// tile filling with what is left, a dial of ticks, or flip cards.
const timersStyles = ['bar', 'fill', 'ring', 'flip'];

/// A Timers card's `style`, bar until set.
String timersStyleOf(Map<String, dynamic> card) {
  final style = card['style'];
  return timersStyles.contains(style) ? style as String : 'bar';
}

/// Whether a Timers card draws its timers as tiles side by side
/// (`layout: vertical`) rather than one row each.
bool timersVertical(Map<String, dynamic> card) => card['layout'] == 'vertical';

/// Whether a Timers card's new timer is typed on a keypad
/// (`timer_input: keypad`) rather than set with buttons.
bool timersKeypad(Map<String, dynamic> card) => card['timer_input'] == 'keypad';

/// A Timers card's measures, which it draws by and the layout guesses its
/// height with until it has drawn.
class TimersSizes {
  const TimersSizes(this.m);

  final DashboardMetrics m;

  double get pad => m.pad;
  double get header => m.disc;
  double get badge => m.disc;
  double get row => m.rowHeight;
  double get button => (m.featureHeight * .82).roundToDouble();
  double get chip => (m.featureHeight * .72).roundToDouble();
  double get key => (m.featureHeight * 1.08).roundToDouble();
  double get gap => m.gap;
  double get time => m.title * 1.2;
  double get bigTime => m.big * .82;

  /// The narrowest a tile of [style] gets before the tiles take fewer
  /// columns.
  double tile(String style) => (style == 'flip' ? 230 : 150) * m.rowHeight / 56;

  /// The header, for a card with a title, and the quick timers, as the card
  /// stands with no timer.
  double estimate(DashboardCard card) =>
      2 * pad +
      (cardTitleOf(card.config).isEmpty ? 0 : header + gap) +
      (quickTimersOf(card).isEmpty ? m.name * 1.4 : chip);
}

/// The height a Timers card takes: what it measured once drawn, and a
/// guess until then. It grows and shrinks with the timers it lists.
double timersCardHeight(DashboardCard card, double width, DashboardMetrics m) =>
    measuredCardHeights.of(card, width) ?? TimersSizes(m).estimate(card);

/// The kiosk's timers on a native dashboard, for a kiosk whose timers are
/// heard rather than shown (Show timers as Audio only) or any dashboard
/// that keeps them in sight. Each timer shows what it has left as a bar, a
/// fill, a dial or flip cards, in rows or tiles, with Pause or Resume, a
/// minute more and Cancel, and a finished one with Dismiss. Quick timers
/// start one with a tap, and the plus opens a timer of any length on the
/// card itself. A Kiosk Satellite card, not one of Home Assistant's.
class TimersCard extends StatefulWidget {
  const TimersCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<TimersCard> createState() => _TimersCardState();
}

class _TimersCardState extends State<TimersCard>
    with SingleTickerProviderStateMixin, ViewportSightMixin {
  static final _timerTextWidths =
      <(String, TextStyle, TextDirection, TextScaler), double>{};

  DashboardTimers? get _timers => widget.scope.manager.timers;
  Listenable? _watched;
  Timer? _tick;

  /// The new timer being set on the card, null while it is closed: its
  /// length with buttons, or the digits typed on the keypad.
  int? _seconds;
  String _digits = '';

  /// The glow of a timer that finished.
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    _watch();
  }

  @override
  void onSightChanged() {
    _follow();
    if (cardInSight &&
        (_timers?.running.value.any((x) => x.active) ?? false)) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _watched?.removeListener(_changed);
    _tick?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  void _watch() {
    final t = _timers;
    _watched = t == null ? null : Listenable.merge([t.running, t.finished]);
    _watched?.addListener(_changed);
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _follow();
  }

  /// A redraw each second while a timer runs and the card shows, and the
  /// glow while one rings.
  void _follow() {
    final t = _timers;
    final running =
        cardInSight && (t?.running.value.any((x) => x.active) ?? false);
    if (running && _tick == null) {
      final now = DateTime.now();
      _tick = Timer(Duration(milliseconds: 1000 - now.millisecond + 5), () {
        _tick = null;
        if (!mounted) return;
        setState(() {});
        _follow();
      });
    } else if (!running) {
      _tick?.cancel();
      _tick = null;
    }
    final ringing = cardInSight && (t?.finished.value.isNotEmpty ?? false);
    if (ringing && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!ringing && _pulse.isAnimating) {
      _pulse.stop();
    }
  }

  /// The ringing ones first, then the running ones by when they end and
  /// the paused ones last, as the Timers view lists them.
  List<VoiceTimer> _ordered(DashboardTimers t, DateTime now) {
    final finished = t.finished.value;
    final running = [
      for (final x in t.running.value)
        if (!finished.any((f) => f.id == x.id)) x,
    ]..sort((a, b) => a.endsAt(now).compareTo(b.endsAt(now)));
    return [...finished, ...running];
  }

  /// Two timers to judge a style by while the card is edited and none
  /// runs: one running and one paused. Their buttons do nothing.
  List<VoiceTimer> _samples(UiStrings l, DateTime now) => [
    VoiceTimer(
      id: '$_sample:1',
      name: l.voiceTimerDefaultName,
      totalSeconds: 444,
      startedAt: now.millisecondsSinceEpoch,
      active: true,
      duration: 600,
    ),
    VoiceTimer(
      id: '$_sample:2',
      name: l.voiceTimerDefaultName,
      totalSeconds: 1335,
      startedAt: now.millisecondsSinceEpoch,
      active: false,
      duration: 1800,
    ),
  ];

  static const _sample = 'sample';

  void _control(VoiceTimer timer, String action) {
    if (timer.id.startsWith('$_sample:')) return;
    _timers?.control(timer.id, action);
  }

  void _setRemaining(VoiceTimer timer, int seconds) {
    if (timer.id.startsWith('$_sample:')) return;
    _timers?.setRemaining(timer.id, seconds);
  }

  Future<void> _start(int seconds) async {
    final t = _timers;
    if (t == null || seconds <= 0) return;
    final error = await t.start(math.min(seconds, _maxSeconds));
    if (error != null && mounted) {
      showToast(
        context,
        source: 'timers',
        title: l10n(context).voiceTimerStartFailed,
        kind: ToastKind.error,
      );
    }
  }

  /// The keypad's digits as hours, minutes and seconds, each up to 99 as
  /// typed, so 90 seconds stays 90 until it starts.
  static (int, int, int) _typed(String digits) {
    final d = digits.padLeft(6, '0');
    return (
      int.parse(d.substring(0, 2)),
      int.parse(d.substring(2, 4)),
      int.parse(d.substring(4, 6)),
    );
  }

  int get _composed {
    if (!timersKeypad(widget.card.config)) return _seconds ?? 0;
    final (h, m, s) = _typed(_digits);
    return math.min(h * 3600 + m * 60 + s, _maxSeconds);
  }

  void _openComposer() => setState(() {
    _seconds = _seconds == null ? 300 : null;
    _digits = '';
  });

  void _startComposed() {
    final seconds = _composed;
    if (seconds <= 0) return;
    setState(() {
      _seconds = null;
      _digits = '';
    });
    unawaited(_start(seconds));
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, t = scope.theme, m = scope.metrics;
    final z = TimersSizes(m);
    final l = l10n(context);
    final config = widget.card.config;
    final style = timersStyleOf(config);
    final vertical = timersVertical(config);
    final timers = _timers;
    final now = DateTime.now();
    final editing = scope.preview || scope.manager.editor.value != null;
    var list = timers == null || !timers.enabled
        ? const <VoiceTimer>[]
        : _ordered(timers, now);
    if (list.isEmpty && editing) list = _samples(l, now);
    final canStart = timers != null && timers.enabled && timers.canStart;
    final composing = canStart && _seconds != null;
    final quick = canStart ? quickTimersOf(widget.card) : const <int>[];
    final title = cardTitleOf(config);
    final ctl = t.controls;
    final red = t.namedColor('red') ?? const Color(0xFFE5484D);
    final amber = t.namedColor('amber') ?? const Color(0xFFFFB300);
    final text = TextStyle(fontFamily: t.fontFamily, color: t.text);
    final tabular = text.copyWith(
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
      height: 1.1,
    );

    final pillText = text.copyWith(
      fontSize: m.name,
      fontWeight: FontWeight.w600,
    );

    Widget icon(String name, double size, Color color) => MdiIcon(
      name: name,
      size: size,
      color: color,
      fallback: Icons.circle_outlined,
    );

    /// A round button in the skin's controls, or a bare one over a fill.
    /// A [wide] one is as wide as its row gives it.
    Widget button({
      required Widget child,
      required String label,
      required VoidCallback? onTap,
      Color? fill,
      double? size,
      bool bare = false,
      bool wide = false,
    }) {
      final d = size ?? z.button;
      final shape = bare
          ? const StadiumBorder()
          : ctl.shape(wide ? Size(d * 2, d) : Size.square(d));
      return Semantics(
        button: true,
        label: label,
        child: SizedBox(
          width: wide ? null : d,
          height: d,
          child: LiftedControl(
            theme: t,
            on: ctl.lifted && !bare,
            corners: ctl.corners(wide ? Size(d * 2, d) : Size.square(d)),
            child: Material(
              color: bare ? Colors.transparent : fill ?? ctl.fill,
              shape: shape,
              child: InkWell(
                customBorder: shape,
                onTap: onTap == null ? null : scope.tapped(onTap),
                // The label says it: the glyph or "+1" adds nothing.
                child: ExcludeSemantics(child: Center(child: child)),
              ),
            ),
          ),
        ),
      );
    }

    /// A wide button: Start, Clear, Dismiss.
    Widget pill({
      required String label,
      required VoidCallback? onTap,
      required Color fill,
      required Color color,
      String? glyph,
      double? height,
    }) {
      final h = height ?? z.button;
      final shape = ctl.shape(Size(h * 3, h));
      final ink = onTap == null
          ? color.withValues(alpha: color.a * .55)
          : color;
      return Semantics(
        button: true,
        enabled: onTap != null,
        child: SizedBox(
          height: h,
          child: LiftedControl(
            theme: t,
            corners: ctl.corners(Size(h * 3, h)),
            child: Material(
              // Fainter than it was: a skin's fill may be see-through.
              color: onTap == null ? fill.withValues(alpha: fill.a * .4) : fill,
              shape: shape,
              child: InkWell(
                customBorder: shape,
                onTap: onTap == null ? null : scope.tapped(onTap),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: h * .42),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (glyph != null) ...[
                        icon(glyph, h * .5, ink),
                        SizedBox(width: h * .14),
                      ],
                      // Smaller rather than cut on a narrow card.
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            label,
                            maxLines: 1,
                            style: pillText.copyWith(color: ink),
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
      );
    }

    Color on(Color fill) =>
        ThemeData.estimateBrightnessForColor(fill) == Brightness.dark
        ? Colors.white
        : const Color(0xFF1B1B1F);

    // What each timer shows.
    ({
      Color tone,
      bool finished,
      bool paused,
      int left,
      double share,
      String detail,
      String glyph,
      String time,
    })
    look(VoiceTimer timer) {
      final finished = timer.finished;
      final paused = !finished && !timer.active;
      final left = timer.remaining(now);
      final name = timer.name.trim().isEmpty
          ? l.voiceTimerDefaultName
          : timer.name.trim();
      return (
        tone: finished
            ? red
            : paused
            ? amber
            : t.primary,
        finished: finished,
        paused: paused,
        left: left,
        share: finished ? 1 : timer.progress(now),
        detail: [
          name,
          if (paused) l.voiceTimerPaused,
          if (timer.shared && timer.origin.isNotEmpty) timer.origin,
        ].join(' · '),
        glyph: finished
            ? 'mdi:bell-ring'
            : paused
            ? 'mdi:pause'
            : 'mdi:timer-sand',
        time: finished ? l.voiceTimerTimesUp : voiceTimerTime(left),
      );
    }

    /// +1, Pause or Resume and Cancel, or Dismiss once it rang. [wide]
    /// Dismiss takes the row's width and [share] has the others share it.
    List<Widget> controls(
      VoiceTimer timer, {
      bool bare = false,
      bool wide = false,
      bool share = false,
    }) {
      final x = look(timer);
      if (x.finished) {
        final dismiss = pill(
          label: l.voiceTimerDismiss,
          glyph: 'mdi:check',
          onTap: () => _control(timer, 'dismiss'),
          fill: red,
          color: Colors.white,
        );
        return [wide || share ? Expanded(child: dismiss) : dismiss];
      }
      Widget part(Widget child) => share ? Expanded(child: child) : child;
      final editable =
          timer.id.startsWith('$_sample:') || timers!.canEdit(timer);
      final space = SizedBox(width: z.gap * .5);
      return [
        if (editable && timer.active) ...[
          part(
            button(
              label: '+${l.nativeDashboardsTimerMinutes('1')}',
              onTap: () => _setRemaining(timer, x.left + 60),
              bare: bare,
              wide: share,
              child: Text(
                '+1',
                style: text.copyWith(
                  fontSize: z.button * .36,
                  fontWeight: FontWeight.w700,
                  color: ctl.icon,
                ),
              ),
            ),
          ),
          space,
        ],
        part(
          button(
            label: timer.active ? l.voiceTimerPause : l.voiceTimerResume,
            onTap: () => _control(timer, timer.active ? 'pause' : 'resume'),
            bare: bare,
            wide: share,
            fill: timer.active
                ? null
                : amber.withValues(alpha: t.dark ? .28 : .22),
            child: icon(
              timer.active ? 'mdi:pause' : 'mdi:play',
              z.button * .5,
              ctl.icon,
            ),
          ),
        ),
        space,
        part(
          button(
            label: l.voiceTimerCancel,
            onTap: () => _control(timer, 'cancel'),
            bare: bare,
            wide: share,
            child: icon('mdi:close', z.button * .48, ctl.icon),
          ),
        ),
      ];
    }

    /// The state's glyph on a soft square of its color, or a solid disc.
    Widget badge(Color tone, String glyph, {bool solid = false, double? size}) {
      final d = size ?? z.badge;
      return Container(
        width: d,
        height: d,
        decoration: solid
            ? BoxDecoration(color: tone, shape: BoxShape.circle)
            : BoxDecoration(
                color: tone.withValues(alpha: t.dark ? .2 : .14),
                borderRadius: ctl.corners(Size.square(d)),
              ),
        alignment: Alignment.center,
        child: icon(glyph, d * .54, solid ? on(tone) : tone),
      );
    }

    /// A ringing timer glows in its color, here behind its row or tile.
    Widget glowing(bool finished, Widget child, {double? radius}) {
      if (!finished) return child;
      return RepaintBoundary(
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, child) => DecoratedBox(
            decoration: BoxDecoration(
              color: red.withValues(alpha: .08 + .1 * _pulse.value),
              borderRadius: BorderRadius.circular(radius ?? m.radius * .55),
            ),
            child: child,
          ),
          child: child,
        ),
      );
    }

    Widget bar(VoiceTimer timer, double thickness) {
      final x = look(timer);
      return RepaintBoundary(
        child: SizedBox(
          height: thickness * 1.8,
          child: x.finished
              ? AnimatedBuilder(
                  animation: _pulse,
                  builder: (context, _) => CustomPaint(
                    painter: _BarPainter(
                      share: 1,
                      color: x.tone,
                      track: ctl.track,
                      thickness: thickness,
                      glow: _pulse.value,
                    ),
                  ),
                )
              : CustomPaint(
                  painter: _BarPainter(
                    share: x.share,
                    color: x.tone,
                    track: ctl.track,
                    thickness: thickness,
                    striped: x.paused,
                  ),
                ),
        ),
      );
    }

    Widget dial(VoiceTimer timer, double size, {Widget? child}) {
      final x = look(timer);
      final ticks = size > z.row * 1.5 ? 60 : 36;
      CustomPaint paint(double glow) => CustomPaint(
        size: Size.square(size),
        painter: TickDialPainter(
          share: x.share,
          color: x.tone,
          track: x.tone.withValues(alpha: t.dark ? .2 : .16),
          ticks: ticks,
          glow: glow,
        ),
        child: SizedBox.square(
          dimension: size,
          child: Center(child: child),
        ),
      );
      return RepaintBoundary(
        child: x.finished
            ? AnimatedBuilder(
                animation: _pulse,
                builder: (context, _) => paint(_pulse.value),
              )
            : paint(0),
      );
    }

    /// The time left on flip cards: minutes and seconds, with the hours
    /// for a timer of an hour or more.
    Widget flips(VoiceTimer timer, double height) {
      final x = look(timer);
      final left = x.finished ? 0 : x.left;
      String two(int v) => v.toString().padLeft(2, '0');
      final hours = left >= 3600 || timer.duration >= 3600;
      final pairs = [
        if (hours) two(left ~/ 3600),
        two((left % 3600) ~/ 60),
        two(left % 60),
      ];
      final digit = x.finished
          ? red
          : x.paused
          ? t.text.withValues(alpha: .45)
          : t.text;
      final card = t.dark
          ? Color.alphaBlend(Colors.white.withValues(alpha: .07), ctl.fill)
          : Color.alphaBlend(Colors.black.withValues(alpha: .04), ctl.fill);
      final hinge = Colors.black.withValues(alpha: t.dark ? .45 : .14);
      final dot = height * .085;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, pair) in pairs.indexed) ...[
            if (i > 0)
              SizedBox(
                width: height * .26,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final gap in [0.0, dot * 1.6]) ...[
                      SizedBox(height: gap),
                      Container(
                        width: dot,
                        height: dot,
                        decoration: BoxDecoration(
                          color: x.tone,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            RepaintBoundary(
              child: FlipCard(
                value: pair,
                width: height * 1.12,
                height: height,
                fontSize: height * .64,
                digitColor: digit,
                cardColor: card,
                backdropColor: hinge,
                fontFamily: t.fontFamily,
                weight: FontWeight.w600,
              ),
            ),
          ],
        ],
      );
    }

    Widget detailText(String detail, {TextAlign? align, bool strong = false}) =>
        Text(
          detail,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: align,
          style: strong
              ? text.copyWith(fontSize: m.name, fontWeight: FontWeight.w600)
              : scope.secondaryText,
        );

    Widget timeText(String time, Color color, double size) => Text(
      time,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.fade,
      style: tabular.copyWith(fontSize: size, color: color),
    );

    // A tile's time, smaller rather than cut where Time's up does not fit.
    Widget bigTime(String time, Color color, {bool start = false}) => SizedBox(
      height: z.bigTime * 1.15,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: start ? AlignmentDirectional.centerStart : Alignment.center,
        child: timeText(time, color, z.bigTime),
      ),
    );

    /// The ground of a timer in a tint of its color, which glows once it
    /// rang.
    Widget tinted(VoiceTimer timer, Widget child, {double? pad}) {
      final x = look(timer);
      final radius = m.radius * .6;
      return glowing(
        x.finished,
        Container(
          padding: EdgeInsets.all(pad ?? z.pad),
          decoration: x.finished
              ? null
              : BoxDecoration(
                  color: x.tone.withValues(alpha: t.dark ? .07 : .05),
                  borderRadius: BorderRadius.circular(radius),
                ),
          child: child,
        ),
        radius: radius,
      );
    }

    /// A row that fills with its color as far as the time left reaches,
    /// with a bright edge where it ends.
    Widget filled(VoiceTimer timer, Widget child, {double? height}) {
      final x = look(timer);
      final fill = DecoratedBox(
        decoration: BoxDecoration(
          color: x.tone.withValues(alpha: t.dark ? .24 : .2),
          border: x.share < 1
              ? Border(right: BorderSide(color: x.tone, width: 2))
              : null,
        ),
      );
      return ClipRRect(
        borderRadius: BorderRadius.circular(
          math.min((height ?? double.infinity) / 2, m.radius * .6),
        ),
        child: SizedBox(
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: x.tone.withValues(alpha: t.dark ? .12 : .08),
                ),
              ),
              Positioned.fill(
                child: x.finished
                    ? RepaintBoundary(
                        child: AnimatedBuilder(
                          animation: _pulse,
                          builder: (context, _) => ColoredBox(
                            color: x.tone.withValues(
                              alpha:
                                  (t.dark ? .24 : .2) *
                                  (.55 + .45 * _pulse.value),
                            ),
                          ),
                        ),
                      )
                    : FractionallySizedBox(
                        alignment: AlignmentDirectional.centerStart,
                        widthFactor: x.share,
                        child: fill,
                      ),
              ),
              child,
            ],
          ),
        ),
      );
    }

    // One row a timer.
    Widget row(VoiceTimer timer) {
      final x = look(timer);
      final timeColor = x.finished ? red : t.text;
      switch (style) {
        case 'fill':
          final h = z.row * 1.04;
          return filled(
            timer,
            height: h,
            Padding(
              padding: EdgeInsetsDirectional.only(
                start: (h - z.badge) / 2,
                end: z.gap * .5,
              ),
              child: Row(
                children: [
                  badge(x.tone, x.glyph, solid: true),
                  SizedBox(width: z.gap * 1.2),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        timeText(x.time, timeColor, z.time),
                        detailText(x.detail),
                      ],
                    ),
                  ),
                  ...controls(timer, bare: true),
                ],
              ),
            ),
          );
        case 'ring':
          return glowing(
            x.finished,
            SizedBox(
              height: z.row * 1.1,
              child: Row(
                children: [
                  dial(
                    timer,
                    z.row * 1.04,
                    child: icon(x.glyph, z.row * .34, x.tone),
                  ),
                  SizedBox(width: z.gap * 1.2),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        timeText(x.time, timeColor, z.time),
                        detailText(x.detail),
                      ],
                    ),
                  ),
                  ...controls(timer),
                ],
              ),
            ),
          );
        case 'flip':
          return glowing(
            x.finished,
            SizedBox(
              height: z.row * 1.08,
              child: Row(
                children: [
                  badge(x.tone, x.glyph),
                  SizedBox(width: z.gap),
                  Expanded(flex: 2, child: detailText(x.detail, strong: true)),
                  SizedBox(width: z.gap),
                  Flexible(
                    flex: 3,
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: flips(timer, z.row * .8),
                      ),
                    ),
                  ),
                  SizedBox(width: z.gap),
                  ...controls(timer),
                ],
              ),
            ),
          );
        default:
          // The time over a bar, and the state's glyph before them.
          return glowing(
            x.finished,
            SizedBox(
              height: z.row,
              child: Row(
                children: [
                  badge(x.tone, x.glyph),
                  SizedBox(width: z.gap * 1.2),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Expanded(child: detailText(x.detail, strong: true)),
                            SizedBox(width: z.gap),
                            timeText(x.time, timeColor, m.name * 1.15),
                          ],
                        ),
                        SizedBox(height: z.gap * .6),
                        bar(timer, m.rowHeight < 56 ? 5 : 6),
                      ],
                    ),
                  ),
                  SizedBox(width: z.gap * 1.2),
                  ...controls(timer),
                ],
              ),
            ),
          );
      }
    }

    /// A timer on a card too narrow for [row]: its buttons share a line
    /// under its name and time.
    Widget narrowRow(VoiceTimer timer) {
      final x = look(timer);
      final timeColor = x.finished ? red : t.text;
      final buttons = Row(
        children: controls(timer, share: true, bare: style == 'fill'),
      );
      Widget words(double size, {bool strong = false}) {
        final time = FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: timeText(x.time, timeColor, size),
        );
        final detail = detailText(x.detail, strong: strong);
        return Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: strong ? [detail, time] : [time, detail],
          ),
        );
      }

      switch (style) {
        case 'fill':
          return filled(
            timer,
            Padding(
              padding: EdgeInsets.all(z.gap),
              child: Column(
                children: [
                  Row(
                    children: [
                      badge(x.tone, x.glyph, solid: true),
                      SizedBox(width: z.gap),
                      words(z.time),
                    ],
                  ),
                  SizedBox(height: z.gap * .6),
                  buttons,
                ],
              ),
            ),
          );
        case 'ring':
          return tinted(
            timer,
            pad: z.gap,
            Column(
              children: [
                Row(
                  children: [
                    dial(
                      timer,
                      z.row * .9,
                      child: icon(x.glyph, z.row * .3, x.tone),
                    ),
                    SizedBox(width: z.gap),
                    words(z.time),
                  ],
                ),
                SizedBox(height: z.gap),
                buttons,
              ],
            ),
          );
        case 'flip':
          return tinted(
            timer,
            pad: z.gap,
            Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    icon(x.glyph, m.name * 1.2, x.tone),
                    SizedBox(width: z.gap * .6),
                    Flexible(child: detailText(x.detail, strong: true)),
                  ],
                ),
                SizedBox(height: z.gap * .8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: flips(timer, z.row * .8),
                ),
                SizedBox(height: z.gap),
                buttons,
              ],
            ),
          );
        default:
          return tinted(
            timer,
            pad: z.gap,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    badge(x.tone, x.glyph),
                    SizedBox(width: z.gap),
                    words(m.name * 1.15, strong: true),
                  ],
                ),
                SizedBox(height: z.gap * .6),
                bar(timer, m.rowHeight < 56 ? 5 : 6),
                SizedBox(height: z.gap * .6),
                buttons,
              ],
            ),
          );
      }
    }

    /// The width [value] takes in [style] with the text around it.
    double widthOf(BuildContext context, String value, TextStyle style) {
      final merged = DefaultTextStyle.of(context).style.merge(style);
      final dir = Directionality.of(context);
      final scaler = MediaQuery.textScalerOf(context);
      final key = (value, merged, dir, scaler);
      if (_timerTextWidths[key] case final cached?) return cached;
      final painter = TextPainter(
        text: TextSpan(text: value, style: merged),
        textDirection: dir,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      if (_timerTextWidths.length > 256) _timerTextWidths.clear();
      return _timerTextWidths[key] = width;
    }

    /// The least a card has inside for [row]: room for the longest time,
    /// Time's up, the widest buttons and some of the name. It does not go
    /// by the timers there are, so a card keeps its look when one rings.
    double rowNeeds(BuildContext context) {
      final size = style == 'bar' ? m.name * 1.15 : z.time;
      final time = tabular.copyWith(fontSize: size);
      final longest = math.max(
        widthOf(context, l.voiceTimerTimesUp, time),
        widthOf(context, '0:00:00', time),
      );
      final buttons = math.max(
        z.button * 3 + z.gap,
        widthOf(context, l.voiceTimerDismiss, pillText) + z.button * 1.48,
      );
      final name = m.name * 3 + z.gap;
      return buttons +
          switch (style) {
            // The time is over the name.
            'fill' => z.badge + z.row * .2 + z.gap * 1.7 + longest,
            'ring' => z.row * 1.04 + z.gap * 1.2 + longest,
            'flip' => z.badge + z.gap * 2 + z.row * 2 + name,
            _ => z.badge + z.gap * 2.4 + longest + name,
          };
    }

    Widget rows(List<VoiceTimer> list) => LayoutBuilder(
      builder: (context, box) {
        final narrow = box.maxWidth < rowNeeds(context);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, timer) in list.indexed) ...[
              if (i > 0) SizedBox(height: z.gap),
              narrow ? narrowRow(timer) : row(timer),
            ],
          ],
        );
      },
    );

    // One tile a timer, side by side.
    Widget tile(VoiceTimer timer, double width) {
      final x = look(timer);
      final timeColor = x.finished ? red : t.text;
      final radius = BorderRadius.circular(m.radius * .6);
      final inner = width - 2 * z.pad;
      final buttons = Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: controls(
          timer,
          wide: true,
          share: inner < z.button * 3 + z.gap,
        ),
      );
      final Widget body;
      switch (style) {
        case 'fill':
          // The tile fills from the bottom up with what is left.
          return ClipRRect(
            borderRadius: radius,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ColoredBox(
                    color: x.tone.withValues(alpha: t.dark ? .12 : .08),
                  ),
                ),
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: FractionallySizedBox(
                      heightFactor: x.share,
                      widthFactor: 1,
                      child: x.finished
                          ? RepaintBoundary(
                              child: AnimatedBuilder(
                                animation: _pulse,
                                builder: (context, _) => ColoredBox(
                                  color: x.tone.withValues(
                                    alpha: .18 + .16 * _pulse.value,
                                  ),
                                ),
                              ),
                            )
                          : DecoratedBox(
                              decoration: BoxDecoration(
                                color: x.tone.withValues(
                                  alpha: t.dark ? .24 : .2,
                                ),
                                border: x.share < 1
                                    ? Border(
                                        top: BorderSide(
                                          color: x.tone,
                                          width: 2,
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.all(z.pad),
                  child: Column(
                    children: [
                      badge(x.tone, x.glyph, solid: true),
                      SizedBox(height: z.gap),
                      bigTime(x.time, timeColor),
                      detailText(x.detail, align: TextAlign.center),
                      SizedBox(height: z.gap * 1.4),
                      buttons,
                    ],
                  ),
                ),
              ],
            ),
          );
        case 'ring':
          final d = math.min(inner * .78, m.rowHeight * 2.7);
          body = Column(
            children: [
              dial(
                timer,
                d,
                child: Padding(
                  padding: EdgeInsets.all(d * .2),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: x.finished
                        ? icon(x.glyph, d * .3, red)
                        : timeText(x.time, timeColor, d * .22),
                  ),
                ),
              ),
              SizedBox(height: z.gap),
              detailText(x.detail, align: TextAlign.center, strong: true),
              SizedBox(height: z.gap * 1.2),
              buttons,
            ],
          );
        case 'flip':
          body = Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  icon(x.glyph, m.name * 1.2, x.tone),
                  SizedBox(width: z.gap * .6),
                  Flexible(child: detailText(x.detail, strong: true)),
                ],
              ),
              SizedBox(height: z.gap),
              SizedBox(
                height: math.min(m.big * 2.1, inner / 4.4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: flips(timer, m.big * 2.1),
                ),
              ),
              SizedBox(height: z.gap),
              // How much is left, as a hairline under the cards.
              FractionallySizedBox(widthFactor: .6, child: bar(timer, 3)),
              SizedBox(height: z.gap),
              buttons,
            ],
          );
        default:
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  badge(x.tone, x.glyph),
                  SizedBox(width: z.gap),
                  Expanded(child: detailText(x.detail, strong: true)),
                ],
              ),
              SizedBox(height: z.gap),
              bigTime(x.time, timeColor, start: true),
              SizedBox(height: z.gap * .6),
              bar(timer, m.rowHeight < 56 ? 5 : 6),
              SizedBox(height: z.gap * 1.4),
              buttons,
            ],
          );
      }
      return tinted(timer, body);
    }

    Widget tiles(List<VoiceTimer> list) => LayoutBuilder(
      builder: (context, box) {
        final gap = z.gap;
        final fit = ((box.maxWidth + gap) / (z.tile(style) + gap)).floor();
        final columns = fit.clamp(1, list.length);
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final timer in list)
              SizedBox(width: width, child: tile(timer, width)),
          ],
        );
      },
    );

    Widget header() => SizedBox(
      height: z.header,
      child: Row(
        children: [
          Container(
            width: z.header,
            height: z.header,
            decoration: BoxDecoration(
              color: t.primary.withValues(alpha: t.dark ? .22 : .14),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: icon('mdi:timer-outline', z.header * .56, t.primary),
          ),
          SizedBox(width: z.gap),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: scope.titleText,
            ),
          ),
          // A timer of any length, set on the card. The plus turns into a
          // cross that closes it.
          if (canStart)
            button(
              label: composing ? l.commonCancel : l.voiceTimerSetATimer,
              onTap: _openComposer,
              size: z.header * .86,
              fill: composing
                  ? t.primary.withValues(alpha: t.dark ? .28 : .2)
                  : null,
              child: AnimatedRotation(
                turns: composing ? .125 : 0,
                duration: const Duration(milliseconds: 200),
                child: icon('mdi:plus', z.header * .5, ctl.icon),
              ),
            ),
        ],
      ),
    );

    /// How many of [labels] fit side by side in [width] and stay readable.
    int chipsFit(
      BuildContext context,
      List<String> labels,
      double width, {
      bool glyph = false,
    }) {
      final style = _Chip.styleOf(scope);
      final widest = labels
          .map((v) => widthOf(context, v, style))
          .fold(0.0, math.max);
      final gap = z.gap * .6;
      final need = _Chip.least(widest, z.chip, glyph: glyph);
      return math.max(1, ((width + gap) / (need + gap)).floor());
    }

    Widget composer() {
      final keypad = timersKeypad(config);
      final seconds = _composed;
      final big = tabular.copyWith(fontSize: m.big * .95);
      final start = pill(
        label: l.voiceStart,
        glyph: 'mdi:play',
        onTap: seconds > 0 ? _startComposed : null,
        fill: t.primary,
        color: on(t.primary),
        height: z.key * .9,
      );
      // Start with [clear] before it. The header's cross closes a new timer
      // and without one it has its own. A narrow card has Start in a line
      // of its own.
      Widget finish({Widget? clear}) => LayoutBuilder(
        builder: (context, box) {
          final gap = SizedBox(width: z.gap, height: z.gap);
          final narrow = box.maxWidth < z.key * 5;
          if (title.isNotEmpty) {
            if (clear == null) return start;
            return narrow
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [start, gap, clear],
                  )
                : Row(
                    children: [
                      clear,
                      gap,
                      Expanded(child: start),
                    ],
                  );
          }
          final close = narrow && clear == null
              ? pill(
                  label: l.commonCancel,
                  onTap: _openComposer,
                  fill: ctl.fill,
                  color: ctl.icon,
                  height: z.key * .9,
                )
              : button(
                  label: l.commonCancel,
                  onTap: _openComposer,
                  size: z.key * .9,
                  child: icon('mdi:close', z.key * .43, ctl.icon),
                );
          if (!narrow) {
            return Row(
              children: [
                close,
                gap,
                if (clear != null) ...[clear, gap],
                Expanded(child: start),
              ],
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              start,
              gap,
              if (clear == null)
                close
              else
                Row(
                  children: [
                    close,
                    gap,
                    Expanded(child: clear),
                  ],
                ),
            ],
          );
        },
      );
      final List<Widget> parts;
      if (keypad) {
        // Digits come in from the right, as on a microwave: 1, 3, 0 is
        // 1:30. What is not typed yet stays faint.
        final d = _digits.padLeft(6, '0');
        final typed = 6 - _digits.length;
        final faint = big.copyWith(color: t.muted.withValues(alpha: .55));
        final spans = <TextSpan>[];
        for (var i = 0; i < 6; i++) {
          if (i == 2 || i == 4) {
            spans.add(TextSpan(text: ':', style: i < typed ? faint : big));
          }
          spans.add(TextSpan(text: d[i], style: i < typed ? faint : big));
        }
        void key(String k) => setState(() {
          if (_digits.isEmpty && k.startsWith('0')) return;
          _digits = (_digits + k).substring(
            0,
            math.min(6, _digits.length + k.length),
          );
        });
        Widget keyButton(String k, {String? glyph, String? label}) {
          final keyShape = ctl.shape(Size(z.key * 2, z.key));
          return Expanded(
            child: Padding(
              padding: EdgeInsets.all(z.gap * .3),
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
                        glyph == null
                            ? () => key(k)
                            : () => setState(
                                () => _digits = _digits.isEmpty
                                    ? ''
                                    : _digits.substring(0, _digits.length - 1),
                              ),
                      ),
                      child: ExcludeSemantics(
                        child: Center(
                          child: glyph != null
                              ? icon(glyph, z.key * .46, ctl.icon)
                              : Text(
                                  k,
                                  style: tabular.copyWith(
                                    fontSize: z.key * .4,
                                    color: ctl.icon,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        parts = [
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text.rich(TextSpan(children: spans), maxLines: 1),
            ),
          ),
          SizedBox(height: z.gap),
          for (final keys in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
          ])
            Row(children: [for (final k in keys) keyButton(k)]),
          Row(
            children: [
              keyButton(
                '',
                glyph: 'mdi:backspace-outline',
                label: l.commonDelete,
              ),
              keyButton('0'),
              keyButton('00'),
            ],
          ),
          SizedBox(height: z.gap * .7),
          finish(
            clear: pill(
              label: l.commonClear,
              onTap: _digits.isEmpty
                  ? null
                  : () => setState(() => _digits = ''),
              fill: ctl.fill,
              color: ctl.icon,
              height: z.key * .9,
            ),
          ),
        ];
      } else {
        void add(int by) => setState(
          () => _seconds = ((_seconds ?? 0) + by).clamp(0, _maxSeconds),
        );
        final step = z.key;
        final time = FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(voiceTimerTime(seconds), style: big),
        );
        Widget by(int minutes, {bool wide = false}) => button(
          label:
              '${minutes < 0 ? '-' : '+'}'
              '${l.nativeDashboardsTimerMinutes('1')}',
          onTap: minutes > 0 || seconds > 0 ? () => add(minutes * 60) : null,
          size: step,
          wide: wide,
          child: icon(
            minutes < 0 ? 'mdi:minus' : 'mdi:plus',
            step * .46,
            ctl.icon,
          ),
        );
        final space = SizedBox(width: z.gap * .6);
        parts = [
          // The time has a line of its own on a narrow card.
          LayoutBuilder(
            builder: (context, box) => box.maxWidth < z.key * 5
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      time,
                      SizedBox(height: z.gap),
                      Row(
                        children: [
                          Expanded(child: by(-1, wide: true)),
                          space,
                          Expanded(child: by(1, wide: true)),
                        ],
                      ),
                    ],
                  )
                : Row(
                    children: [
                      by(-1),
                      Expanded(child: Center(child: time)),
                      by(1),
                    ],
                  ),
          ),
          SizedBox(height: z.gap),
          LayoutBuilder(
            builder: (context, box) {
              const amounts = [5, 10, 30];
              final full = [
                for (final v in amounts) '+${quickTimerLabel(l, v)}',
              ];
              // Where minutes in words do not fit, the number alone, as on
              // a running timer's +1.
              final words = chipsFit(context, full, box.maxWidth) >= 3;
              return Row(
                children: [
                  for (final (i, minutes) in amounts.indexed) ...[
                    if (i > 0) space,
                    Expanded(
                      child: _Chip(
                        label: words ? full[i] : '+$minutes',
                        says: full[i],
                        height: z.chip,
                        scope: scope,
                        onTap: () => add(minutes * 60),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
          SizedBox(height: z.gap),
          finish(),
        ];
      }
      // Keys and buttons as wide as a hand needs on a wide card.
      return Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: z.key * 8),
          child: Container(
            padding: EdgeInsets.all(z.pad),
            decoration: BoxDecoration(
              color: t.primary.withValues(alpha: t.dark ? .08 : .05),
              borderRadius: BorderRadius.circular(m.radius * .6),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: parts,
            ),
          ),
        ),
      );
    }

    // Without a header the plus is at the card's foot: beside the quick
    // timers where the card has the room, else a button under them.
    Widget setTimer() => pill(
      label: l.voiceTimerSetATimer,
      glyph: 'mdi:plus',
      onTap: _openComposer,
      fill: ctl.fill,
      color: ctl.icon,
      height: z.chip,
    );

    Widget add() => button(
      label: l.voiceTimerSetATimer,
      onTap: _openComposer,
      size: z.chip,
      child: icon('mdi:plus', z.chip * .54, ctl.icon),
    );

    // Up to four quick timers share the card's width and more wrap onto new
    // lines. A card too narrow for four has them in even lines. The plus is
    // beside them where they leave it room, else a button under them.
    Widget foot() => LayoutBuilder(
      builder: (context, box) {
        final plus = title.isEmpty;
        if (quick.isEmpty) return setTimer();
        final gap = z.gap * .6;
        final labels = [for (final v in quick) quickTimerLabel(l, v)];
        int fit(double width) => chipsFit(context, labels, width, glyph: true);
        Widget chip(int i, {bool share = true}) => _Chip(
          label: labels[i],
          glyph: 'mdi:timer-outline',
          height: z.chip,
          scope: scope,
          share: share,
          onTap: () => unawaited(_start(quick[i] * 60)),
        );
        Widget line(int from, int to, {bool plus = false}) => Row(
          children: [
            for (var i = from; i < to; i++) ...[
              if (i > from) SizedBox(width: gap),
              Expanded(child: chip(i)),
            ],
            if (plus) ...[SizedBox(width: gap), add()],
          ],
        );
        final count = quick.length;
        final columns = fit(box.maxWidth);
        if (count > 4 && columns >= 4) {
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (var i = 0; i < count; i++) chip(i, share: false),
              if (plus) add(),
            ],
          );
        }
        if (!plus && count <= columns) return line(0, count);
        if (plus && count <= fit(box.maxWidth - z.chip - gap)) {
          return line(0, count, plus: true);
        }
        final lines = (count / columns).ceil();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < lines; i++) ...[
              if (i > 0) SizedBox(height: gap),
              line(
                (count * i / lines).ceil(),
                (count * (i + 1) / lines).ceil(),
              ),
            ],
            if (plus) ...[SizedBox(height: z.gap), setTimer()],
          ],
        );
      },
    );

    // One under the other with a gap between.
    final parts = [
      if (title.isNotEmpty) ...[header(), if (composing) composer()],
      if (list.isNotEmpty)
        if (vertical) tiles(list) else rows(list)
      else if (!composing && quick.isEmpty)
        // No timer and none to start here: say so.
        Text(
          l.voiceTimersEmpty,
          maxLines: 1,
          style: scope.secondaryText.copyWith(height: 1.4),
        ),
      if (composing) ...[
        if (title.isEmpty) composer(),
      ] else if (quick.isNotEmpty || (canStart && title.isEmpty))
        foot(),
    ];
    final content = Padding(
      padding: EdgeInsets.all(z.pad),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, part) in parts.indexed) ...[
            if (i > 0) SizedBox(height: z.gap),
            part,
          ],
        ],
      ),
    );
    // As tall as what it shows: it measures itself once drawn and the
    // view lays out around it, again as timers come and go.
    return CardShell(
      scope: scope,
      child: reportCardHeight(widget.card, content),
    );
  }
}

/// A quick timer or an amount to add, in the skin's controls.
class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.height,
    required this.scope,
    required this.onTap,
    this.glyph,
    this.says,
    this.share = true,
  });

  final String label;
  final String? glyph;

  /// What a screen reader says for a [label] cut short.
  final String? says;

  /// Whether it takes a share of its line, with its label in the middle,
  /// rather than the width of its label.
  final bool share;
  final double height;
  final CardScope scope;
  final VoidCallback onTap;

  static TextStyle styleOf(CardScope scope) => TextStyle(
    fontSize: scope.metrics.name * .95,
    fontWeight: FontWeight.w600,
    fontFamily: scope.theme.fontFamily,
    color: scope.theme.text,
  );

  /// The least a chip [height] tall takes for a label [text] wide, which
  /// may get a little smaller than it is drawn with room to spare.
  static double least(double text, double height, {bool glyph = false}) =>
      (text + (glyph ? height * .62 : 0)) * .85 + height * .4;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, ctl = t.controls;
    final shape = ctl.shape(Size(height * 3, height));
    return Semantics(
      button: true,
      label: says,
      excludeSemantics: says != null,
      onTap: says == null ? null : scope.tapped(onTap),
      child: SizedBox(
        height: height,
        child: LiftedControl(
          theme: t,
          corners: ctl.corners(Size(height * 3, height)),
          child: Material(
            color: ctl.fill,
            shape: shape,
            child: InkWell(
              customBorder: shape,
              onTap: scope.tapped(onTap),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: height * (share ? .2 : .4),
                ),
                // Smaller rather than cut on a narrow card.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (glyph != null) ...[
                        MdiIcon(
                          name: glyph!,
                          size: height * .46,
                          color: t.primary,
                          fallback: Icons.circle_outlined,
                        ),
                        SizedBox(width: height * .16),
                      ],
                      Text(label, maxLines: 1, style: styleOf(scope)),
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
}

/// A rounded bar of the share of a timer still to run, with a bright knob
/// where it ends: stripes while paused and a glow once it rang.
class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.share,
    required this.color,
    required this.track,
    required this.thickness,
    this.striped = false,
    this.glow = 0,
  });

  final double share;
  final Color color;
  final Color track;
  final double thickness;
  final bool striped;
  final double glow;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final r = Radius.circular(thickness / 2);
    final whole = RRect.fromLTRBR(
      0,
      y - thickness / 2,
      size.width,
      y + thickness / 2,
      r,
    );
    canvas.drawRRect(whole, Paint()..color = track);
    final end = size.width * share.clamp(0.0, 1.0);
    if (end <= 0) return;
    final part = RRect.fromLTRBR(
      0,
      y - thickness / 2,
      math.max(end, thickness),
      y + thickness / 2,
      r,
    );
    if (glow > 0) {
      final peak = .25 + .35 * glow;
      canvas
        ..drawRRect(
          part.inflate(thickness * .9),
          Paint()..color = color.withValues(alpha: peak * .32),
        )
        ..drawRRect(
          part.inflate(thickness * .42),
          Paint()..color = color.withValues(alpha: peak * .52),
        );
    }
    canvas.drawRRect(
      part,
      Paint()
        ..shader = LinearGradient(
          colors: [color.withValues(alpha: .55), color],
        ).createShader(part.outerRect),
    );
    if (striped) {
      canvas.save();
      canvas.clipRRect(part);
      final stripe = Paint()
        ..color = Colors.white.withValues(alpha: .28)
        ..strokeWidth = thickness * .45;
      for (var x = -thickness; x < end + thickness; x += thickness * 1.3) {
        canvas.drawLine(
          Offset(x, y + thickness),
          Offset(x + thickness * 2, y - thickness),
          stripe,
        );
      }
      canvas.restore();
    }
    // The knob, a little wider than the bar, where the time left ends.
    if (share < 1) {
      canvas.drawCircle(
        Offset(math.max(end, thickness / 2), y),
        thickness * .9,
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.share != share ||
      old.color != color ||
      old.track != track ||
      old.thickness != thickness ||
      old.striped != striped ||
      old.glow != glow;
}

/// A dial of ticks, lit from the top clockwise for the share of the time
/// still to run, the last lit one longer, and all of them glowing once a
/// timer rang. The Time Alarm card's Ring draws with it too.
class TickDialPainter extends CustomPainter {
  TickDialPainter({
    required this.share,
    required this.color,
    required this.track,
    required this.ticks,
    this.glow = 0,
  });

  final double share;
  final Color color;
  final Color track;
  final int ticks;
  final double glow;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.shortestSide / 2;
    final length = outer * (ticks > 40 ? .13 : .2);
    final width = 2 * math.pi * outer / ticks * .42;
    final lit = (share.clamp(0.0, 1.0) * ticks).ceil();
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width;
    if (glow > 0) {
      final ring = outer - length / 2;
      final spread = length * 1.5;
      final rMax = ring + spread;
      final rMin = math.max(0.0, ring - spread);
      final peak = .18 + .32 * glow;
      canvas.drawCircle(
        center,
        ring,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = spread * 2
          ..shader = ui.Gradient.radial(
            center,
            rMax,
            [
              color.withValues(alpha: 0),
              color.withValues(alpha: peak),
              color.withValues(alpha: 0),
            ],
            [rMin / rMax, ring / rMax, 1.0],
          ),
      );
    }
    for (var i = 0; i < ticks; i++) {
      final a = -math.pi / 2 + 2 * math.pi * i / ticks;
      final on = i < lit;
      // The last lit tick reaches in further: where the time stands.
      final reach = on && i == lit - 1 && share < 1 ? length * 1.45 : length;
      final dir = Offset(math.cos(a), math.sin(a));
      final from = center + dir * (outer - width / 2);
      final to = center + dir * (outer - width / 2 - reach);
      canvas.drawLine(from, to, paint..color = on ? color : track);
    }
  }

  @override
  bool shouldRepaint(TickDialPainter old) =>
      old.share != share ||
      old.color != color ||
      old.track != track ||
      old.ticks != ticks ||
      old.glow != glow;
}
