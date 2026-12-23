import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../managers/native_dashboards/entity_store.dart';
import '../weather_mood_screensaver.dart';
import 'glass_material.dart';

/// The four skies of a [WeatherScene].
enum SkyTime { dawn, day, dusk, night }

/// Which sky it is time for: dawn and dusk while the Weather Mood
/// screensaver has its own, told apart by whether the sun rises. Without a
/// [sun] entity the local time says.
SkyTime skyTimeOf(EntityState? sun, DateTime now, {String? condition}) {
  final state = sun?.state;
  final elevation = sun?.attributes['elevation'];
  final twilight = weatherMoodTwilight(
    state,
    now,
    elevation: elevation is num ? elevation.toDouble() : null,
  );
  if (twilight >= .5) {
    final rising = sun?.attributes['rising'];
    return (rising is bool ? rising : now.hour < 12)
        ? SkyTime.dawn
        : SkyTime.dusk;
  }
  // A clear night is one, whatever the sun entity makes of the hour.
  return condition == 'clear-night' || weatherMoodNight(state, now)
      ? SkyTime.night
      : SkyTime.day;
}

/// The sky a Clock and weather card can show its time over. Each weather
/// condition has a scene at dawn, by day, at dusk and at night, dimmer on a
/// dark card. It is drawn from a few shapes in units of its height and from
/// its right edge, so there is no picture file and it fits a card of any
/// width with the time at its left.
class WeatherScene extends StatelessWidget {
  const WeatherScene({
    super.key,
    required this.condition,
    required this.time,
    required this.dark,
  });

  /// Home Assistant's weather condition, or null for a few clouds.
  final String? condition;
  final SkyTime time;

  /// Whether the card is dark.
  final bool dark;

  /// The color for words on the scene: dark or white, by its sky.
  static Color ink(String? condition, SkyTime time, bool dark) =>
      _Tones.of(_known(condition), time, dark).ink;

  static String _known(String? condition) => switch (condition) {
    'sunny' || 'clear-night' => 'clear',
    null => 'partlycloudy',
    _ when _weather.containsKey(condition) => condition,
    _ => 'exceptional',
  };

  @override
  Widget build(BuildContext context) {
    final painter = _ScenePainter(_known(condition), time, dark);
    return ExcludeSemantics(
      // On a glass card the sky is under the glass, which has its edges
      // all around the card then and not just below the sky.
      child: GlassScene.maybeOf(context) != null
          ? UnderGlass(painter: painter)
          : RepaintBoundary(
              child: CustomPaint(
                painter: painter,
                child: const SizedBox.expand(),
              ),
            ),
    );
  }
}

typedef _Palette = ({
  Color skyTop,
  Color skyMid,
  Color skyLow,
  Color body,
  Color halo,
  Color top,
  Color foot,
  Color grey,
  Color glow,
});

/// A sky's colors from top to bottom, its sun or moon and the halo around
/// it, a cloud's top and foot, and the grey and the glow of a covered sky.
const _light = <SkyTime, _Palette>{
  SkyTime.dawn: (
    skyTop: Color(0xFFB4BCD6),
    skyMid: Color(0xFFE2CBD0),
    skyLow: Color(0xFFFAE0C6),
    body: Color(0xFFF2A97C),
    halo: Color(0xFFFFE9CF),
    top: Color(0xFFFFF7F1),
    foot: Color(0xFFF0C6BA),
    grey: Color(0xFFCFC8CC),
    glow: Color(0xFFF9D3B4),
  ),
  SkyTime.day: (
    skyTop: Color(0xFFA9C8DB),
    skyMid: Color(0xFFCBDFE6),
    skyLow: Color(0xFFEDF1EA),
    body: Color(0xFFF3C364),
    halo: Color(0xFFFFF3D2),
    top: Color(0xFFFFFFFF),
    foot: Color(0xFFD8E3E8),
    grey: Color(0xFFC6D0D4),
    glow: Color(0xFFF2F4EE),
  ),
  SkyTime.dusk: (
    skyTop: Color(0xFF50517A),
    skyMid: Color(0xFF7F5C81),
    skyLow: Color(0xFFE3936F),
    body: Color(0xFFF7AE74),
    halo: Color(0xFFFFC79B),
    top: Color(0xFFA2819B),
    foot: Color(0xFFEBA489),
    grey: Color(0xFF6F687F),
    glow: Color(0xFFD98F74),
  ),
  SkyTime.night: (
    skyTop: Color(0xFF1F273C),
    skyMid: Color(0xFF2E3951),
    skyLow: Color(0xFF4A5872),
    body: Color(0xFFF4E8C8),
    halo: Color(0xFFC9D2E6),
    top: Color(0xFF7C89A5),
    foot: Color(0xFF4C5974),
    grey: Color(0xFF323B4E),
    glow: Color(0xFF66738E),
  ),
};

