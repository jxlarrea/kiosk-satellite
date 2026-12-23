import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'assist_art.dart';

/// The glow's height unit on a screen of [size], kept in proportion to its
/// width so the arc is as gentle on a phone held upright. The arc of a loud
/// voice peaks at about three quarters of it, and the colors behind the arc
/// fade out over two of it.
double auroraReach(Size size) =>
    math.min(size.height * 0.24, size.width * 0.27).clamp(96.0, 200.0);

/// The Aurora skin's glow. In silence it is a dim strip of colors along the
/// bottom edge. A voice raises a pale arc from the middle of the edge and
/// the colors climb behind it, drifting to the right while it talks. While
/// thinking a low arc sways and the colors run faster.
///
/// It is drawn as one mesh with a color per corner. Every part of it is
/// smooth, so a coarse mesh looks the same as working out each pixel, for
/// next to nothing on a weak GPU and with no shader to load first.
class AuroraArt extends StatefulWidget {
  const AuroraArt({
    super.key,
    required this.dark,
    required this.mode,
    required this.reactive,
    required this.level,
    required this.clock,
    this.reach,
    this.countdown,
  });

  final bool dark;
  final ArtMode mode;

  /// Listening or speaking with the reactive bar on: the arc follows
  /// [level]. Otherwise it runs the mode's own animation.
  final bool reactive;
  final ValueListenable<double> level;
  final ArtClock clock;

  /// The glow's height unit. Null takes [auroraReach] of the widget.
  final double? reach;

  /// 1 down to 0 as a docked conversation ends: the glow narrows toward
  /// its middle with it.
  final ValueListenable<double>? countdown;

  @override
  State<AuroraArt> createState() => _AuroraArtState();
}

class _AuroraArtState extends State<AuroraArt> {
  final _mesh = _Mesh();

  /// How much of the arc is up, 0 in silence: in over about 0.4 s and out
  /// more slowly, so it holds between words.
  double _energy = 0;

  /// The arc's flicker with each syllable, on top of [_energy].
  double _lift = 0;

  /// How far into thinking the motion is, 0 to 1.
  double _think = 0;

  /// How far the colors have slid, in widths. A turn opens on the violet
  /// and orange ones.
  double _slide = -0.72;
  double _last = -1;

  /// The loudest recent level while listening and while speaking, each
  /// decaying, so a quiet microphone still moves the arc.
  double _micPeak = 0;
  double _playPeak = 0;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(size: Size.infinite, painter: _AuroraPainter(this)),
  );
}

/// The mesh's corners and colors, kept between frames.
class _Mesh {
  static const columns = 56;

  /// The rows follow the arc, so its slopes are drawn along the mesh and
  /// not in steps across it: [edge] first, the line along the very edge,
  /// in pixels. Then [under] rows up to the arc, evenly, and the rest over
  /// it at the heights in [over], in reaches, closer together near the arc.
  static const edge = [0.0, 1.5, 4.0];
  static const under = 11;
  static final Float64List over = () {
    const steps = 24;
    return Float64List.fromList([
      for (var i = 1; i <= steps; i++)
        _AuroraPainter.top * math.pow(i / steps, 1.7).toDouble(),
    ]);
  }();

  static final int rowCount = edge.length + under + over.length;
  static const _across = columns + 1;

  final positions = Float32List(rowCount * _across * 2);
  final colors = Int32List(rowCount * _across);

  /// The light of the line along the edge, for the first rows.
  static final lines = Float64List.fromList([
    for (final y in edge) math.exp(-y / 1.3) * 0.22,
  ]);

  final Uint16List indices = () {
    final out = Uint16List((rowCount - 1) * columns * 6);
    var i = 0;
    for (var r = 0; r < rowCount - 1; r++) {
      for (var c = 0; c < columns; c++) {
        final a = r * _across + c;
        final b = a + _across;
        out[i++] = a;
        out[i++] = a + 1;
        out[i++] = b;
        out[i++] = a + 1;
        out[i++] = b + 1;
        out[i++] = b;
      }
    }
    return out;
  }();
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter(this.state)
    : super(
        repaint: Listenable.merge([
          state.widget.level,
          state.widget.clock,
          state.widget.countdown,
        ]),
      );

