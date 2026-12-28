import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/screensaver/immich_manager.dart';
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The playlist of a selection larger than its 10,000 entries (issue
/// #1863), against a local fake server that pages its answers. The picks
/// are kept in alphabetical order and were read one after the other to the
/// end, so the first names filled the playlist and the last ones never
/// showed. Each pick now gets an equal share.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The test binding stubs every HttpClient to answer 400 without any
  // network; these tests talk to a real loopback server instead.
  setUpAll(() => HttpOverrides.global = null);

  late HttpServer server;

  /// How many assets each album, person or tag holds, by its id. An asset
  /// is `id-n`, 0 the newest, an hour apart.
  late Map<String, int> library;

  /// What `/api/server/version` answers as its major. On 2 an album's
  /// search answers only every eighth asset, the ones the key's user owns,
  /// and the rest comes from the album's timeline.
  late int major;

  /// The pick each search asked for, in order.
  final searches = <String>[];

  DateTime taken(int n) =>
      DateTime.utc(2026, 12, 1).subtract(Duration(hours: n));

  String month(DateTime at) =>
      '${at.year}-${at.month.toString().padLeft(2, '0')}-01';

  setUp(() async {
    searches.clear();
    major = 3;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = request.uri.path;
      final query = request.uri.queryParameters;
      final response = request.response;
      response.headers.contentType = ContentType.json;
      if (path == '/api/search/metadata') {
        final body =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        final album = (body['albumIds'] as List?)?.single as String?;
        final pick =
            album ??
            (body['personIds'] as List?)?.single as String? ??
            (body['tagIds'] as List).single as String;
        searches.add(pick);
        final before = body['takenBefore'] is String
            ? DateTime.parse(body['takenBefore'] as String).toUtc()
            : null;
        final step = album != null && major == 2 ? 8 : 1;
        final found = [
          for (var n = 0; n < library[pick]!; n += step)
            if (before == null || !taken(n).isAfter(before)) n,
        ];
        final page = (body['page'] as num).toInt();
        final size = (body['size'] as num).toInt();
        final from = (page - 1) * size;
        final to = from + size > found.length ? found.length : from + size;
        response.write(
          jsonEncode({
            'assets': {
              'items': [
                for (final n in found.sublist(from, to))
                  {
                    'id': '$pick-$n',
                    'type': 'IMAGE',
                    'visibility': 'timeline',
                    'fileCreatedAt': taken(n).toIso8601String(),
                  },
              ],
              'nextPage': to < found.length ? '${page + 1}' : null,
            },
          }),
        );
      } else if (path == '/api/server/version') {
        response.write(jsonEncode({'major': major, 'minor': 7, 'patch': 5}));
      } else if (path == '/api/timeline/buckets') {
        final counts = <String, int>{};
        for (var n = 0; n < library[query['albumId']]!; n++) {
          final key = month(taken(n));
          counts[key] = (counts[key] ?? 0) + 1;
        }
        response.write(
          jsonEncode([
            for (final key in counts.keys)
              {'timeBucket': key, 'count': counts[key]},
          ]),
        );
      } else if (path == '/api/timeline/bucket') {
        final album = query['albumId']!;
        final held = [
          for (var n = 0; n < library[album]!; n++)
            if (month(taken(n)) == query['timeBucket']) n,
        ];
        response.write(
          jsonEncode({
            'id': [for (final n in held) '$album-$n'],
            'isImage': [for (final _ in held) true],
            'visibility': [for (final _ in held) 'timeline'],
            'fileCreatedAt': [
              for (final n in held)
                taken(n).toIso8601String().replaceAll('Z', '').split('.').first,
            ],
          }),
        );
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });
  });

  tearDown(() => server.close(force: true));

  /// How many assets of each pick the playlist holds, with the picks of
  /// [library] chosen under the setting [key]. With [newest] each pick has
  /// to give its newest assets and leave none out on the way.
  Future<Map<String, int>> playlist(String key, {bool newest = true}) async {
    SharedPreferences.setMockInitialValues({
      'ks.screensaver.immich_url': 'http://127.0.0.1:${server.port}',
      'ks.screensaver.immich_api_key': 'test-key',
      'ks.screensaver.immich_cache': false,
      'ks.screensaver.$key': jsonEncode([
        for (final id in library.keys) {'id': id, 'name': id},
      ]),
    });
    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    final settings = SettingsManager(bus, commands, log);
    await settings.init();
    final immich = ImmichManager(bus, commands, log, settings);
    immich.windowSize = 10000;
    await immich.init();
    final held = {for (final id in library.keys) id: <int>[]};
    for (final asset in await immich.listAssets()) {
      final cut = asset.id.lastIndexOf('-');
      held[asset.id.substring(0, cut)]!.add(
        int.parse(asset.id.substring(cut + 1)),
      );
    }
    if (newest) {
      for (final MapEntry(key: id, value: taken) in held.entries) {
        taken.sort();
        expect(taken, [
          for (var n = 0; n < taken.length; n++) n,
        ], reason: '$id gives its newest');
      }
    }
    return {for (final id in held.keys) id: held[id]!.length};
  }

  test('a selection that fits is whole, read one person after the '
      'other', () async {
    library = {'betty': 3000, 'zoe': 3000};
    expect(await playlist('immich_people'), {'betty': 3000, 'zoe': 3000});
    expect(searches, [
      for (var page = 0; page < 6; page++) 'betty',
      for (var page = 0; page < 6; page++) 'zoe',
    ]);
  });

  test('two people over the limit get half each', () async {
    library = {'betty': 8000, 'zoe': 8000};
    expect(await playlist('immich_people'), {'betty': 5000, 'zoe': 5000});
  });

  test('a first person larger than the limit leaves the others their '
      'share', () async {
    library = {'betty': 12000, 'mike': 5000, 'zoe': 5000};
    final held = await playlist('immich_people');
    expect(held.values.reduce((a, b) => a + b), 10000);
    expect(held['betty'], inInclusiveRange(3333, 3334));
    expect(held['mike'], inInclusiveRange(3333, 3334));
    expect(held['zoe'], inInclusiveRange(3333, 3334));
  });

  test('a person with less than a share leaves the rest to the '
      'others', () async {
    library = {'betty': 12000, 'mike': 1000, 'zoe': 5000};
    expect(await playlist('immich_people'), {
      'betty': 4500,
      'mike': 1000,
      'zoe': 4500,
    });
  });

  test('more people than the limit has pages still gives each a '
      'share', () async {
    library = {
      for (var n = 0; n < 30; n++) 'p${n.toString().padLeft(2, '0')}': 1000,
    };
    final held = await playlist('immich_people');
    expect(held.values.reduce((a, b) => a + b), 10000);
    expect(held.values, everyElement(inInclusiveRange(333, 334)));
  });

  test('tags over the limit get half each', () async {
    library = {'animals': 8000, 'zoo': 8000};
    expect(await playlist('immich_tags'), {'animals': 5000, 'zoo': 5000});
  });

  test('albums over the limit get half each', () async {
    library = {'alps': 8000, 'zurich': 8000};
    expect(await playlist('immich_album'), {'alps': 5000, 'zurich': 5000});
  });

  // The search's answer comes first, the key user's own from every year,
  // and the timeline fills the rest of the share from the newest month.
  test('albums read from their timelines get half each too', () async {
    major = 2;
    library = {'alps': 8000, 'zurich': 8000};
    expect(await playlist('immich_album', newest: false), {
      'alps': 5000,
      'zurich': 5000,
    });
  });

  test('an album read from its timeline is whole when it fits', () async {
    major = 2;
    library = {'alps': 4000, 'zurich': 4000};
    expect(await playlist('immich_album'), {'alps': 4000, 'zurich': 4000});
  });
}
