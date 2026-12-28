import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../managers/native_dashboards/entity_store.dart';
import '../weather_mood_screensaver.dart';
import 'glass_material.dart';
import 'scrolling_cards.dart';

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
    this.animate = false,
    this.borderRadius = BorderRadius.zero,
  });

  /// Home Assistant's weather condition, or null for a few clouds.
  final String? condition;
  final SkyTime time;

  /// Whether the card is dark.
  final bool dark;

  /// Whether the sky moves: clouds drift, rain and snow fall. It holds
  /// still while Android's animations are off.
  final bool animate;

  /// Corner rounding applied inside the scene's own repaint boundary when
  /// the hosting card skips an outer composited clip layer.
  final BorderRadius borderRadius;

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
    final glass = GlassScene.maybeOf(context) != null;
    final corners = glass ? BorderRadius.zero : borderRadius;
    final painter = _ScenePainter(_known(condition), time, dark, corners);
    return ExcludeSemantics(
      child: animate && !MediaQuery.disableAnimationsOf(context)
          ? _MovingScene(painter, ratio: MediaQuery.devicePixelRatioOf(context))
          // On a glass card the sky is under the glass, which has its edges
          // all around the card then and not just below the sky.
          : glass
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

/// How many weather scenes are moving on screen now, for tests.
@visibleForTesting
int weatherScenesMoving = 0;

/// How many pictures a second a moving scene takes. Everything on screen is
/// drawn again with each one, so none takes more than its motion needs: a
/// cloud moves less than a fifth of a pixel in a tenth of a second.
int _paceOf(String condition) => switch (condition) {
  'clear' || 'exceptional' => 10,
  'partlycloudy' || 'cloudy' || 'fog' => 15,
  _ => 20,
};

/// How many refreshes of a screen with [hertz] of them a second are between
/// two pictures of a moving scene, where drawing the screen once takes
/// [cost] milliseconds. A slow GPU gets fewer pictures, so a scene never
/// takes more than half of its time from the rest of the dashboard.
@visibleForTesting
int weatherSceneRefreshes(String condition, double hertz, double cost) =>
    math.max(
      math.max(1, (hertz / _paceOf(WeatherScene._known(condition))).round()),
      (2 * cost * hertz / 1000).ceil(),
    );

/// A scene in motion. It stops where it is while its view is offstage or
/// under a screensaver and while its card is scrolled out of the view.
class _MovingScene extends StatefulWidget {
  const _MovingScene(this.still, {required this.ratio});

  /// The same scene holding still.
  final _ScenePainter still;
  final double ratio;

  @override
  State<_MovingScene> createState() => _MovingSceneState();
}

class _MovingSceneState extends State<_MovingScene> {
  /// The seconds the scene has moved for.
  final _seconds = ValueNotifier<double>(0);
  late _MovingPainter _painter = _MovingPainter(
    widget.still,
    _seconds,
    widget.ratio,
  );
  Timer? _wait;
  int? _frame;
  Duration? _last;
  List<ScrollableState> _scrollers = const [];
  List<ScrollPosition> _scrolls = const [];
  bool _shown = false;

  /// What drawing the screen once has taken of late, in milliseconds.
  double _cost = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _unfollowScrolls();
    _scrollers = scrollersAround(context);
    _scrolls = [for (final s in _scrollers) s.position..addListener(_resume)];
    _show(TickerMode.valuesOf(context).enabled);
  }

  void _show(bool shown) {
    if (shown == _shown) return;
    _shown = shown;
    if (shown) {
      _start();
    } else {
      _stop();
    }
  }

  /// The view scrolled or was laid out again, so the scene may be in sight.
  /// Where it is now is known a frame later, when [_step] looks.
  void _resume() => _show(TickerMode.valuesOf(context).enabled);

  void _unfollowScrolls() {
    for (final s in _scrolls) {
      s.removeListener(_resume);
    }
  }

  /// Whether any of the scene is inside the view that scrolls it, and
  /// inside a card that does.
  bool get _inSight => _scrollers.every((s) {
    if (!s.mounted) return true;
    final view = s.context.findRenderObject();
    final box = context.findRenderObject();
    if (view is! RenderBox || box is! RenderBox) return true;
    return (Offset.zero & view.size).overlaps(
      MatrixUtils.transformRect(
        box.getTransformTo(view),
        Offset.zero & box.size,
      ),
    );
  });

  @override
  void didUpdateWidget(_MovingScene old) {
    super.didUpdateWidget(old);
    _resume();
    if (!widget.still.shouldRepaint(old.still) && old.ratio == widget.ratio) {
      return;
    }
    _painter.dispose();
    _painter = _MovingPainter(widget.still, _seconds, widget.ratio);
  }

  @override
  void dispose() {
    if (_shown) _stop();
    _unfollowScrolls();
    _painter.dispose();
    _seconds.dispose();
    super.dispose();
  }

  void _start() {
    weatherScenesMoving++;
    SchedulerBinding.instance.addTimingsCallback(_drawn);
    _request();
  }

  void _stop() {
    weatherScenesMoving--;
    SchedulerBinding.instance.removeTimingsCallback(_drawn);
    _wait?.cancel();
    _wait = null;
    final frame = _frame;
    if (frame != null) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(frame);
    }
    _frame = _last = null;
  }

  void _drawn(List<ui.FrameTiming> frames) {
    for (final frame in frames) {
      // A single slow picture, as when a view opens, counts for little.
      final took = math.min(frame.rasterDuration.inMicroseconds / 1000, 100);
      _cost += (took - _cost) * .05;
    }
  }

  void _request() =>
      _frame = SchedulerBinding.instance.scheduleFrameCallback(_step);

  void _step(Duration now) {
    _frame = null;
    final last = _last;
    _last = now;
    if (last != null) {
      if (!_inSight) return _show(false);
      // After a hitch the scene goes on from where it was.
      final passed = (now - last).inMicroseconds / 1e6;
      _seconds.value += passed.clamp(0.0, .2);
    }
    // Wakes between two refreshes of the screen, three quarters of one
    // before the one it is for so frame dispatch and timer jitter do not
    // slip past it to the next refresh.
    final rate = View.of(context).display.refreshRate;
    final hertz = rate.isFinite && rate >= 24 ? rate : 60.0;
    final refreshes = weatherSceneRefreshes(
      widget.still.condition,
      hertz,
      _cost,
    );
    if (refreshes <= 1) {
      _request();
      return;
    }
    _wait = Timer(
      Duration(microseconds: ((refreshes - .75) * 1e6 / hertz).round()),
      _request,
    );
  }

  @override
  Widget build(BuildContext context) => GlassScene.maybeOf(context) != null
      ? UnderGlass(painter: widget.still, moving: _painter)
      : RepaintBoundary(
          child: CustomPaint(painter: _painter, child: const SizedBox.expand()),
        );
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
  const _ScenePainter(
    this.condition,
    this.time,
    this.dark, [
    this.borderRadius = BorderRadius.zero,
  ]);

  final String condition;
  final SkyTime time;
  final bool dark;
  final BorderRadius borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final scale = size.height / _Scene.h;
    canvas.save();
    if (borderRadius == BorderRadius.zero) {
      canvas.clipRect(Offset.zero & size);
    } else {
      canvas.clipRRect(borderRadius.toRRect(Offset.zero & size));
    }
    canvas.scale(scale);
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
      old.condition != condition ||
      old.time != time ||
      old.dark != dark ||
      old.borderRadius != borderRadius;
}