  final _AuroraArtState state;
  AuroraArt get w => state.widget;

  /// Where the mesh ends, in reaches. The glow is down to nothing there.
  static const top = 2.7;

  /// The backdrop the colors are mixed for, dark theme.
  static const _ground = 0x21 / 255;

  /// The columns of color from left to right: center and width in widths of
  /// the glow, then the color. They repeat every [_period] widths, so each
  /// moment shows a different part of them.
  static const _period = 2.08;
  static final _hues = Float64List.fromList(const [
    0.00, 0.100, 0.96, 0.58, 0.18, //
    0.21, 0.100, 0.38, 0.34, 0.92, //
    0.44, 0.120, 0.08, 0.92, 0.82, //
    0.62, 0.090, 0.12, 0.54, 0.95, //
    0.79, 0.100, 0.96, 0.30, 0.42, //
    1.02, 0.150, 0.96, 0.20, 0.96, //
    1.24, 0.090, 0.56, 0.32, 0.96, //
    1.41, 0.095, 0.96, 0.58, 0.28, //
    1.58, 0.095, 0.18, 0.86, 0.44, //
    1.74, 0.100, 0.12, 0.48, 0.95, //
    1.91, 0.095, 0.12, 0.86, 0.66, //
  ]);

  /// How far apart the arc's red and blue edges stand from its green, in
  /// reaches: warm along the top and cool underneath, as a prism splits it.
  static const _split = 0.036;

  /// The falloffs the mesh samples thousands of times a frame, as tables:
  /// a bell e^(-x^2), and the columns' softer shouldered fade.
  static const _tableSize = 512;
  static const _tableEnd = 4.0;
  static Float64List _table(double Function(double x) f) =>
      Float64List.fromList([
        for (var i = 0; i <= _tableSize; i++) f(i * _tableEnd / _tableSize),
        0,
      ]);
  static final _bell = _table((x) => math.exp(-x * x));
  static final _fade = _table((x) => math.exp(-math.pow(x, 1.25)));

  static double _look(Float64List table, double x) {
    final at = x.abs() * (_tableSize / _tableEnd);
    if (at >= _tableSize) return 0;
    final i = at.floor();
    return table[i] + (table[i + 1] - table[i]) * (at - i);
  }

  static double _smooth(double from, double to, double x) {
    final f = ((x - from) / (to - from)).clamp(0.0, 1.0);
    return f * f * (3 - 2 * f);
  }

  /// The level against its source's recent peak, as HAL's light takes it.
  double _scaled(double dt) {
    final l = w.level.value.clamp(0.0, 1.0);
    final decay = math.exp(-0.35 * dt);
    final speaking = w.mode == ArtMode.speaking;
    final peak = math.max(
      l,
      (speaking ? state._playPeak : state._micPeak) * decay,
    );
    if (speaking) {
      state._playPeak = peak;
    } else {
      state._micPeak = peak;
    }
    return (l * math.min(4.0, 0.9 / math.max(peak, 0.1))).clamp(0.0, 1.0);
  }

  /// What [_AuroraArtState._energy] and [_AuroraArtState._lift] head for.
  (double, double) _targets(double t, double dt) {
    switch (w.mode) {
      case ArtMode.idle:
        return (0, 0);
      case ArtMode.thinking:
        return (0.62 + 0.16 * math.sin(3.4 * t), 0.12);
      case ArtMode.listening || ArtMode.speaking when w.reactive:
        final l = _scaled(dt);
        return (((l - 0.05) * 2.4).clamp(0.0, 1.0), l);
      case ArtMode.speaking:
        return (0.85, 0.45 + 0.4 * math.sin(6.1 * t) * math.sin(2.3 * t));
      case ArtMode.listening:
        return (0.3 + 0.08 * math.sin(1.7 * t), 0);
    }
  }

