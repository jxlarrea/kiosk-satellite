import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../managers/sendspin/visualizer_manager.dart';
import 'scene.dart';

/// The spectrum as rays out of the album art's own outline: the left
/// channel up the left side and the right one up the right, the low end at
/// the bottom. A beat sends a ring outward.
///
/// The rings and the rays are one mesh of colored triangles with soft edges.
/// A stroke for each ray is too slow for an Echo Show 5.
class HaloModel extends VisualizerModel {
  static const _ringSeconds = 1.5;

  /// The cover and the space its rays need, as a share of the cover.
  static const room = 1.56;

  /// The corners of a cover [side] long.
  static double corner(double side) => min(24, side * .12);

  SoundFrame _frame = SoundFrame.silent();
  double _glow = 0;

  /// How old each ring is, in seconds.
  final _rings = <double>[];
  final _light = GlowPainter();
  Rect? _outlined;
  int _rays = 0;
  final _points = <(Offset, Offset)>[];

  @override
  void advance(double dt, SoundFrame frame) {
    _frame = frame;
    _glow += (frame.bass - _glow) * min(1, dt * 15);
    for (var i = 0; i < _rings.length; i++) {
      _rings[i] += dt;
    }
    _rings.removeWhere((age) => age >= _ringSeconds);
    if (frame.beat) {
      _rings.add(0);
      if (_rings.length > _maxRings) _rings.removeAt(0);
    }
  }

  @override
  bool get atRest => _rings.isEmpty && _glow < .004 && _frame.loudness < .004;

  @override
  double get pulse => 1 + .02 * _frame.bass;