const _dark = <SkyTime, _Palette>{
  SkyTime.dawn: (
    skyTop: Color(0xFF3A3F58),
    skyMid: Color(0xFF66566A),
    skyLow: Color(0xFFA5806D),
    body: Color(0xFFEBAA7E),
    halo: Color(0xFFE7B894),
    top: Color(0xFFB49CA3),
    foot: Color(0xFF8F6C6B),
    grey: Color(0xFF5C5661),
    glow: Color(0xFFA37D6C),
  ),
  SkyTime.day: (
    skyTop: Color(0xFF34505F),
    skyMid: Color(0xFF486673),
    skyLow: Color(0xFF6A848C),
    body: Color(0xFFEBC57C),
    halo: Color(0xFFE9D8AC),
    top: Color(0xFFB4C4CB),
    foot: Color(0xFF728993),
    grey: Color(0xFF55666E),
    glow: Color(0xFF87999D),
  ),
  SkyTime.dusk: (
    skyTop: Color(0xFF2B2B44),
    skyMid: Color(0xFF523E58),
    skyLow: Color(0xFF9A624F),
    body: Color(0xFFEA9C6C),
    halo: Color(0xFFE8A77F),
    top: Color(0xFF755A72),
    foot: Color(0xFFA66E5D),
    grey: Color(0xFF433E4D),
    glow: Color(0xFF8A5A4D),
  ),
  SkyTime.night: (
    skyTop: Color(0xFF10141F),
    skyMid: Color(0xFF19202F),
    skyLow: Color(0xFF2A3447),
    body: Color(0xFFE9DDBB),
    halo: Color(0xFF8B97AF),
    top: Color(0xFF4D5970),
    foot: Color(0xFF2B3549),
    grey: Color(0xFF1D232F),
    glow: Color(0xFF3C475C),
  ),
};

/// How grey each condition makes the sky, how dark a storm makes it and how
/// much of the sun or the moon glows through.
const _weather = <String, ({double grey, double storm, double glow})>{
  'clear': (grey: 0, storm: 0, glow: 0),
  'partlycloudy': (grey: .06, storm: 0, glow: 0),
  'cloudy': (grey: .55, storm: 0, glow: .5),
  'fog': (grey: .62, storm: 0, glow: .7),
  'exceptional': (grey: .18, storm: 0, glow: .3),
  'rainy': (grey: .68, storm: .16, glow: .3),
  'pouring': (grey: .86, storm: .26, glow: 0),
  'lightning': (grey: .8, storm: .96, glow: .12),
  'lightning-rainy': (grey: .88, storm: 1, glow: .05),
  'snowy': (grey: .5, storm: 0, glow: .6),
  'snowy-rainy': (grey: .7, storm: .12, glow: .3),
  'hail': (grey: .8, storm: .2, glow: .15),
  'windy': (grey: .05, storm: 0, glow: 0),
  'windy-variant': (grey: .5, storm: .06, glow: .3),
};

Color _mix(Color a, Color b, double k) =>
    Color.lerp(a, b, k.clamp(0.0, 1.0).toDouble())!;

/// The colors of one scene.
class _Tones {
  _Tones._({
    required this.sky,
    required this.body,
    required this.halo,
    required this.top,
    required this.foot,
    required this.glow,
    required this.glowing,
    required this.storm,
  });

