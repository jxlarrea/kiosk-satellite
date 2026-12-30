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
/// glow at the horizon, the ground, the face and soft line of each ridge and
/// the floor under the words.
class RidgeModel extends VisualizerModel {
  /// Ridges on the way to the horizon, and how many a second join them.
  static const _rows = 30;
  static const _perSecond = 15.0;

  /// Points a ridge keeps. Farther rows and compact screens use larger steps
  /// that divide 192 evenly so distant horizon ripples never submit thousands
  /// of sub-pixel triangles.
  static const _points = 193;
  static const _compactWidth = 820.0;

  static int _skipWide(int row) => row < 3
      ? 1
      : row < 12
      ? 2
      : row < 20
      ? 4
      : 8;

  static int _skipCompact(int row) => row < 2
      ? 1
      : row < 10
      ? 2
      : row < 19
      ? 4
      : 8;

  final _history = [for (var i = 0; i <= _rows; i++) Float32List(_points)];
  final _rowPeak = Float32List(_rows + 1);
  int _head = 0;

  final _now = Float32List(_points);
  double _nowPeak = 0;
  final _shown = Float32List(_points);
  final _tops = Float32List(_points);
  double _phase = 0;
  double _glow = 0;
  double _tallest = 0;

  /// Points across the ground and down it.
  static const _groundPoints = 13;
  static const _groundRows = 6;

  static const _coarseLen = (_points - 1) ~/ 2 + 1;
  static const _middle = (_coarseLen - 1) ~/ 2;

  static final Float32List _sampleAt = Float32List.fromList([
    for (var i = 0; i <= _middle; i++) pow(i / _middle, .85).toDouble(),
  ]);
  static final Float32List _sampleEdge = Float32List.fromList([
    for (var i = 0; i <= _middle; i++)
      pow(max(0, cos(i / _middle * pi / 2)), .55).toDouble(),
  ]);
  static final Float32List _unitX = Float32List.fromList([
    for (var i = 0; i < _points; i++) i / (_points - 1) * 2 - 1,
  ]);
  static final Float32List _edgeFade = Float32List.fromList([
    for (var i = 0; i < _points; i++)
      min(1.0, min(i / (_points - 1), 1 - i / (_points - 1)) * 5),
  ]);
  static final Float32List _groundUnitX = Float32List.fromList([
    for (var i = 0; i < _groundPoints; i++) i / (_groundPoints - 1) * 2 - 1,
  ]);
  static final Float32List _groundEdgeFade = Float32List.fromList([
    for (var i = 0; i < _groundPoints; i++)
      min(1.0, min(i / (_groundPoints - 1), 1 - i / (_groundPoints - 1)) * 5),
  ]);
  static final Float32List _groundK = Float32List.fromList([
    for (var r = 0; r < _groundRows; r++)
      r == _groundRows - 1 ? 1.0 : pow(r / (_groundRows - 2), 2).toDouble(),
  ]);

  /// Below row 8 the inner flat ribbon of a 4-rail line is wide enough to
  /// span a pixel; farther back it collapses to a sub-pixel sliver that shades
  /// the same 2x2 GPU quad three times, so a 3-rail tent of matching energy
  /// draws the same soft crest without the sliver triangles.
  static const _tentFromRow = 8;

  static (Uint16List, int) _buildMesh(int Function(int row) skipOf) {
    final order = <int>[];
    GlowPainter.appendIndices(order, 0);
    var at = GlowPainter.vertexCount;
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
    // Three for the face of a ridge and four (near) or three (far) for its
    // line, then the floor.
    for (var row = _rows; row >= -1; row--) {
      final count = (_points - 1) ~/ skipOf(row) + 1;
      strip(count, 3);
      strip(count, row >= _tentFromRow ? 3 : 4);
    }
    strip(4, 3);
    return (Uint16List.fromList(order), at);
  }

  static final (Uint16List, int) _meshWide = _buildMesh(_skipWide);
  static final (Uint16List, int) _meshCompact = _buildMesh(_skipCompact);

  final _positions = Float32List(_meshWide.$2 * 2);
  final _colors = Int32List(_meshWide.$2);
  final _coarse = Float32List(_coarseLen);

  @override
  void advance(double dt, SoundFrame frame) {
    _sample(frame);
    _glow += (frame.bass - _glow) * min(1, dt * 12);
    _phase += min(4.0, dt * _perSecond);
    while (_phase >= 1) {
      _phase -= 1;
      _head = _head == 0 ? _rows : _head - 1;
      _history[_head].setAll(0, _now);
      _rowPeak[_head] = _nowPeak;
    }
    var peak = _nowPeak;
    final peaks = _rowPeak;
    for (var i = 0; i <= _rows; i++) {
      final v = peaks[i];
      if (v > peak) peak = v;
    }
    _tallest = peak;
  }

  @override
  bool get atRest => _tallest < .004 && _glow < .004;

