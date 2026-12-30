import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../managers/sendspin/visualizer_manager.dart';
import 'scene.dart';

/// Every moment of the song as a ridge that drifts away to the horizon, the
/// low end in the middle and each channel to its own side.
///
/// All of it is one mesh of colored triangles a frame, back to front: the
/// face of each ridge hides the ones behind it, and its line has soft edges
/// of its own.
class RidgeModel extends VisualizerModel {
  /// Ridges on the way to the horizon, and how many a second join them.
  static const _rows = 30;
  static const _perSecond = 15.0;

  /// Points a ridge keeps. The far ones are drawn with every second or
  /// fourth.
  static const _points = 193;
  static int _skip(int row) => row < 8
      ? 1
      : row < 18
      ? 2
      : 4;

  final _light = GlowPainter();
  final _history = [for (var i = 0; i <= _rows; i++) Float32List(_points)];
  final _now = Float32List(_points);
  final _shown = Float32List(_points);
  double _phase = 0;
  double _glow = 0;
  double _tallest = 0;

  /// Points across the ground and down it.
  static const _groundPoints = 25;
  static const _groundRows = 9;

  late final Uint16List _indices;
  late final Float32List _positions;
  late final Int32List _colors;

  RidgeModel() {
    final order = <int>[];
    var at = 0;
    void strip(int count, int rails) {
      for (var i = 0; i < count - 1; i++) {
        final a = at + i * rails;
        for (var rail = 0; rail < rails - 1; rail++) {
          final p = a + rail;
          order.addAll([p, p + 1, p + rails, p + rails, p + 1, p + rails + 1]);
        }
      }
      at += count * rails;
    }

    strip(_groundRows, _groundPoints);
    // Three for the face of a ridge and four for its line, then the floor.
    for (var row = _rows; row >= -1; row--) {
      final count = (_points - 1) ~/ _skip(row) + 1;
      strip(count, 3);
      strip(count, 4);
    }
    strip(4, 3);
    _positions = Float32List(at * 2);
    _colors = Int32List(at);
    _indices = Uint16List.fromList(order);
  }

  @override
  void advance(double dt, SoundFrame frame) {
    _sample(frame);
    _glow += (frame.bass - _glow) * min(1, dt * 12);
    _phase += min(4.0, dt * _perSecond);
    while (_phase >= 1) {
      _phase -= 1;
      _history.insert(0, _history.removeLast()..setAll(0, _now));
    }
    _tallest = 0;
    for (final row in _history) {
      for (var i = 0; i < _points; i += 8) {
        if (row[i] > _tallest) _tallest = row[i];
      }
    }
  }

  @override
  bool get atRest => _tallest < .004 && _glow < .004;

  final _coarse = Float32List((_points - 1) ~/ 2 + 1);

  void _sample(SoundFrame frame) {
    final middle = (_coarse.length - 1) ~/ 2;
    for (var i = 0; i <= middle; i++) {
      final u = i / middle;
      final at = pow(u, .85).toDouble();
      final edge = pow(max(0, cos(u * pi / 2)), .55).toDouble();
      _coarse[middle - i] = bandAt(frame, false, at) * edge;
      _coarse[middle + i] = bandAt(frame, true, at) * edge;
    }
    _coarse[middle] = (_coarse[middle - 1] + _coarse[middle + 1]) / 2;
    for (var i = 0; i < _coarse.length; i++) {
      final a = _coarse[max(0, i - 1)];
      final b = _coarse[i];
      final c = _coarse[min(_coarse.length - 1, i + 1)];
      _now[i * 2] = (a + 6 * b + c) / 8;
      if (i * 2 + 1 < _points) _now[i * 2 + 1] = (b + c) / 2;
    }
  }

