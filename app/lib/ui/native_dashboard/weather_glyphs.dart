import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// A Home Assistant weather condition drawn as a calm, flat picture: a
/// warm sun, soft clouds, blue rain and snow, an amber bolt. [night] draws
/// a partly cloudy sky with the moon. [dark] is the card's own darkness,
/// which sets how strongly the clouds are outlined.
class WeatherGlyph extends StatelessWidget {
  const WeatherGlyph({
    super.key,
    required this.condition,
    required this.size,
    this.night = false,
    this.dark = false,
  });

  final String? condition;
  final double size;
  final bool night;
  final bool dark;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.square(size),
      painter: WeatherGlyphPainter(
        condition: condition,
        night: night,
        dark: dark,
      ),
    ),
  );
}

/// Paints a [WeatherGlyph] in a 64 by 64 box scaled to its size.
class WeatherGlyphPainter extends CustomPainter {
  const WeatherGlyphPainter({
    required this.condition,
    this.night = false,
    this.dark = false,
  });

  final String? condition;
  final bool night;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height) / 64;
    canvas
      ..save()
      ..translate((size.width - 64 * s) / 2, (size.height - 64 * s) / 2)
      ..scale(s);
    _draw(canvas);
    canvas.restore();
  }

  void _draw(Canvas c) {
    switch (condition) {
      case 'sunny':
        _sun(c, const Offset(32, 32), 1);
      case 'clear-night':
        _moon(c, const Offset(32, 32), 1);
      case 'partlycloudy':
        if (night) {
          _moon(c, const Offset(24, 24), .68);
        } else {
          _sun(c, const Offset(24, 25), .72);
        }
        _cloud(c, const Offset(5, 7), .86);
      case 'cloudy':
        _cloud(c, const Offset(9, -7), .74, back: true);
        _cloud(c, const Offset(-3, 5), .96);
      case 'fog':
        _cloud(c, const Offset(0, -5), 1);
        _lines(c, const [(16.0, 48.0, 48.0), (22.0, 54.5, 42.0)]);
      case 'rainy':
        _cloud(c, const Offset(0, -6), 1);
        _drops(c, const [24, 32, 40], 44, 6);
      case 'pouring':
        _cloud(c, const Offset(0, -7), 1, back: true);
        _drops(c, const [21, 29, 37, 45], 43, 10);
      case 'snowy':
        _cloud(c, const Offset(0, -6), 1);
        _flakes(c, const [Offset(23, 49), Offset(32, 55), Offset(41, 49)]);
      case 'snowy-rainy':
        _cloud(c, const Offset(0, -6), 1);
        _drops(c, const [24, 40], 44, 6);
        _flakes(c, const [Offset(32, 53)]);
      case 'hail':
        _cloud(c, const Offset(0, -6), 1);
        _hail(c, const [Offset(24, 49), Offset(32, 55), Offset(40, 49)]);
      case 'lightning':
        _cloud(c, const Offset(0, -7), 1, storm: true);
        _bolt(c, const Offset(0, 0));
      case 'lightning-rainy':
        _cloud(c, const Offset(0, -7), 1, storm: true);
        _drops(c, const [21, 43], 43, 7);
        _bolt(c, const Offset(0, 0));
      case 'windy':
        _wind(c, const Offset(0, 0));
      case 'windy-variant':
        _cloud(c, const Offset(-2, -9), .9);
        _wind(c, const Offset(0, 14), short: true);
      case 'exceptional':
        _warning(c);
      default:
        _cloud(c, const Offset(0, 3), 1);
    }
  }

  // ── Pieces ───────────────────────────────────────────────────────

  static const _sunTop = Color(0xFFFCD34D);
  static const _sunBottom = Color(0xFFF59E0B);
  static const _ray = Color(0xFFFBBF24);
  static const _blueTop = Color(0xFF60A5FA);
  static const _blueBottom = Color(0xFF2563EB);
  static const _ice = Color(0xFF93C5E5);
  static const _mist = Color(0xFFC3CAD5);

  /// Fills [shape] with a gradient from [from] at [a] to [to] at [b], each
  /// color held past its end.
  ///
  /// The gradient is drawn straight down the bounds of the shape, in a frame
  /// turned so that [a] to [b] points down, with the colors it has where
  /// those bounds begin and end. Impeller draws a gradient that spans the
  /// bounds of its shape along one axis from the colors of its corners. Any
  /// other one goes through a shader that the PowerVR Rogue driver of
  /// Android 10 fills with red and black blocks on OpenGL ES, seen on a
  /// GE8300 and a GE8322 (flutter/flutter#179268). The driver of Android 13
  /// draws it right.
  void _fill(Canvas c, Path shape, Offset a, Offset b, Color from, Color to) {
    final run = b - a;
    final length = run.distance;
    if (length <= 0) return;
    final frame = Matrix4.identity()
      ..translateByDouble(a.dx, a.dy, 0, 1)
      ..rotateZ(math.atan2(-run.dx, run.dy));
    final local = shape.transform(Matrix4.inverted(frame).storage);
    final box = local.getBounds();
    if (box.height <= 0) return;
    Color at(double y) => Color.lerp(from, to, (y / length).clamp(0.0, 1.0))!;
    final stops = <double>[0];
    final colors = <Color>[at(box.top)];
    for (final (y, color) in [(0.0, from), (length, to)]) {
      if (y > box.top && y < box.bottom) {
        stops.add((y - box.top) / box.height);
        colors.add(color);
      }
    }
    stops.add(1);
    colors.add(at(box.bottom));
    c
      ..save()
      ..transform(frame.storage)
      ..drawPath(
        local,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
            stops: stops,
          ).createShader(box),
      )
      ..restore();
  }

  /// The sun: a warm disc with eight short rays, at [at] scaled by [k].
  void _sun(Canvas c, Offset at, double k) {
    final core = 10.5 * k;
    final ray = Paint()
      ..color = _ray
      ..strokeWidth = 2.6 * k
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      final d = Offset(math.cos(a), math.sin(a));
      c.drawLine(at + d * (core + 4.5 * k), at + d * (core + 10 * k), ray);
    }
    final disc = Rect.fromCircle(center: at, radius: core);
    _fill(
      c,
      Path()..addOval(disc),
      disc.topLeft,
      disc.bottomRight,
      _sunTop,
      _sunBottom,
    );
    c.drawCircle(
      at,
      core,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8 * k
        ..color = const Color(0xFFF8AF18),
    );
  }

  static final Path _unitMoon = Path.combine(
    PathOperation.difference,
    Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 15)),
    Path()..addOval(Rect.fromCircle(center: const Offset(9, -7), radius: 12.5)),
  );

  static final Path _unitCloud = () {
    Rect circle(double x, double y, double r) =>
        Rect.fromCircle(center: Offset(x, y), radius: r);
    var shape = Path()
      ..addRRect(RRect.fromLTRBR(10, 33, 54, 46, const Radius.circular(6.5)));
    for (final o in [
      circle(21, 35.5, 8.5),
      circle(33, 29, 12),
      circle(45.5, 36, 8.5),
    ]) {
      shape = Path.combine(PathOperation.union, shape, Path()..addOval(o));
    }
    return shape;
  }();

  /// The moon: a pale blue crescent, at [at] scaled by [k].
  void _moon(Canvas c, Offset at, double k) {
    final r = 15 * k;
    final m = Matrix4.identity()
      ..translateByDouble(at.dx, at.dy, 0, 1)
      ..scaleByDouble(k, k, 1, 1);
    final moon = _unitMoon.transform(m.storage);
    final box = Rect.fromCircle(center: at, radius: r);
    _fill(
      c,
      moon,
      box.topLeft,
      box.bottomRight,
      const Color(0xFFB4DDF2),
      const Color(0xFF6CB5DA),
    );
    c.drawPath(
      moon,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8 * k
        ..color = const Color(0xFF7DBEDD),
    );
  }

  /// A cloud, its bottom left corner near (10, 46) moved by [by] and
  /// scaled by [k] from its middle. [back] is a grayer cloud behind or a
  /// heavy rain cloud, [storm] a dark thundercloud.
  void _cloud(
    Canvas c,
    Offset by,
    double k, {
    bool back = false,
    bool storm = false,
  }) {
    const middle = Offset(32, 33);
    final m = Matrix4.identity()
      ..translateByDouble(middle.dx + by.dx, middle.dy + by.dy, 0, 1)
      ..scaleByDouble(k, k, 1, 1)
      ..translateByDouble(-middle.dx, -middle.dy, 0, 1);
    final shape = _unitCloud.transform(m.storage);
    final box = shape.getBounds();
    final (top, bottom, rim) = storm
        ? (
            const Color(0xFF9CA3AF),
            const Color(0xFF6B7280),
            const Color(0xFF7B8494),
          )
        : back
        ? (
            const Color(0xFFE6ECF4),
            const Color(0xFFC5CFDD),
            dark ? const Color(0xFFD3DBE6) : const Color(0xFFAFBBCC),
          )
        : (
            const Color(0xFFF7FAFE),
            const Color(0xFFDDE7F5),
            dark ? const Color(0xFFE6EEF9) : const Color(0xFFB9C7DA),
          );
    c
      ..drawPath(
        shape,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [top, bottom],
          ).createShader(box),
      )
      ..drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = dark ? .7 : 1.1
          ..color = rim,
      );
  }

  /// Raindrops: short slanted strokes with round ends starting at [top] at
  /// each x, filled as one shape.
  void _drops(Canvas c, List<double> xs, double top, double length) {
    const half = 1.4;
    final run = Offset(-length * .3, length);
    final lean = run.direction;
    final drops = Path();
    for (final x in xs) {
      final start = Offset(x, top);
      drops
        ..arcTo(
          Rect.fromCircle(center: start, radius: half),
          lean + math.pi / 2,
          math.pi,
          true,
        )
        ..arcTo(
          Rect.fromCircle(center: start + run, radius: half),
          lean - math.pi / 2,
          math.pi,
          false,
        )
        ..close();
    }
    _fill(
      c,
      drops,
      Offset(0, top),
      Offset(0, top + length),
      _blueTop,
      _blueBottom,
    );
  }

  /// Snowflakes: three crossing strokes around each point.
  void _flakes(Canvas c, List<Offset> at) {
    final paint = Paint()
      ..color = _ice
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    for (final p in at) {
      for (var i = 0; i < 3; i++) {
        final a = math.pi / 2 + i * math.pi / 3;
        final d = Offset(math.cos(a), math.sin(a)) * 3.6;
        c.drawLine(p - d, p + d, paint);
      }
    }
  }

  /// Hailstones: small pale balls.
  void _hail(Canvas c, List<Offset> at) {
    for (final p in at) {
      c
        ..drawCircle(p, 2.6, Paint()..color = _ice)
        ..drawCircle(
          p,
          2.6,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = .7
            ..color = const Color(0xFF6FAFD3),
        );
    }
  }

  /// A lightning bolt under the cloud.
  void _bolt(Canvas c, Offset by) {
    final bolt = Path()
      ..moveTo(35, 38)
      ..lineTo(26.5, 50.5)
      ..lineTo(32, 50.5)
      ..lineTo(28.5, 61)
      ..lineTo(39.5, 46.5)
      ..lineTo(33.8, 46.5)
      ..lineTo(37.5, 38)
      ..close();
    final shape = bolt.shift(by);
    c
      ..drawPath(
        shape,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_sunTop, _sunBottom],
          ).createShader(shape.getBounds()),
      )
      ..drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .8
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0xFFF6A823),
      );
  }

  /// Level strokes of mist: (from x, at y, to x).
  void _lines(Canvas c, List<(double, double, double)> lines) {
    final paint = Paint()
      ..color = _mist
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (final (from, y, to) in lines) {
      c.drawLine(Offset(from, y), Offset(to, y), paint);
    }
  }

  /// Gusts: strokes that curl at their end, moved by [by].
  void _wind(Canvas c, Offset by, {bool short = false}) {
    final paint = Paint()
      ..color = _mist
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    Path gust(double from, double y, double to, double curl, bool up) {
      final p = Path()
        ..moveTo(from, y)
        ..lineTo(to, y);
      p.arcTo(
        Rect.fromCircle(
          center: Offset(to, up ? y - curl : y + curl),
          radius: curl,
        ),
        up ? math.pi / 2 : -math.pi / 2,
        up ? -math.pi * 1.5 : math.pi * 1.5,
        false,
      );
      return p.shift(by);
    }

    if (!short) c.drawPath(gust(12, 24, 40, 5, true), paint);
    c
      ..drawPath(gust(9, short ? 34 : 33, 47, 5.5, true), paint)
      ..drawPath(gust(15, short ? 43 : 42, 35, 4.5, false), paint);
  }

  /// A warning sign for exceptional weather.
  void _warning(Canvas c) {
    // The triangle grown by 2.5 with round corners: an arc around each
    // corner from the way out of one side to the way out of the next.
    const corners = [Offset(32, 12), Offset(54, 51), Offset(10, 51)];
    final sign = Path();
    for (var i = 0; i < 3; i++) {
      final corner = corners[i];
      final from = (corner - corners[(i + 2) % 3]).direction - math.pi / 2;
      final to = (corners[(i + 1) % 3] - corner).direction - math.pi / 2;
      sign.arcTo(
        Rect.fromCircle(center: corner, radius: 2.5),
        from,
        (to - from) % (2 * math.pi),
        i == 0,
      );
    }
    sign.close();
    _fill(
      c,
      sign,
      const Offset(0, 12),
      const Offset(0, 51),
      _sunTop,
      _sunBottom,
    );
    final mark = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..strokeWidth = 3.6
      ..strokeCap = StrokeCap.round;
    c
      ..drawLine(const Offset(32, 26), const Offset(32, 38), mark)
      ..drawCircle(const Offset(32, 45), 2.1, Paint()..color = mark.color);
  }

  @override
  bool shouldRepaint(WeatherGlyphPainter old) =>
      old.condition != condition || old.night != night || old.dark != dark;
}
