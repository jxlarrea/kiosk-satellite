import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import 'dashboard_cards.dart';
import 'scrolling_cards.dart';
import 'template_cards.dart' show cardColor;

/// The ways a Gauge card draws its reading, by its `gauge_style`: Home
/// Assistant's half circle (`classic`), a ring open at the bottom as a
/// thermostat's (`ring`) and a straight bar (`bar`). Home Assistant knows
/// only the first, which is the default.
const gaugeStyles = ['classic', 'ring', 'bar'];

/// A Gauge card's style, `classic` unless it names another.
String gaugeStyle(Object? v) =>
    gaugeStyles.contains(v) ? v as String : 'classic';

/// A stretch of the gauge from [from] up to the next one, in [color], with
/// a [label] shown in place of the value while the value is in it.
typedef GaugeSegment = ({double from, String color, String? label});

/// A Gauge card's segments in order, from Home Assistant's `segments`, or
/// from its older `severity` (green, yellow and red from a value each)
/// when it has none.
List<GaugeSegment> gaugeSegments(Map<String, Object?> config) {
  final out = <GaugeSegment>[];
  final segments = config['segments'];
  if (segments is List) {
    for (final s in segments) {
      if (s is! Map) continue;
      final from = s['from'], color = s['color'], label = s['label'];
      if (from is! num || color is! String || color.isEmpty) continue;
      out.add((
        from: from.toDouble(),
        color: color,
        label: label is String && label.trim().isNotEmpty ? label : null,
      ));
    }
  } else if (config['severity'] case final Map severity) {
    // Home Assistant's success, warning and error colors.
    for (final (key, color) in const [
      ('green', 'green'),
      ('yellow', 'amber'),
      ('red', 'red'),
    ]) {
      if (severity[key] case final num n) {
        out.add((from: n.toDouble(), color: color, label: null));
      }
    }
  }
  out.sort((a, b) => a.from.compareTo(b.from));
  return out;
}

/// The segment [value] is in: the last one that starts at or below it.
GaugeSegment? gaugeSegmentAt(List<GaugeSegment> segments, double value) {
  GaugeSegment? hit;
  for (final s in segments) {
    if (value >= s.from) hit = s;
  }
  return hit;
}

/// A Gauge card's range, Home Assistant's `min` and `max`: 0 to 100 unless
/// set, and never empty.
(double, double) gaugeRange(Map<String, Object?> config) {
  final min = config['min'] is num ? (config['min'] as num).toDouble() : 0.0;
  var max = config['max'] is num ? (config['max'] as num).toDouble() : 100.0;
  if (max <= min) max = min + 1;
  return (min, max);
}