  @override
  void paint(Canvas canvas, VisualizerScene scene) {
    final focus = scene.focus;
    if (focus.width < 40 || focus.height < 40) return;
    final colors = scene.colors;
    final center = focus.center.dx;
    final front = focus.bottom;
    final horizon = focus.top + focus.height * .3;
    final reach = focus.width * .62;
    final height = focus.height * .5 * scene.intensity;

    _light.paint(
      canvas,
      scene,
      Offset(center, horizon + 10),
      focus.longestSide * (.42 + .16 * _glow),
      (colors[0], .26 + .4 * _glow),
      (colors[1], .08 + .12 * _glow),
    );

    final far = 1 / (1 + _rows * .13);
    double nearness(double z) => (1 / (1 + z * .13) - far) / (1 - far);
    double baseline(double k) => horizon + (front - horizon) * k;

    var at = 0;
    void vertex(double x, double y, int color) {
      _positions[at * 2] = x;
      _positions[at * 2 + 1] = y;
      _colors[at++] = color;
    }

    int fade(int color, double opacity) =>
        (color & 0xFFFFFF) | ((opacity * 255).round() << 24);
    // They thin out toward the sides instead of ending, [u] from 0 to 1.
    double shown(double u, double x) =>
        min(1.0, min(u, 1 - u) * 5) * scene.visible(x);
    double spread(double k) => reach * (.5 + .62 * k);

    // One ground under all of them. Each face fades out into it, so none
    // ends in an edge.
    final ground = argb(scene.ground, 1);
    for (var row = 0; row < _groundRows; row++) {
      final last = row == _groundRows - 1;
      final k = last ? 1.0 : pow(row / (_groundRows - 2), 2).toDouble();
      for (var i = 0; i < _groundPoints; i++) {
        final u = i / (_groundPoints - 1);
        final x = center + (u * 2 - 1) * spread(k);
        vertex(
          x,
          last ? scene.bounds.bottom : baseline(k),
          fade(ground, .95 * min(1.0, k * 12) * shown(u, x)),
        );
      }
    }

    const white = Color(0xFFFFFFFF);
    for (var row = _rows; row >= -1; row--) {
      final heights = row < 0 ? _now : _history[row];
      final z = row < 0 ? 0.0 : row + _phase;
      final k = nearness(z).clamp(0.0, 1.0);
      final skip = _skip(row);
      final y = baseline(k);
      final wide = spread(k);
      final tall = height * (.24 + .76 * k);
      final tone = k > .5
          ? Color.lerp(colors[1], colors[0], k * 2 - 1)!
          : Color.lerp(colors[2], colors[1], k * 2)!;
      final line = argb(row < 0 ? Color.lerp(tone, white, .35)! : tone, 1);
      // The last one fades in at the horizon instead of appearing.
      final strength = min(1.0, .2 + k * .9) * min(1.0, k * 12);
      final face = argb(Color.lerp(scene.ground, tone, .05 * (1 - k))!, 1);
      final faceStrength = .95 * min(1.0, k * 12);
      // It is gone where the next ridge stands.
      final foot = baseline(nearness(z - 1));
      for (var i = 0; i < _points; i += skip) {
        final x = center + (i / (_points - 1) * 2 - 1) * wide;
        _shown[i] = shown(i / (_points - 1), x);
        final color = fade(face, faceStrength * _shown[i]);
        vertex(x, y - heights[i] * tall, color);
        vertex(x, y, color);
        vertex(x, foot, face & 0xFFFFFF);
      }
      final half = (1 + 2 * k - 1) / 2;
      final gapX = 2 * wide * skip / (_points - 1);
      for (var i = 0; i < _points; i += skip) {
        final x = center + (i / (_points - 1) * 2 - 1) * wide;
        final top = y - heights[i] * tall;
        final before = y - heights[max(0, i - skip)] * tall;
        final after = y - heights[min(_points - 1, i + skip)] * tall;
        // Across the line, so a steep slope is not thinner.
        final slope = (after - before) / (2 * gapX);
        final size = 1 / sqrt(1 + slope * slope);
        final nx = -slope * size;
        final color = fade(line, strength * _shown[i]);
        final clear = line & 0xFFFFFF;
        vertex(x - nx * (half + 1), top - size * (half + 1), clear);
        vertex(x - nx * half, top - size * half, color);
        vertex(x + nx * half, top + size * half, color);
        vertex(x + nx * (half + 1), top + size * (half + 1), clear);
      }
    }
    // The floor the words stand on.
    final bounds = scene.bounds;
    final settled = min(bounds.bottom, front + 70);
    final floor = scene.ground;
    for (final x in [
      bounds.left,
      scene.fades ? focus.left + focus.width * .62 : bounds.right - 2,
      scene.fades ? focus.left + focus.width * 1.05 : bounds.right - 1,
      bounds.right,
    ]) {
      vertex(x, front, argb(floor, 0));
      final color = argb(floor, .9 * scene.visible(x));
      vertex(x, settled, color);
      vertex(x, bounds.bottom, color);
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
