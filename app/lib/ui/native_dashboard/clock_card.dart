import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/locale_dates.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';

/// A Digital clock card's measures, which it draws by and the layout sizes
/// it with: its title, the time at its `clock_size` (small, medium or
/// large, as Home Assistant's Clock card) and the date under it.
class ClockSizes {
  ClockSizes(DashboardCard card, this.m)
    : size = switch (card.config['clock_size']) {
        'small' => 'small',
        'large' => 'large',
        _ => 'medium',
      },
      titled = '${card.config['title'] ?? ''}'.trim().isNotEmpty,
      dated = card.config['show_date'] == true;

  final DashboardMetrics m;
  final String size;
  final bool titled;
  final bool dated;

  double get pad => m.inset;
  double get timeFont => switch (size) {
    'small' => m.title * 1.6,
    'large' => m.title * 3.8,
    _ => m.title * 2.6,
  };
  double get titleLine => (m.state * 1.4).ceilToDouble();
  double get dateLine => (m.name * 1.4).ceilToDouble();

  double get height =>
      2 * pad +
      (titled ? titleLine + 4 : 0) +
      timeFont * 1.1 +
      (dated ? dateLine + 2 : 0);
}

/// The height a Digital clock card takes sized to its content.
double clockHeight(DashboardCard card, DashboardMetrics m) =>
    ClockSizes(card, m).height;

/// A digital clock, as Home Assistant's Clock card: an optional `title`,
/// the time at its `clock_size`, with seconds (`show_seconds`) and in the
/// device's format unless `time_format` is 12 or 24, and the date under
/// it with `show_date`. Its lines are centered, or share the card's left
/// or right edge with an `alignment` of `start` or `end`. It ticks on the
/// second only while it shows seconds, and not at all while its view is
/// offstage.
class DigitalClockCard extends StatefulWidget {
  const DigitalClockCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<DigitalClockCard> createState() => _DigitalClockCardState();
}

class _DigitalClockCardState extends State<DigitalClockCard> {
  Timer? _tick;
  bool _shown = true;

  bool get _seconds => widget.card.config['show_seconds'] == true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.valuesOf(context).enabled;
    _schedule();
  }

  @override
  void didUpdateWidget(DigitalClockCard old) {
    super.didUpdateWidget(old);
    if (old.card.config['show_seconds'] != widget.card.config['show_seconds']) {
      _schedule();
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// The next redraw: at the next second while it shows seconds, else at
  /// the minute's turn. None while offstage.
  void _schedule() {
    _tick?.cancel();
    _tick = null;
    if (!_shown) return;
    final now = DateTime.now();
    final wait = _seconds
        ? Duration(milliseconds: 1000 - now.millisecond + 5)
        : Duration(
            seconds: 60 - now.second,
            milliseconds: -now.millisecond + 5,
          );
    _tick = Timer(wait, () {
      if (!mounted) return;
      setState(() {});
      _schedule();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, t = scope.theme;
    final config = widget.card.config;
    final z = ClockSizes(widget.card, scope.metrics);
    final now = DateTime.now();
    final h24 = switch ('${config['time_format'] ?? ''}') {
      '24' => true,
      '12' => false,
      _ => MediaQuery.alwaysUse24HourFormatOf(context),
    };
    final time = DateFormat(
      '${h24 ? 'HH' : 'h'}:mm${_seconds ? ':ss' : ''}',
    ).format(now);
    final amPm = h24 ? null : DateFormat('a').format(now);
    final title = '${config['title'] ?? ''}'.trim();
    // The title, the time and the date on one edge of the card or centered
    // (#1884).
    final side = switch (config['alignment']) {
      'start' => Alignment.centerLeft,
      'end' => Alignment.centerRight,
      _ => Alignment.center,
    };
    return CardShell(
      scope: scope,
      child: Padding(
        padding: EdgeInsets.all(z.pad),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (title.isNotEmpty) ...[
              Align(
                alignment: side,
                child: SizedBox(
                  height: z.titleLine,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: scope.secondaryText,
                  ),
                ),
              ),
              const SizedBox(height: 4),
            ],
            // Smaller rather than cut on a narrow card.
            Align(
              alignment: side,
              child: SizedBox(
                height: z.timeFont * 1.1,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: side,
                  child: Text.rich(
                    TextSpan(
                      text: time,
                      children: [
                        if (amPm != null)
                          TextSpan(
                            text: ' $amPm',
                            style: TextStyle(fontSize: z.timeFont * .36),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: z.timeFont,
                      fontWeight: FontWeight.w300,
                      color: t.text,
                      height: 1,
                      // The digits keep their width as they change.
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
            if (z.dated) ...[
              const SizedBox(height: 2),
              Align(
                alignment: side,
                child: SizedBox(
                  height: z.dateLine,
                  child: Text(
                    fullDate(now),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: scope.bodyText.copyWith(color: t.muted),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
