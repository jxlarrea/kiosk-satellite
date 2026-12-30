import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../managers/sendspin/visualizer_manager.dart';

/// Where a visualizer draws and in which colors.
class VisualizerScene {
  VisualizerScene({
    required this.bounds,
    required this.focus,
    required this.colors,
    this.cover,
    this.intensity = 1,
  }) : ground = Color.lerp(const Color(0xFF000000), colors[3], .3)!;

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
  bool get fades => cover == null && focus.right < bounds.right - 1;
  double get _fadeFrom => focus.left + focus.width * .62;
  double get _fadeTo => focus.left + focus.width * 1.05;

  /// How much of the drawing is left at [x].
  double visible(double x) {
    if (!fades) return 1;
    final u = ((x - _fadeFrom) / (_fadeTo - _fadeFrom)).clamp(0.0, 1.0);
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
  final place = at.clamp(0.0, 1.0) * (frame.bands - 1);
  final band = place.floor();
  final next = min(frame.bands - 1, band + 1);
  final a = right ? frame.right(band) : frame.left(band);
  final b = right ? frame.right(next) : frame.left(next);
  return a + (b - a) * (place - band);
}

/// [color] at [opacity] as the ARGB a vertex holds.
int argb(Color color, double opacity) =>
    ((opacity.clamp(0.0, 1.0) * 255).round() << 24) |
    ((color.r * 255).round() << 16) |
    ((color.g * 255).round() << 8) |
    (color.b * 255).round();

/// A round light, brightest in the middle. Drawn as colored triangles: some
/// PowerVR drivers break up round gradients (issue #1819).
class GlowPainter {
  static const _spokes = 48;
  static const _stops = 5;
  static final Uint16List _indices = _buildIndices();
  final _positions = Float32List((1 + _spokes * _stops) * 2);
  final _colors = Int32List(1 + _spokes * _stops);

  static Uint16List _buildIndices() {
    final out = <int>[];
    for (var s = 0; s < _spokes; s++) {
      final n = (s + 1) % _spokes;
      out.addAll([0, 1 + s, 1 + n]);
      for (var r = 0; r < _stops - 1; r++) {
        final a = 1 + r * _spokes;
        final b = a + _spokes;
        out.addAll([a + s, b + s, a + n, a + n, b + s, b + n]);
      }
    }
    return Uint16List.fromList(out);
  }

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
    _positions[0] = center.dx;
    _positions[1] = center.dy;
    _colors[0] = argb(middle.$1, middle.$2 * scene.visible(center.dx));
    for (var r = 0; r < _stops; r++) {
      final u = (r + 1) / _stops;
      final color = Color.lerp(middle.$1, half.$1, min(1, u * 2))!;
      final opacity = u < .5
          ? middle.$2 + (half.$2 - middle.$2) * u * 2
          : half.$2 * pow(2 - u * 2, 1.4);
      for (var s = 0; s < _spokes; s++) {
        final angle = s / _spokes * pi * 2;
        final x = center.dx + cos(angle) * radius * u;
        final i = 1 + r * _spokes + s;
        _positions[i * 2] = x;
        _positions[i * 2 + 1] = center.dy + sin(angle) * radius * u;
        _colors[i] = argb(color, opacity * scene.visible(x));
      }
    }
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      _positions,
      colors: _colors,
      indices: _indices,
    );
    canvas.drawVertices(mesh, BlendMode.dst, Paint());
    mesh.dispose();
  }
}