/// Home Assistant's Gauge card: a sensor's value along a half circle, a
/// ring or a bar, colored by the segment it is in. With `needle` the whole
/// track shows its segments and a needle points at the value.
class GaugeCard extends StatelessWidget {
  const GaugeCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final id = card.entity;
    if (id == null) return _build(context, null);
    return ValueListenableBuilder<EntityState?>(
      valueListenable: scope.manager.entities.watch(id),
      builder: (context, s, _) => _build(context, s),
    );
  }

  Widget _build(BuildContext context, EntityState? s) {
    final m = scope.metrics, t = scope.theme;
    final config = card.config;
    final style = gaugeStyle(config['gauge_style']);
    final needle = config['needle'] == true;
    final (min, max) = gaugeRange(config);
    final segments = gaugeSegments(config);
    final value = s == null ? null : double.tryParse(s.state);
    final fraction = value == null || !value.isFinite
        ? 0.0
        : ((value - min) / (max - min)).clamp(0.0, 1.0);
    final segment = value == null ? null : gaugeSegmentAt(segments, value);
    final color = cardColor(t, segment?.color) ?? t.primary;
    // Each segment's stretch of the track, cut to the range.
    final bands = <GaugeBand>[
      for (final (i, seg) in segments.indexed)
        if (cardColor(t, seg.color) case final c?)
          (
            from: ((seg.from - min) / (max - min)).clamp(0.0, 1.0),
            to: i + 1 < segments.length
                ? ((segments[i + 1].from - min) / (max - min)).clamp(0.0, 1.0)
                : 1.0,
            color: c,
          ),
    ]..removeWhere((b) => b.to <= b.from);
    final unit = config['unit'] is String
        ? config['unit'] as String
        : s?.unit;
    final name = card.name ?? scope.nameOf(s) ?? '';
    // A segment's label stands for the value, as in Home Assistant. A state
    // that is not a number shows in Home Assistant's words.
    final reading = switch ((s, value)) {
      (null, _) => '',
      _ when segment?.label != null => segment!.label!,
      (final s?, final double _) => stateNumber(scope, s),
      (final s?, null) => stateText(scope, s),
    };
    final showUnit =
        value != null && segment?.label == null && (unit?.isNotEmpty ?? false);

    Widget valueText(double size) => Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: reading,
            style: TextStyle(
              fontSize: size,
              fontWeight: FontWeight.w500,
              color: t.text,
              height: 1.1,
            ),
          ),
          if (showUnit)
            TextSpan(
              text: ' $unit',
              // Never smaller than a state's words, as on a bar.
              style: TextStyle(
                fontSize: math.max(size * .45, m.state),
                color: t.muted,
              ),
            ),
        ],
      ),
      maxLines: 1,
      textAlign: TextAlign.center,
    );

    Widget painted(double f) {
      final painter = GaugePainter(
        style: style,
        fraction: f,
        color: color,
        track: t.box,
        bands: needle ? bands : const [],
        needle: needle,
        needleColor: t.text,
      );
      return switch (style) {
        'bar' => _Bar(
          scope: scope,
          name: name,
          value: valueText(m.title),
          painter: painter,
        ),
        'ring' => _Ring(
          scope: scope,
          name: name,
          painter: painter,
          value: valueText,
        ),
        _ => _Classic(
          scope: scope,
          name: name,
          painter: painter,
          value: valueText,
        ),
      };
    }

    final animate =
        !scope.preview &&
        TickerMode.valuesOf(context).enabled &&
        inScrollersSight(context, scrollersAround(context));
    return CardShell(
      scope: scope,
      unavailable: s?.state == 'unavailable',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: runCardAction(
            scope,
            tapAction(card, card.entity),
            card.entity,
          ),
          onLongPress: runCardAction(
            scope,
            holdAction(card, card.entity),
            card.entity,
          ),
          child: Padding(
            padding: EdgeInsets.all(m.inset),
            // The value moves to a new reading rather than jumping, or snaps
            // immediately while offscreen.
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: fraction),
              duration: animate
                  ? const Duration(milliseconds: 450)
                  : Duration.zero,
              curve: Curves.easeOutCubic,
              builder: (context, f, _) => painted(f),
            ),
          ),
        ),
      ),
    );
  }
}

/// A segment's stretch of the track, as fractions of the range.
typedef GaugeBand = ({double from, double to, Color color});

/// The half circle Home Assistant draws: its thickness and where it sits
/// in a box of [size], as wide as twice its radius.
({Offset center, double radius, double stroke}) classicGauge(Size size) {
  final outer = math.max(
    1.0,
    math.min(size.width / 2, size.height * .94).toDouble(),
  );
  final stroke = outer * .2;
  return (
    center: Offset(size.width / 2, size.height / 2 + outer / 2),
    radius: outer - stroke / 2,
    stroke: stroke,
  );
}

/// The ring, open at the bottom as a thermostat's: its thickness and where
/// it sits in a box of [size].
({Offset center, double radius, double stroke}) ringGauge(Size size) {
  final outer = math.max(1.0, size.shortestSide / 2);
  final stroke = outer * .15;
  return (
    center: size.center(Offset.zero),
    radius: outer - stroke / 2,
    stroke: stroke,
  );
}

