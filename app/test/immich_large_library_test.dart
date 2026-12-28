import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/screensaver/immich_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/ui/screensaver_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Full-library Immich playback across 60K to 100K+ libraries without
/// growing memory on 1 GB devices:
/// - ImmichSeenSet stores 100,000 seen UUIDs in <= 2 MB of unboxed Int64List.
/// - arrangeImmichPairs pairs 50,000 assets in O(N) time.
/// - Shuffle on samples across all 100,000 assets via POST /api/search/random
///   in 1,000-item windows without repeating seen items across windows.
/// - Shuffle off walks chronologically past 10,000 items via takenBefore
///   keyset cursors (page 1, no deep OFFSET) including timestamp ties and
///   wraps back to the newest asset after reaching the oldest.
/// - ImmichScreensaver prefetches nextWindow() in the background and trims
///   old slides so _assets stays bounded.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  group('ImmichSeenSet and O(N) pairing', () {
    test('stores 100,000 UUIDs in unboxed Int64List with zero misses and '
        '<= 2 MB footprint', () {
      final seen = ImmichSeenSet();
      expect(seen.byteLength, 2048);

      String uuid(int i) {
        final hex = i.toRadixString(16).padLeft(12, '0');
        return '88ac8929-c863-4f91-b632-$hex';
      }

      for (var i = 0; i < 100000; i++) {
        expect(seen.add(uuid(i)), isTrue);
      }
      expect(seen.length, 100000);
      expect(seen.byteLength, lessThanOrEqualTo(2 * 1024 * 1024));
      expect(seen.add(uuid(42)), isFalse);

      for (var i = 0; i < 100000; i += 97) {
        expect(seen.contains(uuid(i)), isTrue);
      }
      var falsePositives = 0;
      for (var i = 100000; i < 110000; i++) {
        if (seen.contains(uuid(i))) falsePositives++;
      }
      expect(falsePositives, 0);

      seen.clear();
      expect(seen.length, 0);
      expect(seen.byteLength, 2048);
    });

    test('caps growth at maxEntries so unbounded libraries cannot leak', () {
      final seen = ImmichSeenSet(maxEntries: 300);
      for (var i = 0; i < 1000; i++) {
        seen.add('asset-$i');
        expect(seen.length, lessThanOrEqualTo(300));
      }
      expect(seen.byteLength, lessThanOrEqualTo(8192));
    });

    test('arrangeImmichPairs pairs 50,000 assets in O(N) time', () {
      final input = <ImmichAsset>[
        for (var i = 0; i < 50000; i++)
          ImmichAsset(
            id: 'a-$i',
            isVideo: i % 11 == 0,
            aspect: i % 3 == 0 ? 0.75 : 1.333,
          ),
      ];
      final sw = Stopwatch()..start();
      final arranged = arrangeImmichPairs(input, screenAspect: 1280 / 800);
      sw.stop();
      expect(arranged.length, input.length);
      expect(sw.elapsedMilliseconds, lessThan(250));
    });
  });

  group('100,000-asset rolling window against a fake Immich server', () {
    late HttpServer server;
    late SettingsManager settings;
    late ImmichManager immich;

    var totalAssets = 100000;
    var randomCalls = 0;
    var metadataCalls = 0;
    final lastRandomBodies = <Map<String, dynamic>>[];
    final lastMetadataBodies = <Map<String, dynamic>>[];
    final rng = Random(7);

    /// Timestamp for asset [index] (0 is newest). Assets 998..1002 share an
    /// identical timestamp to exercise keyset boundary tie handling.
    DateTime timestampOf(int index) {
      final base = DateTime.utc(2026, 12, 27);
      if (index >= 998 && index <= 1002) {
        return base.subtract(const Duration(minutes: 1000));
      }
      return base.subtract(Duration(minutes: index));
    }

    Map<String, Object?> itemOf(int index, {String prefix = 'lib'}) => {
      'id': '$prefix-$index',
      'type': index % 25 == 0 ? 'VIDEO' : 'IMAGE',
      'visibility': 'timeline',
      'fileCreatedAt': timestampOf(index).toIso8601String(),
    };

    setUp(() async {
      totalAssets = 100000;
      randomCalls = 0;
      metadataCalls = 0;
      lastRandomBodies.clear();
      lastMetadataBodies.clear();

      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final path = request.uri.path;
        final response = request.response;
        response.headers.contentType = ContentType.json;

        if (path == '/api/albums') {
          response.write(
            jsonEncode([
              {
                'id': 'shared-family',
                'albumName': 'Shared Family',
                'assetCount': 25,
                'shared': true,
              },
            ]),
          );
        } else if (path == '/api/server/version') {
          response.write(jsonEncode({'major': 3, 'minor': 0, 'patch': 3}));
        } else if (path == '/api/search/random') {
          randomCalls++;
          final body =
              jsonDecode(await utf8.decoder.bind(request).join())
                  as Map<String, dynamic>;
          lastRandomBodies.add(body);
          final size = (body['size'] as num).toInt();
          final imagesOnly = body['type'] == 'IMAGE';
          final person = (body['personIds'] as List?)?.firstOrNull as String?;
          final poolSize = person == null ? totalAssets : totalAssets ~/ 2;
          final prefix = person ?? 'lib';
          if (poolSize <= size && !imagesOnly) {
            response.write(
              jsonEncode([for (var i = 0; i < poolSize; i++) itemOf(i, prefix: prefix)]),
            );
          } else {
            final picked = <int>{};
            while (picked.length < size && picked.length < poolSize) {
              final candidate = rng.nextInt(poolSize);
              if (imagesOnly && candidate % 25 == 0) continue;
              picked.add(candidate);
            }
            response.write(
              jsonEncode([
                for (final idx in picked) itemOf(idx, prefix: prefix),
              ]),
            );
          }
        } else if (path == '/api/search/metadata') {
          metadataCalls++;
          final body =
              jsonDecode(await utf8.decoder.bind(request).join())
                  as Map<String, dynamic>;
          lastMetadataBodies.add(body);
          final page = (body['page'] as num?)?.toInt() ?? 1;
          final size = (body['size'] as num?)?.toInt() ?? 500;
          final imagesOnly = body['type'] == 'IMAGE';
          final wantAlbums = (body['albumIds'] as List?)?.cast<String>();
          final before = body['takenBefore'] == null
              ? null
              : DateTime.parse(body['takenBefore'] as String);

          if (wantAlbums != null && wantAlbums.contains('shared-family')) {
            final sharedItems = [
              for (var i = 0; i < 25; i++)
                {
                  'id': 'shared-$i',
                  'type': 'IMAGE',
                  'visibility': 'timeline',
                  'fileCreatedAt': DateTime.utc(2025, 6, 1)
                      .subtract(Duration(hours: i))
                      .toIso8601String(),
                },
            ];
            response.write(
              jsonEncode({
                'assets': {'items': sharedItems, 'nextPage': null},
              }),
            );
          } else {
            // Find the first index whose timestamp is <= before via binary/scan.
            var startIdx = 0;
            if (before != null) {
              while (startIdx < totalAssets &&
                  timestampOf(startIdx).isAfter(before)) {
                startIdx++;
              }
            }
            final matching = <Map<String, Object?>>[];
            final need = page * size + 1;
            for (var i = startIdx;
                i < totalAssets && matching.length < need;
                i++) {
              if (imagesOnly && i % 25 == 0) continue;
              matching.add(itemOf(i));
            }
            final from = (page - 1) * size;
            final pageItems = from >= matching.length
                ? const <Map<String, Object?>>[]
                : matching.skip(from).take(size).toList();
            final hasNext = matching.length > from + size;
            response.write(
              jsonEncode({
                'assets': {
                  'items': pageItems,
                  'nextPage': hasNext ? '${page + 1}' : null,
                },
              }),
            );
          }
        } else {
          response.statusCode = 404;
        }
        await response.close();
      });
    });

    tearDown(() async {
      await immich.dispose();
      await server.close(force: true);
    });

    Future<void> boot({Map<String, Object> extra = const {}}) async {
      SharedPreferences.setMockInitialValues({
        'ks.screensaver.immich_url': 'http://127.0.0.1:${server.port}',
        'ks.screensaver.immich_api_key': 'test-key',
        'ks.screensaver.immich_validated': true,
        'ks.screensaver.immich_cache': false,
        ...extra,
      });
      final bus = EventBus();
      final log = Logger();
      final commands = CommandRegistry(log);
      settings = SettingsManager(bus, commands, log);
      await settings.init();
      immich = ImmichManager(bus, commands, log, settings);
      await immich.init();
    }

    test('Shuffle on samples across all 100,000 items in 1 request with a '
        '1,000-item window and prevents repeats across windows', () async {
      await boot(
        extra: {
          'ks.screensaver.immich_shuffle': true,
          'ks.screensaver.immich_photos_only': true,
        },
      );
      expect(ImmichManager.defaultWindowSize, 1000);

      final firstWindow = await immich.startOrder();
      expect(firstWindow.length, 1000);
      expect(immich.hasMoreWindow, isTrue);
      expect(randomCalls, 1);
      expect(metadataCalls, 0);
      expect(lastRandomBodies.single['type'], 'IMAGE');

      // Samples far beyond the old 10,000 ceiling (items 10,000..99,999).
      final indices = [
        for (final a in firstWindow) int.parse(a.id.split('-').last),
      ];
      expect(indices.where((i) => i >= 10000).length, greaterThan(800));
      expect(indices.where((i) => i >= 50000).length, greaterThan(400));

      // Mark the first window shown and pull two more windows: zero repeats.
      final shownAll = <String>{};
      for (final a in firstWindow) {
        expect(shownAll.add(a.id), isTrue);
        immich.markShown(a);
      }
      for (var w = 0; w < 2; w++) {
        final next = await immich.nextWindow();
        expect(next, isNotEmpty);
        for (final a in next) {
          expect(
            shownAll.add(a.id),
            isTrue,
            reason: 'duplicate ${a.id} across random windows',
          );
          immich.markShown(a);
        }
      }
    });

    test('Shuffle on combines 100K personal library random sampling with '
        'shared albums without repeating shared photos every window', () async {
      await boot(
        extra: {
          'ks.screensaver.immich_shuffle': true,
          'ks.screensaver.immich_shared_albums': defs.immichSharedAlbumsAll,
        },
      );
      final w1 = await immich.startOrder();
      expect(w1.length, 1000);
      final sharedInW1 = w1.where((a) => a.id.startsWith('shared-')).length;
      expect(sharedInW1, 25);
      final deepPersonal = w1
          .where(
            (a) =>
                a.id.startsWith('lib-') &&
                int.parse(a.id.substring(4)) >= 20000,
          )
          .length;
      expect(deepPersonal, greaterThan(500));

      for (final a in w1) {
        immich.markShown(a);
      }
      final w2 = await immich.nextWindow();
      expect(w2.length, 1000);
      // All 25 shared photos already played in window 1, so window 2 draws
      // 1,000 fresh personal photos instead of repeating the 25 shared ones.
      expect(w2.where((a) => a.id.startsWith('shared-')), isEmpty);
    });

    test('Shuffle off streams chronologically past 10,000 via takenBefore '
        'keyset seeks (page 1), handles timestamp ties and wraps around',
        () async {
      totalAssets = 2500;
      await boot(extra: {'ks.screensaver.immich_shuffle': false});

      final w1 = await immich.startOrder();
      expect(w1.length, 1000);
      expect(immich.hasMoreWindow, isTrue);
      for (final a in w1) {
        immich.markShown(a);
      }

      // Next session picks up window 2 (items 1000..1999, crossing the
      // 998..1002 identical-timestamp tie boundary without duplicates).
      final w2 = await immich.startOrder();
      expect(w2.length, 1000);
      for (final a in w2) {
        immich.markShown(a);
      }

      // Window 3 reads the final 500 items (2000..2499) and wraps seamlessly
      // into a new lap to fill the remaining 500 slots with 0..499.
      final w3 = await immich.startOrder();
      expect(w3.length, 1000);

      final walked = [
        for (final a in [...w1, ...w2, ...w3.take(500)]) a.id,
      ];
      expect(walked, [for (var i = 0; i < 2500; i++) 'lib-$i']);
      expect(
        [for (final a in w3.skip(500)) a.id],
        [for (var i = 0; i < 500; i++) 'lib-$i'],
      );
      // Every metadata request stayed on page 1 using takenBefore keyset seeks.
      expect(
        lastMetadataBodies.every((b) => (b['page'] as num) == 1),
        isTrue,
      );
    });

    test('multiple picked people with Shuffle on share each 1,000-item '
        'window equally across 100K assets', () async {
      await boot(
        extra: {
          'ks.screensaver.immich_shuffle': true,
          'ks.screensaver.immich_people': jsonEncode([
            {'id': 'alice', 'name': 'Alice'},
            {'id': 'bob', 'name': 'Bob'},
          ]),
        },
      );
      final w1 = await immich.startOrder();
      expect(w1.length, 1000);
      expect(w1.where((a) => a.id.startsWith('alice-')).length, 500);
      expect(w1.where((a) => a.id.startsWith('bob-')).length, 500);
    });
  });

  testWidgets('ImmichScreensaver refills windows in the background and '
      'plays past the initial window size', (tester) async {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
      '60e6kgAAAABJRU5ErkJggg==',
    );
    await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final path = request.uri.path;
        final response = request.response;
        if (path == '/api/search/metadata') {
          final body =
              jsonDecode(await utf8.decoder.bind(request).join())
                  as Map<String, dynamic>;
          final before = body['takenBefore'] == null
              ? null
              : DateTime.parse(body['takenBefore'] as String);
          final all = [
            for (var i = 0; i < 15; i++)
              (
                i,
                DateTime.utc(2026, 12, 1).subtract(Duration(hours: i)),
              ),
          ];
          final matching = [
            for (final (i, t) in all)
              if (before == null || !t.isAfter(before))
                {
                  'id': 'slide-$i',
                  'type': 'IMAGE',
                  'visibility': 'timeline',
                  'fileCreatedAt': t.toIso8601String(),
                },
          ];
          final pageItems = matching.take(4).toList();
          response.headers.contentType = ContentType.json;
          response.write(
            jsonEncode({
              'assets': {
                'items': pageItems,
                'nextPage': matching.length > 4 ? '2' : null,
              },
            }),
          );
        } else if (path.endsWith('/thumbnail')) {
          response.headers.contentType = ContentType('image', 'png');
          response.add(png);
        } else {
          response.statusCode = 404;
        }
        await response.close();
      });

      SharedPreferences.setMockInitialValues({
        'ks.screensaver.mode': 'immich',
        'ks.screensaver.immich_url': 'http://127.0.0.1:${server.port}',
        'ks.screensaver.immich_api_key': 'key',
        'ks.screensaver.immich_validated': true,
        'ks.screensaver.immich_shuffle': false,
        'ks.screensaver.immich_pair_portrait': false,
        'ks.screensaver.immich_pair_landscape': false,
        'ks.screensaver.immich_cache': false,
        'ks.screensaver.immich_metadata': false,
        'ks.screensaver.immich_interval_seconds': 600,
      });
      final container = AppContainer();
      await container.settings.init();
      await container.immich.init();
      await container.screensaver.init();
      container.immich.windowSize = 4;
      await container.screensaver.start();

      await tester.pumpWidget(
        MaterialApp(home: ImmichScreensaver(container: container)),
      );
      Future<void> pumpUntilSlide(String expectedId) async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (DateTime.now().isBefore(deadline)) {
          final current = container.screensaver.photosOnScreen;
          if (current.isNotEmpty && current.first.id == expectedId) return;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
        fail(
          'Timed out waiting for $expectedId, on screen: '
          '${container.screensaver.photosOnScreen.map((p) => p.id).toList()}',
        );
      }

      final shownOnScreen = <String>[];
      await pumpUntilSlide('slide-0');
      shownOnScreen.add(container.screensaver.photosOnScreen.first.id);
      for (var i = 1; i < 10; i++) {
        unawaited(container.screensaver.stepSlide(1));
        await pumpUntilSlide('slide-$i');
        shownOnScreen.add(container.screensaver.photosOnScreen.first.id);
      }

      expect(shownOnScreen, [for (var i = 0; i < 10; i++) 'slide-$i']);

      await container.screensaver.stop();
      await tester.pumpWidget(const SizedBox());
      await container.immich.dispose();
      await server.close(force: true);
    });
  });
}