  void _sample(SoundFrame frame) {
    final coarse = _coarse;
    final atTbl = _sampleAt;
    final edgeTbl = _sampleEdge;
    for (var i = 0; i <= _middle; i++) {
      final at = atTbl[i];
      final edge = edgeTbl[i];
      coarse[_middle - i] = bandAt(frame, false, at) * edge;
      coarse[_middle + i] = bandAt(frame, true, at) * edge;
    }
    coarse[_middle] = (coarse[_middle - 1] + coarse[_middle + 1]) * .5;

    final now = _now;
    var peak = 0.0;
    const last = _coarseLen - 1;
    for (var i = 0; i < _coarseLen; i++) {
      final a = coarse[i > 0 ? i - 1 : 0];
      final b = coarse[i];
      final c = coarse[i < last ? i + 1 : last];
      final even = (a + 6 * b + c) * .125;
      now[i * 2] = even;
      if (even > peak) peak = even;
      if (i * 2 + 1 < _points) {
        final odd = (b + c) * .5;
        now[i * 2 + 1] = odd;
        if (odd > peak) peak = odd;
      }
    }
    _nowPeak = peak;
  }

  @override
  void paint(Canvas canvas, VisualizerScene scene) {
    final focus = scene.focus;
    if (focus.width < 40 || focus.height < 40) return;
    final compact = focus.width < _compactWidth;
    final colors = scene.colors;
    final center = focus.center.dx;
    final front = focus.bottom;
    final horizon = focus.top + focus.height * .3;
    final spanY = front - horizon;
    final reach = focus.width * .62;
    final height = focus.height * .5 * scene.intensity;
    final fades = scene.fades;

    final pos = _positions;
    final col = _colors;
    var at = GlowPainter.writeVertices(
      pos,
      col,
      0,
      scene,
      Offset(center, horizon + 10),
      focus.longestSide * (.42 + .16 * _glow),
      (colors[0], .26 + .4 * _glow),
      (colors[1], .08 + .12 * _glow),
    );

    const far = 1 / (1 + _rows * .13);
    const invNearDenom = 1 / (1 - far);

    final c0 = rgbOf(colors[0]);
    final c1 = rgbOf(colors[1]);
    final c2 = rgbOf(colors[2]);
    final groundRgb = rgbOf(scene.ground);

    // One ground under all of them. Each face fades out into it, so none
    // ends in an edge.
    final gUnitX = _groundUnitX;
    final gEdge = _groundEdgeFade;
    final gK = _groundK;
    final boundsBottom = scene.bounds.bottom;
    for (var row = 0; row < _groundRows; row++) {
      final last = row == _groundRows - 1;
      final k = gK[row];
      final wide = reach * (.5 + .62 * k);
      final y = last ? boundsBottom : horizon + spanY * k;
      final baseOp = .95 * min(1.0, k * 12);
      for (var i = 0; i < _groundPoints; i++) {
        final x = center + gUnitX[i] * wide;
        final vis = fades ? gEdge[i] * scene.visible(x) : gEdge[i];
        pos[at * 2] = x;
        pos[at * 2 + 1] = y;
        col[at++] = packArgb(groundRgb, baseOp * vis);
      }
    }

    final unitX = _unitX;
    final edgeFade = _edgeFade;
    final shown = _shown;
    final tops = _tops;
    const historyMod = _rows + 1;

    for (var row = _rows; row >= -1; row--) {
      final heights = row < 0 ? _now : _history[(_head + row) % historyMod];
      final z = row < 0 ? 0.0 : row + _phase;
      final rawK = ((1 / (1 + z * .13)) - far) * invNearDenom;
      final k = rawK <= 0 ? 0.0 : (rawK >= 1 ? 1.0 : rawK);
      final skip = compact ? _skipCompact(row) : _skipWide(row);
      final y = horizon + spanY * k;
      final wide = reach * (.5 + .62 * k);
      final tall = height * (.24 + .76 * k);
      final toneRgb = k > .5
          ? lerpRgb256(c1, c0, ((k * 2 - 1) * 256 + .5).toInt())
          : lerpRgb256(c2, c1, (k * 512 + .5).toInt());
      final lineRgb = row < 0 ? lerpRgb256(toneRgb, 0xFFFFFF, 90) : toneRgb;
      // The last one fades in at the horizon instead of appearing.
      final horizonFade = min(1.0, k * 12);
      final strength = min(1.0, .2 + k * .9) * horizonFade;
      final faceRgb = lerpRgb256(
        groundRgb,
        toneRgb,
        (.05 * (1 - k) * 256 + .5).toInt(),
      );
      final faceStrength = .95 * horizonFade;
      // It is gone where the next ridge stands.
      final zPrev = z - 1;
      final footK = ((1 / (1 + zPrev * .13)) - far) * invNearDenom;
      final foot = horizon + spanY * footK;

      var cols = 0;
      for (var i = 0; i < _points; i += skip) {
        final x = center + unitX[i] * wide;
        final vis = fades ? edgeFade[i] * scene.visible(x) : edgeFade[i];
        shown[cols] = vis;
        final top = y - heights[i] * tall;
        tops[cols] = top;
        cols++;

        final color = packArgb(faceRgb, faceStrength * vis);
        pos[at * 2] = x;
        pos[at * 2 + 1] = top;
        col[at++] = color;

        pos[at * 2] = x;
        pos[at * 2 + 1] = y;
        col[at++] = color;

        pos[at * 2] = x;
        pos[at * 2 + 1] = foot;
        col[at++] = faceRgb;
      }

      final tent = row >= _tentFromRow;
      final half = k;
      final outer = tent ? 1 + 1.35 * k : half + 1;
      final lineStrength = tent
          ? min(1.0, strength * (2 * k + 1) / (1 + 1.35 * k))
          : strength;
      final gapX = 2 * wide * skip / (_points - 1);
      final inv2GapX = 1 / (2 * gapX);
      final lastCol = cols - 1;
      var cIdx = 0;
      if (tent) {
        for (var i = 0; i < _points; i += skip) {
          final x = center + unitX[i] * wide;
          final top = tops[cIdx];
          final before = tops[cIdx > 0 ? cIdx - 1 : 0];
          final after = tops[cIdx < lastCol ? cIdx + 1 : lastCol];
          final slope = (after - before) * inv2GapX;
          final s2 = slope * slope;
          final size = s2 < .04 ? 1 - .5 * s2 : 1 / sqrt(1 + s2);
          final nx = -slope * size;
          final color = packArgb(lineRgb, lineStrength * shown[cIdx]);
          cIdx++;

          final nxOuter = nx * outer;
          final nyOuter = size * outer;

          pos[at * 2] = x - nxOuter;
          pos[at * 2 + 1] = top - nyOuter;
          col[at++] = lineRgb;

          pos[at * 2] = x;
          pos[at * 2 + 1] = top;
          col[at++] = color;

          pos[at * 2] = x + nxOuter;
          pos[at * 2 + 1] = top + nyOuter;
          col[at++] = lineRgb;
        }
      } else {
        for (var i = 0; i < _points; i += skip) {
          final x = center + unitX[i] * wide;
          final top = tops[cIdx];
          final before = tops[cIdx > 0 ? cIdx - 1 : 0];
          final after = tops[cIdx < lastCol ? cIdx + 1 : lastCol];
          // Across the line, so a steep slope is not thinner.
          final slope = (after - before) * inv2GapX;
          final s2 = slope * slope;
          final size = s2 < .04 ? 1 - .5 * s2 : 1 / sqrt(1 + s2);
          final nx = -slope * size;
          final color = packArgb(lineRgb, lineStrength * shown[cIdx]);
          cIdx++;

          final nxOuter = nx * outer;
          final nyOuter = size * outer;
          final nxHalf = nx * half;
          final nyHalf = size * half;

          pos[at * 2] = x - nxOuter;
          pos[at * 2 + 1] = top - nyOuter;
          col[at++] = lineRgb;

          pos[at * 2] = x - nxHalf;
          pos[at * 2 + 1] = top - nyHalf;
          col[at++] = color;

          pos[at * 2] = x + nxHalf;
          pos[at * 2 + 1] = top + nyHalf;
          col[at++] = color;

          pos[at * 2] = x + nxOuter;
          pos[at * 2 + 1] = top + nyOuter;
          col[at++] = lineRgb;
        }
      }
    }

    // The floor the words stand on.
    final bounds = scene.bounds;
    final settled = min(bounds.bottom, front + 70);
    for (var f = 0; f < 4; f++) {
      final x = switch (f) {
        0 => bounds.left,
        1 => fades ? focus.left + focus.width * .62 : bounds.right - 2,
        2 => fades ? focus.left + focus.width * 1.05 : bounds.right - 1,
        _ => bounds.right,
      };
      pos[at * 2] = x;
      pos[at * 2 + 1] = front;
      col[at++] = groundRgb;

      final color = packArgb(groundRgb, fades ? .9 * scene.visible(x) : .9);
      pos[at * 2] = x;
      pos[at * 2 + 1] = settled;
      col[at++] = color;

      pos[at * 2] = x;
      pos[at * 2 + 1] = boundsBottom;
      col[at++] = color;
    }

    final expectedVerts = compact ? _meshCompact.$2 : _meshWide.$2;
    final indices = compact ? _meshCompact.$1 : _meshWide.$1;
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      at == pos.length ~/ 2
          ? pos
          : Float32List.sublistView(pos, 0, expectedVerts * 2),
      colors: at == col.length
          ? col
          : Int32List.sublistView(col, 0, expectedVerts),
      indices: indices,
    );
    canvas.drawVertices(mesh, BlendMode.dst, visualizerMeshPaint);
    mesh.dispose();
  }
}