/// Where the ring starts, in degrees clockwise from three o'clock, and how
/// far it sweeps.
const _ringStart = 135.0, _ringSweep = 270.0;

/// A gauge's track, the value or the segments along it, and the needle.
class GaugePainter extends CustomPainter {
  GaugePainter({
    required this.style,
    required this.fraction,
    required this.color,
    required this.track,
    required this.bands,
    required this.needle,
    required this.needleColor,
  });

  final String style;
  final double fraction;
  final Color color;
  final Color track;

  /// The segments drawn along the whole track, with a needle.
  final List<GaugeBand> bands;
  final bool needle;
  final Color needleColor;

  static double _rad(double deg) => deg * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final f = fraction.clamp(0.0, 1.0);
    switch (style) {
      case 'bar':
        _paintBar(canvas, size, f);
      case 'ring':
        _paintArc(canvas, size, f, ring: true);
      default:
        _paintArc(canvas, size, f, ring: false);
    }
  }

  void _paintArc(Canvas canvas, Size size, double f, {required bool ring}) {
    final g = ring ? ringGauge(size) : classicGauge(size);
    final start = ring ? _ringStart : 180.0;
    final sweep = ring ? _ringSweep : 180.0;
    final rect = Rect.fromCircle(center: g.center, radius: g.radius);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = g.stroke
      ..strokeCap = StrokeCap.butt;
    Offset at(double x, [double? r]) {
      final a = _rad(start + sweep * x);
      return g.center + Offset(math.cos(a), math.sin(a)) * (r ?? g.radius);
    }

    // The ring's ends are round, as a thermostat's: a dot on each end in
    // the color that reaches it.
    void cap(double x, Color c) {
      if (ring) canvas.drawCircle(at(x), g.stroke / 2, Paint()..color = c);
    }

    void arc(double from, double to, Color c) => canvas.drawArc(
      rect,
      _rad(start + sweep * from),
      _rad(sweep * (to - from)),
      false,
      line..color = c,
    );

    arc(0, 1, track);
    cap(0, track);
    cap(1, track);
    if (needle) {
      for (final b in bands) {
        arc(b.from, b.to, b.color);
        if (b.from == 0) cap(0, b.color);
        if (b.to == 1) cap(1, b.color);
      }
      if (ring) {
        // A knob on the ring, as a thermostat's target.
        final k = at(f);
        canvas.drawCircle(k, g.stroke / 2 + 2, Paint()..color = Colors.white);
        canvas.drawCircle(
          k,
          g.stroke / 2 + 2,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(2, g.stroke * .22)
            ..color = needleColor,
        );
      } else {
        // Home Assistant's needle: a thin wedge from inside the arc out
        // across it, leaving the middle for the value.
        final a = _rad(start + sweep * f);
        final dir = Offset(math.cos(a), math.sin(a));
        final side = Offset(-dir.dy, dir.dx);
        final inner = g.radius - g.stroke * 1.4;
        final tip = g.center + dir * (g.radius + g.stroke / 2);
        final base = g.center + dir * inner;
        final half = math.max(1.5, g.stroke * .16);
        canvas.drawPath(
          Path()
            ..moveTo(tip.dx, tip.dy)
            ..lineTo(base.dx + side.dx * half, base.dy + side.dy * half)
            ..lineTo(base.dx - side.dx * half, base.dy - side.dy * half)
            ..close(),
          Paint()..color = needleColor,
        );
      }
      return;
    }
    if (f > 0) {
      arc(0, f, color);
      cap(0, color);
      cap(f, color);
    }
  }

  void _paintBar(Canvas canvas, Size size, double f) {
    final h = size.height;
    final radius = Radius.circular(h / 2);
    final whole = RRect.fromRectAndRadius(Offset.zero & size, radius);
    canvas.drawRRect(whole, Paint()..color = track);
    if (needle) {
      canvas.save();
      canvas.clipRRect(whole);
      for (final b in bands) {
        canvas.drawRect(
          Rect.fromLTRB(b.from * size.width, 0, b.to * size.width, h),
          Paint()..color = b.color,
        );
      }
      canvas.restore();
      // A marker across the bar at the value.
      final w = math.max(4.0, h * .4);
      final x = (f * size.width).clamp(w / 2, size.width - w / 2);
      final marker = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(x, h / 2), width: w, height: h + 8),
        Radius.circular(w / 2),
      );
      canvas.drawRRect(marker, Paint()..color = Colors.white);
      canvas.drawRRect(
        marker,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = needleColor,
      );
      return;
    }
    if (f > 0) {
      final w = math.max(h, f * size.width);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), radius),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(GaugePainter old) =>
      old.style != style ||
      old.fraction != fraction ||
      old.color != color ||
      old.track != track ||
      old.needle != needle ||
      old.needleColor != needleColor ||
      !_sameBands(old.bands, bands);

  static bool _sameBands(List<GaugeBand> a, List<GaugeBand> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Home Assistant's look: the half circle with the value inside it and the
/// name under it.
class _Classic extends StatelessWidget {
  const _Classic({
    required this.scope,
    required this.name,
    required this.painter,
    required this.value,
  });

  final CardScope scope;
  final String name;
  final GaugePainter painter;
  final Widget Function(double size) value;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: LayoutBuilder(
          builder: (context, box) {
            final g = classicGauge(box.biggest);
            final inner = g.radius - g.stroke / 2;
            return Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(child: CustomPaint(painter: painter)),
                Positioned(
                  left: g.center.dx - inner * .78,
                  width: inner * 1.56,
                  top: g.center.dy - inner * .62,
                  height: inner * .62,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.bottomCenter,
                    child: value(inner * .5),
                  ),
                ),
              ],
            );
          },
        ),
      ),
      if (name.isNotEmpty) ...[
        SizedBox(height: scope.metrics.gap / 2),
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: scope.secondaryText,
        ),
      ],
    ],
  );
}

