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
/// The glow, the rays and the active rings are drawn as one mesh of colored
/// triangles with soft edges.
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
  Rect? _outlined;
  int _rays = 0;
  double _step = 0;

  /// Cached per-ray geometry: [startX, startY, normalX, normalY] followed by
  /// 10 cap points of [dxInner, dyInner, dxOuter, dyOuter] (44 floats/ray).
  static const _geomStride = 4 + _rayPoints * 4;
  final _rayGeom = Float32List(_maxRays * 2 * _geomStride);

  /// Cached 24-bit base RGB tones along one side, refreshed when colors change.
  final _toneRgb = Int32List(_maxRays);
  final _atTable = Float32List(_maxRays);
  int _toneRays = 0;
  int _c0 = -1;
  int _c1 = -1;
  int _c2 = -1;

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
    final rays = side > 170 ? 64 : 44;

    final pos = _positions;
    final col = _colors;
    var at = GlowPainter.writeVertices(
      pos,
      col,
      0,
      scene,
      cover.center,
      (cover.longestSide * .5 + length * (.9 + _glow * 1.1)) * 1.25,
      (colors[0], .1 + .34 * _glow),
      (colors[2], .06 + .2 * _glow),
    );

    _outline(cover, cover.inflate(gap), corner + gap, rays);
    _updateTones(rays, colors);

    final frame = _frame;
    final intensity = scene.intensity;
    final geom = _rayGeom;
    final tones = _toneRgb;
    final ats = _atTable;
    final totalRays = rays * 2;
    for (var i = 0; i < totalRays; i++) {
      final right = i >= rays;
      final bandIdx = right ? i - rays : i;
      final raw = bandAt(frame, right, ats[bandIdx]) * intensity;
      final level = _pow12Unit(raw);
      final whiteMix = (level * 64 + .5).toInt();
      final rgb = lerpRgb256(tones[bandIdx], 0xFFFFFF, whiteMix);
      final color = packArgb(rgb, .62 + .38 * level);
      final clear = color & 0xFFFFFF;
      final rayLen = 1.5 + level * length;

      var g = i * _geomStride;
      final sx = geom[g];
      final sy = geom[g + 1];
      final tx = sx + geom[g + 2] * rayLen;
      final ty = sy + geom[g + 3] * rayLen;
      g += 4;
      for (var p = 0; p < _cap; p++) {
        pos[at * 2] = tx + geom[g];
        pos[at * 2 + 1] = ty + geom[g + 1];
        col[at++] = color;
        pos[at * 2] = tx + geom[g + 2];
        pos[at * 2 + 1] = ty + geom[g + 3];
        col[at++] = clear;
        g += 4;
      }
      for (var p = 0; p < _cap; p++) {
        pos[at * 2] = sx + geom[g];
        pos[at * 2 + 1] = sy + geom[g + 1];
        col[at++] = color;
        pos[at * 2] = sx + geom[g + 2];
        pos[at * 2 + 1] = sy + geom[g + 3];
        col[at++] = clear;
        g += 4;
      }
    }

    final ringCount = _rings.length;
    if (ringCount > 0) {
      final ringRgb = rgbOf(colors[1]);
      for (var i = 0; i < ringCount; i++) {
        final age = _rings[i] / _ringSeconds;
        final out = gap + length * (.25 + 1.15 * sqrt(age));
        final rem = 1 - age;
        final alpha = .42 * rem * sqrt(rem);
        at = _writeRing(
          pos,
          col,
          at,
          cover.inflate(out),
          corner + out,
          2.2 - 1.6 * age,
          packArgb(ringRgb, alpha),
        );
      }
    }

    final indexTable = rays == 44 ? _indices44 : _indices64;
    final activeIndices =
        GlowPainter.indexCount +
        totalRays * _rayIndexCount +
        ringCount * _ringIndexCount;
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      Float32List.sublistView(pos, 0, at * 2),
      colors: Int32List.sublistView(col, 0, at),
      indices: Uint16List.sublistView(indexTable, 0, activeIndices),
    );
    canvas.drawVertices(mesh, BlendMode.dst, visualizerMeshPaint);
    mesh.dispose();
  }

  static const _maxRings = 4;
  static const _maxRays = 64;

  /// Points around a ring, and around a ray with its round ends. A ring has
  /// four at each of them across its line, a ray two.
  static const _corner = 10;
  static const _ringPoints = _corner * 4;
  static const _ringIndexCount = _ringPoints * 3 * 6;
  static const _cap = 5;
  static const _rayPoints = _cap * 2;
  static const _rayIndexCount = (_rayPoints - 2) * 3 + _rayPoints * 6;
  static const _vertices =
      GlowPainter.vertexCount +
      _maxRays * 2 * _rayPoints * 2 +
      _maxRings * _ringPoints * 4;
  final _positions = Float32List(_vertices * 2);
  final _colors = Int32List(_vertices);

  static Uint16List _buildIndices(int rays) {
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

    GlowPainter.appendIndices(out, 0);
    var at = GlowPainter.vertexCount;
    for (var i = 0; i < rays * 2; i++) {
      for (var p = 1; p < _rayPoints - 1; p++) {
        out.addAll([at, at + p * 2, at + p * 2 + 2]);
      }
      loop(at, _rayPoints, 2);
      at += _rayPoints * 2;
    }
    for (var i = 0; i < _maxRings; i++) {
      loop(at, _ringPoints, 4);
      at += _ringPoints * 4;
    }
    return Uint16List.fromList(out);
  }

  static final Uint16List _indices44 = _buildIndices(44);
  static final Uint16List _indices64 = _buildIndices(64);

  static const _powSlots = 256;
  static final Float32List _pow12Table = Float32List.fromList([
    for (var i = 0; i <= _powSlots; i++) pow(i / _powSlots, 1.2).toDouble(),
  ]);

  static double _pow12Unit(double u) {
    if (u <= 0) return 0;
    if (u >= 1) return 1;
    final scaled = u * _powSlots;
    final idx = scaled.toInt();
    final a = _pow12Table[idx];
    return a + (_pow12Table[idx + 1] - a) * (scaled - idx);
  }

  /// Quarter-turn and half-turn unit vectors for corners and ray caps.
  static final Float32List _quarterCos = Float32List.fromList([
    for (var i = 0; i < _corner; i++) cos(i / (_corner - 1) * pi / 2),
  ]);
  static final Float32List _quarterSin = Float32List.fromList([
    for (var i = 0; i < _corner; i++) sin(i / (_corner - 1) * pi / 2),
  ]);
  static final Float32List _roundCos = Float32List.fromList([
    for (var i = 0; i < _cap; i++) cos(i / (_cap - 1) * pi),
  ]);
  static final Float32List _roundSin = Float32List.fromList([
    for (var i = 0; i < _cap; i++) sin(i / (_cap - 1) * pi),
  ]);

  void _updateTones(int rays, List<Color> colors) {
    final c0 = rgbOf(colors[0]);
    final c1 = rgbOf(colors[1]);
    final c2 = rgbOf(colors[2]);
    if (_toneRays == rays && _c0 == c0 && _c1 == c1 && _c2 == c2) return;
    _toneRays = rays;
    _c0 = c0;
    _c1 = c1;
    _c2 = c2;
    for (var i = 0; i < rays; i++) {
      final at = i / (rays - 1);
      _atTable[i] = at;
      _toneRgb[i] = at < .5
          ? lerpRgb256(c0, c1, (at * 512 + .5).toInt())
          : lerpRgb256(c1, c2, ((at * 2 - 1) * 256 + .5).toInt());
    }
  }

  int _writeRing(
    Float32List pos,
    Int32List col,
    int at,
    Rect edge,
    double corner,
    double width,
    int color,
  ) {
    final clear = color & 0xFFFFFF;
    final half = max(0.0, width / 2 - .5);
    final r0 = corner - half - 1;
    final r1 = corner - half;
    final r2 = corner + half;
    final r3 = corner + half + 1;
    final qCos = _quarterCos;
    final qSin = _quarterSin;
    for (var side = 0; side < 4; side++) {
      final x = side == 0 || side == 3
          ? edge.right - corner
          : edge.left + corner;
      final y = side < 2 ? edge.bottom - corner : edge.top + corner;
      for (var q = 0; q < _corner; q++) {
        final tx = qCos[q];
        final ty = qSin[q];
        final double dx;
        final double dy;
        switch (side) {
          case 0:
            dx = tx;
            dy = ty;
          case 1:
            dx = -ty;
            dy = tx;
          case 2:
            dx = -tx;
            dy = -ty;
          default:
            dx = ty;
            dy = -tx;
        }
        pos[at * 2] = x + dx * r0;
        pos[at * 2 + 1] = y + dy * r0;
        col[at++] = clear;

        pos[at * 2] = x + dx * r1;
        pos[at * 2 + 1] = y + dy * r1;
        col[at++] = color;

        pos[at * 2] = x + dx * r2;
        pos[at * 2 + 1] = y + dy * r2;
        col[at++] = color;

        pos[at * 2] = x + dx * r3;
        pos[at * 2 + 1] = y + dy * r3;
        col[at++] = clear;
      }
    }
    return at;
  }

  /// Where each ray starts and points, both sides from the bottom center up.
  void _outline(Rect cover, Rect edge, double corner, int rays) {
    if (_outlined == cover && _rays == rays) return;
    _outlined = cover;
    _rays = rays;
    final across = edge.width / 2 - corner;
    final up = edge.height - 2 * corner;
    final quarter = pi * corner / 2;
    final perimeterHalf = 2 * across + up + 2 * quarter;
    _step = perimeterHalf / rays;
    final half = (_step * .25).clamp(1.0, 3.5);
    final inner = half - .5;
    final outer = half + .5;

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

    final geom = _rayGeom;
    final rCos = _roundCos;
    final rSin = _roundSin;
    final centerX2 = 2 * edge.center.dx;

    void storeRay(int index, double sx, double sy, double nx, double ny) {
      var g = index * _geomStride;
      geom[g] = sx;
      geom[g + 1] = sy;
      geom[g + 2] = nx;
      geom[g + 3] = ny;
      g += 4;
      for (var end = 0; end < 2; end++) {
        final way = end == 0 ? 1.0 : -1.0;
        for (var p = 0; p < _cap; p++) {
          final rx = rCos[p];
          final ry = rSin[p];
          final dx = (-ny * rx + nx * ry) * way;
          final dy = (nx * rx + ny * ry) * way;
          geom[g] = dx * inner;
          geom[g + 1] = dy * inner;
          geom[g + 2] = dx * outer;
          geom[g + 3] = dy * outer;
          g += 4;
        }
      }
    }

    for (var i = 0; i < rays; i++) {
      final (p, n) = at((i + .5) * _step);
      storeRay(i, centerX2 - p.dx, p.dy, -n.dx, n.dy);
      storeRay(rays + i, p.dx, p.dy, n.dx, n.dy);
    }
  }
}