/// Draws [still] as it is after [seconds] of motion.
class _MovingPainter extends CustomPainter {
  _MovingPainter(this.still, this.seconds, this.ratio)
    : super(repaint: seconds);

  final _ScenePainter still;
  final ValueNotifier<double> seconds;
  final double ratio;
  _Scene? _scene;
  double _density = 0;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final scale = size.height / _Scene.h, w = size.width / scale;
    final density = math
        .min(scale * math.min(ratio, 2.25), 2048 / math.max(w, _Scene.h))
        .clamp(.5, 4.0)
        .toDouble();
    var scene = _scene;
    if (scene == null || scene.w != w || (_density - density).abs() > .01) {
      scene?.dispose();
      _density = density;
      scene = _scene = _Scene.moving(
        w,
        density,
        still.condition,
        still.time,
        still.dark,
        _Tones.of(still.condition, still.time, still.dark),
      );
    }
    canvas.save();
    if (still.borderRadius == BorderRadius.zero) {
      canvas.clipRect(Offset.zero & size);
    } else {
      canvas.clipRRect(still.borderRadius.toRRect(Offset.zero & size));
    }
    canvas.scale(scale);
    scene.play(canvas, seconds.value);
    canvas.restore();
  }

  void dispose() {
    _scene?.dispose();
    _scene = null;
  }

  @override
  bool shouldRepaint(_MovingPainter old) => old != this;
}

/// A slow sway of a part of a scene: how many seconds it takes there and
/// back, how far it goes each way and where in its way it starts.
typedef _Sway = (double seconds, double reach, double from);

/// Where [sway] is after [s] seconds. It starts from 0.
double _swayed(_Sway sway, double s) =>
    sway.$2 *
    (math.sin(2 * math.pi * (s / sway.$1 + sway.$3)) -
        math.sin(2 * math.pi * sway.$3));

/// 0 to 1 with a soft start and end.
double _soft(double v) {
  final k = v.clamp(0.0, 1.0);
  return k * k * (3 - 2 * k);
}

/// The small shapes of a moving scene in one indexed mesh, so all of its
/// rain, snow or lightning is a single draw of plain colored triangles.
class _Mesh {
  var _points = Float32List(1024);
  var _colors = Int32List(512);
  var _indices = Uint16List(1536);
  int _vCount = 0;
  int _iCount = 0;

  void _ensure(int verts, int indices) {
    if (_vCount + verts > _colors.length) {
      var next = _colors.length * 2;
      while (next < _vCount + verts) {
        next *= 2;
      }
      _points = Float32List(next * 2)..setAll(0, _points);
      _colors = Int32List(next)..setAll(0, _colors);
    }
    if (_iCount + indices > _indices.length) {
      var next = _indices.length * 2;
      while (next < _iCount + indices) {
        next *= 2;
      }
      _indices = Uint16List(next)..setAll(0, _indices);
    }
  }

  static Float32List _ring(int sides) {
    final out = Float32List(sides * 2);
    for (var i = 0; i < sides; i++) {
      final a = i * 2 * math.pi / sides;
      out[i * 2] = math.cos(a);
      out[i * 2 + 1] = math.sin(a);
    }
    return out;
  }

  static final _oct = _ring(8);
  static final _dodec = _ring(12);
  static final _glowRing = _ring(48);

  void _fanRing(
    double x,
    double y,
    double r,
    Float32List ring,
    int sides,
    int centerColor,
    int edgeColor,
  ) {
    _ensure(sides + 1, sides * 3);
    final pts = _points, cols = _colors, idx = _indices;
    final base = _vCount;
    var p = base * 2;
    pts[p] = x;
    pts[p + 1] = y;
    cols[base] = centerColor;
    p += 2;
    for (var i = 0; i < sides; i++) {
      pts[p] = x + ring[i * 2] * r;
      pts[p + 1] = y + ring[i * 2 + 1] * r;
      cols[base + 1 + i] = edgeColor;
      p += 2;
    }
    var k = _iCount;
    for (var i = 0; i < sides; i++) {
      idx[k] = base;
      idx[k + 1] = base + 1 + i;
      idx[k + 2] = base + 1 + (i + 1 == sides ? 0 : i + 1);
      k += 3;
    }
    _vCount = base + sides + 1;
    _iCount = k;
  }

  void disc(double x, double y, double r, int color) => r <= 2.2
      ? _fanRing(x, y, r, _oct, 8, color, color)
      : _fanRing(x, y, r, _dodec, 12, color, color);

  void glow(double x, double y, double r, int centerColor, int edgeColor) =>
      _fanRing(x, y, r, _glowRing, 48, centerColor, edgeColor);