  @override
  void paint(Canvas canvas, VisualizerScene scene) {
    final cover = scene.cover;
    if (cover == null || cover.shortestSide < 24) return;
    final colors = scene.colors;
    final side = cover.shortestSide;
    final corner = HaloModel.corner(side);
    final space =
        min(
          scene.focus.height - cover.height,
          scene.focus.width - cover.width,
        ) /
        2;
    final gap = (side * .035).clamp(4.0, 14.0);
    final length = max(8.0, min(space, side * .5) - gap - 4);

    _light.paint(
      canvas,
      scene,
      cover.center,
      (cover.longestSide * .5 + length * (.9 + _glow * 1.1)) * 1.25,
      (colors[0], .1 + .34 * _glow),
      (colors[2], .06 + .2 * _glow),
    );

    _at = 0;
    for (var i = 0; i < _maxRings; i++) {
      if (i >= _rings.length) {
        _skip(_ringPoints * 4);
        continue;
      }
      final age = _rings[i] / _ringSeconds;
      final out = gap + length * (.25 + 1.15 * sqrt(age));
      _ring(
        cover.inflate(out),
        corner + out,
        2.2 - 1.6 * age,
        argb(colors[1], .42 * pow(1 - age, 1.6)),
      );
    }

    _outline(cover, cover.inflate(gap), corner + gap, side > 170 ? 64 : 44);
    final half = (_step * .25).clamp(1.0, 3.5);
    for (var i = 0; i < _points.length; i++) {
      final right = i >= _rays;
      final at = (right ? i - _rays : i) / (_rays - 1);
      final level = pow(
        (bandAt(_frame, right, at) * scene.intensity).clamp(0.0, 1.0),
        1.2,
      ).toDouble();
      final tone = at < .5
          ? Color.lerp(colors[0], colors[1], at * 2)!
          : Color.lerp(colors[1], colors[2], at * 2 - 1)!;
      final color = argb(
        Color.lerp(tone, const Color(0xFFFFFFFF), level * .25)!,
        .62 + .38 * level,
      );
      final (start, normal) = _points[i];
      _ray(start, normal, 1.5 + level * length, half, color);
    }
    _skip(_positions.length ~/ 2 - _at);
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      _positions,
      colors: _colors,
      indices: _indices,
    );
    canvas.drawVertices(mesh, BlendMode.dst, Paint());
    mesh.dispose();
  }

  static const _maxRings = 4;
  static const _maxRays = 64;

  /// Points around a ring, and around a ray with its round ends. A ring has
  /// four at each of them across its line, a ray two.
  static const _corner = 17;
  static const _ringPoints = _corner * 4;
  static const _cap = 5;
  static const _rayPoints = _cap * 2;
  static const _vertices =
      _maxRings * _ringPoints * 4 + _maxRays * 2 * _rayPoints * 2;
  final _positions = Float32List(_vertices * 2);
  final _colors = Int32List(_vertices);
  int _at = 0;

  static final _indices = () {
    final out = <int>[];
    void loop(int first, int points, int rails) {
      for (var i = 0; i < points; i++) {
        final a = first + i * rails;
        final b = first + (i + 1) % points * rails;
        for (var rail = 0; rail < rails - 1; rail++) {
          final p = a + rail;
          final q = b + rail;
          out.addAll([p, p + 1, q, q, p + 1, q + 1]);
        }
      }
    }

    var at = 0;
    for (var i = 0; i < _maxRings; i++) {
      loop(at, _ringPoints, 4);
      at += _ringPoints * 4;
    }
    for (var i = 0; i < _maxRays * 2; i++) {
      for (var p = 1; p < _rayPoints - 1; p++) {
        out.addAll([at, at + p * 2, at + p * 2 + 2]);
      }
      loop(at, _rayPoints, 2);
      at += _rayPoints * 2;
    }
    return Uint16List.fromList(out);
  }();

  /// The way a corner's and a round end's points look, a quarter and a half
  /// turn.
  static final _quarter = [
    for (var i = 0; i < _corner; i++)
      Offset.fromDirection(i / (_corner - 1) * pi / 2),
  ];
  static final _round = [
    for (var i = 0; i < _cap; i++) Offset.fromDirection(i / (_cap - 1) * pi),
  ];

  void _vertex(double x, double y, int color) {
    _positions[_at * 2] = x;
    _positions[_at * 2 + 1] = y;
    _colors[_at++] = color;
  }

  /// Leaves the next [count] out of the picture.
  void _skip(int count) {
    _positions.fillRange(_at * 2, (_at + count) * 2, 0);
    _at += count;
  }

  void _ring(Rect edge, double corner, double width, int color) {
    final clear = color & 0xFFFFFF;
    final half = max(0.0, width / 2 - .5);
    for (var side = 0; side < 4; side++) {
      final x = side == 0 || side == 3
          ? edge.right - corner
          : edge.left + corner;
      final y = side < 2 ? edge.bottom - corner : edge.top + corner;
      for (final turn in _quarter) {
        final (dx, dy) = switch (side) {
          0 => (turn.dx, turn.dy),
          1 => (-turn.dy, turn.dx),
          2 => (-turn.dx, -turn.dy),
          _ => (turn.dy, -turn.dx),
        };
        for (final (out, tone) in [
          (corner - half - 1, clear),
          (corner - half, color),
          (corner + half, color),
          (corner + half + 1, clear),
        ]) {
          _vertex(x + dx * out, y + dy * out, tone);
        }
      }
    }
  }

  void _ray(
    Offset start,
    Offset normal,
    double length,
    double half,
    int color,
  ) {
    final clear = color & 0xFFFFFF;
    final inner = half - .5;
    final outer = half + .5;
    for (var end = 0; end < 2; end++) {
      // The far end turns one way and the near end back.
      final way = end == 0 ? 1.0 : -1.0;
      final x = start.dx + (end == 0 ? normal.dx * length : 0);
      final y = start.dy + (end == 0 ? normal.dy * length : 0);
      for (final turn in _round) {
        final dx = (-normal.dy * turn.dx + normal.dx * turn.dy) * way;
        final dy = (normal.dx * turn.dx + normal.dy * turn.dy) * way;
        _vertex(x + dx * inner, y + dy * inner, color);
        _vertex(x + dx * outer, y + dy * outer, clear);
      }
    }
  }

  double _step = 0;

  /// Where each ray starts and points, both sides from the bottom center up.
  void _outline(Rect cover, Rect edge, double corner, int rays) {
    if (_outlined == cover && _rays == rays) return;
    _outlined = cover;
    _rays = rays;
    final across = edge.width / 2 - corner;
    final up = edge.height - 2 * corner;
    final quarter = pi * corner / 2;
    final half = 2 * across + up + 2 * quarter;
    _step = half / rays;
    // The right half, as an offset from the outline's center line.
    (Offset, Offset) at(double d) {
      if (d < across) {
        return (Offset(edge.center.dx + d, edge.bottom), const Offset(0, 1));
      }
      d -= across;
      if (d < quarter) {
        final n = Offset(sin(d / corner), cos(d / corner));
        return (
          Offset(edge.right - corner, edge.bottom - corner) + n * corner,
          n,
        );
      }
      d -= quarter;
      if (d < up) {
        return (
          Offset(edge.right, edge.bottom - corner - d),
          const Offset(1, 0),
        );
      }
      d -= up;
      if (d < quarter) {
        final n = Offset(cos(d / corner), -sin(d / corner));
        return (Offset(edge.right - corner, edge.top + corner) + n * corner, n);
      }
      d -= quarter;
      return (Offset(edge.right - corner - d, edge.top), const Offset(0, -1));
    }

    final side = [for (var i = 0; i < rays; i++) at((i + .5) * _step)];
    _points
      ..clear()
      ..addAll([
        for (final (p, n) in side)
          (Offset(2 * edge.center.dx - p.dx, p.dy), Offset(-n.dx, n.dy)),
      ])
      ..addAll(side);
  }
}
