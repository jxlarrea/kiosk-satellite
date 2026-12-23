import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/screensaver/photo_metadata.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/screensaver_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// getScreensaverPhotos (issue #2113): which photos a slideshow has on
/// screen, with their id and details, for the remote API.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The Immich slideshow talks to a real loopback server.
  setUpAll(() => HttpOverrides.global = null);

  // 30x40, a portrait photo.
  final portrait = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAB4AAAAoCAIAAABmcd1FAAAALklEQVR4nO3MQQEAQAQAsHMttJJYNil4bQEWXfl2/KVXrVar1Wq1Wq1Wq9WH9QCo5QF3BVxaYAAAAABJRU5ErkJggg==',
  );

  Future<void> pumpUntil(WidgetTester tester, bool Function() done) async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (!done() && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await tester.pump();
    }
    expect(done(), isTrue);
  }

  Future<List<Object?>> ask(AppContainer c) async {
    final result = await c.commands.execute('getScreensaverPhotos', const {});
    expect(result.ok, isTrue);
    // As it goes over the wire.
    return jsonDecode(jsonEncode(result.data)) as List;
  }

  testWidgets('an Immich pair names both photos and where they came from', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        final path = request.uri.path;
        final response = request.response;
        response.headers.contentType = ContentType.json;
        if (path == '/api/search/metadata') {
          response.write(
            jsonEncode({
              'assets': {
                'items': [
                  {'id': 'one', 'type': 'IMAGE'},
                  {'id': 'two', 'type': 'IMAGE'},
                ],
                'nextPage': null,
              },
            }),
          );
        } else if (path.endsWith('/thumbnail')) {
          response.headers.contentType = ContentType('image', 'png');
          response.add(portrait);
        } else if (path == '/api/assets/one') {
          response.write(
            jsonEncode({
              'originalFileName': 'IMG_1.jpg',
              'exifInfo': {
                'dateTimeOriginal': '2025-03-29T14:22:00.000Z',
                'make': 'Canon',
                'model': 'Canon EOS R5',
                'iso': 400,
                'city': 'Lima',
                'country': 'Peru',
                'description': 'At the lake',
              },
            }),
          );
        } else {
          // The second photo's details fail. It is still named.
          response.statusCode = 404;
        }
        response.close();
      });
      SharedPreferences.setMockInitialValues({
        'ks.screensaver.mode': 'immich',
        'ks.screensaver.immich_url': 'http://127.0.0.1:${server.port}',
        'ks.screensaver.immich_api_key': 'test-key',
        'ks.screensaver.immich_validated': true,
        'ks.screensaver.immich_shuffle': false,
        'ks.screensaver.immich_cache': false,
        'ks.screensaver.immich_pair_portrait': true,
        'ks.screensaver.immich_interval_seconds': 600,
        // The details do not depend on the overlay.
        'ks.screensaver.immich_metadata': false,
        'ks.screensaver.immich_album': '[{"id":"alb","name":"Frame"}]',
        'ks.screensaver.immich_tags': '[{"id":"t","name":"Kiosk"}]',
      });
      final c = AppContainer();
      await c.settings.init();
      await c.immich.init();
      await c.screensaver.init();
      expect(await ask(c), isEmpty);
      await c.screensaver.start();
      expect(await ask(c), isEmpty, reason: 'nothing has loaded yet');
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: ImmichScreensaver(container: c)),
      );
      await pumpUntil(tester, () => c.screensaver.photosOnScreen.isNotEmpty);

      const from = {
        'album': {'id': 'alb', 'name': 'Frame'},
        'tag': {'id': 't', 'name': 'Kiosk'},
      };
      final expected = [
        {
          'source': 'immich',
          'type': 'photo',
          'id': 'one',
          ...from,
          'fileName': 'IMG_1.jpg',
          'taken': '2025-03-29T14:22:00.000Z',
          'camera': 'Canon EOS R5',
          'exposure': 'ISO 400',
          'location': 'Lima, Peru',
          'description': 'At the lake',
        },
        {'source': 'immich', 'type': 'photo', 'id': 'two', ...from},
      ];
      expect(await ask(c), expected);

      // The slideshow keeps its playlist, so the answer keeps its source.
      await c.settings.set(
        defs.screensaverImmichAlbum,
        '[{"id":"other","name":"Other"}]',
      );
      expect(await ask(c), expected);

      await tester.pumpWidget(const SizedBox());
      expect(await ask(c), isEmpty, reason: 'the slideshow left the screen');
      await c.immich.dispose();
      await server.close(force: true);
    });
  });

  testWidgets('a local photo is named by its file and follows the slides', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('ks-photos');
      for (final name in ['a b.png', 'c.png']) {
        await File('${directory.path}/$name').writeAsBytes(portrait);
      }
      SharedPreferences.setMockInitialValues({
        'ks.screensaver.mode': 'local',
        'ks.screensaver.local_folder': directory.path,
        'ks.screensaver.local_shuffle': false,
        'ks.screensaver.local_interval_seconds': 600,
      });
      final c = AppContainer();
      await c.settings.init();
      await c.screensaver.init();
      await c.screensaver.start();
      await tester.pumpWidget(
        MaterialApp(
          home: LocalMediaScreensaver(container: c, mode: 'local'),
        ),
      );
      await pumpUntil(tester, () => c.screensaver.photosOnScreen.isNotEmpty);
      expect(await ask(c), [
        {
          'source': 'local',
          'type': 'photo',
          'id': '${directory.path}/a b.png',
          'fileName': 'a b.png',
        },
      ]);
      unawaited(c.screensaver.stepSlide(1));
      await pumpUntil(
        tester,
        () => c.screensaver.photosOnScreen.single.id.endsWith('/c.png'),
      );
      await c.screensaver.stop();
      expect(await ask(c), isEmpty);
      await tester.pumpWidget(const SizedBox());
      await directory.delete(recursive: true);
    });
  });

  test('slow or failed details never hold back the id', () async {
    const wait = Duration(milliseconds: 20);
    const bare = {'source': 'immich', 'type': 'video', 'id': 'v'};
    expect(
      await ScreensaverPhoto(
        source: 'immich',
        id: 'v',
        isVideo: true,
        details: () => Completer<Map<String, String>>().future,
      ).describe(wait: wait),
      bare,
    );
    expect(
      await ScreensaverPhoto(
        source: 'immich',
        id: 'v',
        isVideo: true,
        details: () async => throw const SocketException('down'),
      ).describe(wait: wait),
      bare,
    );
  });
}