  /// A line [len] long along unit vector ([ux], [uy]) with a point at each end.
  void lineUnit(
    double x,
    double y,
    double ux,
    double uy,
    double len,
    double half,
    int color,
  ) {
    if (len <= 0) return;
    _ensure(6, 12);
    final ax = ux * half, ay = uy * half;
    final ex = x + ux * len, ey = y + uy * len;
    final pts = _points, cols = _colors, idx = _indices;
    final b = _vCount;
    final p = b * 2;
    pts[p] = x - ay;
    pts[p + 1] = y + ax;
    pts[p + 2] = x + ay;
    pts[p + 3] = y - ax;
    pts[p + 4] = ex - ay;
    pts[p + 5] = ey + ax;
    pts[p + 6] = ex + ay;
    pts[p + 7] = ey - ax;
    pts[p + 8] = x - ax;
    pts[p + 9] = y - ay;
    pts[p + 10] = ex + ax;
    pts[p + 11] = ey + ay;
    for (var i = 0; i < 6; i++) {
      cols[b + i] = color;
    }
    final k = _iCount;
    idx[k] = b;
    idx[k + 1] = b + 1;
    idx[k + 2] = b + 2;
    idx[k + 3] = b + 2;
    idx[k + 4] = b + 1;
    idx[k + 5] = b + 3;
    idx[k + 6] = b;
    idx[k + 7] = b + 1;
    idx[k + 8] = b + 4;
    idx[k + 9] = b + 2;
    idx[k + 10] = b + 3;
    idx[k + 11] = b + 5;
    _vCount = b + 6;
    _iCount = k + 12;
  }

  static final _starPerimeter = () {
    const side = [(0.0, 1.0), (.0625, .5625), (.25, .25), (.5625, .0625)];
    final out = Float32List(32);
    var n = 0;
    // Walk all four 90-degree rotations so adjacent points form a closed
    // 16-vertex ring around the center.
    for (final (qx, qy) in const [(1, 1), (1, -1), (-1, -1), (-1, 1)]) {
      final swap = qx != qy;
      for (final (ax, ay) in side) {
        out[n++] = (swap ? ay : ax) * qx;
        out[n++] = (swap ? ax : ay) * qy;
      }
    }
    return out;
  }();

  /// A star with four points, its sides curved in.
  void star(double x, double y, double r, int color) =>
      _fanRing(x, y, r, _starPerimeter, 16, color, color);

  /// A seven-cornered lightning bolt partitioned into five convex triangles.
  void bolt(double cx, double y, double s, int color) {
    _ensure(7, 15);
    final pts = _points, cols = _colors, idx = _indices;
    final b = _vCount, p = b * 2;
    pts[p] = cx + 7 * s;
    pts[p + 1] = y;
    pts[p + 2] = cx - 9 * s;
    pts[p + 3] = y + 27 * s;
    pts[p + 4] = cx;
    pts[p + 5] = y + 27 * s;
    pts[p + 6] = cx - 6 * s;
    pts[p + 7] = y + 52 * s;
    pts[p + 8] = cx + 14 * s;
    pts[p + 9] = y + 20 * s;
    pts[p + 10] = cx + 4 * s;
    pts[p + 11] = y + 20 * s;
    pts[p + 12] = cx + 13 * s;
    pts[p + 13] = y;
    for (var i = 0; i < 7; i++) {
      cols[b + i] = color;
    }
    final k = _iCount;
    idx[k] = b;
    idx[k + 1] = b + 1;
    idx[k + 2] = b + 2;
    idx[k + 3] = b;
    idx[k + 4] = b + 2;
    idx[k + 5] = b + 5;
    idx[k + 6] = b;
    idx[k + 7] = b + 5;
    idx[k + 8] = b + 6;
    idx[k + 9] = b + 2;
    idx[k + 10] = b + 3;
    idx[k + 11] = b + 4;
    idx[k + 12] = b + 2;
    idx[k + 13] = b + 4;
    idx[k + 14] = b + 5;
    _vCount = b + 7;
    _iCount = k + 15;
  }

  void draw(Canvas canvas) {
    if (_iCount == 0) return;
    final vertices = ui.Vertices.raw(
      VertexMode.triangles,
      Float32List.sublistView(_points, 0, _vCount * 2),
      colors: Int32List.sublistView(_colors, 0, _vCount),
      indices: Uint16List.sublistView(_indices, 0, _iCount),
    );
    canvas.drawVertices(vertices, BlendMode.dst, _paint);
    vertices.dispose();
    _vCount = 0;
    _iCount = 0;
  }

  static final _paint = Paint();
}

/// One sprite to pack into a moving scene's atlas before animation begins.
class _AtlasPart {
  _AtlasPart(this.bounds, this.sway, void Function() draw) : draws = [draw];

  Rect bounds;
  final _Sway? sway;
  final List<void Function()> draws;
}

/// Consecutive sprites drawn in a single [Canvas.drawRawAtlas] call.
class _AtlasBatch {
  _AtlasBatch(this.transforms, this.rects, this.movers);

  final Float32List transforms;
  final Float32List rects;
  final List<(int, double, _Sway)> movers;

  static final _paint = Paint()..filterQuality = FilterQuality.low;

  void draw(Canvas canvas, ui.Image atlas, double s) {
    for (var i = 0; i < movers.length; i++) {
      final (txIndex, baseLeft, sway) = movers[i];
      transforms[txIndex] = baseLeft + _swayed(sway, s);
    }
    canvas.drawRawAtlas(atlas, transforms, rects, null, null, null, _paint);
  }
}

/// A drop, a flake or a stone on its way down a moving scene: where its
/// column is, where it comes in, how far it falls, how much of that it has
/// behind it at the start and how much of it it falls each second.
class _Falling {
  _Falling({
    required this.i,
    required this.x,
    required this.top,
    required this.long,
    required this.start,
    required this.speed,
    required this.size,
    required this.turn,
  });

  final int i;
  final double x, top, long, start, speed;

  /// Its own size and turn among the others, 0 to 1.
  final double size, turn;

  /// Whether it is one of the near ones, which are larger and faster.
  bool get near => i.isOdd;
}

/// One drawing of a scene, [w] wide in units where it is [h] high.
class _Scene {
  _Scene(this.canvas, this.w, this.condition, this.time, this.dark, this.t)
    : _aside = ((380 - w) * .7).clamp(0.0, 90.0).toDouble(),
      _steps = null,
      _parts = null;

