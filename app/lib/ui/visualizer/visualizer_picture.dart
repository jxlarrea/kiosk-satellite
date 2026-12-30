import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'demo_song.dart';
import 'now_playing_visualizer.dart';
import 'palette.dart';
import 'scene.dart';

/// A built-in visualizer in the middle of a song, for the picker. Drawn by
/// the visualizer itself, so the picture is always what it looks like.
class VisualizerPicture extends CustomPainter {
  const VisualizerPicture(this.style);

  final String style;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn at the size of a small view and scaled to the tile: the lines
    // would be too thick for a picture this small.
    const height = 250.0;
    final scale = size.height / height;
    final bounds = Rect.fromLTWH(0, 0, size.width / scale, height);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..scale(scale);
    final model = visualizerModel(style);
    const step = 1 / 60;
    for (var t = 3.2; t < 5.05; t += step) {
      model.advance(step, demoSong(t));
    }
    final own = style == 'halo';
    final cover = own
        ? Rect.fromCenter(center: bounds.center, width: 140, height: 140)
        : null;
    final scene = VisualizerScene(
      bounds: bounds,
      focus: own
          ? bounds
          : Rect.fromLTRB(0, 24, bounds.right, bounds.bottom - 24),
      cover: cover,
      colors: defaultVisualizerColors,
    );
    canvas.drawRect(bounds, Paint()..color = scene.ground);
    model.paint(canvas, scene);
    if (cover != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(cover, const Radius.circular(14)),
        Paint()
          ..shader = ui.Gradient.linear(cover.topLeft, cover.bottomRight, [
            defaultVisualizerColors[1],
            defaultVisualizerColors[3],
          ]),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(VisualizerPicture old) => old.style != style;
}

/// The same picture as a PNG, for the picker in Remote Admin.
Future<Uint8List?> visualizerPicturePng(String style) async {
  const size = Size(480, 300);
  final recorder = ui.PictureRecorder();
  VisualizerPicture(style).paint(Canvas(recorder), size);
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.width.ceil(), size.height.ceil());
  picture.dispose();
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}
