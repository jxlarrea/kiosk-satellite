import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/generated/ui_strings.dart';
import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/dashboard_timers.dart';
import '../../managers/voice_timers/voice_timer_manager.dart';
import '../mdi_icon.dart';
import '../toast.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart' show measuredCardHeights;
import 'dashboard_theme.dart';
import 'template_cards.dart' show ReportHeight;

/// The quick timers a Timers card offers until it sets its own, in
/// minutes.
const defaultQuickTimers = [1, 5, 10, 15];

/// The lengths a Timers card's Quick timers setting offers, in minutes.
const quickTimerChoices = [1, 2, 3, 5, 10, 15, 20, 30, 45, 60, 90, 120];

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

/// A Timers card's measures, which it draws by and the layout guesses its
/// height with until it has drawn.
class TimersSizes {
  const TimersSizes(this.m);

  final DashboardMetrics m;

  double get pad => m.inset;
  double get header => m.disc;
  double get ring => (m.rowHeight * .82).roundToDouble();
  double get row => ring;
  double get button => (m.featureHeight * .8).roundToDouble();
  double get chip => (m.featureHeight * .72).roundToDouble();
  double get gap => m.gap;
  double get time => m.title * 1.35;

  /// The header and the quick timers, as the card stands with no timer.
  double estimate(DashboardCard card) =>
      2 * pad +
      header +
      gap +
      (quickTimersOf(card).isEmpty ? m.name * 1.4 : chip);
}

/// The height a Timers card takes: what it measured once drawn, and a
/// guess until then. It grows and shrinks with the timers it lists.
double timersCardHeight(DashboardCard card, double width, DashboardMetrics m) =>
    measuredCardHeights.of(card, width) ?? TimersSizes(m).estimate(card);

/// The kiosk's timers on a native dashboard, for a kiosk whose timers are
/// heard rather than shown (Show timers as Audio only) or any dashboard
/// that keeps them in sight: each timer with a ring of the time it has
/// left, the time, its name, and Pause or Resume, a minute more and
/// Cancel. A finished one rings red with Dismiss. Quick timers start one
/// with a tap, and the plus opens the Timers view for any length. A
/// Kiosk Satellite card, not one of Home Assistant's.
class TimersCard extends StatefulWidget {
  const TimersCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<TimersCard> createState() => _TimersCardState();
}