  void _step(double t) {
    final first = state._last < 0;
    final dt = first ? 0.0 : (t - state._last).clamp(0.0, 0.1);
    state._last = t;
    double ease(double from, double to, double rate) =>
        from + (to - from) * (1 - math.exp(-rate * dt));
    final (energy, lift) = _targets(t, dt);
    state._energy = ease(
      state._energy,
      energy,
      energy > state._energy ? 6.0 : 3.0,
    );
    state._lift = ease(state._lift, lift, lift > state._lift ? 18.0 : 7.0);
    final think = w.mode == ArtMode.thinking ? 1.0 : 0.0;
    state._think = ease(state._think, think, 4);
    state._slide +=
        dt * (0.02 + 0.13 * state._energy * (1 - state._think)) +
        dt * 0.32 * state._think;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final watch = Stopwatch()..start();
    final t = w.clock.seconds;
    _step(t);
    final open = (w.countdown?.value ?? 1).clamp(0.0, 1.0);
    if (open <= 0) return;
    _build(size, t, open);
    final mesh = state._mesh;
    final vertices = ui.Vertices.raw(
      VertexMode.triangles,
      mesh.positions,
      colors: mesh.colors,
      indices: mesh.indices,
    );
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      // dst: the corners' own colors, with none from the paint.
      ..drawVertices(vertices, BlendMode.dst, Paint())
      ..restore();
    vertices.dispose();
    ArtCost.paint(watch);
  }

  /// The colors at [at] widths along [_hues], into [_r], [_g] and [_b].
  void _hue(double at) {
    final hues = _hues;
    var r = 0.0, g = 0.0, b = 0.0, sum = 1e-4;
    for (var i = 0; i < hues.length; i += 5) {
      final d = (at - hues[i] + _period / 2) % _period - _period / 2;
      final k = _look(_bell, d / hues[i + 1]);
      if (k == 0) continue;
      r += k * hues[i + 2];
      g += k * hues[i + 3];
      b += k * hues[i + 4];
      sum += k;
    }
    _r = r / sum;
    _g = g / sum;
    _b = b / sum;
  }

  double _r = 0, _g = 0, _b = 0;

  /// The brightest the light gets. It rolls off toward this, well short of
  /// white: the arc stays pale, never glaring.
  static const _bright = 0.88;