/// A ring open at the bottom, the value in its middle and the name in the
/// opening.
class _Ring extends StatelessWidget {
  const _Ring({
    required this.scope,
    required this.name,
    required this.painter,
    required this.value,
  });

  final CardScope scope;
  final String name;
  final GaugePainter painter;
  final Widget Function(double size) value;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final g = ringGauge(box.biggest);
      final inner = g.radius - g.stroke / 2;
      final outer = g.radius + g.stroke / 2;
      return Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: CustomPaint(painter: painter)),
          Positioned(
            left: g.center.dx - inner * .8,
            width: inner * 1.6,
            top: g.center.dy - inner * .5,
            height: inner * .9,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: value(inner * .55),
            ),
          ),
          if (name.isNotEmpty)
            Positioned(
              left: g.center.dx - outer * .55,
              width: outer * 1.1,
              top: g.center.dy + outer * .62,
              height: outer * .38,
              child: Center(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: scope.secondaryText.copyWith(
                    fontSize: math.min(
                      scope.metrics.state,
                      math.max(9.0, outer * .17),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// The name and value on a line, with the bar under them.
class _Bar extends StatelessWidget {
  const _Bar({
    required this.scope,
    required this.name,
    required this.value,
    required this.painter,
  });

  final CardScope scope;
  final String name;
  final Widget value;
  final GaugePainter painter;

  @override
  Widget build(BuildContext context) {
    final m = scope.metrics;
    final thickness = (m.gap * 1.5).clamp(10.0, 16.0);
    return Padding(
      // A bar under its name stands where a card's words do, further in
      // than a dial.
      padding: EdgeInsets.symmetric(horizontal: m.pad - m.inset),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: scope.bodyText,
                ),
              ),
              SizedBox(width: m.gap),
              Flexible(
                child: FittedBox(fit: BoxFit.scaleDown, child: value),
              ),
            ],
          ),
          SizedBox(height: m.gap),
          SizedBox(
            height: thickness,
            child: RepaintBoundary(child: CustomPaint(painter: painter)),
          ),
        ],
      ),
    );
  }
}