  factory _Tones.of(String condition, SkyTime time, bool dark) {
    final p = (dark ? _dark : _light)[time]!;
    final w = _weather[condition]!;
    final base = dark ? const Color(0xFF1E242B) : const Color(0xFF525E6A);
    final storm = switch (time) {
      SkyTime.night => _mix(
        base,
        dark ? const Color(0xFF0B0E14) : const Color(0xFF151A24),
        .75,
      ),
      SkyTime.dusk => _mix(
        base,
        dark ? const Color(0xFF1B1722) : const Color(0xFF3A3247),
        .6,
      ),
      SkyTime.dawn => _mix(
        base,
        dark ? const Color(0xFF2A242C) : const Color(0xFF6A5E6C),
        .5,
      ),
      SkyTime.day => base,
    };
    Color sky(Color c, double grey, double dim) =>
        _mix(_mix(c, p.grey, w.grey * grey), storm, w.storm * dim);
    var colors = [
      sky(p.skyTop, 1, 1.1),
      sky(p.skyMid, 1, .9),
      sky(p.skyLow, .8, .6),
    ];
    // Snow is white, so a bright sky behind it is a little deeper.
    if (condition == 'snowy' &&
        !dark &&
        (time == SkyTime.day || time == SkyTime.dawn)) {
      colors = [for (final c in colors) _mix(c, const Color(0xFFB7C6CF), .35)];
    }
    return _Tones._(
      sky: colors,
      body: p.body,
      halo: p.halo,
      top: _mix(_mix(p.top, p.grey, w.grey * .35), storm, w.storm * .62),
      foot: _mix(_mix(p.foot, p.grey, w.grey * .55), storm, w.storm * .85),
      glow: _mix(p.glow, storm, w.storm * .5),
      glowing: w.glow,
      storm: w.storm,
    );
  }

  final List<Color> sky;
  final Color body, halo, top, foot, glow;
  final double glowing, storm;

  static const _black = Color(0xFF35373B);

  /// Whichever of dark and white reads better over the part of the sky the
  /// words are on, its upper two thirds.
  Color get ink {
    double worst(Color c) {
      final own = c.computeLuminance();
      var least = double.infinity;
      for (var i = 0; i <= 8; i++) {
        final at = .66 * i / 8;
        final behind =
            (at < .55
                    ? _mix(sky[0], sky[1], at / .55)
                    : _mix(sky[1], sky[2], (at - .55) / .45))
                .computeLuminance();
        least = math.min(
          least,
          (math.max(own, behind) + .05) / (math.min(own, behind) + .05),
        );
      }
      return least;
    }

    return worst(_black) >= worst(Colors.white) ? _black : Colors.white;
  }
}

/// A cloud: its rounded foot, and the round tops on it as x, y and radius.
typedef _Cloud = ({RRect foot, List<(double, double, double)> tops});

final _Cloud _full = (
  foot: RRect.fromLTRBR(0, 24, 104, 50, const Radius.circular(13)),
  tops: const [(30, 24, 17), (56, 17, 24), (82, 27, 15)],
);
final _Cloud _long = (
  foot: RRect.fromLTRBR(0, 28, 146, 54, const Radius.circular(13)),
  tops: const [(28, 29, 16), (56, 20, 22), (90, 16, 27), (120, 30, 16)],
);
final _Cloud _small = (
  foot: RRect.fromLTRBR(0, 17, 66, 35, const Radius.circular(9)),
  tops: const [(22, 17, 12), (41, 14, 15)],
);

class _ScenePainter extends CustomPainter {
  const _ScenePainter(this.condition, this.time, this.dark);

  final String condition;
  final SkyTime time;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final scale = size.height / _Scene.h;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..scale(scale);
    _Scene(
      canvas,
      size.width / scale,
      condition,
      time,
      dark,
      _Tones.of(condition, time, dark),
    ).draw();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.condition != condition || old.time != time || old.dark != dark;
}

