import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/locale_dates.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/settings/definitions.dart' show fontFamilyOptions;
import '../clock_faces.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'scrolling_cards.dart';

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

  double get pad => m.pad;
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

/// A Digital clock card's `font`, one of the Clock screensaver's Font
/// Family values, or null for the skin's own font (#2055).
String? clockCardFont(Map<String, Object?> config) =>
    namedCardFont(config['font']);

/// [font] when it is one of the Clock screensaver's Font Family values,
/// else null for the skin's own font.
String? namedCardFont(Object? font) =>
    font is String && fontFamilyOptions.contains(font) ? font : null;

/// The family [font] draws in, or null for the skin's own font. Digital
/// clock cards and the text of templates (#2147) both choose from these.
/// System is Android's default family by name, since no family at all would
/// leave the card in the skin's font.
String? cardFontFamily(Object? font) => switch (namedCardFont(font)) {
  null => null,
  'system' => 'sans-serif',
  final name => clockFontFamily(name),
};

/// The weight of a Digital clock card's time: its `font_weight`, or the
/// weight of its font, which is light for every font but Nunito (#2055).
FontWeight clockCardWeight(Map<String, Object?> config) =>
    clockWeightOverride('${config['font_weight'] ?? ''}') ??
    switch (clockCardFont(config)) {
      null => FontWeight.w300,
      final font => clockFontWeight(font),
    };

/// The weight of a Digital clock card's date, or null for its own, which
/// is medium. A `font_weight` heavier than that makes the date heavier
/// too, and a lighter one leaves it, since small text gets harder to read
/// as it gets thinner.
FontWeight? clockCardDateWeight(Map<String, Object?> config) {
  final weight = clockWeightOverride('${config['font_weight'] ?? ''}');
  return weight != null && weight.value > FontWeight.w500.value
      ? weight
      : null;
}

/// The card's `time_format`: `24`, `12` or `custom`, or the device's own
/// ([h24]) until set.
String clockCardTimeFormat(Map<String, Object?> config, {required bool h24}) =>
    switch ('${config['time_format'] ?? ''}') {
      '24' => '24',
      '12' => '12',
      'custom' => 'custom',
      _ => h24 ? '24' : '12',
    };

/// The card's `date_format`, the whole date until set (#2116).
String clockCardDateFormat(Map<String, Object?> config) =>
    switch (config['date_format']) {
      final String f
          when const {
            'short',
            'numeric',
            'numeric_year',
            'custom',
          }.contains(f) =>
        f,
      _ => 'full',
    };

String _pattern(Object? value) => value is String ? value.trim() : '';

/// What a custom time or date reads as until its pattern is typed, which
/// the pattern's field shows as its placeholder.
String clockTimePatternDefault({required bool h24}) => h24 ? 'HH:mm' : 'h:mm a';
const clockDatePatternDefault = 'EEE, d MMM';

/// AM or PM at the end of a pattern, which the card draws small.
final _trailingAmPm = RegExp(r'\s*a+$');

final _clockFormats = <(String, String), DateFormat>{};

DateFormat _cachedClockFormat(String pattern) {
  final locale = Intl.getCurrentLocale();
  final key = (pattern, locale);
  final hit = _clockFormats[key];
  if (hit != null) return hit;
  if (_clockFormats.length >= 32) _clockFormats.remove(_clockFormats.keys.first);
  return _clockFormats[key] = DateFormat(pattern, locale);
}

/// The card's time at [now] and the AM or PM it draws small after it. A
/// custom pattern that cannot be written falls back to the device's format.
(String, String?) clockCardTime(
  Map<String, Object?> config,
  DateTime now, {
  required bool h24,
}) {
  final format = clockCardTimeFormat(config, h24: h24);
  if (format == 'custom') {
    final typed = _pattern(config['time_pattern']);
    final pattern = typed.isEmpty ? clockTimePatternDefault(h24: h24) : typed;
    final digits = pattern.replaceFirst(_trailingAmPm, '');
    if (digits.isNotEmpty && digits != pattern) {
      final time = patternDate(digits, now);
      if (time != null) return (time, _cachedClockFormat('a').format(now));
    }
    final time = patternDate(pattern, now);
    if (time != null) return (time, null);
  }
  final on24 = format == 'custom' ? h24 : format == '24';
  final seconds = config['show_seconds'] == true ? ':ss' : '';
  return (
    _cachedClockFormat('${on24 ? 'HH' : 'h'}:mm$seconds').format(now),
    on24 || config['hide_am_pm'] == true
        ? null
        : _cachedClockFormat('a').format(now),
  );
}

/// The card's date at [now]. A custom pattern that cannot be written falls
/// back to the whole date.
String clockCardDate(Map<String, Object?> config, DateTime now) {
  switch (clockCardDateFormat(config)) {
    case 'short':
      return shortDate(now);
    case 'numeric':
      return numericDate(now);
    case 'numeric_year':
      return numericFullDate(now);
    case 'custom':
      final typed = _pattern(config['date_pattern']);
      return patternDate(
            typed.isEmpty ? clockDatePatternDefault : typed,
            now,
          ) ??
          fullDate(now);
  }
  return fullDate(now);
}

