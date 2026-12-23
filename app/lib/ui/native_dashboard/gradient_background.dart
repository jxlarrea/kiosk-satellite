import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../managers/native_dashboards/dashboard_gradient.dart';
import 'glass_material.dart' show GlassScene;

/// Draws [gradient] over a box of [size] at the canvas's corner, its last
/// layer first, as CSS lays them.
void paintGradient(Canvas canvas, Size size, DashboardGradient gradient) {
  final rect = Offset.zero & size;
  for (final layer in gradient.layers.reversed) {
    final paint = Paint();
    if (layer.solid) {
      canvas.drawRect(rect, paint..color = Color(layer.stops.single.argb));
      continue;
    }
    if (!layer.radial) {
      final l = layer.line(size.width, size.height);
      final from = Offset(l.x0, l.y0), along = Offset(l.x1, l.y1) - from;
      final places = layer.places(along.distance);
      // Stops before the line or past it move its ends, since the canvas
      // only takes the ones along it.
      final first = places.first.$1;
      final run = math.max(places.last.$1 - first, 1e-4);
      paint.shader = ui.Gradient.linear(
        from + along * first,
        from + along * (first + run),
        [for (final p in places) Color(p.$2)],
        [for (final p in places) ((p.$1 - first) / run).clamp(0, 1)],
      );
    } else {
      final e = layer.ellipse(size.width, size.height);
      var places = layer.places(e.rx);
      if (places.last.$1 <= 0) {
        // All of it is past the center, so only the last color shows.
        canvas.drawRect(rect, paint..color = Color(places.last.$2));
        continue;
      }
      if (places.first.$1 < 0) places = _fromCenter(places);
      final run = places.last.$1;
      paint.shader = ui.Gradient.radial(
        Offset.zero,
        e.rx * run,
        [for (final p in places) Color(p.$2)],
        [for (final p in places) (p.$1 / run).clamp(0, 1)],
        TileMode.clamp,
        // A circle drawn at the center and stretched to the ellipse.
        Float64List.fromList([
          1, 0, 0, 0, //
          0, e.ry / e.rx, 0, 0,
          0, 0, 1, 0,
          e.x, e.y, 0, 1,
        ]),
      );
    }
    canvas.drawRect(rect, paint);
  }
}

/// [places] of a radial layer that start before its center, from the color
/// at the center on.
List<(double, int)> _fromCenter(List<(double, int)> places) {
  final next = places.indexWhere((p) => p.$1 > 0);
  final (a, from) = places[next - 1];
  final (b, to) = places[next];
  return [(0, blendArgb(from, to, -a / (b - a))), ...places.sublist(next)];
}

/// A dashboard's gradient background, drawn into a picture once and shown
/// as that, so the cards over it never make the GPU blend its layers again.
class GradientBackground extends StatefulWidget {
  const GradientBackground({super.key, required this.gradient});

  final DashboardGradient gradient;

  @override
  State<GradientBackground> createState() => _GradientBackgroundState();
}

class _GradientBackgroundState extends State<GradientBackground> {
  ui.Image? _image;
  (Size, double, DashboardGradient)? _of;

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  ui.Image _bake(Size size, double ratio) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(ratio);
    paintGradient(canvas, size, widget.gradient);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      math.max(1, (size.width * ratio).ceil()),
      math.max(1, (size.height * ratio).ceil()),
    );
    picture.dispose();
    return image;
  }

  @override
  Widget build(BuildContext context) {
    // No sharper and no taller than a Glass background, for the same
    // reasons: more shows nothing, and the remote admin's editor lays a
    // view out many screens tall to measure it.
    final ratio = math.min(MediaQuery.devicePixelRatioOf(context), 2.0);
    final screen = MediaQuery.sizeOf(context).height;
    return LayoutBuilder(
      builder: (context, box) {
        final room = box.biggest;
        if (room.isEmpty || !room.isFinite) return const SizedBox.expand();
        final size = Size(room.width, math.min(room.height, screen));
        final of = (size, ratio, widget.gradient);
        if (_of != of) {
          _image?.dispose();
          _image = _bake(size, ratio);
          _of = of;
        }
        final picture = RawImage(
          image: _image,
          fit: BoxFit.fill,
          filterQuality: FilterQuality.low,
        );
        // Under GlassSource its boundary is already right above this and an
        // inner one would keep another gradient from repainting GlassSource.
        return GlassScene.maybeOf(context) != null
            ? picture
            : RepaintBoundary(child: picture);
      },
    );
  }
}

/// A gradient ([css]) as the settings show it, filling its box. Draws
/// nothing for one the app cannot read.
class GradientSwatch extends StatelessWidget {
  const GradientSwatch({super.key, required this.css});

  final String css;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _SwatchPainter(css, readGradient(css)),
    child: const SizedBox.expand(),
  );
}

class _SwatchPainter extends CustomPainter {
  const _SwatchPainter(this.css, this.gradient);

  final String css;
  final DashboardGradient? gradient;

  @override
  void paint(Canvas canvas, Size size) {
    if (gradient case final g? when !size.isEmpty) {
      canvas.clipRect(Offset.zero & size);
      paintGradient(canvas, size, g);
    }
  }

  @override
  bool shouldRepaint(_SwatchPainter old) => old.css != css;
}

final _read = <String, DashboardGradient?>{};

/// [DashboardGradient.parse] with the last few kept, since the background
/// asks again each time it builds.
DashboardGradient? readGradient(String css) {
  if (_read.containsKey(css)) return _read[css];
  if (_read.length >= 48) _read.remove(_read.keys.first);
  return _read[css] = DashboardGradient.parse(css);
}