  /// A scene to [play]. What holds still or moves as a whole, such as the
  /// sky and every cloud, is rasterized once into a shared sprite atlas at
  /// [density] pixels per scene unit and drawn as textured quads from then on.
  _Scene.moving(
    this.w,
    double density,
    this.condition,
    this.time,
    this.dark,
    this.t,
  ) : _aside = ((380 - w) * .7).clamp(0.0, 90.0).toDouble(),
      _steps = [],
      _parts = [] {
    draw();
    _bake(density);
    _steps = null;
  }

  static const h = 140.0;

  late Canvas canvas;

  /// Intermediate steps collected while building a moving scene: each is an
  /// [_AtlasPart] or a live `void Function(double s)`.
  List<Object>? _steps;

  /// The parts of a moving scene from back to front, each drawn as it is
  /// after some seconds, or null for a scene that holds still.
  final List<void Function(double s)>? _parts;
  ui.Image? _atlas;
  final _mesh = _Mesh();
  final _fillPaint = Paint();
  final _strokePaint = Paint()..style = PaintingStyle.stroke;

  void play(Canvas on, double s) {
    canvas = on;
    final parts = _parts!;
    for (var i = 0; i < parts.length; i++) {
      parts[i](s);
    }
  }

  void dispose() {
    _atlas?.dispose();
    _atlas = null;
  }

  /// A part drawn by [draw] that holds still, or that has a [sway] once the
  /// scene moves. [bounds] is its extent in scene units, or the whole sky
  /// when omitted.
  void _part(void Function() draw, [_Sway? sway, Rect? bounds]) {
    final steps = _steps;
    if (steps == null) return draw();
    var minDx = 0.0, maxDx = 0.0;
    if (sway != null) {
      final base = math.sin(2 * math.pi * sway.$3);
      final a = sway.$2 * (-1 - base), b = sway.$2 * (1 - base);
      minDx = math.min(a, b);
      maxDx = math.max(a, b);
    }
    final visible = Rect.fromLTRB(-maxDx, 0, w - minDx, h);
    final clipped = bounds == null
        ? Rect.fromLTWH(0, 0, w, h)
        : bounds.inflate(1).intersect(visible.inflate(1));
    if (clipped.width <= 0 || clipped.height <= 0) return;
    if (sway == null && steps.isNotEmpty && steps.last is _AtlasPart) {
      final prev = steps.last as _AtlasPart;
      if (prev.sway == null) {
        prev.bounds = prev.bounds.expandToInclude(clipped);
        prev.draws.add(draw);
        return;
      }
    }
    steps.add(_AtlasPart(clipped, sway, draw));
  }

  /// Packs every [_AtlasPart] into one [ui.Image] and batches consecutive
  /// parts into single [Canvas.drawRawAtlas] calls.
  void _bake(double density) {
    final steps = _steps!, out = _parts!;
    final atlasParts = [
      for (final step in steps)
        if (step is _AtlasPart) step,
    ];
    if (atlasParts.isEmpty) {
      for (final step in steps) {
        out.add(step as void Function(double));
      }
      return;
    }
    var atlasW = math.max(4, (w * density).ceil() + 4);
    for (final p in atlasParts) {
      atlasW = math.max(atlasW, (p.bounds.width * density).ceil() + 4);
    }
    var cursorX = 0, cursorY = 0, shelfH = 0;
    final placements = <(int x, int y, int cw, int ch, double sw, double sh)>[];
    for (final p in atlasParts) {
      final sw = p.bounds.width * density, sh = p.bounds.height * density;
      final cw = sw.ceil() + 3, ch = sh.ceil() + 3;
      if (cursorX > 0 && cursorX + cw > atlasW) {
        cursorX = 0;
        cursorY += shelfH + 1;
        shelfH = 0;
      }
      placements.add((cursorX, cursorY, cw, ch, sw, sh));
      cursorX += cw + 1;
      if (ch > shelfH) shelfH = ch;
    }
    final atlasH = math.max(1, cursorY + shelfH);
    final recorder = ui.PictureRecorder();
    final atlasCanvas = Canvas(recorder);
    for (var i = 0; i < atlasParts.length; i++) {
      final p = atlasParts[i];
      final (cx, cy, cw, ch, _, _) = placements[i];
      final ox = cx + 1.0, oy = cy + 1.0;
      atlasCanvas
        ..save()
        ..clipRect(
          Rect.fromLTWH(
            cx.toDouble(),
            cy.toDouble(),
            cw.toDouble(),
            ch.toDouble(),
          ),
        )
        ..translate(ox - p.bounds.left * density, oy - p.bounds.top * density)
        ..scale(density);
      canvas = atlasCanvas;
      for (final fn in p.draws) {
        fn();
      }
      atlasCanvas.restore();
    }
    final picture = recorder.endRecording();
    final image = _atlas = picture.toImageSync(atlasW, atlasH);
    picture.dispose();

    final invDensity = 1 / density;
    var partIdx = 0;
    var i = 0;
    while (i < steps.length) {
      final step = steps[i];
      if (step is! _AtlasPart) {
        out.add(step as void Function(double));
        i++;
        continue;
      }
      var end = i + 1;
      while (end < steps.length && steps[end] is _AtlasPart) {
        end++;
      }
      final count = end - i;
      final transforms = Float32List(count * 4);
      final rects = Float32List(count * 4);
      final movers = <(int, double, _Sway)>[];
      for (var j = 0; j < count; j++) {
        final p = steps[i + j] as _AtlasPart;
        final (cx, cy, _, _, sw, sh) = placements[partIdx++];
        final ox = cx + 1.0, oy = cy + 1.0;
        final base = j * 4;
        transforms[base] = invDensity;
        transforms[base + 1] = 0;
        transforms[base + 2] = p.bounds.left;
        transforms[base + 3] = p.bounds.top;
        rects[base] = ox;
        rects[base + 1] = oy;
        rects[base + 2] = ox + sw;
        rects[base + 3] = oy + sh;
        if (p.sway case final sway?) {
          movers.add((base + 2, p.bounds.left, sway));
        }
      }
      final batch = _AtlasBatch(transforms, rects, movers);
      out.add((s) => batch.draw(canvas, image, s));
      i = end;
    }
  }

