import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/screensaver/immich_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A shared album on an Immich from before 3.0 (issue #1827), against a
/// local fake server. Its search answers only what the key's user owns,
/// as Immich 2.7.5 does, so the photos anyone else added have to come from
/// the album's timeline.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The test binding stubs every HttpClient to answer 400 without any
  // network; these tests talk to a real loopback server instead.
  setUpAll(() => HttpOverrides.global = null);

  late HttpServer server;
  late SettingsManager settings;
  late ImmichManager immich;

  /// The paths with queries the server was asked for, the search aside.
  final requests = <String>[];

  /// The album: every asset is in it unless `albums` overrides its membership.
  /// `owner` is `me` for the key's user.
  late List<Map<String, Object?>> library;

  /// What `/api/albums` answers when asked (issue #2183).
  late List<Map<String, Object?>> albumsList;

  /// What `/api/server/version` answers as its major, or null for a
  /// server that answers 404 there.
  int? major;
  late int minor;

  /// Whether the search stops at the key user's own assets.
  late bool searchOwnedOnly;

  /// The status the timeline answers with.
  late int timelineStatus;

  /// Whether the timeline honors `visibility` the way Immich does. Off, it
  /// answers archived assets anyway, each marked as one.
  late bool honorsVisibility;

  String month(DateTime taken) =>
      '${taken.year}-${taken.month.toString().padLeft(2, '0')}-01';

  /// A time the way a timeline bucket writes it: UTC with no zone.
  String bare(DateTime taken) =>
      taken.toIso8601String().replaceAll('Z', '').split('.').first;

  bool inAlbum(Map<String, Object?> asset, String? albumId) {
    if (albumId == null) return true;
    final memberships = asset['albums'] as List<String>?;
    if (memberships == null) return true;
    return memberships.contains(albumId);
  }

  bool visible(Map<String, Object?> asset, Map<String, String> query) =>
      inAlbum(asset, query['albumId']) &&
      (!honorsVisibility ||
          query['visibility'] != 'timeline' ||
          asset['archived'] != true) &&
      (query['isFavorite'] != 'true' || asset['favorite'] == true);

  setUp(() async {
    requests.clear();
    major = 2;
    minor = 7;
    searchOwnedOnly = true;
    timelineStatus = 200;
    honorsVisibility = true;
    albumsList = [
      {
        'id': 'family',
        'albumName': 'Family',
        'assetCount': 6,
        'shared': true,
      },
    ];
    library = [
      {'id': 'mine-nov', 'owner': 'me', 'taken': DateTime.utc(2026, 11, 2)},
      {'id': 'mine-oct', 'owner': 'me', 'taken': DateTime.utc(2026, 10, 15)},
      {
        'id': 'theirs-video',
        'owner': 'them',
        'taken': DateTime.utc(2026, 11, 21),
        'video': true,
      },
      {
        'id': 'theirs-nov',
        'owner': 'them',
        'taken': DateTime.utc(2026, 11, 20, 10),
        'ratio': 0.75,
      },
      {
        'id': 'theirs-oct',
        'owner': 'them',
        'taken': DateTime.utc(2026, 10, 20),
      },
      {
        'id': 'theirs-archived',
        'owner': 'them',
        'taken': DateTime.utc(2026, 9, 5),
        'archived': true,
      },
      {'id': 'theirs-old', 'owner': 'them', 'taken': DateTime.utc(2019, 3, 5)},
    ];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = request.uri.path;
      final query = request.uri.queryParameters;
      final response = request.response;
      response.headers.contentType = ContentType.json;
      if (path == '/api/albums') {
        requests.add(
          request.uri.query.isEmpty ? path : '$path?${request.uri.query}',
        );
        if (query['assetId'] != null) {
          final asset = library.firstWhere(
            (a) => a['id'] == query['assetId'],
            orElse: () => const {},
          );
          final assetAlbums = (asset['albums'] as List<String>?) ?? const [];
          response.write(
            jsonEncode([
              for (final album in albumsList)
                if (assetAlbums.contains(album['id'])) album,
            ]),
          );
        } else if (major != null && major! < 3 && query['shared'] == 'true') {
          response.write(
            jsonEncode([
              for (final album in albumsList)
                if (album['shared'] == true) album,
            ]),
          );
        } else {
          // Immich 3.0+ ignores ?shared=true and returns every album with
          // its boolean shared flag.
          response.write(jsonEncode(albumsList));
        }
      } else if (path.startsWith('/api/assets/')) {
        response.write(jsonEncode({'id': path.split('/')[3], 'exifInfo': {}}));
      } else if (path == '/api/search/metadata') {
        final body =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        final wantAlbums = (body['albumIds'] as List?)?.cast<String>();
        final after = body['takenAfter'] == null
            ? null
            : DateTime.parse(body['takenAfter'] as String);
        final ownScope = searchOwnedOnly || wantAlbums == null;
        final found =
            [
              for (final asset in library)
                if ((!ownScope || asset['owner'] == 'me') &&
                    (wantAlbums == null ||
                        wantAlbums.every((id) => inAlbum(asset, id))) &&
                    asset['archived'] != true &&
                    (body['isFavorite'] != true || asset['favorite'] == true) &&
                    (after == null ||
                        !(asset['taken'] as DateTime).isBefore(after)))
                  asset,
            ]..sort(
              (a, b) =>
                  (b['taken'] as DateTime).compareTo(a['taken'] as DateTime),
            );
        response.write(
          jsonEncode({
            'assets': {
              'items': [
                for (final asset in found)
                  {
                    'id': asset['id'],
                    'type': asset['video'] == true ? 'VIDEO' : 'IMAGE',
                    'visibility': 'timeline',
                    'duration': asset['video'] == true
                        ? '0:00:03.00000'
                        : '0:00:00.00000',
                    'fileCreatedAt': (asset['taken'] as DateTime)
                        .toIso8601String(),
                  },
              ],
              'nextPage': null,
            },
          }),
        );
      } else if (path == '/api/server/version') {
        requests.add(path);
        if (major == null) {
          response.statusCode = 404;
        } else {
          response.write(
            jsonEncode({'major': major, 'minor': minor, 'patch': 5}),
          );
        }
      } else if (path.startsWith('/api/timeline/') && timelineStatus != 200) {
        requests.add('$path?${request.uri.query}');
        response.statusCode = timelineStatus;
        response.write(jsonEncode({'message': 'Internal server error'}));
      } else if (path == '/api/timeline/buckets') {
        requests.add('$path?${request.uri.query}');
        final counts = <String, int>{};
        for (final asset in library) {
          if (!visible(asset, query)) continue;
          final key = month(asset['taken'] as DateTime);
          counts[key] = (counts[key] ?? 0) + 1;
        }
        final months = counts.keys.toList()..sort((a, b) => b.compareTo(a));
        response.write(
          jsonEncode([
            for (final key in months) {'timeBucket': key, 'count': counts[key]},
          ]),
        );
      } else if (path == '/api/timeline/bucket') {
        requests.add('$path?${request.uri.query}');
        final held =
            [
              for (final asset in library)
                if (visible(asset, query) &&
                    month(asset['taken'] as DateTime) == query['timeBucket'])
                  asset,
            ]..sort(
              (a, b) =>
                  (b['taken'] as DateTime).compareTo(a['taken'] as DateTime),
            );
        response.write(
          jsonEncode({
            'id': [for (final asset in held) asset['id']],
            'isImage': [for (final asset in held) asset['video'] != true],
            'duration': [
              for (final asset in held)
                asset['video'] == true ? '00:00:03.000' : null,
            ],
            'visibility': [
              for (final asset in held)
                asset['archived'] == true ? 'archive' : 'timeline',
            ],
            'ratio': [for (final asset in held) asset['ratio'] ?? 1.333],
            'fileCreatedAt': [
              for (final asset in held) bare(asset['taken'] as DateTime),
            ],
          }),
        );
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });

    SharedPreferences.setMockInitialValues({
      'ks.screensaver.immich_url': 'http://127.0.0.1:${server.port}',
      'ks.screensaver.immich_api_key': 'test-key',
      'ks.screensaver.immich_cache': false,
      'ks.screensaver.immich_album': jsonEncode([
        {'id': 'family', 'name': 'Family'},
      ]),
    });
    final bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    immich = ImmichManager(bus, commands, log, settings);
    await immich.init();
  });

  tearDown(() => server.close(force: true));

  List<String> ids(List<ImmichAsset> assets) => [for (final a in assets) a.id];

  List<String> timeline() => [
    for (final request in requests)
      if (request.startsWith('/api/timeline/')) request,
  ];

  const everyone = [
    'theirs-video',
    'theirs-nov',
    'mine-nov',
    'theirs-oct',
    'mine-oct',
    'theirs-old',
  ];

  test('a shared album lists what other people added, newest first', () async {
    final assets = await immich.listAssets();
    expect(ids(assets), everyone);
    final video = assets.first;
    expect(video.isVideo, isTrue);
    expect(video.durationSeconds, 3);
    expect(assets[1].aspect, 0.75);
    final asked = Uri.parse(timeline().first).queryParameters;
    expect(asked['albumId'], 'family');
    expect(asked['visibility'], 'timeline');
  });

  test('Immich 3 searches the whole album, so its timeline is left '
      'alone', () async {
    major = 3;
    searchOwnedOnly = false;
    expect(ids(await immich.listAssets()), everyone);
    expect(timeline(), isEmpty);
  });

  test('an album with nothing missing costs one request', () async {
    library = [
      for (final asset in library)
        if (asset['owner'] == 'me') asset,
    ];
    expect(ids(await immich.listAssets()), ['mine-nov', 'mine-oct']);
    expect(timeline(), hasLength(1));
    expect(timeline().single, startsWith('/api/timeline/buckets?'));
  });

  test('a server that does not say its version has its timeline '
      'read', () async {
    major = null;
    expect(ids(await immich.listAssets()), everyone);
  });

  test('the whole library is one search and no more', () async {
    await settings.set(defs.screensaverImmichAlbum, '[]');
    expect(ids(await immich.listAssets()), ['mine-nov', 'mine-oct']);
    expect(requests, isEmpty);
  });

  test('archived media stays out on a server that ignores the ask', () async {
    honorsVisibility = false;
    expect(ids(await immich.listAssets()), everyone);
    expect(
      timeline(),
      contains(startsWith('/api/timeline/bucket?')),
      reason: 'the months were read, the archived photo\'s among them',
    );
  });

  test('Photos only drops the videos other people added', () async {
    await settings.set(defs.screensaverImmichPhotosOnly, true);
    expect(ids(await immich.listAssets()), [
      for (final id in everyone)
        if (id != 'theirs-video') id,
    ]);
  });

  test('Favorites only goes to the timeline too', () async {
    library[1]['favorite'] = true; // mine-oct
    library[3]['favorite'] = true; // theirs-nov
    await settings.set(defs.screensaverImmichFavoritesOnly, true);
    expect(ids(await immich.listAssets()), ['theirs-nov', 'mine-oct']);
    for (final request in timeline()) {
      expect(Uri.parse(request).queryParameters['isFavorite'], 'true');
    }
  });

  test('a date window skips the months outside it and checks the '
      'rest', () async {
    await settings.set(
      defs.screensaverImmichTakenWithin,
      defs.immichTakenSince,
    );
    await settings.set(defs.screensaverImmichTakenFrom, '2026-11-10');
    expect(ids(await immich.listAssets()), ['theirs-video', 'theirs-nov']);
    expect(
      [
        for (final request in timeline())
          if (request.startsWith('/api/timeline/bucket?'))
            Uri.parse(request).queryParameters['timeBucket'],
      ],
      ['2026-11-01'],
    );
  });

  test('Immich 1.135, the first whose search takes an album, has its '
      'timeline read', () async {
    major = 1;
    minor = 135;
    expect(ids(await immich.listAssets()), everyone);
  });

  test('Immich before 1.135 is left alone', () async {
    major = 1;
    minor = 134;
    expect(ids(await immich.listAssets()), ['mine-nov', 'mine-oct']);
    expect(timeline(), isEmpty);
  });

  test('a timeline that fails leaves the search\'s answer', () async {
    timelineStatus = 500;
    expect(ids(await immich.listAssets()), ['mine-nov', 'mine-oct']);
  });

  group('timeline answers', () {
    test('a time with no zone is UTC', () {
      expect(immichUtc('2026-11-21T10:00:00'), DateTime.utc(2026, 11, 21, 10));
      expect(
        immichUtc('2026-11-21T10:00:00.000Z'),
        DateTime.utc(2026, 11, 21, 10),
      );
      expect(
        immichUtc('2026-11-21T10:00:00+02:00'),
        DateTime.utc(2026, 11, 21, 8),
      );
      expect(immichUtc('2026-11-01'), DateTime.utc(2026, 11));
      expect(immichUtc('soon'), isNull);
      expect(immichUtc(null), isNull);
    });

    test('a bucket of lists reads an asset at a time', () {
      final items = immichBucketItems({
        'id': ['a', 'b'],
        'isImage': [true, false],
        'duration': [null, '00:00:03.000'],
        'visibility': ['timeline', 'archive'],
        'ratio': [0.75, 1.778],
        'fileCreatedAt': ['2026-11-21T10:00:00', '2026-11-20T10:00:00'],
      });
      expect(items, [
        {
          'id': 'a',
          'type': 'IMAGE',
          'duration': null,
          'visibility': 'timeline',
          'ratio': 0.75,
          'fileCreatedAt': '2026-11-21T10:00:00.000Z',
        },
        {
          'id': 'b',
          'type': 'VIDEO',
          'duration': '00:00:03.000',
          'visibility': 'archive',
          'ratio': 1.778,
          'fileCreatedAt': '2026-11-20T10:00:00.000Z',
        },
      ]);
      expect(immichAspect(items.first), 0.75);
    });

    test('a bucket missing a list, or not a bucket at all, reads as far as '
        'it goes', () {
      expect(
        immichBucketItems({
          'id': ['a'],
        }).single,
        containsPair('type', 'IMAGE'),
      );
      expect(immichBucketItems({'message': 'no'}), isEmpty);
      expect(immichBucketItems('no'), isEmpty);
      expect(immichBucketItems(const []), isEmpty);
    });

    test('a ratio of 1 is a shape the server does not know', () {
      expect(immichAspect({'ratio': 1}), isNull);
      expect(immichAspect({'ratio': 1.5}), 1.5);
      expect(immichAspect({'ratio': 1.5, 'width': 300, 'height': 400}), 0.75);
    });

    test('a month is in the window with a day to spare on either side', () {
      final from = DateTime.utc(2026, 11, 10);
      expect(immichBucketInWindow('2026-11-01', from, null), isTrue);
      expect(immichBucketInWindow('2026-10-01', from, null), isFalse);
      expect(
        immichBucketInWindow('2026-10-01', DateTime.utc(2026, 11, 1, 6), null),
        isTrue,
      );
      final to = DateTime.utc(2026, 10, 31, 20);
      expect(immichBucketInWindow('2026-11-01', null, to), isTrue);
      expect(immichBucketInWindow('2026-12-01', null, to), isFalse);
      expect(
        immichBucketInWindow('2026-10-01T00:00:00.000Z', from, null),
        isFalse,
      );
      expect(immichBucketInWindow('whenever', from, to), isTrue);
    });
  });

  group('All media plus shared albums (issue #2183)', () {
    setUp(() async {
      await settings.set(defs.screensaverImmichAlbum, '[]');
      albumsList = [
        {
          'id': 'personal',
          'albumName': 'Personal Trips',
          'assetCount': 1,
          'shared': false,
        },
        {
          'id': 'family',
          'albumName': 'Family',
          'assetCount': 2,
          'shared': true,
        },
        {
          'id': 'work',
          'albumName': 'Work Offsite',
          'assetCount': 1,
          'shared': true,
        },
      ];
      library = [
        {
          'id': 'mine-unalbumed',
          'owner': 'me',
          'albums': <String>[],
          'taken': DateTime.utc(2026, 11, 25),
        },
        {
          'id': 'theirs-family',
          'owner': 'them',
          'albums': <String>['family'],
          'taken': DateTime.utc(2026, 11, 22),
        },
        {
          'id': 'mine-personal',
          'owner': 'me',
          'albums': <String>['personal'],
          'taken': DateTime.utc(2026, 11, 18),
        },
        {
          'id': 'theirs-work',
          'owner': 'them',
          'albums': <String>['work'],
          'taken': DateTime.utc(2026, 11, 12),
        },
        {
          'id': 'mine-in-family',
          'owner': 'me',
          'albums': <String>['family'],
          'taken': DateTime.utc(2026, 11, 5),
        },
      ];
    });

    test('all shared albums merges unalbumed library media and every shared '
        'album on Immich 3 without querying non-shared albums', () async {
      major = 3;
      searchOwnedOnly = false;
      await settings.set(
        defs.screensaverImmichSharedAlbums,
        defs.immichSharedAlbumsAll,
      );
      final assets = await immich.listAssets();
      expect(ids(assets), [
        'mine-unalbumed',
        'theirs-family',
        'mine-personal',
        'theirs-work',
        'mine-in-family',
      ]);
      expect(timeline(), isEmpty);
      expect(assets[1].album?.name, 'Family');
      expect(assets[3].album?.name, 'Work Offsite');
      // Own asset also in a shared album was already taken by the library
      // search and is never duplicated.
      expect(assets[4].album, isNull);
    });

    test('all shared albums also reads the pre-3.0 timeline for shared '
        'albums', () async {
      major = 2;
      searchOwnedOnly = true;
      await settings.set(
        defs.screensaverImmichSharedAlbums,
        defs.immichSharedAlbumsAll,
      );
      expect(ids(await immich.listAssets()), [
        'mine-unalbumed',
        'theirs-family',
        'mine-personal',
        'theirs-work',
        'mine-in-family',
      ]);
      expect(timeline(), isNotEmpty);
    });

    test('picked shared albums include only those alongside the full '
        'library and skip ones later unshared', () async {
      major = 3;
      searchOwnedOnly = false;
      await settings.set(
        defs.screensaverImmichSharedAlbums,
        jsonEncode([
          {'id': 'family', 'name': 'Old Name'},
          {'id': 'personal', 'name': 'No Longer Shared'},
          {'id': 'deleted', 'name': 'Gone'},
        ]),
      );
      final assets = await immich.listAssets();
      expect(ids(assets), [
        'mine-unalbumed',
        'theirs-family',
        'mine-personal',
        'mine-in-family',
      ]);
      // Refreshes the album name from the server's current listing.
      expect(assets[1].album?.name, 'Family');
    });

    test('picking an album in Media source ignores Shared albums', () async {
      major = 3;
      searchOwnedOnly = false;
      await settings.set(
        defs.screensaverImmichSharedAlbums,
        defs.immichSharedAlbumsAll,
      );
      await settings.set(
        defs.screensaverImmichAlbum,
        jsonEncode([
          {'id': 'personal', 'name': 'Personal Trips'},
        ]),
      );
      requests.clear();
      expect(ids(await immich.listAssets()), ['mine-personal']);
      expect(
        requests.where((r) => r.startsWith('/api/albums')),
        isEmpty,
      );
    });

    test('metadata overlay prefers the picked shared album', () async {
      library[1]['albums'] = <String>['work', 'family'];
      await settings.set(defs.screensaverImmichMetadata, true);
      await settings.set(defs.screensaverImmichMetadataAlbum, true);
      await settings.set(
        defs.screensaverImmichSharedAlbums,
        jsonEncode([
          {'id': 'family', 'name': 'Family'},
        ]),
      );
      final details = await immich.assetDetails(
        const ImmichAsset(id: 'theirs-family', isVideo: false),
      );
      expect(details['album'], 'Family');
    });
  });
}
