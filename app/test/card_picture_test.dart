import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/native_dashboard/card_picture.dart';
import 'package:kiosk_satellite/ui/resized_image.dart';

/// A solid PNG of [width] x [height], encoded by the engine.
Future<Uint8List> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF3366CC),
  );
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  tearDown(() {
    SizedImage.fetch = (url, headers) => throw StateError(url);
    PaintingBinding.instance.imageCache.clear();
  });

  test('a camera still is asked for at the size it is drawn', () {
    expect(
      sizedCameraStill(
        'http://ha.local/api/camera_proxy/camera.door?token=abc',
        464,
        261,
      ),
      'http://ha.local/api/camera_proxy/camera.door?token=abc&width=464&height=261',
    );
    // A size the address already asks for stays.
    const sized = 'http://ha.local/api/camera_proxy/camera.door?width=10';
    expect(sizedCameraStill(sized, 464, 261), sized);
    // Home Assistant only scales its cameras' stills.
    const person = 'http://ha.local/api/image/serve/abc/512x512';
    expect(sizedCameraStill(person, 464, 261), person);
    const elsewhere = 'https://example.com/plan.png';
    expect(sizedCameraStill(elsewhere, 464, 261), elsewhere);
  });

  testWidgets('a new still lets go of the one before', (tester) async {
    final asked = <String>[];
    late final Uint8List bytes;
    await tester.runAsync(() async => bytes = await _png(64, 36));
    SizedImage.fetch = (url, headers) async {
      asked.add(url);
      return bytes;
    };
    Widget picture(String url) => MaterialApp(
      home: Center(
        child: SizedBox(
          width: 200,
          height: 100,
          child: CardPicture(
            url: url,
            errorBuilder: (_, _, _) => const Text('failed'),
          ),
        ),
      ),
    );
    SizedImage shown() =>
        tester.widget<Image>(find.byType(Image)).image as SizedImage;
    Future<void> settle() async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }

    await tester.pumpWidget(picture('http://ha.local/still?ks=1'));
    await settle();
    final first = shown();
    expect(PaintingBinding.instance.imageCache.containsKey(first), isTrue);
    // The box in device pixels, not the picture's own size.
    final ratio = tester.view.devicePixelRatio;
    expect(
      (first.width, first.height),
      ((200 * ratio).ceil(), (100 * ratio).ceil()),
    );

    await tester.pumpWidget(picture('http://ha.local/still?ks=2'));
    await settle();
    final second = shown();
    expect(second, isNot(first));
    expect(PaintingBinding.instance.imageCache.containsKey(first), isFalse);
    expect(PaintingBinding.instance.imageCache.containsKey(second), isTrue);
    expect(asked, ['http://ha.local/still?ks=1', 'http://ha.local/still?ks=2']);
    expect(find.text('failed'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
