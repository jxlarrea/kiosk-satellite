import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../managers/sendspin/visualizer_manager.dart';

/// Shared paint for vertex-colored meshes.
final visualizerMeshPaint = Paint();

/// Where a visualizer draws and in which colors.
class VisualizerScene {
  VisualizerScene({
    required this.bounds,
    required this.focus,
    required this.colors,
    this.cover,
    this.intensity = 1,
  }) : ground = Color.lerp(const Color(0xFF000000), colors[3], .3)!,
       fades = cover == null && focus.right < bounds.right - 1,
       _fadeFrom = focus.left + focus.width * .62,
       _invFadeSpan = focus.width > 0 ? 1 / (focus.width * .43) : 0;

  /// The whole view.
  final Rect bounds;

  /// The part no words, buttons or lyrics cover.
  final Rect focus;

  /// The album art, for a visualizer that grows around it.
  final Rect? cover;

  /// Four colors, brightest first.
  final List<Color> colors;

  /// The dark the picture stands on.
  final Color ground;
  final double intensity;

  /// Words stand to the right of the focus, so the drawing fades out before
  /// they start. Around the album art it ends inside the focus anyway.
  final bool fades;
  final double _fadeFrom;
  final double _invFadeSpan;

  /// How much of the drawing is left at [x].
  double visible(double x) {
    if (!fades) return 1;
    final u = ((x - _fadeFrom) * _invFadeSpan).clamp(0.0, 1.0);
    return 1 - u * u * (3 - 2 * u);
  }
}

/// A visualizer's motion and its drawing. It moves with the sound and not
/// with the screen, so two frames of sound drawn as one lose nothing.
abstract class VisualizerModel {
  /// [dt] seconds passed and [frame] sounds now.
  void advance(double dt, SoundFrame frame);

  /// Nothing moves until the next sound.
  bool get atRest;

  /// How much larger than its place the album art is drawn.
  double get pulse => 1;

  void paint(Canvas canvas, VisualizerScene scene);
}

/// A value of [channel] between two bands, [at] from 0 to 1.
double bandAt(SoundFrame frame, bool right, double at) {
  final clamped = at <= 0 ? 0.0 : (at >= 1 ? 1.0 : at);
  final last = frame.bands - 1;
  final place = clamped * last;
  final band = place.toInt();
  final next = band < last ? band + 1 : last;
  final a = right ? frame.right(band) : frame.left(band);
  final b = right ? frame.right(next) : frame.left(next);
  return a + (b - a) * (place - band);
}

/// 24-bit RGB integer (0x00RRGGBB) of [color].
int rgbOf(Color color) =>
    ((color.r * 255 + .5).toInt() << 16) |
    ((color.g * 255 + .5).toInt() << 8) |
    (color.b * 255 + .5).toInt();

/// Linearly interpolates two 24-bit RGB values by [t] in 0..256.
int lerpRgb256(int a, int b, int t) {
  final ar = (a >> 16) & 0xFF;
  final ag = (a >> 8) & 0xFF;
  final ab = a & 0xFF;
  final br = (b >> 16) & 0xFF;
  final bg = (b >> 8) & 0xFF;
  final bb = b & 0xFF;
  return ((ar + (((br - ar) * t) >> 8)) << 16) |
      ((ag + (((bg - ag) * t) >> 8)) << 8) |
      (ab + (((bb - ab) * t) >> 8));
}

/// Packs 24-bit [rgb] and [opacity] (0..1) into an ARGB32 vertex color.
int packArgb(int rgb, double opacity) {
  final a = (opacity * 255 + .5).toInt();
  final clamped = a <= 0 ? 0 : (a >= 255 ? 255 : a);
  return (clamped << 24) | rgb;
}

/// [color] at [opacity] as the ARGB a vertex holds.
int argb(Color color, double opacity) => packArgb(rgbOf(color), opacity);

/// A round light, brightest in the middle. Drawn as colored triangles: some
/// PowerVR drivers break up round gradients (issue #1819).
class GlowPainter {
  static const _spokes = 32;
  static const _stops = 5;
  static const vertexCount = 1 + _spokes * _stops;
  static const indexCount = _spokes * (1 + (_stops - 1) * 2) * 3;