class _TimersCardState extends State<TimersCard>
    with SingleTickerProviderStateMixin {
  DashboardTimers? get _timers => widget.scope.manager.timers;
  Listenable? _watched;
  Timer? _tick;
  bool _shown = true;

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
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.valuesOf(context).enabled;
    _follow();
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
    final running = _shown && (t?.running.value.any((x) => x.active) ?? false);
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
    final ringing = _shown && (t?.finished.value.isNotEmpty ?? false);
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

  Future<void> _start(int minutes) async {
    final t = _timers;
    if (t == null) return;
    final error = await t.start(minutes * 60);
    if (error != null && mounted) {
      showToast(
        context,
        source: 'timers',
        title: l10n(context).voiceTimerStartFailed,
        kind: ToastKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, t = scope.theme;
    final z = TimersSizes(scope.metrics);
    final l = l10n(context);
    final timers = _timers;
    final now = DateTime.now();
    final list = timers == null || !timers.enabled
        ? const <VoiceTimer>[]
        : _ordered(timers, now);
    final canStart = timers != null && timers.enabled && timers.canStart;
    final quick = canStart ? quickTimersOf(widget.card) : const <int>[];
    final title = '${widget.card.config['title'] ?? ''}'.trim();
    final ctl = t.controls;
    final red = t.namedColor('red') ?? const Color(0xFFE5484D);
    final amber = t.namedColor('amber') ?? const Color(0xFFFFB300);
    final rim = ctl.rim == null
        ? BorderSide.none
        : BorderSide(color: ctl.rim!, width: ctl.rimWidth);

    Widget round({
      required Widget child,
      required String label,
      required VoidCallback onTap,
      Color? fill,
      double? size,
    }) {
      final d = size ?? z.button;
      return Semantics(
        button: true,
        label: label,
        child: SizedBox.square(
          dimension: d,
          child: Material(
            color: fill ?? t.box,
            shape: CircleBorder(side: rim),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: scope.tapped(onTap),
              // The label says it: the glyph or "+1" adds nothing.
              child: ExcludeSemantics(child: Center(child: child)),
            ),
          ),
        ),
      );
    }

    Widget icon(String name, double size, Color color) => MdiIcon(
      name: name,
      size: size,
      color: color,
      fallback: Icons.circle_outlined,
    );

    final header = SizedBox(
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
              title.isEmpty ? l.voiceTimers : title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: scope.titleText,
            ),
          ),
          // Any length, on the Timers view's wheels.
          if (canStart)
            round(
              label: l.voiceTimerSetATimer,
              onTap: () => unawaited(timers.openView()),
              size: z.header * .86,
              child: icon('mdi:plus', z.header * .5, ctl.icon),
            ),
        ],
      ),
    );

    Widget timerRow(VoiceTimer timer) {
      final finished = timer.finished;
      final paused = !finished && !timer.active;
      final tone = finished
          ? red
          : paused
          ? amber
          : t.primary;
      final left = timer.remaining(now);
      final name = timer.name.trim().isEmpty
          ? l.voiceTimerDefaultName
          : timer.name.trim();
      final detail = [
        name,
        if (paused) l.voiceTimerPaused,
        if (timer.shared && timer.origin.isNotEmpty) timer.origin,
      ].join(' · ');
      final ring = AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) => CustomPaint(
          painter: _RingPainter(
            share: finished ? 1 : timer.progress(now),
            color: tone,
            track: tone.withValues(alpha: t.dark ? .2 : .16),
            glow: finished ? _pulse.value : 0,
          ),
          child: Center(
            child: icon(
              finished
                  ? 'mdi:bell-ring'
                  : paused
                  ? 'mdi:pause'
                  : 'mdi:timer-sand',
              z.ring * .36,
              tone,
            ),
          ),
        ),
      );
      final editable = timers!.canEdit(timer);
      return SizedBox(
        height: z.row,
        child: Row(
          children: [
            SizedBox.square(dimension: z.ring, child: ring),
            SizedBox(width: z.gap),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    finished ? l.voiceTimerTimesUp : voiceTimerTime(left),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: z.time,
                      height: 1.1,
                      fontWeight: FontWeight.w600,
                      fontFamily: t.fontFamily,
                      color: finished ? red : t.text,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: scope.secondaryText,
                  ),
                ],
              ),
            ),
            if (finished)
              Semantics(
                button: true,
                label: l.voiceTimerDismiss,
                child: SizedBox(
                  height: z.button,
                  child: Material(
                    color: red,
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: scope.tapped(
                        () => timers.control(timer.id, 'dismiss'),
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: z.button * .42,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            icon('mdi:check', z.button * .5, Colors.white),
                            SizedBox(width: z.button * .14),
                            Text(
                              l.voiceTimerDismiss,
                              style: TextStyle(
                                fontSize: scope.metrics.name,
                                fontWeight: FontWeight.w600,
                                fontFamily: t.fontFamily,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              )
            else ...[
              if (editable && timer.active) ...[
                round(
                  label: '+${l.nativeDashboardsTimerMinutes('1')}',
                  onTap: () => timers.setRemaining(timer.id, left + 60),
                  child: Text(
                    '+1',
                    style: TextStyle(
                      fontSize: z.button * .36,
                      fontWeight: FontWeight.w700,
                      fontFamily: t.fontFamily,
                      color: ctl.icon,
                    ),
                  ),
                ),
                SizedBox(width: z.gap * .6),
              ],
              round(
                label: timer.active ? l.voiceTimerPause : l.voiceTimerResume,
                onTap: () =>
                    timers.control(timer.id, timer.active ? 'pause' : 'resume'),
                fill: timer.active
                    ? null
                    : amber.withValues(alpha: t.dark ? .28 : .22),
                child: icon(
                  timer.active ? 'mdi:pause' : 'mdi:play',
                  z.button * .5,
                  ctl.icon,
                ),
              ),
              SizedBox(width: z.gap * .6),
              round(
                label: l.voiceTimerCancel,
                onTap: () => timers.control(timer.id, 'cancel'),
                child: icon('mdi:close', z.button * .48, ctl.icon),
              ),
            ],
          ],
        ),
      );
    }

    Widget chip(int minutes) => Semantics(
      button: true,
      child: SizedBox(
        height: z.chip,
        child: Material(
          color: t.box,
          shape: StadiumBorder(side: rim),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: scope.tapped(() => unawaited(_start(minutes))),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: z.chip * .4),
              // Smaller rather than cut on a narrow card.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    icon('mdi:timer-outline', z.chip * .46, t.primary),
                    SizedBox(width: z.chip * .16),
                    Text(
                      quickTimerLabel(l, minutes),
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: scope.metrics.name * .95,
                        fontWeight: FontWeight.w600,
                        fontFamily: t.fontFamily,
                        color: t.text,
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

    // Up to four share the card's width, more wrap onto new lines.
    final chips = quick.length <= 4
        ? Row(
            children: [
              for (final (i, minutes) in quick.indexed) ...[
                if (i > 0) SizedBox(width: z.gap * .6),
                Expanded(child: chip(minutes)),
              ],
            ],
          )
        : Wrap(
            spacing: z.gap * .6,
            runSpacing: z.gap * .6,
            children: [for (final minutes in quick) chip(minutes)],
          );

    final content = Padding(
      padding: EdgeInsets.all(z.pad),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          SizedBox(height: z.gap),
          // No timer and none to start here: say so.
          if (list.isEmpty && quick.isEmpty)
            Text(
              l.voiceTimersEmpty,
              maxLines: 1,
              style: scope.secondaryText.copyWith(height: 1.4),
            )
          else
            for (final (i, timer) in list.indexed) ...[
              if (i > 0) SizedBox(height: z.gap),
              timerRow(timer),
            ],
          if (quick.isNotEmpty) ...[
            if (list.isNotEmpty) SizedBox(height: z.gap),
            chips,
          ],
        ],
      ),
    );
    // As tall as what it shows: it measures itself once drawn and the
    // view lays out around it, again as timers come and go.
    return CardShell(
      scope: scope,
      child: LayoutBuilder(
        builder: (context, box) => ClipRect(
          child: ReportHeight(
            onHeight: (h) =>
                measuredCardHeights.report(widget.card, box.maxWidth, h),
            child: content,
          ),
        ),
      ),
    );
  }
}

/// A ring of the share of a timer still to run, from the top around
/// clockwise, over a faint track, with a glow while it rings.
class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.share,
    required this.color,
    required this.track,
    required this.glow,
  });

  final double share;
  final Color color;
  final Color track;
  final double glow;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide * .1;
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - stroke) / 2;
    if (glow > 0) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = color.withValues(alpha: .18 + .3 * glow)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, stroke * 1.4),
      );
    }
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (share <= 0) return;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * share.clamp(0.0, 1.0),
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.share != share ||
      old.color != color ||
      old.track != track ||
      old.glow != glow;
}