  /// A part that is drawn by [still] in a scene that holds still, and anew
  /// by [moving] each time in one that moves.
  void _live(void Function() still, void Function(double s) moving) {
    final steps = _steps;
    steps == null ? still() : steps.add(moving);
  }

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
    _part(() {
      final skyBox = _steps == null
          ? Rect.fromLTWH(0, 0, w, h)
          : Rect.fromLTWH(-2, -2, w + 4, h + 4);
      canvas.drawRect(
        skyBox,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            const Offset(0, h),
            t.sky,
            const [0, .55, 1],
          ),
      );
      if (t.glowing > 0) {
        _low
            ? _glow(Offset(x(110), 118), 190, t.glow, .95 * t.glowing)
            : _glow(Offset(x(96), 40), 150, t.glow, .95 * t.glowing);
      }
    });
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
          _bars(
            [(262, 131, 300, 12, .57)],
            _mix(t.top, t.foot, .7),
            const [(42, 11, 0)],
          );
          _behind(_small, 200, 88, .9, .9, const (32, 22, 0));
          _behind(_small, 60, 30, .9, .92, const (28, -18, 0));
          _cloud(_full, 126, 78, 1.05, sway: const (23, 25, 0));
        } else {
          _behind(_small, 200, 26, .9, .9, const (32, 22, 0));
          _cloud(_full, 170, 62, 1, sway: const (23, 27, 0));
          _cloud(_small, 62, 60, .9, opacity: .92, sway: const (19, -18, 0));
        }
      case 'cloudy':
        _behind(_long, 232, 4, .8, .75, const (40, 18, 0));
        _behind(_full, 84, 0, .95, .85, const (36, -18, 0));
        _cloud(
          _full,
          176,
          22,
          .95,
          foot: _mix(t.top, t.foot, .7),
          opacity: .95,
          sway: const (28, 25, 0),
        );
        _bank(
          110,
          74,
          5,
          _mix(_back, t.top, .3),
          _backFoot,
          opacity: .8,
          size: 1.1,
          sway: const (45, 11, 0),
        );
        _bank(
          118,
          92,
          8,
          _mix(t.top, _back, .25),
          t.foot,
          opacity: .95,
          sway: const (35, -14, 0),
        );
        _bank(127, 112, 21, t.top, t.foot, sway: const (28, 18, 0));
      case 'fog':
        _sunOrMoon(rings: false, veil: .55);
        _bars(
          [
            (236, 34, 150, 10, .38),
            (120, 50, 140, 12, .42),
            (250, 66, 190, 13, .46),
            (150, 84, 170, 13, .52),
            (300, 101, 230, 14, .55),
            (w + 20 + _aside, 115, w - 150, 13, .5),
            (110, 116, 150, 13, .6),
            (w + 20 + _aside, 127, w + 60, 26, .75),
          ],
          t.top,
          const [
            (20, 24, 0),
            (23, -23, 0),
            (26, 22, 0),
            (29, -21, 0),
            (32, 20, 0),
            (35, -15, 0),
            (38, 18, 0),
            (36, 6, 0),
          ],
          .16,
        );
      case 'exceptional':
        if (_night) _stars(.5, .8);
        _ringed();
        _bars(
          [
            (250, 24, 120, 5, .5),
            (120, 16, 100, 4, .45),
            (270, 118, 180, 7, .6),
            (150, 128, 190, 9, .65),
            (64, 108, 90, 5, .5),
          ],
          t.top,
          const [
            (30, 17, 0),
            (25, -14, 0),
            (36, 20, 0),
            (42, -14, 0),
            (28, 13, 0),
          ],
        );
      case 'rainy':
        _rain(26, falling: (14, 55));
        _deck();
      case 'pouring':
        _rain(
          56,
          falling: (26, 95),
          from: 262,
          top: 50,
          long: (15, 26),
          thick: (1.7, 2.6),
        );
        _deck(heavy: true);
      case 'lightning':
        // The bolts come out from behind the clouds.
        _bolt(118, 35, 1.65, every: 9, first: .97, flush: false);
        _bolt(50, 33, 1.2, opacity: .75, every: 9, first: .45);
        _deck(heavy: true);
      case 'lightning-rainy':
        _rain(
          42,
          falling: (18, 80),
          from: 250,
          top: 50,
          long: (13, 21),
          thick: (1.6, 2.3),
        );
        _bolt(112, 35, 1.65, every: 8, first: .97);
        _deck(heavy: true);
      case 'snowy':
        _deck();
        _snow(34, 52);
      case 'snowy-rainy':
        _rain(16, falling: (8, 50));
        _deck();
        _snow(17, 56);
      case 'hail':
        _deck(heavy: true);
        _hail();
      case 'windy':
        if (_night) _stars(.7);
        _sunOrMoon();
        _cloud(
          _small,
          70,
          _low ? 40 : 66,
          .85,
          opacity: .95,
          sway: const (18, 25, 0),
        );
        _gusts(const [
          (178, 62, 58, 9, true),
          (180, 84, 134, 12, true),
          (150, 100, 96, 8, false),
          (290, 118, 176, 10, true),
        ]);
      case 'windy-variant':
        _behind(_long, 238, 0, .8, .8, const (24, 25, 0));
        _cloud(_full, 90, 4, 1, sway: const (20, 22, 0));
        _cloud(
          _full,
          176,
          24,
          .85,
          foot: _mix(t.top, t.foot, .7),
          sway: const (18, 29, .1),
        );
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
    final vertices = ui.Vertices(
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
    );
    canvas.drawVertices(vertices, BlendMode.dst, _Mesh._paint);
    vertices.dispose();
  }

  void _disc(Offset at, double r, Color color, [double opacity = 1]) => canvas
      .drawCircle(at, r, _fillPaint..color = color.withValues(alpha: opacity));

  /// A [shape] with its left side [right] from the scene's.
  void _cloud(
    _Cloud shape,
    double right,
    double y,
    double s, {
    Color? top,
    Color? foot,
    double opacity = 1,
    _Sway? sway,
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
    _part(
      () => _fill(
        path,
        [upper, upper, foot ?? t.foot],
        stops: const [0, .45, 1],
        opacity: opacity,
      ),
      sway,
      path.getBounds(),
    );
  }

  void _behind(
    _Cloud shape,
    double right,
    double y,
    double s,
    double o, [
    _Sway? sway,
  ]) => _cloud(
    shape,
    right,
    y,
    s,
    top: _back,
    foot: _backFoot,
    opacity: o,
    sway: sway,
  );

  /// The clouds that rain, snow and lightning come from, across the top.
  void _deck({bool heavy = false}) {
    _behind(_long, 236, -22, .9, .7, const (35, 13, 0));
    _behind(_full, 150, -12, 1, .8, const (31, 13, .3));
    _behind(_full, 40, -16, 1, .8, const (33, 13, .1));
    if (heavy) _behind(_long, 150, -26, 1.2, .95, const (40, 11, .5));
    _cloud(_full, 198, 3, .92, sway: const (24, 18, 0));
    _cloud(
      _long,
      98,
      -3,
      .95,
      foot: _mix(t.top, t.foot, .85),
      sway: const (27, 16, .45),
    );
    if (heavy) {
      _cloud(
        _small,
        128,
        21,
        1,
        top: _mix(t.top, t.foot, .25),
        sway: const (20, 22, .2),
      );
    }
  }

  /// Cloud tops from edge to edge, low under the words and rising to the
  /// right.
  void _bank(
    double left,
    double right,
    int seed,
    Color top,
    Color foot, {
    double opacity = 1,
    double size = 1,
    _Sway? sway,
  }) {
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
    _part(
      () => _fill(path, [top, foot], opacity: opacity),
      sway,
      path.getBounds(),
    );
  }

  /// Long thin clouds with round ends: the distance of each from the right,
  /// its top, width, height and opacity. In a moving scene each has its one
  /// of [sways], and grows fainter and stronger by [breath] of its opacity.
  void _bars(
    List<(double, double, double, double, double)> bars,
    Color color,
    List<_Sway> sways, [
    double breath = 0,
  ]) {
    void draw(double? s) {
      for (var i = 0; i < bars.length; i++) {
        final (right, y, width, height, opacity) = bars[i];
        if (width <= height) continue;
        final moved = s == null ? 0.0 : _swayed(sways[i], s);
        final lit = s == null || breath == 0
            ? 1.0
            : 1 + _swayed((13 + i * 2.1, breath, 0), s);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x(right) + moved, y, width, height),
            Radius.circular(height / 2),
          ),
          _fillPaint..color = color.withValues(alpha: opacity * lit),
        );
      }
    }

    _live(() => draw(null), draw);
  }

  /// The thin clouds a low sun stands behind.
  void _strata() {
    _bars(
      [(230, 112, 150, 6, .82), (150, 121, 190, 7, .82), (92, 104, 74, 5, .82)],
      _mix(t.top, t.foot, .35),
      const [(28, 17, 0), (35, -14, 0), (23, 14, .2)],
    );
    _bars(
      [(262, 131, 300, 12, .82)],
      _mix(t.top, t.foot, .7),
      const [(42, 11, 0)],
    );
  }

  /// The sun, low at dawn and larger at dusk, or the moon. The rings around
  /// it swell and settle one after the other in a moving scene.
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
      final halo = _night
          ? const [(3.0, .07), (1.9, .10)]
          : const [(4.4, .22), (3.0, .31), (1.95, .44)];
      void draw(double? s) {
        for (var i = 0; i < halo.length; i++) {
          final (k, opacity) = halo[i];
          final swell = s == null
              ? 0.0
              : _swayed((9, 1, (i + 1 - halo.length) * .12), s);
          _disc(
            center,
            r * k * (1 + .035 * swell),
            t.halo,
            opacity * veil * (1 + .1 * swell),
          );
        }
      }

      _live(() => draw(null), draw);
    }
    _part(
      () => _body(center, r, veil),
      null,
      Rect.fromCircle(center: center, radius: r + 1),
    );
    return center;
  }

  void _body(Offset center, double r, double veil) {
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
      return;
    }
    _disc(center, r, t.body, veil);
    final glow = switch (time) {
      SkyTime.dawn => const [Color(0xB3FFE0B0), Color(0x8CEE8F78)],
      SkyTime.dusk => const [Color(0xB3FFD9A0), Color(0xBFE9745A)],
      _ => null,
    };
    if (glow != null) _fill(Path()..addOval(disc), glow, opacity: veil);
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
    void draw(double? s) {
      final swell = s == null ? 0.0 : _swayed(const (10, 1, 0), s);
      for (final (r, width, opacity, way) in const [
        (46.0, 5.0, .55, 1),
        (52.0, 2.0, .3, -1),
        (82.0, 2.5, .28, 1),
      ]) {
        canvas.drawCircle(
          center,
          r * (1 + .012 * swell * way),
          _strokePaint
            ..strokeWidth = width
            ..color = t.halo.withValues(
              alpha: opacity * (1 + .22 * swell * way),
            ),
        );
      }
      for (final side in const [-1, 1]) {
        final glint = s == null ? 0.0 : _swayed((7, .14, side > 0 ? 0 : .5), s);
        _disc(
          center.translate(46 * side * (1 + .012 * swell), 0),
          6 * (1 + glint),
          t.body,
          .75,
        );
      }
    }

    _live(() => draw(null), draw);
  }

  /// The few stars with four points: from the right, height and size.
  static const _points = [
    (186.0, 30.0, 4.6),
    (34.0, 84.0, 5.4),
    (146.0, 92.0, 3.6),
  ];

  /// Stars across the sky, faint behind the words. In a moving scene they
  /// twinkle in four sets, each at its own pace.
  void _stars([double amount = 1, double veil = 1]) {
    // The same stars each time it is drawn.
    final random = math.Random(11);
    final moon = Offset(x(92), 46);
    final stars = <(Offset, double, double)>[];
    for (var i = 0; i < (w / 12 * amount).floor(); i++) {
      final at = Offset(
        6 + random.nextDouble() * math.max(0, w - 12),
        6 + random.nextDouble() * 120,
      );
      final size = random.nextDouble(), light = random.nextBool();
      if ((at - moon).distance < 40) continue;
      stars.add(
        at.dx < 215 && at.dy < 100
            ? (at, .5 + size * .3, .35)
            : (at, .6 + size * .75, light ? .9 : .6),
      );
    }
    final color = dark ? const Color(0xFFD9DEEA) : Colors.white;
    final white = _rgb(color), gold = _rgb(t.body);
    _live(
      () {
        for (final opacity in const [.35, .6, .9]) {
          final path = Path();
          for (final (at, r, light) in stars) {
            if (light != opacity) continue;
            path.addOval(Rect.fromCircle(center: at, radius: r));
          }
          canvas.drawPath(
            path,
            Paint()..color = color.withValues(alpha: opacity * veil),
          );
        }
        final points = Path();
        for (final (right, y, s) in _points) {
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
      },
      (s) {
        double dimmed(double seconds) =>
            .5 - .5 * math.cos(2 * math.pi * s / seconds);
        final d0 = dimmed(5.0) * .55;
        final d1 = dimmed(6.7) * .55;
        final d2 = dimmed(8.4) * .55;
        final d3 = dimmed(10.1) * .22;
        for (var i = 0; i < stars.length; i++) {
          final (at, r, light) = stars[i];
          final dim = switch (i & 3) {
            0 => d0,
            1 => d1,
            2 => d2,
            _ => d3,
          };
          _mesh.disc(at.dx, at.dy, r, white | _alpha(light * veil * (1 - dim)));
        }
        for (var i = 0; i < _points.length; i++) {
          final (right, y, size) = _points[i];
          _mesh.star(
            x(right),
            y,
            size * (1 - .32 * dimmed(6 + i * 2.3)),
            gold | _alpha(.9 * veil),
          );
        }
        _mesh.draw(canvas);
      },
    );
  }

  /// A color for [_mesh] is one of these with an [_alpha] in it.
  static int _rgb(Color color) => color.toARGB32() & 0xFFFFFF;
  static int _alpha(double opacity) =>
      (opacity.clamp(0.0, 1.0) * 255).round() << 24;

  /// [count] of what falls in a moving scene, spread over its right side.
  /// Each falls [speed] a second or a little less, and comes in behind the
  /// clouds above [top], or under the words at the left.
  List<_Falling> _falls(int count, double from, double top, double speed) {
    final random = math.Random(count * 7 + 5);
    return [
      for (var i = 0; i < count; i++)
        () {
          final right =
              from +
              (-12 - from) * (i + .5 + (random.nextDouble() - .5) * .7) / count;
          final start = right > 186 ? 100.0 : top - 14;
          final long = h + 26 - start;
          final pace = (i.isOdd ? 1 : .8) * (.88 + .24 * random.nextDouble());
          return _Falling(
            i: i,
            x: x(right),
            top: start,
            long: long,
            // Steps of the golden ratio leave no rows and no gaps.
            start: i * .618 % 1,
            speed: speed * pace / long,
            size: random.nextDouble(),
            turn: random.nextDouble(),
          );
        }(),
    ];
  }

  /// Where each of [falls] is after [s] seconds, moved left by [lean] of
  /// its way down, and how much of it shows: it fades in as it comes in.
  void _fall(
    List<_Falling> falls,
    double s,
    double lean,
    void Function(_Falling p, double x, double y, double seen) put, {
    bool flush = true,
  }) {
    for (var i = 0; i < falls.length; i++) {
      final p = falls[i];
      final along = p.start + s * p.speed, falling = along.floor();
      final down = (along - falling) * p.long;
      // Its next fall is a little to the side of this one.
      final aside = falling == 0
          ? 0.0
          : ((falling * .618 + p.i * .37) % 1 - .5) * 8;
      put(p, p.x + aside - (down - 45) * lean, p.top + down, _soft(down / 14));
    }
    if (flush) _mesh.draw(canvas);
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

  static final _rainSpan = math.sqrt(1 + .27 * .27);
  static final _rainUx = -.27 / _rainSpan;
  static final _rainUy = 1 / _rainSpan;

  /// [count] drops, or in a moving scene as many as [falling] says, at its
  /// speed. Those are fewer, smaller and fainter: rain that falls draws the
  /// eye far more than rain that holds still.
  void _rain(
    int count, {
    required (int, double) falling,
    double from = 228,
    double top = 54,
    (double, double) long = const (9, 15),
    (double, double) thick = const (1.5, 2.1),
  }) {
    final bright = !dark && !_low && !_night || !dark && time == SkyTime.dawn;
    final color = bright && t.storm <= .3
        ? _mix(t.top, const Color(0xFF4E7086), .78)
        : _mix(t.top, Colors.white, .35);
    if (_parts != null) {
      final (many, speed) = falling;
      final falls = _falls(many, from, top, speed), tint = _rgb(color);
      // In lightning-rainy the bolt follows right behind the rain and draws
      // in the same mesh flush before the clouds.
      final flush = condition != 'lightning-rainy';
      return _live(
        () {},
        (s) => _fall(falls, s, .27, (p, x, y, seen) {
          final length = .8 * (long.$1 + (long.$2 - long.$1) * p.size);
          _mesh.lineUnit(
            x,
            y,
            _rainUx,
            _rainUy,
            length * _rainSpan,
            .4 * (p.near ? thick.$2 : thick.$1),
            tint | _alpha((p.near ? .5 : .3) * seen),
          );
        }, flush: flush),
      );
    }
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

  /// Unit offsets, unit directions and length ratios for the six arms and
  /// twelve forks of a branched snowflake at zero rotation.
  static final _flakeLines = () {
    final out = Float32List(18 * 5);
    var n = 0;
    for (var arm = 0; arm < 6; arm++) {
      final a = arm * math.pi / 3;
      final ax = math.cos(a), ay = math.sin(a);
      out[n++] = 0;
      out[n++] = 0;
      out[n++] = ax;
      out[n++] = ay;
      out[n++] = 1;
      for (final bend in const [.7, -.7]) {
        out[n++] = ax * .58;
        out[n++] = ay * .58;
        out[n++] = math.cos(a + bend);
        out[n++] = math.sin(a + bend);
        out[n++] = .4;
      }
    }
    return out;
  }();

  void _snow(int count, double top) {
    final color = dark ? const Color(0xFFDCE4EA) : Colors.white;
    if (_parts != null) {
      final falls = _falls(count, 236, top, 13), tint = _rgb(color);
      final every = math.max(2, count ~/ 4);
      return _live(
        () {},
        (s) => _fall(falls, s, 0, (p, x, y, seen) {
          // Each floats from side to side on its way.
          final cx =
              x + 4 * math.sin(2 * math.pi * (s / (6 + p.size * 3) + p.turn));
          if (p.i % every != 1) {
            _mesh.disc(
              cx,
              y,
              1.2 + p.size * 1.6,
              tint | _alpha((p.near ? .92 : .68) * seen),
            );
            return;
          }
          final r = 5 + p.size * 2, shade = tint | _alpha(seen);
          final turn = p.turn + s * (p.turn > .5 ? .25 : -.25);
          final c = math.cos(turn), sn = math.sin(turn);
          final lines = _flakeLines;
          for (var n = 0; n < lines.length; n += 5) {
            final ox = lines[n], oy = lines[n + 1];
            final ux = lines[n + 2], uy = lines[n + 3];
            _mesh.lineUnit(
              cx + (ox * c - oy * sn) * r,
              y + (ox * sn + oy * c) * r,
              ux * c - uy * sn,
              ux * sn + uy * c,
              r * lines[n + 4],
              .6,
              shade,
            );
          }
        }),
      );
    }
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

  static final _hailSpan = math.sqrt(.9 * .9 + 2.6 * 2.6);
  static final _hailUx = .9 / _hailSpan;
  static final _hailUy = -2.6 / _hailSpan;

  void _hail() {
    final color = dark ? const Color(0xFFE3EAEF) : Colors.white;
    final under = _mix(t.foot, const Color(0xFF8FA3B1), .5);
    if (_parts != null) {
      final falls = _falls(13, 240, 58, 60);
      final tint = _rgb(color), below = _rgb(under);
      return _live(
        () {},
        (s) => _fall(falls, s, .3, (p, x, y, seen) {
          final r = 2.2 + p.size * 1.6;
          _mesh
            ..lineUnit(
              x + r * .9,
              y - r * 2.2,
              _hailUx,
              _hailUy,
              r * _hailSpan,
              .6,
              tint | _alpha(.35 * seen),
            )
            ..disc(x, y, r, tint | _alpha(.8 * seen))
            ..disc(
              x + r * .25,
              y + r * .3,
              r * .55,
              below | _alpha(.35 * seen),
            );
        }),
      );
    }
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
      ..drawPath(shade, Paint()..color = under.withValues(alpha: .35));
  }

  /// A bolt of lightning. In a moving scene it strikes [every] so many
  /// seconds and fades to a faint one between, [first] being where in that
  /// time it starts. Only the sky around it lights up with it.
  void _bolt(
    double right,
    double y,
    double s, {
    double opacity = 1,
    required double every,
    required double first,
    bool flush = true,
  }) {
    final color = dark ? const Color(0xFFF2D28C) : const Color(0xFFFFE3A0);
    final cx = x(right), middle = Offset(cx, y + 26 * s);
    if (_parts != null) {
      final tint = _rgb(color);
      return _live(() {}, (seconds) {
        final lit = _strike((seconds / every + first) % 1 * every);
        final glow = .6 * (lit - .2) * opacity;
        if (glow > 0) {
          _mesh.glow(middle.dx, middle.dy, 46 * s, tint | _alpha(glow), tint);
        }
        _mesh.bolt(cx, y, s, tint | _alpha(opacity * lit));
        if (flush) _mesh.draw(canvas);
      });
    }
    final bolt = Path()
      ..moveTo(cx + 7 * s, y)
      ..lineTo(cx - 9 * s, y + 27 * s)
      ..lineTo(cx, y + 27 * s)
      ..lineTo(cx - 6 * s, y + 52 * s)
      ..lineTo(cx + 14 * s, y + 20 * s)
      ..lineTo(cx + 4 * s, y + 20 * s)
      ..lineTo(cx + 13 * s, y)
      ..close();
    _glow(middle, 46 * s, color, .55 * opacity);
    canvas.drawPath(bolt, _fillPaint..color = color.withValues(alpha: opacity));
  }

  /// How lit a bolt is [after] so many seconds from its strike: up at once,
  /// a dip, up again and a slow fade.
  static double _strike(double after) => after < .12
      ? .3 + .7 * after / .12
      : after < .24
      ? 1 - .45 * (after - .12) / .12
      : after < .36
      ? .55 + .45 * (after - .24) / .12
      : .3 + .7 * math.exp((.36 - after) / 1.1);

  /// Wind: lines that curl at their end, up or down. Each has its distance
  /// from the right, its height, its length and the size of its curl. In a
  /// moving scene each runs in along its line and out through its curl.
  void _gusts(List<(double, double, double, double, bool)> gusts) {
    final white = dark
        ? .35
        : switch (time) {
            SkyTime.dusk => .55,
            SkyTime.night => .3,
            _ => .5,
          };
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = _mix(t.top, Colors.white, white).withValues(alpha: .9);
    final movingPath = Path();
    _live(
      () {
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
        canvas.drawPath(path, paint);
      },
      (s) {
        movingPath.reset();
        for (var i = 0; i < gusts.length; i++) {
          final (right, y, length, r, up) = gusts[i];
          // Each lasts six seconds and one starts every two, so there is
          // always one on its way.
          const every = 8.0;
          final at = (s / every + .42 + i * .25) % 1 * every;
          final long = length + r * math.pi * 1.5;
          final tail = long * _soft((at - 3.6) / 2.6);
          final head = long * _soft(at / 2.6);
          if (head - tail < .5) continue;
          final left = x(right);
          if (tail < length) {
            movingPath
              ..moveTo(left + tail, y)
              ..lineTo(left + math.min(head, length), y);
          }
          if (head > length) {
            // The curl is three quarters of a circle that starts at the
            // end of the line.
            final from = math.max(0.0, tail - length) / r;
            final way = up ? -1 : 1;
            movingPath.arcTo(
              Rect.fromCircle(
                center: Offset(left + length, y + r * way),
                radius: r,
              ),
              -way * math.pi / 2 + from * way,
              ((head - length) / r - from) * way,
              tail >= length,
            );
          }
        }
        canvas.drawPath(movingPath, paint);
      },
    );
  }
}