/// One drawing of a scene, [w] wide in units where it is [h] high.
class _Scene {
  _Scene(this.canvas, this.w, this.condition, this.time, this.dark, this.t)
    : _aside = ((380 - w) * .7).clamp(0.0, 90.0).toDouble();

  static const h = 140.0;

  final Canvas canvas;
  final double w;
  final String condition;
  final SkyTime time;
  final bool dark;
  final _Tones t;

  /// How far a narrow card moves its scene out at the right, to leave the
  /// words their room.
  final double _aside;

  bool get _night => time == SkyTime.night;
  bool get _low => time == SkyTime.dawn || time == SkyTime.dusk;

  /// What is behind the nearest clouds: fainter, closer to the sky.
  late final Color _back = _mix(t.top, t.sky[1], .5);
  late final Color _backFoot = _mix(t.foot, t.sky[2], .5);

  double x(double fromRight) => w - fromRight + _aside;

  void draw() {
    _fill(
      Path()..addRect(Rect.fromLTWH(0, 0, w, h)),
      t.sky,
      stops: const [0, .55, 1],
    );
    if (t.glowing > 0) {
      _low
          ? _glow(Offset(x(110), 118), 190, t.glow, .95 * t.glowing)
          : _glow(Offset(x(96), 40), 150, t.glow, .95 * t.glowing);
    }
    switch (condition) {
      case 'clear':
        if (_night) _stars();
        _sunOrMoon();
        if (_low) _strata();
      case 'partlycloudy':
        if (_night) _stars(.7);
        _sunOrMoon(
          at: switch (time) {
            SkyTime.dawn => (128, 74, 21),
            SkyTime.dusk => (128, 76, 24),
            _ => null,
          },
        );
        if (_low) {
          _bars([(262, 131, 300, 12, .57)], _mix(t.top, t.foot, .7));
          _behind(_small, 200, 88, .9, .9);
          _behind(_small, 60, 30, .9, .92);
          _cloud(_full, 126, 78, 1.05);
        } else {
          _behind(_small, 200, 26, .9, .9);
          _cloud(_full, 170, 62, 1);
          _cloud(_small, 62, 60, .9, opacity: .92);
        }
      case 'cloudy':
        _behind(_long, 232, 4, .8, .75);
        _behind(_full, 84, 0, .95, .85);
        _cloud(
          _full,
          176,
          22,
          .95,
          foot: _mix(t.top, t.foot, .7),
          opacity: .95,
        );
        _bank(110, 74, 5, _mix(_back, t.top, .3), _backFoot, .8, 1.1);
        _bank(118, 92, 8, _mix(t.top, _back, .25), t.foot, .95);
        _bank(127, 112, 21, t.top, t.foot);
      case 'fog':
        _sunOrMoon(rings: false, veil: .55);
        _bars([
          (236, 34, 150, 10, .38),
          (120, 50, 140, 12, .42),
          (250, 66, 190, 13, .46),
          (150, 84, 170, 13, .52),
          (300, 101, 230, 14, .55),
          (w + 20 + _aside, 115, w - 150, 13, .5),
          (110, 116, 150, 13, .6),
          (w + 20 + _aside, 127, w + 60, 26, .75),
        ], t.top);
      case 'exceptional':
        if (_night) _stars(.5, .8);
        _ringed();
        _bars([
          (250, 24, 120, 5, .5),
          (120, 16, 100, 4, .45),
          (270, 118, 180, 7, .6),
          (150, 128, 190, 9, .65),
          (64, 108, 90, 5, .5),
        ], t.top);
      case 'rainy':
        _rain(26);
        _deck();
      case 'pouring':
        _rain(56, from: 262, top: 50, long: (15, 26), thick: (1.7, 2.6));
        _deck(heavy: true);
      case 'lightning':
        _deck(heavy: true);
        _bolt(118, 40, 1.3);
        _bolt(52, 42, .8, .75);
      case 'lightning-rainy':
        _rain(42, from: 250, top: 50, long: (13, 21), thick: (1.6, 2.3));
        _deck(heavy: true);
        _bolt(112, 40, 1.3);
      case 'snowy':
        _deck();
        _snow(34, 52);
      case 'snowy-rainy':
        _rain(16);
        _deck();
        _snow(17, 56);
      case 'hail':
        _deck(heavy: true);
        _hail();
      case 'windy':
        if (_night) _stars(.7);
        _sunOrMoon();
        _cloud(_small, 70, _low ? 40 : 66, .85, opacity: .95);
        _gusts(const [
          (178, 62, 58, 9, true),
          (180, 84, 134, 12, true),
          (150, 100, 96, 8, false),
          (290, 118, 176, 10, true),
        ]);
      case 'windy-variant':
        _behind(_long, 238, 0, .8, .8);
        _cloud(_full, 90, 4, 1);
        _cloud(_full, 176, 24, .85, foot: _mix(t.top, t.foot, .7));
        _gusts(const [
          (178, 78, 62, 9, true),
          (178, 96, 130, 12, true),
          (300, 114, 150, 9, false),
          (120, 118, 74, 8, true),
        ]);
    }
  }