  /// Fills the mesh for this moment. It runs for every corner in every
  /// frame, a couple of thousand times, so the inner loop is written out
  /// flat: no closures and no calls that box a number.
  void _build(Size size, double t, double open) {
    final reach = w.reach ?? auroraReach(size);
    final energy = state._energy;
    final lift = state._lift;
    final mesh = state._mesh;
    final rows = _Mesh.rowCount;
    const across = _Mesh.columns + 1;
    final colors = mesh.colors;
    final positions = mesh.positions;
    final lines = _Mesh.lines;
    final heights = _Mesh.over;
    const edges = 3;
    const arcRow = edges + _Mesh.under;
    final low0 = _Mesh.edge.last / reach;
    final bell = _bell;
    final fade = _fade;
    final sway = 0.16 * math.sin(2.2 * t) * state._think;
    final peak = energy * (0.34 + 0.42 * lift);
    final strength = 0.20 + energy * (0.50 + 0.16 * lift);
    final dark = w.dark;

    for (var c = 0; c < across; c++) {
      final x = c / _Mesh.columns;
      // The colors come in from the left and wander a little on the way.
      final at = x - state._slide + 0.015 * math.sin(t * 0.55 + x * 5);
      _hue(at + 0.16);
      // Under the arc: the colors further along, cooler.
      final ur = _r * 0.74 + 0.26 * 0.42;
      final ug = _g * 0.74 + 0.26 * 0.60;
      final ub = _b * 0.74 + 0.26 * 0.95;
      _hue(at);
      final r = _r, g = _g, b = _b;

      final u = x - 0.5 - sway;
      final crestAt = peak * _look(bell, u / 0.21);
      final middle = _look(bell, u / 0.30);
      // How far this column's color climbs: highest behind the arc.
      final tall =
          0.30 +
          energy *
              (0.16 +
                  (0.48 + 0.22 * lift) * middle +
                  0.05 * math.sin(at * 17 + t * 0.9));
      // And how strong it is: weaker toward the corners.
      final own = strength * (1 - energy * 0.5 * (1 - middle));
      final side = 1 - 0.65 * _smooth(0.30, 0.56, u.abs());
      final crestAlpha = energy * (0.36 + 0.10 * lift) * side;
      // Closing in from both sides as a docked conversation runs out.
      final window = open >= 1
          ? 255.0
          : 255 *
                (1 -
                    _smooth(
                      open * 1.15 - 0.15,
                      open * 1.15,
                      (2 * x - 1).abs(),
                    ));

      for (var row = 0; row < rows; row++) {
        double v;
        if (row < edges) {
          v = _Mesh.edge[row] / reach;
        } else if (row < arcRow) {
          v = crestAt * (row - edges + 1) / _Mesh.under;
        } else {
          v = crestAt + heights[row - arcRow];
        }
        if (row >= edges && v < low0) v = low0;
        // Down to nothing by the mesh's end.
        var end = (top - v) / (top * 0.3);
        end = end <= 0 ? 0 : (end >= 1 ? 1 : end * end * (3 - 2 * end));
        final d = v - crestAt;
        var below = (0.02 - d) / 0.16;
        below = below <= 0 ? 0 : (below >= 1 ? 1 : below);
        below = below * below * (3 - 2 * below) * energy;
        final curtain = own * _look(fade, v / tall) * end * (1 - 0.7 * below);
        final under = below * 0.42 * side;
        final line = row < edges ? lines[row] * energy * side : 0.0;
        final crest = crestAlpha * _look(bell, d / (d > 0 ? 0.17 : 0.16));
        final dr = d - _split;
        final db = d + _split;
        final crestR = crestAlpha * _look(bell, dr / (dr > 0 ? 0.17 : 0.16));
        final crestB = crestAlpha * _look(bell, db / (db > 0 ? 0.17 : 0.16));
        double alpha, or, og, ob;
        if (dark) {
          var lr = r * curtain + ur * under + crestR;
          var lg = g * curtain + ug * under + crest;
          var lb = b * curtain + ub * under + crestB;
          // 1 - e^-x, near enough: _bright times that of the light over it.
          final xr = lr / _bright, xg = lg / _bright, xb = lb / _bright;
          lr = lr / (1 + xr * (0.5 + xr / 12)) + line;
          lg = lg / (1 + xg * (0.5 + xg / 12)) + line;
          lb = lb / (1 + xb * (0.5 + xb / 12)) + line;
          // The light as a color laid over the backdrop, so the glow also
          // works where the backdrop lets the screen through.
          var a = lr > lg ? lr : lg;
          if (lb > a) a = lb;
          a /= 1 - _ground;
          final per = a > 1e-4 ? 1 / a : 0.0;
          alpha = a;
          or = lr * per + _ground;
          og = lg * per + _ground;
          ob = lb * per + _ground;
        } else {
          // On paper the bloom is ink. A thin wash of it hardly shows where
          // the same light on black does, so the faint parts are lifted far
          // more than the strong ones. The arc is white over it, as pale
          // against the colors as it is in the dark.
          final x = 2.6 * curtain;
          final bloom = x / (1 + x * (0.5 + x / 12));
          final low = under * 1.1;
          var ink = bloom + low;
          final per = 0.94 / (ink + 1e-4);
          if (ink > 0.92) ink = 0.92;
          final white = crest * 1.75;
          final wr = crestR * 1.75, wb = crestB * 1.75;
          alpha = white + ink * (1 - white);
          final over = 1 / (alpha + 1e-4);
          or =
              over *
              (wr + ink * (1 - wr) * (0.06 + per * (r * bloom + ur * low)));
          og =
              over *
              (white +
                  ink * (1 - white) * (0.06 + per * (g * bloom + ug * low)));
          ob =
              over *
              (wb + ink * (1 - wb) * (0.06 + per * (b * bloom + ub * low)));
        }
        if (alpha > 1) alpha = 1;
        // Every part is at least 0, so only the top needs a stop.
        final i = row * across + c;
        positions[i * 2] = x * size.width;
        positions[i * 2 + 1] = size.height - v * reach;
        colors[i] =
            (alpha * window + 0.5).toInt() << 24 |
            (or >= 1 ? 255 : (or * 255 + 0.5).toInt()) << 16 |
            (og >= 1 ? 255 : (og * 255 + 0.5).toInt()) << 8 |
            (ob >= 1 ? 255 : (ob * 255 + 0.5).toInt());
      }
    }
  }

  @override
  bool shouldRepaint(_AuroraPainter old) => true;
}