  static final Float32List _unitCos = Float32List.fromList([
    for (var s = 0; s < _spokes; s++) cos(s / _spokes * pi * 2),
  ]);
  static final Float32List _unitSin = Float32List.fromList([
    for (var s = 0; s < _spokes; s++) sin(s / _spokes * pi * 2),
  ]);
  static final Float32List _stopU = Float32List.fromList([
    for (var r = 0; r < _stops; r++) (r + 1) / _stops,
  ]);
  static final Int32List _stopMix256 = Int32List.fromList([
    for (var r = 0; r < _stops; r++)
      (min(1.0, (r + 1) / _stops * 2) * 256 + .5).toInt(),
  ]);
  static final Float32List _stopTail = Float32List.fromList([
    for (var r = 0; r < _stops; r++)
      (r + 1) / _stops < .5
          ? 0.0
          : pow(2 - (r + 1) / _stops * 2, 1.4).toDouble(),
  ]);

  static final Uint16List _indices = () {
    final out = <int>[];
    appendIndices(out, 0);
    return Uint16List.fromList(out);
  }();

  /// Appends this glow's triangle indices starting at vertex [base].
  static void appendIndices(List<int> out, int base) {
    for (var s = 0; s < _spokes; s++) {
      final n = (s + 1) % _spokes;
      out.addAll([base, base + 1 + s, base + 1 + n]);
      for (var r = 0; r < _stops - 1; r++) {
        final a = base + 1 + r * _spokes;
        final b = a + _spokes;
        out.addAll([a + s, b + s, a + n, a + n, b + s, b + n]);
      }
    }
  }

  /// Writes [vertexCount] glow vertices into [positions] and [colors] at [at],
  /// so a caller can batch the glow and its own geometry in one drawVertices.
  static int writeVertices(
    Float32List positions,
    Int32List colors,
    int at,
    VisualizerScene scene,
    Offset center,
    double radius,
    (Color, double) middle,
    (Color, double) half,
  ) {
    if (radius <= 0) {
      positions.fillRange(at * 2, (at + vertexCount) * 2, 0);
      colors.fillRange(at, at + vertexCount, 0);
      return at + vertexCount;
    }
    final cx = center.dx;
    final cy = center.dy;
    final midRgb = rgbOf(middle.$1);
    final halfRgb = rgbOf(half.$1);
    final midOp = middle.$2;
    final halfOp = half.$2;
    final fades = scene.fades;
    positions[at * 2] = cx;
    positions[at * 2 + 1] = cy;
    colors[at] = packArgb(midRgb, fades ? midOp * scene.visible(cx) : midOp);
    var idx = at + 1;
    final uCos = _unitCos;
    final uSin = _unitSin;
    for (var r = 0; r < _stops; r++) {
      final u = _stopU[r];
      final ringRadius = radius * u;
      final rgb = lerpRgb256(midRgb, halfRgb, _stopMix256[r]);
      final opacity = u < .5
          ? midOp + (halfOp - midOp) * u * 2
          : halfOp * _stopTail[r];
      if (!fades) {
        final packed = packArgb(rgb, opacity);
        for (var s = 0; s < _spokes; s++) {
          positions[idx * 2] = cx + uCos[s] * ringRadius;
          positions[idx * 2 + 1] = cy + uSin[s] * ringRadius;
          colors[idx++] = packed;
        }
      } else {
        for (var s = 0; s < _spokes; s++) {
          final x = cx + uCos[s] * ringRadius;
          positions[idx * 2] = x;
          positions[idx * 2 + 1] = cy + uSin[s] * ringRadius;
          colors[idx++] = packArgb(rgb, opacity * scene.visible(x));
        }
      }
    }
    return idx;
  }

  final _positions = Float32List(vertexCount * 2);
  final _colors = Int32List(vertexCount);

  /// [middle] at the center, [half] halfway out, nothing at [radius].
  void paint(
    Canvas canvas,
    VisualizerScene scene,
    Offset center,
    double radius,
    (Color, double) middle,
    (Color, double) half,
  ) {
    if (radius <= 0) return;
    writeVertices(_positions, _colors, 0, scene, center, radius, middle, half);
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      _positions,
      colors: _colors,
      indices: _indices,
    );
    canvas.drawVertices(mesh, BlendMode.dst, visualizerMeshPaint);
    mesh.dispose();
  }
}
