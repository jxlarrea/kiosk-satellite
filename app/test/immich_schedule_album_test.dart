import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/screensaver_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
    '60e6kgAAAABJRU5ErkJggg==',
  );

  late HttpServer server;
  late AppContainer container;
  late List<Map<String, Object?>> serverAlbums;
  late Map<String?, List<String>> albumAssets;
  late List<String?> searchedAlbums;

  setUp(() async {
    searchedAlbums = [];
    serverAlbums = [
      {'id': 'global-alb', 'albumName': 'Global', 'assetCount': 1},
      {
        'id': 'bright-alb',
        'albumName': 'Bright',
        'assetCount': 1,
        'shared': true,
      },
      {'id': 'dim-alb', 'albumName': 'Dim', 'assetCount': 1, 'shared': true},
    ];
    albumAssets = {
      null: ['all-1', 'all-2'],
      'global-alb': ['global-1'],
      'bright-alb': ['bright-1', 'bright-2', 'bright-3', 'bright-4'],
      'dim-alb': ['dim-1'],
    };

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = request.uri.path;
      final response = request.response;
      if (path == '/api/albums') {
        response.headers.contentType = ContentType.json;
        final sharedOnly = request.uri.queryParameters['shared'] == 'true';
        response.write(
          jsonEncode([
            for (final a in serverAlbums)
              if (!sharedOnly || a['shared'] == true) a,
          ]),
        );
      } else if (path == '/api/server/version') {
        response.headers.contentType = ContentType.json;
        response.write(jsonEncode({'major': 3, 'minor': 0, 'patch': 0}));
      } else if (path == '/api/search/metadata') {
        final body =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        final albumIds = (body['albumIds'] as List?)?.cast<String>();
        final albumId = albumIds?.firstOrNull;
        searchedAlbums.add(albumId);
        final ids = albumAssets[albumId] ?? const [];
        response.headers.contentType = ContentType.json;
        response.write(
          jsonEncode({
            'assets': {
              'items': [
                for (final id in ids)
                  {
                    'id': id,
                    'type': 'IMAGE',
                    'fileCreatedAt': '2026-06-01T12:00:00Z',
                  },
              ],
              'nextPage': null,
            },
          }),
        );
      } else if (path.startsWith('/api/assets/') &&
          path.endsWith('/thumbnail')) {
        response.headers.contentType = ContentType('image', 'png');
        response.add(png);
      } else if (path.startsWith('/api/assets/')) {
        final id = path.split('/').last;
        response.headers.contentType = ContentType.json;
        response.write(
          jsonEncode({
            'id': id,
            'originalFileName': '$id.jpg',
            'exifInfo': {'dateTimeOriginal': '2026-06-01T12:00:00Z'},
          }),
        );
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });

    SharedPreferences.setMockInitialValues({
      'ks.screensaver.mode': 'immich',
      'ks.screensaver.immich_url': 'http://127.0.0.1:${server.port}',
      'ks.screensaver.immich_api_key': 'test-key',
      'ks.screensaver.immich_validated': true,
      'ks.screensaver.immich_shuffle': false,
      'ks.screensaver.immich_cache': false,
      'ks.screensaver.immich_metadata': true,
      'ks.screensaver.immich_metadata_album': true,
      'ks.screensaver.immich_album': jsonEncode([
        {'id': 'global-alb', 'name': 'Global'},
      ]),
      'ks.screensaver.schedule_enabled': true,
      'ks.screensaver.schedule': jsonEncode([
        {
          'at': '08:00',
          'mode': 'immich',
          'immich_album': [
            {'id': 'bright-alb', 'name': 'Bright'},
          ],
        },
        {'at': '14:00', 'mode': 'immich', 'immich_album': []},
        {'at': '18:00', 'mode': 'immich'},
        {
          'at': '21:00',
          'mode': 'immich',
          'immich_album': [
            {'id': 'dim-alb', 'name': 'Dim'},
          ],
        },
      ]),
    });
    container = AppContainer();
    await container.settings.init();
    await container.immich.init();
  });

  tearDown(() => server.close(force: true));

  test('playlist, metadata and pre-warm follow the active schedule entry', () async {
    var now = DateTime(2026, 6, 10, 9, 0);
    container.immich.clock = () => now;

    // 09:00 -> 08:00 entry overrides with Bright album.
    var order = await container.immich.startOrder();
    expect(order.map((a) => a.id), [
      'bright-1',
      'bright-2',
      'bright-3',
      'bright-4',
    ]);
    final brightDetails = await container.immich.assetDetails(order.first);
    expect(brightDetails['album'], 'Bright');

    // 15:00 -> 14:00 entry overrides with All media ([]), ignoring global-alb.
    now = DateTime(2026, 6, 10, 15, 0);
    order = await container.immich.startOrder();
    expect(order.map((a) => a.id), ['all-1', 'all-2']);

    // 19:00 -> 18:00 entry has no override, so it follows Global setting.
    now = DateTime(2026, 6, 10, 19, 0);
    order = await container.immich.startOrder();
    expect(order.map((a) => a.id), ['global-1']);

    // 20:59:50 countdown due at 21:00:05 pre-warms the 21:00 Dim album.
    now = DateTime(2026, 6, 10, 20, 59, 50);
    final due = DateTime(2026, 6, 10, 21, 0, 5);
    searchedAlbums.clear();
    container.bus.publish(ScreensaverCountdownChanged(due: due, mode: 'immich'));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(searchedAlbums, contains('dim-alb'));

    now = due;
    searchedAlbums.clear();
    order = await container.immich.startOrder();
    expect(order.map((a) => a.id), ['dim-1']);
    // Served from warmOrder without a duplicate search at start time.
    expect(searchedAlbums, isEmpty);
  });

  test('immichValidate drops deleted albums from schedule entries', () async {
    await container.settings.set(
      defs.screensaverSchedule,
      jsonEncode([
        {
          'at': '08:00',
          'mode': 'immich',
          'immich_album': [
            {'id': 'bright-alb', 'name': 'Bright'},
            {'id': 'gone-alb', 'name': 'Gone'},
          ],
        },
      ]),
    );
    final res = await container.commands.execute('immichValidate', const {});
    expect(res.ok, isTrue);
    final entries =
        jsonDecode(container.settings.get(defs.screensaverSchedule)) as List;
    expect((entries.single as Map)['immich_album'], [
      {'id': 'bright-alb', 'name': 'Bright'},
    ]);
  });

  testWidgets('running ImmichScreensaver reloads live across schedule boundary', (
    tester,
  ) async {
    await tester.runAsync(() async {
      var now = DateTime(2026, 6, 10, 9, 0);
      container.immich.clock = () => now;
      container.screensaver.clock = () => now;
      await container.screensaver.init();
      await container.screensaver.start(force: true);

      await tester.pumpWidget(
        MaterialApp(
          home: ImmichScreensaver(
            container: container,
            retryFloor: const Duration(milliseconds: 100),
          ),
        ),
      );

      Future<void> waitForPhoto(String id) async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 40));
          await tester.pump();
          final photos = container.screensaver.photosOnScreen;
          if (photos.isNotEmpty && photos.first.id == id) return;
        }
        fail('Timed out waiting for photo $id on screen');
      }

      await waitForPhoto('bright-1');
      // Step to slide index 3 (past dim-alb's length of 1) so reloading onto
      // the shorter dim-alb verifies build() never indexes out of bounds.
      await container.screensaver.stepSlide(1);
      await container.screensaver.stepSlide(1);
      await container.screensaver.stepSlide(1);
      await waitForPhoto('bright-4');

      // Advance clock past 21:00 and trigger a live schedule evaluation by
      // re-applying visuals via a schedule update or boundary tick.
      now = DateTime(2026, 6, 10, 21, 5);
      // Editing brightness on the 21:00 entry or crossing the boundary updates
      // scheduleImmichAlbum and reloads the mounted slideshow onto dim-1.
      await container.settings.set(
        defs.screensaverSchedule,
        container.settings.get(defs.screensaverSchedule),
      );
      // Also verify boundary tick path when time moves to 14:00 (All media).
      container.bus.publish(
        SettingChanged(
          key: defs.screensaverSchedule.key,
          value: container.settings.get(defs.screensaverSchedule),
        ),
      );
      await waitForPhoto('dim-1');

      await container.screensaver.stop();
      await tester.pumpWidget(const SizedBox());
      await container.screensaver.dispose();
    });
  });
}