  /// [path] filled from its top to its bottom. The gradient is vertical
  /// and as tall as the path, which every graphics driver draws right
  /// where Impeller's other gradients leave blocks on some.
  void _fill(
    Path path,
    List<Color> colors, {
    List<double>? stops,
    double opacity = 1,
  }) {
    final box = path.getBounds();
    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(box.topLeft, box.bottomLeft, [
          for (final c in colors) c.withValues(alpha: c.a * opacity),
        ], stops),
    );
  }

  /// A round glow, [color] at its middle and nothing at its edge. A fan of
  /// triangles and not a radial gradient, for the same drivers.
  void _glow(Offset at, double radius, Color color, double opacity) {
    const parts = 48;
    canvas.drawVertices(
      ui.Vertices(
        VertexMode.triangleFan,
        [
          at,
          for (var i = 0; i <= parts; i++)
            at + Offset.fromDirection(i * 2 * math.pi / parts, radius),
        ],
        colors: [
          color.withValues(alpha: opacity),
          for (var i = 0; i <= parts; i++) color.withValues(alpha: 0),
        ],
      ),
      BlendMode.dst,
      Paint(),
    );
  }

  void _disc(Offset at, double r, Color color, [double opacity = 1]) => canvas
      .drawCircle(at, r, Paint()..color = color.withValues(alpha: opacity));

  /// A [shape] with its left side [right] from the scene's.
  void _cloud(
    _Cloud shape,
    double right,
    double y,
    double s, {
    Color? top,
    Color? foot,
    double opacity = 1,
  }) {
    final left = x(right), b = shape.foot;
    final path = Path()
      ..addRRect(
        RRect.fromLTRBR(
          left + b.left * s,
          y + b.top * s,
          left + b.right * s,
          y + b.bottom * s,
          Radius.circular(b.tlRadiusX * s),
        ),
      );
    for (final (cx, cy, r) in shape.tops) {
      path.addOval(
        Rect.fromCircle(
          center: Offset(left + cx * s, y + cy * s),
          radius: r * s,
        ),
      );
    }
    final upper = top ?? t.top;
    _fill(
      path,
      [upper, upper, foot ?? t.foot],
      stops: const [0, .45, 1],
      opacity: opacity,
    );
  }

  void _behind(_Cloud shape, double right, double y, double s, double o) =>
      _cloud(shape, right, y, s, top: _back, foot: _backFoot, opacity: o);

  /// The clouds that rain, snow and lightning come from, across the top.
  void _deck({bool heavy = false}) {
    _behind(_long, 236, -22, .9, .7);
    _behind(_full, 150, -12, 1, .8);
    _behind(_full, 40, -16, 1, .8);
    if (heavy) _behind(_long, 150, -26, 1.2, .95);
    _cloud(_full, 198, 3, .92);
    _cloud(_long, 98, -3, .95, foot: _mix(t.top, t.foot, .85));
    if (heavy) _cloud(_small, 128, 21, 1, top: _mix(t.top, t.foot, .25));
  }

  /// Cloud tops from edge to edge, low under the words and rising to the
  /// right.
  void _bank(
    double left,
    double right,
    int seed,
    Color top,
    Color foot, [
    double opacity = 1,
    double size = 1,
  ]) {
    final random = math.Random(seed);
    double pick(double a, double b) => a + (b - a) * random.nextDouble();
    final path = Path();
    var at = -20.0;
    while (at < w + 30) {
      var k = ((at - w * .34) / (w * .5)).clamp(0.0, 1.0);
      k = k * k * (3 - 2 * k);
      final r = pick(13, 25) * size * (.8 + .35 * k);
      final y = left + (right - left) * k + r + pick(-3, 5);
      path
        ..addOval(Rect.fromCircle(center: Offset(at, y), radius: r))
        ..addRect(Rect.fromLTRB(at - r, y, at + r, math.max(y, h) + 2));
      at += r * pick(1.05, 1.4);
    }
    _fill(path, [top, foot], opacity: opacity);
  }

  /// Long thin clouds with round ends: the distance of each from the right,
  /// its top, width, height and opacity.
  void _bars(List<(double, double, double, double, double)> bars, Color color) {
    for (final (right, y, width, height, opacity) in bars) {
      if (width <= height) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x(right), y, width, height),
          Radius.circular(height / 2),
        ),
        Paint()..color = color.withValues(alpha: opacity),
      );
    }
  }

  /// The thin clouds a low sun stands behind.
  void _strata() {
    _bars([
      (230, 112, 150, 6, .82),
      (150, 121, 190, 7, .82),
      (92, 104, 74, 5, .82),
    ], _mix(t.top, t.foot, .35));
    _bars([(262, 131, 300, 12, .82)], _mix(t.top, t.foot, .7));
  }

  /// The sun, low at dawn and larger at dusk, or the moon.
  Offset _sunOrMoon({
    bool rings = true,
    double veil = 1,
    (double, double, double)? at,
  }) {
    final (right, y, r) =
        at ??
        switch (time) {
          SkyTime.dawn => (112.0, 98.0, 23.0),
          SkyTime.day => (92.0, 50.0, 20.0),
          SkyTime.dusk => (108.0, 102.0, 28.0),
          SkyTime.night => (92.0, 46.0, 19.0),
        };
    final center = Offset(x(right), y);
    if (rings) {
      for (final (k, opacity)
          in _night
              ? const [(3.0, .07), (1.9, .10)]
              : const [(4.4, .22), (3.0, .31), (1.95, .44)]) {
        _disc(center, r * k, t.halo, opacity * veil);
      }
    }
    final disc = Rect.fromCircle(center: center, radius: r);
    if (_night) {
      canvas.drawPath(
        Path.combine(
          PathOperation.difference,
          Path()..addOval(disc),
          Path()..addOval(
            Rect.fromCircle(
              center: center + Offset.fromDirection(-.5585, r * .52),
              radius: r * .86,
            ),
          ),
        ),
        Paint()..color = t.body.withValues(alpha: veil),
      );
      return center;
    }
    _disc(center, r, t.body, veil);
    final glow = switch (time) {
      SkyTime.dawn => const [Color(0xB3FFE0B0), Color(0x8CEE8F78)],
      SkyTime.dusk => const [Color(0xB3FFD9A0), Color(0xBFE9745A)],
      _ => null,
    };
    if (glow != null) _fill(Path()..addOval(disc), glow, opacity: veil);
    return center;
  }

  /// The sun or the moon in rings, with a bright spot at each side: a sky
  /// out of the ordinary.
  void _ringed() {
    final center = _sunOrMoon(
      rings: false,
      veil: .95,
      at: switch (time) {
        SkyTime.dawn => (112, 84, 18),
        SkyTime.day => (112, 66, 17),
        SkyTime.dusk => (112, 86, 20),
        SkyTime.night => (112, 64, 17),
      },
    );
    for (final (r, width, opacity) in const [
      (46.0, 5.0, .55),
      (52.0, 2.0, .3),
      (82.0, 2.5, .28),
    ]) {
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = t.halo.withValues(alpha: opacity),
      );
    }
    for (final side in const [-46.0, 46.0]) {
      _disc(center.translate(side, 0), 6, t.body, .75);
    }
  }

  /// Stars across the sky, faint behind the words.
  void _stars([double amount = 1, double veil = 1]) {
    // The same stars each time it is drawn.
    final random = math.Random(11);
    final moon = Offset(x(92), 46);
    final faint = Path(), soft = Path(), bright = Path();
    for (var i = 0; i < (w / 12 * amount).floor(); i++) {
      final at = Offset(
        6 + random.nextDouble() * math.max(0, w - 12),
        6 + random.nextDouble() * 120,
      );
      final size = random.nextDouble(), light = random.nextBool();
      if ((at - moon).distance < 40) continue;
      final words = at.dx < 215 && at.dy < 100;
      (words
              ? faint
              : light
              ? bright
              : soft)
          .addOval(
            Rect.fromCircle(
              center: at,
              radius: words ? .5 + size * .3 : .6 + size * .75,
            ),
          );
    }
    final color = dark ? const Color(0xFFD9DEEA) : Colors.white;
    for (final (path, opacity) in [(faint, .35), (soft, .6), (bright, .9)]) {
      canvas.drawPath(
        path,
        Paint()..color = color.withValues(alpha: opacity * veil),
      );
    }
    // A few with four points.
    final points = Path();
    for (final (right, y, s) in const [
      (186.0, 30.0, 4.6),
      (34.0, 84.0, 5.4),
      (146.0, 92.0, 3.6),
    ]) {
      final cx = x(right);
      points
        ..moveTo(cx, y - s)
        ..quadraticBezierTo(cx, y, cx + s, y)
        ..quadraticBezierTo(cx, y, cx, y + s)
        ..quadraticBezierTo(cx, y, cx - s, y)
        ..quadraticBezierTo(cx, y, cx, y - s)
        ..close();
    }
    canvas.drawPath(
      points,
      Paint()..color = t.body.withValues(alpha: .9 * veil),
    );
  }

  /// [count] places spread over the scene's right side under its clouds,
  /// clear of the words. [place] gets each with its number.
  void _scatter(
    int count,
    double from,
    double top,
    math.Random random,
    void Function(int i, Offset at) place,
  ) {
    for (var i = 0; i < count; i++) {
      final right =
          from +
          (-12 - from) * (i + .5 + (random.nextDouble() - .5) * .7) / count;
      // Steps of the golden ratio leave no rows and no gaps.
      final y = top + (i * .618 % 1) * (h - top - 5);
      if (right > 186 && y < 104) continue;
      place(i, Offset(x(right), y));
    }
  }

  void _rain(
    int count, {
    double from = 228,
    double top = 54,
    (double, double) long = const (9, 15),
    (double, double) thick = const (1.5, 2.1),
  }) {
    final bright = !dark && !_low && !_night || !dark && time == SkyTime.dawn;
    final color = bright && t.storm <= .3
        ? _mix(t.top, const Color(0xFF4E7086), .78)
        : _mix(t.top, Colors.white, .35);
    final random = math.Random(count);
    final drops = [<Offset>[], <Offset>[], <Offset>[], <Offset>[]];
    _scatter(count, from, top, random, (i, at) {
      final length = long.$1 + (long.$2 - long.$1) * random.nextDouble();
      drops[random.nextInt(4)]
        ..add(at)
        ..add(at.translate(-length * .27, length));
    });
    for (final (i, points) in drops.indexed) {
      canvas.drawPoints(
        ui.PointMode.lines,
        points,
        Paint()
          ..color = color.withValues(alpha: i < 2 ? .52 : .82)
          ..strokeWidth = i.isEven ? thick.$1 : thick.$2
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _snow(int count, double top) {
    final random = math.Random(count + 3);
    final far = Path(), near = Path(), flakes = <Offset>[];
    final every = math.max(2, count ~/ 4);
    _scatter(count, 236, top, random, (i, at) {
      if (i % every != 1) {
        (random.nextBool() ? near : far).addOval(
          Rect.fromCircle(center: at, radius: 1.2 + random.nextDouble() * 1.6),
        );
        return;
      }
      // Three crossed lines with a small fork near each end.
      final s = 5 + random.nextDouble() * 2, turn = random.nextDouble();
      for (var arm = 0; arm < 6; arm++) {
        final a = turn + arm * math.pi / 3;
        final fork = at + Offset.fromDirection(a, s * .58);
        flakes
          ..add(at)
          ..add(at + Offset.fromDirection(a, s));
        for (final bend in const [.7, -.7]) {
          flakes
            ..add(fork)
            ..add(fork + Offset.fromDirection(a + bend, s * .4));
        }
      }
    });
    final color = dark ? const Color(0xFFDCE4EA) : Colors.white;
    canvas
      ..drawPath(far, Paint()..color = color.withValues(alpha: .68))
      ..drawPath(near, Paint()..color = color.withValues(alpha: .92))
      ..drawPoints(
        ui.PointMode.lines,
        flakes,
        Paint()
          ..color = color
          ..strokeWidth = 1.2
          ..strokeCap = StrokeCap.round,
      );
  }

  void _hail() {
    final random = math.Random(4);
    final stones = Path(), shade = Path(), trails = <Offset>[];
    _scatter(24, 240, 58, random, (i, at) {
      final r = 2.2 + random.nextDouble() * 1.6;
      stones.addOval(Rect.fromCircle(center: at, radius: r));
      shade.addOval(
        Rect.fromCircle(center: at.translate(r * .25, r * .3), radius: r * .55),
      );
      trails
        ..add(at.translate(r * .9, -r * 2.2))
        ..add(at.translate(r * 1.8, -r * 4.8));
    });
    final color = dark ? const Color(0xFFE3EAEF) : Colors.white;
    canvas
      ..drawPoints(
        ui.PointMode.lines,
        trails,
        Paint()
          ..color = color.withValues(alpha: .35)
          ..strokeWidth = 1.2
          ..strokeCap = StrokeCap.round,
      )
      ..drawPath(stones, Paint()..color = color.withValues(alpha: .95))
      ..drawPath(
        shade,
        Paint()
          ..color = _mix(
            t.foot,
            const Color(0xFF8FA3B1),
            .5,
          ).withValues(alpha: .35),
      );
  }

  void _bolt(double right, double y, double s, [double opacity = 1]) {
    final color = dark ? const Color(0xFFF2D28C) : const Color(0xFFFFE3A0);
    final cx = x(right);
    _glow(Offset(cx, y + 26 * s), 46 * s, color, .55 * opacity);
    canvas.drawPath(
      Path()
        ..moveTo(cx + 7 * s, y)
        ..lineTo(cx - 9 * s, y + 27 * s)
        ..lineTo(cx, y + 27 * s)
        ..lineTo(cx - 6 * s, y + 52 * s)
        ..lineTo(cx + 14 * s, y + 20 * s)
        ..lineTo(cx + 4 * s, y + 20 * s)
        ..lineTo(cx + 13 * s, y)
        ..close(),
      Paint()..color = color.withValues(alpha: opacity),
    );
  }

  /// Wind: lines that curl at their end, up or down. Each has its distance
  /// from the right, its height, its length and the size of its curl.
  void _gusts(List<(double, double, double, double, bool)> gusts) {
    final path = Path();
    for (final (right, y, length, r, up) in gusts) {
      path
        ..moveTo(x(right), y)
        ..relativeLineTo(length, 0)
        ..relativeArcToPoint(
          Offset(-r, up ? -r : r),
          radius: Radius.circular(r),
          largeArc: true,
          clockwise: !up,
        );
    }
    final white = dark
        ? .35
        : switch (time) {
            SkyTime.dusk => .55,
            SkyTime.night => .3,
            _ => .5,
          };
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = _mix(t.top, Colors.white, white).withValues(alpha: .9),
    );
  }
}