final _quoted = RegExp("'[^']*'");
final _secondsLetter = RegExp('[sS]');

/// Whether the card shows seconds, and so ticks on each: with
/// `show_seconds`, or by a letter of a custom pattern.
bool clockCardSeconds(Map<String, Object?> config) {
  bool typed(String key) =>
      _pattern(config[key]).replaceAll(_quoted, '').contains(_secondsLetter);
  return ('${config['time_format']}' == 'custom'
          ? typed('time_pattern')
          : config['show_seconds'] == true) ||
      (config['show_date'] == true &&
          config['date_format'] == 'custom' &&
          typed('date_pattern'));
}

/// The height a Digital clock card takes sized to its content.
double clockHeight(DashboardCard card, DashboardMetrics m) =>
    ClockSizes(card, m).height;

/// A digital clock, as Home Assistant's Clock card: an optional `title`,
/// the time at its `clock_size`, with seconds (`show_seconds`) and in the
/// device's format unless `time_format` is 12, 24 or a `time_pattern` of
/// its own (`custom`), and the date under it with `show_date`, in its
/// `date_format`. Its lines are centered, or share the card's left
/// or right edge with an `alignment` of `start` or `end`. A `font` draws
/// all three in one of the Clock screensaver's fonts in place of the
/// skin's, and a `font_weight` sets how heavy the time is. It ticks on
/// the second only while it shows seconds, and not at all while its view
/// is offstage.
class DigitalClockCard extends StatefulWidget {
  const DigitalClockCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<DigitalClockCard> createState() => _DigitalClockCardState();
}

class _DigitalClockCardState extends State<DigitalClockCard>
    with ViewportSightMixin {
  Timer? _tick;
  final _timeTick = ValueNotifier<int>(0);
  int? _lastDateDay;

  bool get _seconds => clockCardSeconds(widget.card.config);

  bool get _dateHasSeconds {
    final config = widget.card.config;
    return config['show_date'] == true &&
        config['date_format'] == 'custom' &&
        _pattern(
          config['date_pattern'],
        ).replaceAll(_quoted, '').contains(_secondsLetter);
  }

  @override
  void onSightChanged() {
    if (cardInSight && mounted) _timeTick.value++;
    _schedule();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(DigitalClockCard old) {
    super.didUpdateWidget(old);
    refreshViewportSight();
    if (clockCardSeconds(old.card.config) != _seconds) _schedule();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _timeTick.dispose();
    super.dispose();
  }

  /// The next redraw: at the next second while it shows seconds, else at
  /// the minute's turn. None while offstage or scrolled out of sight.
  void _schedule() {
    _tick?.cancel();
    _tick = null;
    if (!cardInSight) return;
    final now = DateTime.now();
    final wait = _seconds
        ? Duration(milliseconds: 1000 - now.millisecond + 5)
        : Duration(
            seconds: 60 - now.second,
            milliseconds: -now.millisecond + 5,
          );
    _tick = Timer(wait, () {
      if (!mounted) return;
      final cur = DateTime.now();
      if (_dateHasSeconds || cur.day != _lastDateDay) {
        setState(() {});
      } else {
        _timeTick.value++;
      }
      _schedule();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, t = scope.theme;
    final config = widget.card.config;
    final z = ClockSizes(widget.card, scope.metrics);
    final now = DateTime.now();
    _lastDateDay = now.day;
    final h24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final title = '${config['title'] ?? ''}'.trim();
    // The title, the time and the date on one edge of the card or centered
    // (#1884).
    final side = switch (config['alignment']) {
      'start' => Alignment.centerLeft,
      'end' => Alignment.centerRight,
      _ => Alignment.center,
    };
    // The card's own font and weight, the skin's font and a light time
    // until set (#2055).
    final font = clockCardFont(config);
    final family = cardFontFamily(font);
    final weight = clockCardWeight(config);
    return CardShell(
      scope: scope,
      clip: false,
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
                    style: scope.secondaryText.copyWith(fontFamily: family),
                  ),
                ),
              ),
              const SizedBox(height: 4),
            ],
            // Smaller rather than cut on a narrow card. Isolated in its own
            // repaint boundary so second ticks only repaint the digits.
            RepaintBoundary(
              child: ValueListenableBuilder<int>(
                valueListenable: _timeTick,
                builder: (context, _, _) {
                  final (time, amPm) = clockCardTime(
                    config,
                    DateTime.now(),
                    h24: h24,
                  );
                  return Align(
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
                            fontFamily: family,
                            fontWeight: weight,
                            // Inter's cut for large type, as on the Clock
                            // screensaver.
                            fontVariations: font == null
                                ? null
                                : clockFontVariations(
                                    clockOpticalSize(font),
                                    weight,
                                  ),
                            color: t.text,
                            height: 1,
                            // The digits keep their width as they change.
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (z.dated) ...[
              const SizedBox(height: 2),
              Align(
                alignment: side,
                child: SizedBox(
                  height: z.dateLine,
                  child: Text(
                    clockCardDate(config, now),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: scope.bodyText.copyWith(
                      color: t.muted,
                      fontFamily: family,
                      fontWeight: clockCardDateWeight(config),
                    ),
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
