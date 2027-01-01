import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/analytics/usage_counters.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/music_library/ha_library_source.dart';
import 'package:kiosk_satellite/managers/music_library/library_hidden.dart';
import 'package:kiosk_satellite/managers/music_library/library_model.dart';
import 'package:kiosk_satellite/managers/music_library/ma_library_source.dart';
import 'package:kiosk_satellite/managers/music_library/music_library_manager.dart';
import 'package:kiosk_satellite/managers/music_library/music_requests.dart';
import 'package:kiosk_satellite/managers/music_library/sonos_library_source.dart';
import 'package:kiosk_satellite/managers/sendspin/music_assistant_api.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/voice/ha_socket.dart';
import 'package:kiosk_satellite/ui/music_library_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A Music Assistant answering from canned results, recording each call.
/// An answer that is a function is handed the call's arguments.
class _FakeMa {
  final calls = <(String, Map<String, Object?>)>[];
  final answers = <String, Object?>{};

  Future<Map<String, Object?>> call(
    String command,
    Map<String, Object?> args,
  ) async {
    calls.add((command, args));
    if (!answers.containsKey(command)) {
      return {
        'ok': false,
        'error': {'code': 'unknown', 'message': 'no $command'},
      };
    }
    final answer = answers[command];
    return {
      'ok': true,
      'result': answer is Object? Function(Map<String, Object?>)
          ? answer(args)
          : answer,
    };
  }
}

/// A provider's logo as Music Assistant sends it: an SVG in a data URI.
String _logo(String fill) => Uri.dataFromString(
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 8 8">'
  '<rect width="8" height="8" fill="$fill"/></svg>',
  mimeType: 'image/svg+xml',
  base64: true,
).toString();

Map<String, Object?> _track(String id, String name, {int duration = 200}) => {
  'media_type': 'track',
  'item_id': id,
  'provider': 'library',
  'uri': 'library://track/$id',
  'name': name,
  'duration': duration,
  'artists': [
    {'name': 'Juniper Lane', 'uri': 'library://artist/1', 'item_id': '1'},
  ],
  'image': {'path': 'x', 'proxy_id': 'p$id'},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Music Assistant source', () {
    MaLibrarySource source(
      _FakeMa ma, {
      String own = 'up-own',
      bool newestFirst = false,
    }) => MaLibrarySource(
      call: ma.call,
      webBase: () => 'https://ma.local',
      ownQueueId: () async => own,
      playlistNewestFirst: () => newestFirst,
    );

    test('lists entries with their covers through the image proxy', () async {
      final ma = _FakeMa()
        ..answers['music/tracks/library_items'] = [
          _track('1', 'Tidelines'),
          {'media_type': 'mystery', 'name': 'skipped'},
        ];
      final page = await source(
        ma,
      ).list(const LibraryCategory('tracks', LibraryKind.track));
      expect(page.items, hasLength(1));
      final item = page.items.single;
      expect(item.title, 'Tidelines');
      expect(item.subtitle, 'Juniper Lane');
      expect(item.durationMs, 200000);
      expect(item.art, 'https://ma.local/imageproxy/p1?size=256&fmt=jpg');
      expect(page.more, isFalse);
    });

    test(
      'builds Discover from the library when nothing is recommended',
      () async {
        final ma = _FakeMa()
          ..answers['music/recommendations'] = [
            {'name': 'In progress', 'items': <Object>[]},
          ]
          ..answers['music/recently_played_items'] = [_track('1', 'One')]
          ..answers['music/playlists/library_items'] = <Object>[]
          ..answers['music/tracks/library_items'] = [_track('2', 'Two')];
        final shelves = await source(ma).discover();
        expect(shelves.map((s) => s.key), ['recent', 'added']);
      },
    );

    Map<String, Object?> row(String id, {bool on = true}) => {
      'item_id': id,
      'provider': 'recommendations',
      'name': id,
      'uri': 'library://folder/$id',
      'media_type': 'folder',
      'items': <Object>[],
      'enabled_by_default': on,
    };

    test(
      'Discover loads each recommendation row on its own, hidden rows left out',
      () async {
        final ma = _FakeMa()
          ..answers['music/recommendations'] = [
            row('recently_added_albums'),
            row('random_artists', on: false),
            row('recently_played'),
            row('in_progress'),
          ]
          ..answers['music/recommendations/items'] = (args) => switch (args) {
            {'item_id': 'in_progress'} => <Object>[],
            {'item_id': final String id} => [_track(id, id)],
            _ => null,
          };
        final shelves = await source(ma).discover();
        // In progress is empty, so Recently played leads.
        expect(shelves.map((s) => s.title), [
          'recently_played',
          'recently_added_albums',
        ]);
        expect(shelves.first.items.single.title, 'recently_played');
        // Recently played wears the app's translated title.
        expect(shelves.map((s) => s.key), ['recent', null]);
        final asked = [
          for (final (command, args) in ma.calls)
            if (command == 'music/recommendations/items') args,
        ];
        expect(asked, hasLength(3));
        expect(asked.first, {
          'provider': 'recommendations',
          'item_id': 'in_progress',
        });
      },
    );

    test('Discover follows the layout saved in Music Assistant', () {
      final folders = [
        row('in_progress'),
        row('recently_played'),
        row('recently_added_albums'),
        row('random_artists', on: false),
        row('forgotten_tracks', on: false),
      ];
      List<String?> ids(Map<String, Object?> preferences) => [
        for (final f in MaLibrarySource.discoverRows(folders, preferences))
          (f['item_id'] ?? f['uri']) as String?,
      ];
      // Browse by genre comes last unless moved.
      expect(ids(const {}), [
        'in_progress',
        'recently_played',
        'recently_added_albums',
        'genres',
      ]);
      expect(
        ids({
          'discover.rows': {
            'hidden': ['genres'],
          },
        }),
        ['in_progress', 'recently_played', 'recently_added_albums'],
      );
      expect(
        ids({
          'discover.rows': {
            'hidden': ['library://folder/in_progress'],
            'shown': ['library://folder/random_artists'],
            'order': [
              'players',
              'library://folder/random_artists',
              'library://folder/recently_added_albums',
              'library://folder/recently_played',
            ],
          },
        }),
        [
          'random_artists',
          'genres',
          'recently_added_albums',
          'recently_played',
        ],
      );
      // Older pages saved a position and an enabled flag per row.
      expect(
        ids({
          'discoverRowSettings': {
            'library://folder/recently_added_albums': {
              'position': 0,
              'enabled': true,
            },
            'library://folder/recently_played': {
              'position': 1,
              'enabled': false,
            },
          },
        }),
        // In progress, unsaved, goes where it has no row before it: first.
        ['in_progress', 'recently_added_albums', 'genres'],
      );
    });

    Map<String, Object?> genre(String id, String name) => {
      'media_type': 'genre',
      'item_id': id,
      'provider': 'library',
      'uri': 'library://genre/$id',
      'name': name,
    };

    test(
      'Browse by genre offers the eight genres with the most music',
      () async {
        final ma = _FakeMa()
          ..answers['music/recommendations'] = <Object>[]
          ..answers['music/genres/library_items'] = [
            for (var i = 1; i <= 10; i++) genre('$i', 'Genre $i'),
          ]
          ..answers['music/genres/media_counts'] = {
            '3': {'track': 9, 'album': 1},
            '7': {'track': 4},
          };
        final shelves = await source(ma).discover();
        final genres = shelves.single;
        expect(genres.key, 'genres');
        expect(genres.items.map((g) => g.title), [
          'Genre 3',
          'Genre 7',
          'Genre 1',
          'Genre 2',
          'Genre 4',
          'Genre 5',
          'Genre 6',
          'Genre 8',
        ]);
        expect(genres.items.first.kind, LibraryKind.genre);
        expect(genres.items.first.expandable, isTrue);
      },
    );

    test("a genre opens on Music Assistant's rows, else its tracks", () async {
      final ma = _FakeMa()
        ..answers['music/genres/overview'] = [
          {
            'item_id': 'genre_artist',
            'name': 'Artists',
            'items': [
              {
                'media_type': 'artist',
                'item_id': '1',
                'provider': 'library',
                'uri': 'library://artist/1',
                'name': 'Juniper Lane',
              },
            ],
          },
          {'item_id': 'genre_album', 'name': 'Albums', 'items': <Object>[]},
        ];
      final item = LibraryItem(
        id: 'library://genre/15',
        kind: LibraryKind.genre,
        title: 'Dance',
        raw: genre('15', 'Dance'),
      );
      final detail = await source(ma).open(item);
      expect(detail.shelves.map((s) => s.title), ['Artists']);
      expect(detail.tracks, isEmpty);
      expect(ma.calls.single.$2, {
        'item_id': '15',
        'provider_instance_id_or_domain': 'library',
      });

      ma.answers['music/genres/overview'] = <Object>[];
      ma.answers['music/genres/tracks'] = [_track('4', 'Four')];
      final tracks = await source(ma).open(item);
      expect(tracks.tracks.single.title, 'Four');
    });

    Map<String, Object?> album(
      String provider,
      String id,
      String name, {
      List<Map<String, Object?>> mappings = const [],
    }) => {
      'media_type': 'album',
      'item_id': id,
      'provider': provider,
      'uri': '$provider://album/$id',
      'name': name,
      'version': '',
      'provider_mappings': mappings,
    };

    test(
      'an artist in the library lists its saved albums, then the rest of its providers',
      () async {
        final ma = _FakeMa()
          ..answers['music/artists/artist_tracks'] = <Object>[]
          ..answers['music/artists/artist_albums'] = (args) => switch (args) {
            {'provider_instance_id_or_domain': 'library'} => [
              album(
                'library',
                '3',
                'Glass Harbor',
                mappings: [
                  {'provider_instance': 'spotify--x', 'item_id': 'sp3'},
                ],
              ),
            ],
            {'provider_instance_id_or_domain': 'spotify--x'} => [
              album('spotify--x', 'sp3', 'Glass Harbor (Deluxe)'),
              album('spotify--x', 'sp4', 'Tidelines'),
              album('spotify--x', 'sp5', 'glass harbor'),
            ],
            _ => throw StateError('unexpected $args'),
          };
        final item = LibraryItem(
          id: 'library://artist/1',
          kind: LibraryKind.artist,
          title: 'Juniper Lane',
          raw: {
            'media_type': 'artist',
            'item_id': '1',
            'provider': 'library',
            'provider_mappings': [
              {'provider_instance': 'spotify--x', 'item_id': 'spa'},
              {
                'provider_instance': 'tidal--y',
                'item_id': 'ta',
                'available': false,
              },
            ],
          },
        );
        final detail = await source(ma).open(item);
        // The Spotify copy of the saved album and the same name again are
        // left out.
        expect(detail.shelves.single.items.map((a) => a.title), [
          'Glass Harbor',
          'Tidelines',
        ]);
        final asked = [
          for (final (command, args) in ma.calls)
            if (command == 'music/artists/artist_albums') args,
        ];
        expect(asked.last, {
          'item_id': 'spa',
          'provider_instance_id_or_domain': 'spotify--x',
        });
        expect(asked, hasLength(2));
      },
    );

    test(
      'an artist in the library keeps its saved albums when a provider fails',
      () async {
        final ma = _FakeMa()
          ..answers['music/artists/artist_tracks'] = <Object>[]
          ..answers['music/artists/get'] = {
            'provider_mappings': [
              {'provider_instance': 'spotify--x', 'item_id': 'spa'},
            ],
          }
          ..answers['music/artists/artist_albums'] = (args) => switch (args) {
            {'provider_instance_id_or_domain': 'library'} => [
              album('library', '3', 'Glass Harbor'),
            ],
            _ => throw StateError('provider down'),
          };
        // A shelf's artist carries no mappings, so they are read first.
        final item = LibraryItem(
          id: 'library://artist/1',
          kind: LibraryKind.artist,
          title: 'Juniper Lane',
          raw: {'media_type': 'artist', 'item_id': '1', 'provider': 'library'},
        );
        final detail = await source(ma).open(item);
        expect(detail.shelves.single.items.map((a) => a.title), [
          'Glass Harbor',
        ]);
        expect(ma.calls.map((c) => c.$1), contains('music/artists/get'));
      },
    );

    test(
      'an artist from a provider lists only that provider\'s albums',
      () async {
        final ma = _FakeMa()
          ..answers['music/artists/artist_tracks'] = <Object>[]
          ..answers['music/artists/artist_albums'] = [
            album('spotify--x', 'sp4', 'Tidelines'),
          ];
        final item = LibraryItem(
          id: 'spotify--x://artist/spa',
          kind: LibraryKind.artist,
          title: 'Juniper Lane',
          raw: {
            'media_type': 'artist',
            'item_id': 'spa',
            'provider': 'spotify--x',
            'provider_mappings': [
              {'provider_instance': 'spotify--x', 'item_id': 'spa'},
            ],
          },
        );
        final detail = await source(ma).open(item);
        expect(detail.shelves.single.items.single.title, 'Tidelines');
        expect(
          ma.calls.where((c) => c.$1 == 'music/artists/artist_albums'),
          hasLength(1),
        );
      },
    );

    test('the Browse root shows each provider with its logo', () async {
      final ma = _FakeMa()
        ..answers['music/browse'] = [
          {
            'media_type': 'folder',
            'name': 'Spotify',
            'path': 'spotify--x://',
            'provider': 'spotify',
            'uri': 'spotify--x://',
          },
          {
            'media_type': 'folder',
            'name': 'Ambient Sounds',
            'path': 'ambient_sounds://',
            'provider': 'ambient_sounds',
            'uri': 'ambient_sounds://',
          },
        ]
        ..answers['providers/manifests'] = [
          {
            'domain': 'spotify',
            'icon_images': ['default', 'monochrome'],
          },
          {
            'domain': 'ambient_sounds',
            'icon_images': ['default', 'dark'],
          },
        ]
        ..answers['providers/icon'] = (args) =>
            'data:image/svg+xml;base64,${args['provider']}-${args['variant']}';
      final s = source(ma);
      final page = await s.browse(null);
      expect(page.items.map((i) => (i.art, i.artDark)), [
        ('data:image/svg+xml;base64,spotify-default', null),
        (
          'data:image/svg+xml;base64,ambient_sounds-default',
          'data:image/svg+xml;base64,ambient_sounds-dark',
        ),
      ]);
      // The logos are asked for once.
      await s.browse(null);
      expect(ma.calls.where((c) => c.$1 == 'providers/icon'), hasLength(3));
      expect(
        ma.calls.where((c) => c.$1 == 'providers/manifests'),
        hasLength(1),
      );
    });

    // Discussion #1935: the same album from a music folder and from
    // Spotify looked the same in a list.
    test('an entry names the providers it comes from', () async {
      Map<String, Object?> album(
        String id,
        String provider, [
        List<String>? mapped,
      ]) => {
        'media_type': 'album',
        'item_id': id,
        'provider': provider,
        'uri': '$provider://album/$id',
        'name': 'Glass Harbor',
        'provider_mappings': ?mapped
            ?.map((d) => {'provider_domain': d, 'provider_instance': '$d--x'})
            .toList(),
      };
      final ma = _FakeMa()
        ..answers['music/albums/library_items'] = [
          // In the library, from a music folder and from Spotify, which
          // has it twice.
          album('1', 'library', ['filesystem_local', 'spotify', 'spotify']),
          // Found on Spotify: its one mapping.
          album('2', 'spotify--x', ['spotify']),
          // No mappings: the instance it was found on.
          album('3', 'tidal--abc'),
          album('4', 'library'),
        ]
        ..answers['music/browse'] = [
          {
            'media_type': 'folder',
            'name': 'Spotify',
            'path': 'spotify--x://',
            'provider': 'spotify--x',
            'uri': 'spotify--x://',
          },
        ];
      final s = source(ma);
      final page = await s.list(
        const LibraryCategory('albums', LibraryKind.album),
      );
      expect(page.items.map((i) => i.providers), [
        ['filesystem_local', 'spotify'],
        ['spotify'],
        ['tidal'],
        isEmpty,
      ]);
      // A provider's folder already shows its logo as its picture.
      expect((await s.browse(null)).items.single.providers, isEmpty);
    });

    test('a provider logo is kept once the server has answered', () async {
      final ma = _FakeMa()
        ..answers['providers/manifests'] = [
          {
            'domain': 'spotify',
            'icon_images': ['default', 'dark'],
          },
        ];
      final s = source(ma);
      // The server does not answer for the logo yet.
      expect(await s.providerLogo('spotify'), (light: null, dark: null));
      expect(s.knownProviderLogo('spotify'), isNull);
      ma.answers['providers/icon'] = (Map<String, Object?> args) =>
          'data:image/svg+xml;base64,${args['variant']}';
      expect(await s.providerLogo('spotify'), (
        light: 'data:image/svg+xml;base64,default',
        dark: 'data:image/svg+xml;base64,dark',
      ));
      expect(s.knownProviderLogo('spotify'), (
        light: 'data:image/svg+xml;base64,default',
        dark: 'data:image/svg+xml;base64,dark',
      ));
      // Asked for once from then on.
      await s.providerLogo('spotify');
      expect(ma.calls.where((c) => c.$1 == 'providers/icon'), hasLength(4));
      // A provider with no logo is known too, as having none.
      expect(await s.providerLogo('builtin'), (light: null, dark: null));
      expect(s.knownProviderLogo('builtin'), (light: null, dark: null));
    });

    test('lists in the order picked, artists only on an album', () async {
      final ma = _FakeMa()
        ..answers['music/artists/library_items'] = <Object>[]
        ..answers['music/playlists/library_items'] = <Object>[];
      final s = source(ma);
      const artists = LibraryCategory('artists', LibraryKind.artist);
      const playlists = LibraryCategory('playlists', LibraryKind.playlist);
      await s.list(playlists);
      await s.list(playlists, sort: LibrarySort.recentlyPlayed);
      await s.list(playlists, sort: LibrarySort.mostPlayed, albumArtists: true);
      await s.list(artists, sort: LibrarySort.nameDesc, albumArtists: true);
      await s.list(artists, sort: LibrarySort.recentlyAdded);
      expect(
        [for (final (_, args) in ma.calls) args['order_by']],
        [
          'sort_name',
          'last_played_desc',
          'play_count_desc',
          'sort_name_desc',
          'timestamp_added_desc',
        ],
      );
      expect(
        [for (final (_, args) in ma.calls) args['album_artists_only']],
        [null, null, null, true, null],
      );
    });

    test('Genres lists under Tracks, the genres with music', () async {
      final ma = _FakeMa()
        ..answers['music/genres/library_items'] = [genre('15', 'Dance')]
        ..answers['music/tracks/library_items'] = <Object>[];
      final s = source(ma);
      expect(
        [for (final c in await s.availableCategories()) c.key],
        [
          'artists',
          'albums',
          'tracks',
          'genres',
          'playlists',
          'radios',
          'podcasts',
          'audiobooks',
        ],
      );
      final page = await s.list(
        const LibraryCategory('genres', LibraryKind.genre),
        offset: 60,
        sort: LibrarySort.nameDesc,
      );
      expect(page.items.single.title, 'Dance');
      expect(page.items.single.kind, LibraryKind.genre);
      expect(ma.calls.last.$2, {
        'limit': 60,
        'offset': 60,
        'order_by': 'sort_name_desc',
        'hide_empty': true,
      });
      await s.list(const LibraryCategory('tracks', LibraryKind.track));
      expect(ma.calls.last.$2.containsKey('hide_empty'), isFalse);
      // The picker keeps to the lists it can open.
      expect(
        MusicLibraryManager.pickerCategories(
          s.categories,
        ).any((c) => c.kind == LibraryKind.genre),
        isFalse,
      );
    });

    test('Genres stays out of a library that has none', () async {
      final ma = _FakeMa()..answers['music/genres/library_items'] = <Object>[];
      final keys = [
        for (final c in await source(ma).availableCategories()) c.key,
      ];
      expect(keys, isNot(contains('genres')));
      expect(keys, containsAll(['tracks', 'playlists']));
    });

    test('Genres stays out until the server answers for it', () async {
      // A server from before genres, or one that is not connected yet.
      final ma = _FakeMa();
      final s = source(ma);
      expect([
        for (final c in await s.availableCategories()) c.key,
      ], isNot(contains('genres')));
      ma.answers['music/genres/library_items'] = [genre('15', 'Dance')];
      expect([
        for (final c in await s.availableCategories()) c.key,
      ], contains('genres'));
      // Asked once more, then remembered.
      await s.availableCategories();
      expect(ma.calls, hasLength(2));
    });

    test('a track tapped in a playlist plays the playlist from it', () async {
      final ma = _FakeMa()..answers['player_queues/play_media'] = null;
      final playlist = LibraryItem(
        id: 'library://playlist/5',
        kind: LibraryKind.playlist,
        title: 'Night Shift',
      );
      final track = LibraryItem(
        id: 'library://track/7',
        kind: LibraryKind.track,
        title: 'Tidelines',
        raw: _track('7', 'Tidelines'),
      );
      final error = await source(
        ma,
      ).play(track, PlayMode.replace, pick: 'ma:living', within: playlist);
      expect(error, isNull);
      final (command, args) = ma.calls.single;
      expect(command, 'player_queues/play_media');
      expect(args['queue_id'], 'living');
      expect(args['media'], 'library://playlist/5');
      expect(args['start_item'], '7');
      expect(args['option'], 'replace');
    });

    group('a playlist', () {
      final playlist = LibraryItem(
        id: 'library://playlist/5',
        kind: LibraryKind.playlist,
        title: 'Night Shift',
        raw: const {'item_id': '5', 'provider': 'library'},
      );
      final track = LibraryItem(
        id: 'library://track/7',
        kind: LibraryKind.track,
        title: 'Tidelines',
        raw: _track('7', 'Tidelines'),
      );
      _FakeMa withTracks() => _FakeMa()
        ..answers['music/playlists/playlist_tracks'] = [
          _track('1', 'Oldest'),
          _track('2', 'Middle'),
          _track('3', 'Newest'),
        ]
        ..answers['player_queues/play_media'] = null;

      test('is listed whole, past the 500 tracks of 2.11', () async {
        final ma = withTracks();
        await source(ma).open(playlist);
        final (command, args) = ma.calls.single;
        expect(command, 'music/playlists/playlist_tracks');
        expect(args, {
          'item_id': '5',
          'provider_instance_id_or_domain': 'library',
          'limit': 0,
        });
      });

      test('lists and plays in its own order by default', () async {
        final ma = withTracks();
        final detail = await source(ma).open(playlist);
        expect(
          [for (final t in detail.tracks) t.title],
          ['Oldest', 'Middle', 'Newest'],
        );
        await source(ma).play(playlist, PlayMode.replace, pick: 'ma:living');
        await source(
          ma,
        ).play(track, PlayMode.replace, pick: 'ma:living', within: playlist);
        for (final (_, args) in ma.calls.skip(1)) {
          expect(args.keys, isNot(contains('sort_field')));
          expect(args.keys, isNot(contains('sort_by')));
        }
      });

      test('lists newest first and plays in that order', () async {
        final ma = withTracks();
        final s = source(ma, newestFirst: true);
        final detail = await s.open(playlist);
        expect(
          [for (final t in detail.tracks) t.title],
          ['Newest', 'Middle', 'Oldest'],
        );
        // 2.10 takes no sort for the list, so the server is not asked.
        expect(ma.calls.single.$2.keys, isNot(contains('sort_field')));

        await s.play(playlist, PlayMode.replace, pick: 'ma:living');
        await s.play(
          track,
          PlayMode.replace,
          pick: 'ma:living',
          within: playlist,
        );
        final plays = [for (final (_, args) in ma.calls.skip(1)) args];
        expect(plays, hasLength(2));
        for (final args in plays) {
          expect(args['media'], 'library://playlist/5');
          expect(args['sort_field'], 'position');
          expect(args['sort_direction'], 'desc');
          expect(args['sort_by'], 'position_desc');
        }
        expect(plays.last['start_item'], '7');
      });

      test('newest first leaves albums and lone tracks alone', () async {
        final ma = _FakeMa()..answers['player_queues/play_media'] = null;
        final s = source(ma, newestFirst: true);
        final album = LibraryItem(
          id: 'library://album/3',
          kind: LibraryKind.album,
          title: 'Glass Harbor',
        );
        await s.play(album, PlayMode.replace, pick: 'ma:living');
        await s.play(track, PlayMode.replace, pick: 'ma:living', within: album);
        await s.play(track, PlayMode.replace, pick: 'ma:living');
        for (final (_, args) in ma.calls) {
          expect(args.keys, isNot(contains('sort_field')));
          expect(args.keys, isNot(contains('sort_by')));
        }
      });
    });

    test('plays on this device through its own queue', () async {
      final ma = _FakeMa()..answers['player_queues/play_media'] = null;
      final item = LibraryItem(
        id: 'library://album/3',
        kind: LibraryKind.album,
        title: 'Glass Harbor',
      );
      expect(await source(ma).play(item, PlayMode.add, pick: ''), isNull);
      expect(ma.calls.single.$2['queue_id'], 'up-own');
      expect(ma.calls.single.$2['option'], 'add');
      expect(
        await source(ma, own: '').play(item, PlayMode.add, pick: ''),
        'no_speaker',
      );
    });

    test('needs a Music Assistant speaker, or this device', () {
      final s = source(_FakeMa());
      expect(s.needsSpeaker(''), isFalse);
      expect(s.needsSpeaker('ma:x'), isFalse);
      expect(s.needsSpeaker('ha:media_player.x'), isTrue);
    });
  });

  group('Home Assistant source', () {
    test('hides the picture and speech sources at the root', () async {
      final sent = <Map<String, Object?>>[];
      final source = HaLibrarySource(
        baseUrl: () => 'https://ha.local',
        request: (command) async {
          sent.add(command);
          if (command['type'] == 'get_states') {
            return [
              {
                'entity_id': 'media_player.kitchen',
                'attributes': {'supported_features': 4194304 | 2097152},
              },
            ];
          }
          return {
            'title': 'Root',
            'children': [
              {
                'title': 'Radio Browser',
                'media_class': 'app',
                'media_content_id': 'media-source://radio_browser',
                'media_content_type': 'app',
                'can_expand': true,
                'thumbnail': '/api/brands/integration/radio_browser/logo.png',
              },
              {
                'title': 'Camera',
                'media_class': 'app',
                'media_content_id': 'media-source://camera',
                'can_expand': true,
              },
            ],
          };
        },
      );
      await expectLater(source.browse(null), throwsA(isA<LibraryError>()));
      await source.follow('ha:media_player.kitchen');
      expect(source.hasSearch, isTrue);
      final page = await source.browse(null);
      expect(page.items.map((i) => i.title), ['Radio Browser']);
      expect(
        page.items.single.art,
        'https://ha.local/api/brands/integration/radio_browser/logo.png',
      );
      expect(page.items.single.kind, LibraryKind.folder);
    });

    test('plays with the queue mode the speaker supports', () async {
      final sent = <Map<String, Object?>>[];
      final source = HaLibrarySource(
        baseUrl: () => '',
        request: (command) async {
          sent.add(command);
          if (command['type'] == 'get_states') {
            return [
              {
                'entity_id': 'media_player.kitchen',
                'attributes': {'supported_features': 2097152},
              },
            ];
          }
          return null;
        },
      );
      await source.follow('ha:media_player.kitchen');
      final item = LibraryItem(
        id: 'media-source://radio_browser/x',
        kind: LibraryKind.radio,
        title: 'Coastline FM',
        raw: const {
          'media_content_id': 'media-source://radio_browser/x',
          'media_content_type': 'audio/mpeg',
        },
      );
      expect(
        await source.play(item, PlayMode.next, pick: 'ha:media_player.kitchen'),
        isNull,
      );
      final call = sent.last;
      expect(call['service'], 'play_media');
      expect((call['service_data'] as Map)['enqueue'], 'next');
      expect(await source.play(item, PlayMode.next, pick: ''), 'no_speaker');
    });

    test(
      'searches Radio Browser and Local Media on a DLNA speaker without SEARCH_MEDIA',
      () async {
        final sent = <Map<String, Object?>>[];
        final source = HaLibrarySource(
          baseUrl: () => 'https://ha.local',
          request: (command) async {
            sent.add(command);
            switch (command['type']) {
              case 'get_states':
                return [
                  {
                    'entity_id': 'media_player.living_room_dlna',
                    // BROWSE_MEDIA | PLAY_MEDIA only, no SEARCH_MEDIA (4194304).
                    'attributes': {'supported_features': 131072 | 16384},
                  },
                ];
              case 'media_player/browse_media':
                return {
                  'title': 'Root',
                  'children': [
                    {
                      'title': 'Radio Browser',
                      'media_class': 'app',
                      'media_content_id': 'media-source://radio_browser',
                      'media_content_type': 'app',
                      'can_expand': true,
                    },
                    {
                      'title': 'Local Media',
                      'media_class': 'app',
                      'media_content_id': 'media-source://media_source',
                      'media_content_type': 'app',
                      'can_expand': true,
                    },
                    {
                      'title': 'DLNA Server',
                      'media_class': 'app',
                      'media_content_id': 'media-source://dlna_dms',
                      'media_content_type': 'app',
                      'can_expand': true,
                    },
                  ],
                };
              case 'media_source/search_media':
                final id = command['media_content_id'];
                if (id == 'media-source://radio_browser') {
                  return {
                    'result': [
                      {
                        'title': 'Radio 91.2',
                        'media_class': 'music',
                        'media_content_id':
                            'media-source://radio_browser/963ccae5',
                        'media_content_type': 'audio/mpeg',
                        'can_play': true,
                        'can_expand': false,
                      },
                    ],
                  };
                }
                if (id == 'media-source://media_source') {
                  return {
                    'result': [
                      {
                        'title': 'Radiohead Live.mp3',
                        'media_class': 'music',
                        'media_content_id':
                            'media-source://media_source/local/radiohead.mp3',
                        'media_content_type': 'audio/mpeg',
                        'can_play': true,
                        'can_expand': false,
                      },
                      {
                        'title': 'Radio Snapshot.jpg',
                        'media_class': 'image',
                        'media_content_id':
                            'media-source://media_source/local/snap.jpg',
                        'media_content_type': 'image/jpeg',
                        'can_play': true,
                        'can_expand': false,
                      },
                    ],
                  };
                }
                throw HaError(
                  'Search is not supported for media with content ID $id',
                  code: 'search_media_failed',
                );
            }
            return null;
          },
        );

        await source.follow('ha:media_player.living_room_dlna');
        expect(source.hasSearch, isTrue);

        // The prefetched root serves the first browse without a second call.
        final browseCallsBefore = sent
            .where((c) => c['type'] == 'media_player/browse_media')
            .length;
        expect(browseCallsBefore, 1);
        final root = await source.browse(null);
        expect(root.items.map((i) => i.title), [
          'Radio Browser',
          'Local Media',
          'DLNA Server',
        ]);
        expect(
          sent.where((c) => c['type'] == 'media_player/browse_media').length,
          1,
        );

        final shelves = await source.search('Radio 91.2');
        expect(shelves.map((s) => s.key), ['tracks', 'radio']);
        final radioShelf = shelves.singleWhere((s) => s.key == 'radio');
        expect(radioShelf.items.single.title, 'Radio 91.2');
        expect(radioShelf.items.single.kind, LibraryKind.radio);
        final trackShelf = shelves.singleWhere((s) => s.key == 'tracks');
        expect(trackShelf.items.map((i) => i.title), ['Radiohead Live.mp3']);

        // Never called media_player.search_media on the DLNA entity.
        expect(sent.any((c) => c['service'] == 'search_media'), isFalse);

        // A second search skips dlna_dms now that it reported unsupported.
        sent.clear();
        await source.search('Radio');
        expect(
          sent
              .where((c) => c['type'] == 'media_source/search_media')
              .map((c) => c['media_content_id']),
          ['media-source://radio_browser', 'media-source://media_source'],
        );
      },
    );

    test(
      'detects an unfolded single media source at root and checks HA version',
      () async {
        expect(HaSocket.supportsMediaSourceSearchVersion('2026.7.3'), isFalse);
        expect(HaSocket.supportsMediaSourceSearchVersion('2026.8.0'), isTrue);
        expect(HaSocket.supportsMediaSourceSearchVersion('2026.12.2'), isTrue);
        expect(HaSocket.supportsMediaSourceSearchVersion('2027.1.0'), isTrue);

        var supported = true;
        final source = HaLibrarySource(
          baseUrl: () => '',
          supportsMediaSourceSearch: () => supported,
          request: (command) async {
            if (command['type'] == 'get_states') return const [];
            if (command['type'] == 'media_player/browse_media') {
              // Cast and Sonos unfold a single media source at root.
              return {
                'title': 'Radio Browser',
                'media_content_id': 'media-source://radio_browser',
                'children': [
                  {
                    'title': 'Popular',
                    'media_class': 'directory',
                    'media_content_id': 'media-source://radio_browser/popular',
                    'can_expand': true,
                  },
                ],
              };
            }
            if (command['type'] == 'media_source/search_media') {
              expect(
                command['media_content_id'],
                'media-source://radio_browser',
              );
              return {
                'result': [
                  {
                    'title': 'Radio 91.2',
                    'media_class': 'music',
                    'media_content_id': 'media-source://radio_browser/abc',
                    'media_content_type': 'audio/mpeg',
                    'can_play': true,
                    'can_expand': false,
                  },
                ],
              };
            }
            return null;
          },
        );

        await source.follow('ha:media_player.cast_speaker');
        expect(source.hasSearch, isTrue);
        final shelves = await source.search('91.2');
        expect(shelves.single.items.single.title, 'Radio 91.2');

        supported = false;
        expect(source.hasSearch, isFalse);
      },
    );

    test(
      'libraryPickerSource awaits Home Assistant speaker search readiness and keeps hidden media sources searchable in the picker',
      () async {
        SharedPreferences.setMockInitialValues({
          'ks.ha.url': 'https://ha.local',
          'ks.ha.token': 'token',
          'ks.sendspin.ma_url': '',
          'ks.sendspin.ma_token': '',
          'ks.library.hidden': '{"ha": ["media-source://radio_browser"]}',
        });
        final c = AppContainer();
        await c.settings.init();
        c.musicLibrary.sourceFactory = (_) => HaLibrarySource(
          baseUrl: () => 'https://ha.local',
          request: (command) async {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            if (command['type'] == 'get_states') {
              return [
                {
                  'entity_id': 'media_player.dlna',
                  'attributes': {'supported_features': 131072},
                },
              ];
            }
            if (command['type'] == 'media_player/browse_media') {
              return {
                'children': [
                  {
                    'title': 'Radio Browser',
                    'media_class': 'app',
                    'media_content_id': 'media-source://radio_browser',
                    'can_expand': true,
                  },
                ],
              };
            }
            if (command['type'] == 'media_source/search_media') {
              return {
                'result': [
                  {
                    'title': 'Radio 91.2',
                    'media_class': 'music',
                    'media_content_id': 'media-source://radio_browser/912',
                    'media_content_type': 'audio/mpeg',
                    'can_play': true,
                    'can_expand': false,
                  },
                ],
              };
            }
            return null;
          },
        );
        await c.musicLibrary.init();

        // The kiosk library hides Radio Browser, so search is off there.
        final libSrc = c.musicLibrary.sourceFor('ha') as HaLibrarySource;
        await libSrc.follow('ha:media_player.dlna');
        expect(libSrc.hasSearch, isFalse);

        // The picker keeps hidden entries pickable and searchable, and
        // libraryPickerSource waits for follow() before reporting search.
        final picker = await c.commands.execute('libraryPickerSource', {
          'source': 'ha',
          'speaker': 'ha:media_player.dlna',
        });
        expect(picker.ok, isTrue);
        expect((picker.data as Map)['search'], isTrue);

        final searched = await c.commands.execute('libraryPickerSearch', {
          'source': 'ha',
          'speaker': 'ha:media_player.dlna',
          'query': 'Radio 91.2',
        });
        expect(searched.ok, isTrue);
        final items = (searched.data as Map)['items'] as List;
        expect(items, hasLength(1));
        expect((items.single as Map)['title'], 'Radio 91.2');
        expect((items.single as Map)['kind'], 'radio');
      },
    );
  });

  group('Show lists and folders', () {
    test('a hidden entry leaves the root of Browse, not a folder', () async {
      final source = HaLibrarySource(
        baseUrl: () => '',
        request: (command) async {
          if (command['type'] == 'get_states') return const [];
          return {
            'children': [
              for (final id in ['radio_browser', 'media_source', 'spotify'])
                {
                  'title': id,
                  'media_class': 'app',
                  'media_content_id': 'media-source://$id',
                  'can_expand': true,
                },
            ],
          };
        },
      )..hidden = () => {'media-source://radio_browser'};
      await source.follow('ha:media_player.kitchen');
      expect((await source.browse(null)).items.map((i) => i.title), [
        'media_source',
        'spotify',
      ]);
      expect((await source.browseFolder(null)).items, hasLength(3));
      final folder = LibraryItem(
        id: 'media-source://x',
        kind: LibraryKind.folder,
        title: 'x',
        raw: const {'media_content_id': 'media-source://x'},
      );
      expect((await source.browse(folder)).items, hasLength(3));
    });

    test(
      'the library leaves out hidden lists, the picker keeps them',
      () async {
        SharedPreferences.setMockInitialValues({
          'ks.ha.url': '',
          'ks.ha.token': '',
          'ks.sendspin.ma_url': 'ma.local:8095',
          'ks.sendspin.ma_token': 'token',
          'ks.library.hidden': '{"ma": ["category:tracks"], "sonos": ["x"]}',
        });
        final c = AppContainer();
        await c.settings.init();
        const album = LibraryItem(
          id: 'library://album/1',
          kind: LibraryKind.album,
          title: 'Punisher',
        );
        c.musicLibrary.sourceFactory = (_) => _FakeSource(album);
        await c.musicLibrary.init();
        final src = c.musicLibrary.sourceFor('ma')!;
        expect((await src.availableCategories()).map((c) => c.key), [
          'albums',
          'artists',
        ]);
        expect(src.shownCategories.map((c) => c.key), ['albums', 'artists']);

        final picker = await c.commands.execute('libraryPickerSource', {
          'source': 'ma',
        });
        final cats = (picker.data as Map)['categories'] as List;
        expect(cats.map((c) => (c as Map)['key']), contains('tracks'));

        final listed = await c.commands.execute('libraryHideable', {});
        final sources = (listed.data as Map)['sources'] as List;
        expect((sources.single as Map)['categories'], [
          'albums',
          'tracks',
          'artists',
        ]);

        // Showing it again keeps what another source hides.
        await c.musicLibrary.setHidden({
          ...c.musicLibrary.hidden,
          'ma': const <String>[],
        });
        expect(c.settings.get(defs.libraryHidden), '{"sonos":["x"]}');
        expect(src.shownCategories, hasLength(3));
      },
    );

    test('reads only what it understands', () {
      expect(decodeLibraryHidden('nope'), isEmpty);
      expect(decodeLibraryHidden('{"ha": "x", "ma": [1, "a", ""]}'), {
        'ma': {'a'},
      });
      expect(validateLibraryHidden('{"ha": ["a"]}'), isNull);
      expect(validateLibraryHidden('["a"]'), isNotNull);
      expect(
        encodeLibraryHidden({
          'sonos': ['b', 'a'],
          'ha': const [],
        }),
        '{"sonos":["a","b"]}',
      );
    });
  });

  group('Sonos source', () {
    test('reads favorites, their kind from the metadata they carry', () {
      const didl =
          '<DIDL-Lite><item id="FV:2/7" parentID="FV:2" restricted="false">'
          '<dc:title>Hit List</dc:title>'
          '<upnp:class>object.itemobject.item.sonos-favorite</upnp:class>'
          '<res protocolInfo="x-sonosapi-radio:*:*:*">'
          'x-sonosapi-radio:sonos%3a2997?sid=303&amp;flags=0</res>'
          '<upnp:albumArtURI>/getaa?s=1</upnp:albumArtURI>'
          '<r:type>instantPlay</r:type><r:description>Sonos Radio</r:description>'
          '<r:resMD>&lt;DIDL-Lite&gt;&lt;item&gt;&lt;upnp:class&gt;'
          'object.item.audioItem.audioBroadcast&lt;/upnp:class&gt;'
          '&lt;/item&gt;&lt;/DIDL-Lite&gt;</r:resMD></item>'
          '<item id="FV:2/1" parentID="FV:2" restricted="false">'
          '<dc:title>Discover</dc:title><res></res><r:type>shortcut</r:type>'
          '</item></DIDL-Lite>';
      final items = SonosLibrarySource.parseEntries(
        didl,
        baseUrl: 'http://10.0.0.2:1400',
      );
      expect(items, hasLength(2));
      final hit = items.first;
      expect(hit.kind, LibraryKind.radio);
      expect(hit.subtitle, 'Sonos Radio');
      expect(hit.art, 'http://10.0.0.2:1400/getaa?s=1');
      expect(hit.playable, isTrue);
      expect(hit.expandable, isFalse);
      expect(
        (hit.raw! as Map)['uri'],
        'x-sonosapi-radio:sonos%3a2997?sid=303&flags=0',
      );
      expect(
        SonosLibrarySource.isStream((hit.raw! as Map)['uri'] as String),
        isTrue,
      );
      // A shortcut has nothing to play.
      expect(items.last.playable, isFalse);
    });
  });

  group('music by voice', () {
    LibraryItem item(String title, LibraryKind kind, [String by = '']) =>
        LibraryItem(id: title, kind: kind, title: title, subtitle: by);

    test('an exact title wins, an artist over a track of that name', () {
      final best = MusicRequests.bestMatch([
        LibraryShelf(
          key: 'tracks',
          items: [
            item('Punisher', LibraryKind.track, 'Phoebe Bridgers'),
            item('Punisher (Live)', LibraryKind.track, 'Phoebe Bridgers'),
          ],
        ),
        LibraryShelf(
          key: 'albums',
          items: [item('Punisher', LibraryKind.album, 'Phoebe Bridgers')],
        ),
      ], query: 'punisher')!;
      expect(best.item.kind, LibraryKind.album);
      expect(best.others.single.kind, LibraryKind.track);
    });

    test('with an artist named, other bands of that name stay out', () {
      final best = MusicRequests.bestMatch(
        [
          LibraryShelf(
            key: 'artists',
            items: [
              item('Punisher', LibraryKind.artist),
              item('Punisher', LibraryKind.artist),
            ],
          ),
          LibraryShelf(
            key: 'albums',
            items: [item('Punisher', LibraryKind.album, 'Phoebe Bridgers')],
          ),
          LibraryShelf(
            key: 'tracks',
            items: [item('Punisher', LibraryKind.track, 'Phoebe Bridgers')],
          ),
        ],
        query: 'Punisher',
        artist: 'Phoebe Bridgers',
      )!;
      expect(best.item.kind, LibraryKind.album);
      expect(best.others.map((o) => o.kind), [LibraryKind.track]);
    });

    test('a track in the library wins over a stranger of that name', () {
      final best = MusicRequests.bestMatch([
        LibraryShelf(key: 'artists', items: [item('Sola', LibraryKind.artist)]),
        LibraryShelf(
          key: 'tracks',
          items: [
            LibraryItem(
              id: 'library://track/9',
              kind: LibraryKind.track,
              title: 'Sola',
              subtitle: 'Hillkidd',
              inLibrary: true,
            ),
          ],
        ),
      ], query: 'Sola')!;
      expect(best.item.kind, LibraryKind.track);
      expect(best.item.inLibrary, isTrue);
    });

    test('a name heard as one word finds it written as two', () {
      final best = MusicRequests.bestMatch([
        LibraryShelf(
          key: 'artists',
          items: [item('Nightshift', LibraryKind.artist)],
        ),
        LibraryShelf(
          key: 'tracks',
          items: [
            LibraryItem(
              id: 'library://track/3',
              kind: LibraryKind.track,
              title: 'Night Shift',
              subtitle: 'Lucy Dacus',
              inLibrary: true,
            ),
          ],
        ),
      ], query: 'Nightshift')!;
      expect(best.item.title, 'Night Shift');
    });

    test('the kind and the artist narrow it down', () {
      final shelves = [
        LibraryShelf(
          key: 'tracks',
          items: [
            item('Blouse', LibraryKind.track, 'Someone Else'),
            item('Blouse', LibraryKind.track, 'Clairo'),
          ],
        ),
        LibraryShelf(
          key: 'albums',
          items: [item('Blouse', LibraryKind.album, 'Clairo')],
        ),
      ];
      final track = MusicRequests.bestMatch(
        shelves,
        query: 'Blouse',
        kind: 'track',
        artist: 'clairo',
      )!;
      expect(track.item.kind, LibraryKind.track);
      expect(track.item.subtitle, 'Clairo');
      expect(
        MusicRequests.bestMatch(shelves, query: 'x', kind: 'radio'),
        isNull,
      );
    });

    test('a genre with no title match takes the first track', () {
      final best = MusicRequests.bestMatch([
        LibraryShelf(
          key: 'playlists',
          items: [item('Chill Mix', LibraryKind.playlist)],
        ),
        LibraryShelf(
          key: 'tracks',
          items: [item('Lanterns', LibraryKind.track)],
        ),
      ], query: 'jazz')!;
      expect(best.item.title, 'Lanterns');
    });

    test('play lands on the speaker this kiosk follows', () async {
      SharedPreferences.setMockInitialValues({
        'ks.ha.url': '',
        'ks.ha.token': '',
        'ks.sendspin.ma_url': 'ma.local:8095',
        'ks.sendspin.ma_token': 'token',
        'ks.sendspin.client_id': 'tablet',
        'ks.sendspin.player_source': 'ma',
        'ks.sendspin.player': 'ma:kitchen',
        'ks.sendspin.player_name': 'Kitchen',
      });
      final c = AppContainer();
      await c.settings.init();
      final source = _VoiceSource();
      c.musicLibrary.sourceFactory = (_) => source;
      await c.musicLibrary.init();
      final r = await c.musicLibrary.requests.handle({
        'action': 'play',
        'query': 'Punisher',
        'artist': 'Phoebe Bridgers',
        'mode': 'next',
      });
      expect(r['ok'], isTrue, reason: '$r');
      expect(r['result'], 'playing_next');
      expect(r['title'], 'Punisher');
      expect(r['speaker'], 'Kitchen');
      expect(source.played.single, ('Punisher', PlayMode.next, 'ma:kitchen'));
      final none = await c.musicLibrary.requests.handle({
        'action': 'play',
        'query': 'Nothing like it',
        'kind': 'radio',
      });
      expect(none['ok'], isFalse);
      expect(none['error'], 'nothing_found');
      // Both requests count for usage analytics, the Play next that went
      // through as a queue add.
      final counts = UsageCounters.read(c.settings);
      expect(counts['library_voice_requests'], 2);
      expect(counts['library_queue_adds'], 1);
    });
  });

  test('a genre gets an icon from its name, a note when nothing fits', () {
    expect(genreIcon('Hip-Hop'), Icons.mic_rounded);
    expect(genreIcon('Classical'), Icons.piano_rounded);
    expect(genreIcon('Composer'), Icons.piano_rounded);
    expect(genreIcon('Dance'), Icons.celebration_rounded);
    expect(genreIcon('Synthpop'), Icons.graphic_eq_rounded);
    expect(genreIcon('Indie Rock'), Icons.bolt_rounded);
    expect(genreIcon('Folk'), Icons.mic_external_on_rounded);
    expect(genreIcon('Acoustic'), Icons.waves_rounded);
    expect(genreIcon('Country'), Icons.music_note_rounded);
    expect(genreIcon('K-Pop'), Icons.auto_awesome_rounded);
    expect(genreIcon('Unknown'), Icons.music_note_rounded);
  });

  test('a translated genre gets its icon from the English sort name', () {
    LibraryItem genre(String title, [Object? raw]) => LibraryItem(
      id: 'library://genre/1',
      kind: LibraryKind.genre,
      title: title,
      raw: raw,
    );
    expect(
      genreIconFor(genre('Elektronisch', const {'sort_name': 'electronic'})),
      Icons.graphic_eq_rounded,
    );
    expect(genreIconFor(genre('Electronic')), Icons.graphic_eq_rounded);
    expect(
      genreIconFor(genre('Hip-Hop', const {'sort_name': ''})),
      Icons.mic_rounded,
    );
  });

  group('the overlay', () {
    final album = LibraryItem(
      id: 'library://album/1',
      kind: LibraryKind.album,
      title: 'Glass Harbor',
      subtitle: 'Juniper Lane',
      expandable: true,
      raw: const {'year': 2024},
    );

    Future<AppContainer> container({
      LibrarySource? source,
      int textScale = 100,
      bool ha = false,
    }) async {
      SharedPreferences.setMockInitialValues({
        'ks.library.text_scale': textScale,
        'ks.ha.url': ha ? 'http://ha.local:8123' : '',
        'ks.ha.token': ha ? 'token' : '',
        'ks.sendspin.ma_url': 'ma.local:8095',
        'ks.sendspin.ma_token': 'token',
        'ks.sendspin.client_id': 'tablet',
        // Now Playing on, so the player bar draws its every button.
        'ks.sendspin.fullscreen': true,
      });
      final c = AppContainer();
      await c.settings.init();
      c.musicLibrary.sourceFactory = (_) => source ?? _FakeSource(album);
      // No test reaches a real Music Assistant.
      c.sendspin.apiFactory = ({required baseUrl, required token}) =>
          _QueueApi();
      await c.musicLibrary.init();
      return c;
    }

    for (final (name, size) in [
      ('a tablet', const Size(1280, 800)),
      ('a tablet in portrait', const Size(753, 1205)),
      ('an Echo Show 5', const Size(960, 480)),
      ('an Echo Show 5 at 1.22x', const Size(788, 394)),
      ('a phone', const Size(390, 844)),
    ]) {
      testWidgets('Discover and an album draw on $name', (tester) async {
        final c = await container();
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        c.musicLibrary.visible.value = true;
        // A track playing, so the player bar draws every control.
        c.sendspin.nowPlaying.value = {
          'title': 'A long track title that goes on for a while',
          'artist': 'Juniper Lane',
          'playing': true,
          'durationMs': 200000,
          'positionMs': 60000,
          'receivedAt': DateTime.now().millisecondsSinceEpoch,
          'shuffle': false,
          'repeat': 'off',
          'supportedCommands': const <String>[],
        };
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(children: [MusicLibraryOverlay(container: c)]),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        expect(find.text('Glass Harbor'), findsWidgets);
        // The close button ends the header, on the Echo Show 5 too.
        double closeEnd() => tester.getTopRight(find.byTooltip('Close')).dx;
        expect(closeEnd(), greaterThan(size.width - 40));
        // A shelf that mixes kinds says what each entry is.
        expect(find.text('Track · Juniper Lane'), findsOneWidget);
        expect(find.text('Album · Juniper Lane'), findsOneWidget);
        // Below the fold on a short screen, so not built there.
        if (size.height >= 600) {
          expect(find.text('Browse by genre'), findsOneWidget);
          // A long word shrinks to fit its tile instead of breaking.
          double fontSize(String text) =>
              tester.widget<Text>(find.text(text).first).style!.fontSize!;
          expect(fontSize('Elektronisch'), lessThan(fontSize('Folk')));
        }
        await tester.tap(find.text('Glass Harbor').first);
        await tester.pump(const Duration(milliseconds: 100));
        // The album loads after the frame that asked for it.
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull, reason: 'album on $name');
        expect(find.text('Track 1'), findsOneWidget);
        expect(closeEnd(), greaterThan(size.width - 40), reason: 'album');
        // Back steps out of the album before it closes the library.
        expect(c.musicLibrary.backHandler?.call(), isTrue);
        await tester.pump(const Duration(milliseconds: 100));
        expect(c.musicLibrary.backHandler?.call(), isFalse);
        c.musicLibrary.visible.value = false;
        c.sendspin.nowPlaying.value = null;
        await tester.pump();
      });
    }

    for (final (name, size) in [
      ('a tablet', const Size(1280, 800)),
      ('an Echo Show 5', const Size(960, 480)),
      ('a phone', const Size(390, 844)),
    ]) {
      testWidgets('the keyboard hides the player bar on $name', (tester) async {
        final c = await container();
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        c.musicLibrary.visible.value = true;
        // Hosted in a Scaffold like the kiosk screen, which shrinks its
        // body above the keyboard and takes the inset out of its
        // MediaQuery.
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(children: [MusicLibraryOverlay(container: c)]),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byTooltip('Show queue'), findsOneWidget);
        // The Echo Show 5's keyboard takes the bottom 62% of the screen.
        tester.view.viewInsets = FakeViewPadding(bottom: size.height * 0.62);
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        expect(find.byTooltip('Show queue'), findsNothing);
        tester.view.resetViewInsets();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byTooltip('Show queue'), findsOneWidget);
        c.musicLibrary.visible.value = false;
        await tester.pump();
      });
    }

    for (final (name, size) in [
      ('a tablet', const Size(1280, 800)),
      ('a phone', const Size(390, 844)),
    ]) {
      testWidgets('a list sorts and keeps its order on $name', (tester) async {
        final source = _FakeSource(album);
        final c = await container(source: source);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        c.musicLibrary.visible.value = true;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(children: [MusicLibraryOverlay(container: c)]),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byTooltip('Sort'), findsNothing);
        if (size.width < 600) {
          await tester.tap(find.text('Library'));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.text('Artists').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Artists').first);
        await tester.pumpAndSettle();
        expect(source.listed.last, ('artists', LibrarySort.name, false));

        await tester.tap(find.byTooltip('Sort'));
        await tester.pumpAndSettle();
        expect(find.text('Album artists only'), findsOneWidget);
        await tester.tap(find.text('Recently played'));
        await tester.pumpAndSettle();
        expect(source.listed.last, (
          'artists',
          LibrarySort.recentlyPlayed,
          false,
        ));

        await tester.tap(find.byTooltip('Sort'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Album artists only'));
        await tester.pumpAndSettle();
        expect(source.listed.last, (
          'artists',
          LibrarySort.recentlyPlayed,
          true,
        ));
        expect(tester.takeException(), isNull);

        // Albums keeps its own order and has no album artist filter.
        await tester.ensureVisible(find.text('Albums').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Albums').first);
        await tester.pumpAndSettle();
        expect(source.listed.last, ('albums', LibrarySort.name, false));
        await tester.tap(find.byTooltip('Sort'));
        await tester.pumpAndSettle();
        expect(find.text('Album artists only'), findsNothing);
        await tester.tap(find.text('Z to A'));
        await tester.pumpAndSettle();
        expect(source.listed.last, ('albums', LibrarySort.nameDesc, false));
        expect(
          c.musicLibrary.sortFor(
            source,
            const LibraryCategory('artists', LibraryKind.artist),
          ),
          LibrarySort.recentlyPlayed,
        );
        c.musicLibrary.visible.value = false;
        await tester.pump();
      });
    }

    for (final (name, size) in [
      ('a tablet', const Size(1280, 800)),
      ('an Echo Show 5', const Size(960, 480)),
      ('a phone', const Size(390, 844)),
    ]) {
      testWidgets('Genres lists the genres and opens one on $name', (
        tester,
      ) async {
        final source = _GenreSource(album);
        final c = await container(source: source);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        c.musicLibrary.visible.value = true;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(children: [MusicLibraryOverlay(container: c)]),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (size.width >= 1000 && size.height >= 600) {
          // Discover's own grid keeps its name beside the list's.
          expect(find.text('Browse by genre'), findsOneWidget);
        } else {
          // The lists are chips under the Library tab.
          await tester.tap(find.text('Library'));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.text('Genres').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Genres').first);
        await tester.pumpAndSettle();
        expect(source.listed.last, ('genres', LibrarySort.name, false));
        expect(find.text('Browse by genre'), findsNothing);
        expect(find.byTooltip('Sort'), findsOneWidget);
        expect(find.byIcon(Icons.nightlife_rounded), findsOneWidget);
        // A hold offers to play the genre or queue it.
        await tester.longPress(find.text('Jazz'));
        await tester.pumpAndSettle();
        expect(find.text('Play now'), findsOneWidget);
        expect(find.text('Add to queue'), findsOneWidget);
        await tester.tapAt(const Offset(4, 4));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Jazz'));
        await tester.pumpAndSettle();
        expect(source.opened.single.kind, LibraryKind.genre);
        expect(tester.takeException(), isNull, reason: 'Genres on $name');
        c.musicLibrary.visible.value = false;
        await tester.pump();
      });
    }

    for (final (name, size) in [
      ('a tablet', const Size(1280, 800)),
      ('a tablet in portrait', const Size(753, 1205)),
      ('an Echo Show 5', const Size(960, 480)),
      ('a phone', const Size(390, 844)),
    ]) {
      for (final scale in [50, 200]) {
        testWidgets('text at $scale% fits on $name', (tester) async {
          final c = await container(textScale: scale);
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);
          c.musicLibrary.visible.value = true;
          c.sendspin.nowPlaying.value = {
            'title': 'A long track title that goes on for a while',
            'artist': 'Juniper Lane',
            'playing': true,
            'durationMs': 200000,
            'positionMs': 60000,
            'receivedAt': DateTime.now().millisecondsSinceEpoch,
            'shuffle': false,
            'repeat': 'off',
            'supportedCommands': const <String>[],
          };
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Stack(children: [MusicLibraryOverlay(container: c)]),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 200));
          expect(tester.takeException(), isNull, reason: 'Discover');
          // The Albums grid.
          c.musicLibrary.opening = (query: null, category: 'albums');
          c.musicLibrary.reopened.value++;
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pump(const Duration(milliseconds: 200));
          expect(tester.takeException(), isNull, reason: 'Albums');
          expect(find.text('Glass Harbor'), findsWidgets);
          // An album.
          await tester.tap(find.text('Glass Harbor').first);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pump(const Duration(milliseconds: 200));
          expect(tester.takeException(), isNull, reason: 'the album');
          // The Speakers sheet, a route of its own.
          c.musicLibrary.backHandler?.call();
          await tester.pumpAndSettle();
          await tester.tap(find.bySemanticsLabel(RegExp(r'^Speakers: ')).first);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'Speakers');
          await tester.tapAt(const Offset(4, 4));
          await tester.pumpAndSettle();
          // The sort menu.
          await tester.tap(find.byTooltip('Sort'));
          await tester.pumpAndSettle();
          expect(find.text('Most played'), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'the sort menu');
          await tester.tapAt(const Offset(4, 4));
          await tester.pumpAndSettle();
          // The queue.
          await tester.tap(find.byTooltip('Show queue').first);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'the queue');
          c.musicLibrary.visible.value = false;
          c.sendspin.nowPlaying.value = null;
          await tester.pump(const Duration(seconds: 1));
        });
      }
    }

    testWidgets('a play shows what it starts until the player reports it', (
      tester,
    ) async {
      final c = await container();
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      c.musicLibrary.visible.value = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(children: [MusicLibraryOverlay(container: c)]),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      c.musicLibrary.pick.value = 'ma:living';
      // Queuing changes nothing that plays: no wait.
      await c.musicLibrary.play(album, PlayMode.add);
      expect(c.musicLibrary.starting.value, isNull);
      await c.musicLibrary.play(album, PlayMode.replace);
      expect(c.musicLibrary.starting.value, album);
      await tester.pump();
      // The bar names it at once, and the cover spins.
      expect(find.text('Loading…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      // The player's report ends the wait.
      c.sendspin.nowPlaying.value = {
        'title': 'Glass Harbor',
        'artist': 'Juniper Lane',
        'playing': true,
      };
      expect(c.musicLibrary.starting.value, isNull);
      await tester.pump();
      expect(find.text('Loading…'), findsNothing);
      // A player that never reports lets go after a while.
      await c.musicLibrary.play(album, PlayMode.now);
      expect(c.musicLibrary.starting.value, album);
      // Two plays by their source, one queue add, for usage analytics.
      final counts = UsageCounters.read(c.settings);
      expect(counts['library_queue_adds'], 1);
      expect(
        counts.entries
            .where((e) => e.key.startsWith('library_plays_'))
            .map((e) => e.value),
        [2],
      );
      await tester.pump(const Duration(seconds: 16));
      expect(c.musicLibrary.starting.value, isNull);
      c.musicLibrary.visible.value = false;
      c.sendspin.nowPlaying.value = null;
      await tester.pump(const Duration(seconds: 7));
    });

    // Each layout draws the source its own way: a box over the side
    // navigation, a button atop the rail and a pill in the header.
    for (final (name, size, picker) in [
      ('a tablet', const Size(1280, 800), find.text('Source')),
      ('an Echo Show 5', const Size(960, 480), find.byTooltip('Source')),
      ('a phone', const Size(390, 844), find.text('Music Assistant')),
    ]) {
      testWidgets('Show source selection hides the picker on $name', (
        tester,
      ) async {
        final c = await container(ha: true);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        c.musicLibrary.visible.value = true;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(children: [MusicLibraryOverlay(container: c)]),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(picker.first);
        await tester.pumpAndSettle();
        expect(find.byType(SimpleDialog), findsOneWidget);
        await tester.tap(find.text('Home Assistant').last);
        await tester.pumpAndSettle();
        expect(c.settings.get(defs.librarySource), 'ha');
        // Turned off while the library is open, as from the remote admin.
        await c.settings.set(defs.librarySourcePicker, false);
        await tester.pumpAndSettle();
        expect(find.text('Source'), findsNothing);
        expect(find.byTooltip('Source'), findsNothing);
        expect(find.text('Home Assistant'), findsNothing);
        c.musicLibrary.visible.value = false;
        await tester.pump();
      });
    }

    // The speaker pill sits in the header on a tablet and an Echo Show 5
    // and in the row under it on a phone.
    for (final (name, size) in [
      ('a tablet', const Size(1280, 800)),
      ('an Echo Show 5', const Size(960, 480)),
      ('a phone', const Size(390, 844)),
    ]) {
      testWidgets('Show speaker selection pill hides the pill on $name', (
        tester,
      ) async {
        final c = await container(ha: true);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        c.musicLibrary.visible.value = true;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(children: [MusicLibraryOverlay(container: c)]),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.speaker_outlined), findsOneWidget);
        // Turned off while the library is open, as from the remote admin.
        await c.settings.set(defs.librarySpeakerPill, false);
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.speaker_outlined), findsNothing);
        // With the source picker off too the phone drops the empty row.
        await c.settings.set(defs.librarySourcePicker, false);
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.speaker_outlined), findsNothing);
        expect(tester.takeException(), isNull);
        c.musicLibrary.visible.value = false;
        await tester.pump();
      });
    }

    // A tablet's player bar has the slider, an Echo Show 5's the button
    // that opens the Speakers sheet.
    for (final (name, size, sliders) in [
      ('a tablet', const Size(1280, 800), 1),
      ('an Echo Show 5', const Size(960, 480), 0),
    ]) {
      testWidgets('Show volume control hides the player bar volume on $name', (
        tester,
      ) async {
        final c = await container(ha: true);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        c.musicLibrary.visible.value = true;
        // No length: the seek bar is a slider too.
        c.sendspin.nowPlaying.value = {
          'title': 'Track A',
          'artist': 'Juniper Lane',
          'playing': false,
        };
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(children: [MusicLibraryOverlay(container: c)]),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        final button = find.byIcon(Icons.volume_up_rounded);
        final open = find.byIcon(Icons.open_in_full_rounded);
        final before = tester.widgetList(find.byType(Slider)).length;
        expect(button, findsOneWidget);
        expect(open, findsOneWidget);
        // Turned off while the library is open, as from the remote admin.
        await c.settings.set(defs.libraryVolume, false);
        await tester.pump(const Duration(milliseconds: 300));
        expect(button, findsNothing);
        expect(tester.widgetList(find.byType(Slider)).length, before - sliders);
        expect(open, findsOneWidget);
        // Now Playing has its own switch.
        expect(c.settings.get(defs.sendspinFullscreenVolume), isTrue);
        expect(tester.takeException(), isNull);
        c.musicLibrary.visible.value = false;
        c.sendspin.nowPlaying.value = null;
        await tester.pump(const Duration(seconds: 1));
      });
    }

    testWidgets('each grid density step changes the tile size', (tester) async {
      final source = _FakeSource(album);
      final c = await container(source: source);
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      c.musicLibrary.visible.value = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(children: [MusicLibraryOverlay(container: c)]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Albums').first);
      await tester.pumpAndSettle();
      // Changed while the list is open, as from the remote admin.
      Future<double> tile(String density) async {
        await c.settings.set(defs.libraryGridDensity, density);
        await tester.pumpAndSettle();
        return tester.getSize(find.byType(LibraryArt).first).width;
      }

      final standard = await tile('standard');
      final compact = await tile('compact');
      final comfortable = await tile('comfortable');
      expect(compact, lessThan(standard));
      expect(comfortable, greaterThan(standard));
      c.musicLibrary.visible.value = false;
      await tester.pump();
    });

    // Discussion #1935.
    testWidgets('Provider icons draws each provider on tiles and rows', (
      tester,
    ) async {
      final mapped = LibraryItem(
        id: 'library://album/2',
        kind: LibraryKind.album,
        title: 'Glass Harbor',
        subtitle: 'Juniper Lane',
        expandable: true,
        providers: const ['filesystem_local', 'spotify', 'nologo'],
      );
      final source = _FakeSource(mapped)
        ..logos['filesystem_local'] = (light: _logo('#111'), dark: null)
        ..logos['spotify'] = (light: _logo('#1db954'), dark: _logo('#fff'));
      final c = await container(source: source);
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      c.musicLibrary.visible.value = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(children: [MusicLibraryOverlay(container: c)]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Albums').first);
      await tester.pumpAndSettle();
      // Off by default: the library looks as it did.
      expect(find.byType(LibraryProviders), findsNothing);
      await c.settings.set(defs.libraryProviderIcons, true);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      final marks = find.byType(LibraryProviders);
      expect(marks, findsOneWidget);
      // The two providers with a logo, inside the cover's corner.
      expect(
        find.descendant(of: marks, matching: find.byType(SvgPicture)),
        findsNWidgets(2),
      );
      final cover = tester.getRect(find.byType(LibraryArt).first);
      final plate = tester.getRect(marks);
      expect(cover.contains(plate.topLeft), isTrue);
      expect(cover.contains(plate.bottomRight), isTrue);
      expect(tester.takeException(), isNull);
      // As rows they sit at the end of the row, and a list scrolled back
      // to draws them in its first frame.
      await c.settings.set(defs.libraryListView, true);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(LibraryProviders),
          matching: find.byType(SvgPicture),
        ),
        findsNWidgets(2),
      );
      expect(
        tester.getRect(find.byType(LibraryProviders)).left,
        greaterThan(tester.getRect(find.text('Glass Harbor')).right),
      );
      expect(tester.takeException(), isNull);
      c.musicLibrary.visible.value = false;
      await tester.pump();
    });

    for (final (name, size) in [
      ('a tablet', const Size(1280, 800)),
      ('an Echo Show 5', const Size(960, 480)),
      ('a phone', const Size(390, 844)),
    ]) {
      testWidgets('List view lists the library as rows on $name', (
        tester,
      ) async {
        final source = _FakeSource(album)..pages = 2;
        final c = await container(source: source);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        c.musicLibrary.visible.value = true;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(children: [MusicLibraryOverlay(container: c)]),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // The sidebar on a tablet, the Library tab elsewhere, which opens
        // on the first list.
        await tester.tap(
          size.width >= 1000 ? find.text('Albums').first : find.text('Library'),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        // Tiles by default.
        final tile = tester.getSize(find.byType(LibraryArt).first).width;
        expect(tile, greaterThan(100));
        // Changed while the list is open, as from the remote admin.
        await c.settings.set(defs.libraryListView, true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(
          tester.getSize(find.byType(LibraryArt).first).width,
          lessThan(50),
        );
        expect(tester.takeException(), isNull);
        // The next page is still asked for at the end of the list, with a
        // spinner under the rows until it lands.
        final spinner = find.descendant(
          of: find.byType(ListView),
          matching: find.byType(CircularProgressIndicator),
        );
        expect(spinner, findsOneWidget);
        expect(source.listed, hasLength(1));
        await tester.drag(
          find.text('Glass Harbor').first,
          const Offset(0, -40),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(source.listed, hasLength(2));
        expect(spinner, findsNothing);
        // A row opens its album as a tile does.
        await tester.tap(find.text('Glass Harbor').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Track 1'), findsOneWidget);
        c.musicLibrary.visible.value = false;
        await tester.pump();
      });
    }

    // Issue #1710: a tablet takes the rail by choice, or on its own in
    // portrait. The sidebar's LIBRARY heading tells the two apart.
    for (final (name, size, navigation, rail) in [
      ('landscape, Automatic', const Size(1280, 800), 'auto', false),
      ('portrait, Automatic', const Size(640, 1024), 'auto', true),
      ('portrait, Sidebar', const Size(640, 1024), 'sidebar', false),
      ('landscape, Rail', const Size(1280, 800), 'rail', true),
    ]) {
      testWidgets('a tablet in $name lists the places on the '
          '${rail ? 'rail' : 'sidebar'}', (tester) async {
        final source = _FakeSource(album);
        final c = await container(source: source);
        await c.settings.set(defs.libraryNavigation, navigation);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        c.musicLibrary.visible.value = true;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(children: [MusicLibraryOverlay(container: c)]),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('LIBRARY'), rail ? findsNothing : findsOneWidget);
        if (rail) {
          // The rail's Library tab opens the first list with the category
          // chips and the tablet's tiles.
          await tester.tap(find.text('Library'));
          await tester.pumpAndSettle();
          expect(find.text('Albums'), findsOneWidget);
          expect(find.text('Artists'), findsOneWidget);
          expect(find.byType(LibraryArt), findsWidgets);
          // Switched while open, as from the remote admin.
          await c.settings.set(defs.libraryNavigation, 'sidebar');
          await tester.pumpAndSettle();
          expect(find.text('LIBRARY'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        c.musicLibrary.visible.value = false;
        await tester.pump();
      });
    }

    for (final (name, close) in [
      (
        'a screensaver starts',
        (AppContainer c) {
          c.screensaver.activeView.value = 'clock';
        },
      ),
      (
        'the library closes',
        (AppContainer c) {
          c.musicLibrary.visible.value = false;
        },
      ),
    ]) {
      testWidgets('the Speakers sheet goes when $name', (tester) async {
        final c = await container();
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        c.musicLibrary.visible.value = true;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(children: [MusicLibraryOverlay(container: c)]),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.bySemanticsLabel(RegExp(r'^Speakers: ')));
        await tester.pumpAndSettle();
        expect(find.text('Speakers'), findsOneWidget);
        close(c);
        await tester.pumpAndSettle();
        expect(find.text('Speakers'), findsNothing);
        c.screensaver.activeView.value = null;
        c.musicLibrary.visible.value = false;
        await tester.pump();
      });
    }

    for (final (name, size) in [
      ('a tablet', const Size(1280, 800)),
      ('a phone', const Size(390, 844)),
    ]) {
      testWidgets('the queue opens, reorders and removes on $name', (
        tester,
      ) async {
        final c = await container();
        final api = _QueueApi();
        c.sendspin.apiFactory = ({required baseUrl, required token}) => api;
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        c.musicLibrary.visible.value = true;
        c.sendspin.nowPlaying.value = {
          'title': 'Track A',
          'artist': 'Juniper Lane',
          'playing': false,
          'durationMs': 200000,
          'positionMs': 0,
        };
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(children: [MusicLibraryOverlay(container: c)]),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.byTooltip('Show queue'));
        await tester.pumpAndSettle();
        expect(find.text('Queue'), findsOneWidget);
        expect(find.text('Track B'), findsOneWidget);
        expect(find.text('Track D'), findsOneWidget);
        expect(tester.takeException(), isNull);
        // Swipe a row away: Music Assistant deletes it.
        await tester.drag(find.text('Track C'), const Offset(-600, 0));
        await tester.pumpAndSettle();
        expect(api.calls, contains('player_queues/delete_item'));
        expect(
          api.args['player_queues/delete_item'],
          containsPair('item_id_or_index', 'c'),
        );
        // Clear asks first.
        await tester.tap(find.text('Clear').first);
        await tester.pumpAndSettle();
        expect(find.text('Clear the queue?'), findsOneWidget);
        await tester.tap(find.text('Clear').last);
        await tester.pumpAndSettle();
        expect(api.calls, contains('player_queues/clear'));
        c.musicLibrary.visible.value = false;
        c.sendspin.nowPlaying.value = null;
        await tester.pump(const Duration(seconds: 1));
      });
    }

    testWidgets('with nothing playing the bar shows the queue to resume', (
      tester,
    ) async {
      final c = await container();
      final api = _QueueApi();
      c.sendspin.apiFactory = ({required baseUrl, required token}) => api;
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      c.musicLibrary.visible.value = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(children: [MusicLibraryOverlay(container: c)]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nothing playing'), findsNothing);
      expect(find.text('Track A'), findsOneWidget);
      // Play resumes the queue on its current track, with a ring around
      // the button until the player reports it.
      final before = tester.getRect(find.byTooltip('Play').last);
      final next = tester.getRect(find.byTooltip('Next track').last);
      await tester.tap(find.byTooltip('Play').last);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      // The ring takes no room: nothing around the button moves.
      expect(tester.getRect(find.byTooltip('Play').last), before);
      expect(tester.getRect(find.byTooltip('Next track').last), next);
      await tester.pumpAndSettle();
      expect(api.calls, contains('player_queues/play_index'));
      expect(api.args['player_queues/play_index'], containsPair('index', 'a'));
      c.musicLibrary.visible.value = false;
      await tester.pump(const Duration(seconds: 1));
    });
  });
}

class _QueueApi extends MusicAssistantApi {
  _QueueApi() : super(baseUrl: 'ma.local', token: 't');

  final calls = <String>[];
  final args = <String, Map<String, Object?>>{};

  @override
  Future<MusicAssistantResult> call(
    String command, {
    Map<String, Object?> args = const {},
    Duration timeout = const Duration(seconds: 15),
  }) async {
    calls.add(command);
    this.args[command] = args;
    Map<String, Object?> item(String id) => {
      'queue_item_id': id,
      'duration': 200,
      'media_item': {
        'name': 'Track ${id.toUpperCase()}',
        'artists': [
          {'name': 'Juniper Lane'},
        ],
      },
    };
    final Object? result = switch (command) {
      'player_queues/get_active_queue' => {
        'queue_id': 'q1',
        'current_index': 0,
        'items': 4,
        'current_item': {'queue_item_id': 'a'},
      },
      'player_queues/items' => [
        for (final id in ['a', 'b', 'c', 'd']) item(id),
      ],
      _ => null,
    };
    return MusicAssistantResult.success(result, const {});
  }
}

/// A library with a Genres list.
class _GenreSource extends _FakeSource {
  _GenreSource(super.album);

  @override
  List<LibraryCategory> get categories => const [
    LibraryCategory('tracks', LibraryKind.track),
    LibraryCategory('genres', LibraryKind.genre),
  ];

  final opened = <LibraryItem>[];

  @override
  Future<LibraryPage> list(
    LibraryCategory category, {
    int offset = 0,
    bool favorites = false,
    LibrarySort? sort,
    bool albumArtists = false,
  }) async {
    listed.add((category.key, sort, albumArtists));
    if (category.key != 'genres') return LibraryPage(items: [album]);
    return const LibraryPage(
      items: [
        LibraryItem(
          id: 'library://genre/jazz',
          kind: LibraryKind.genre,
          title: 'Jazz',
          expandable: true,
        ),
        LibraryItem(
          id: 'library://genre/rock',
          kind: LibraryKind.genre,
          title: 'Rock',
          expandable: true,
        ),
      ],
    );
  }

  @override
  Future<LibraryDetail> open(LibraryItem item) {
    opened.add(item);
    return super.open(item);
  }
}

class _FakeSource extends LibrarySource {
  _FakeSource(this.album);

  final LibraryItem album;

  @override
  String get key => 'ma';

  @override
  bool get hasDiscover => true;

  @override
  bool get hasSearch => true;

  @override
  bool needsSpeaker(String pick) => false;

  @override
  List<LibraryCategory> get categories => const [
    LibraryCategory('albums', LibraryKind.album),
    LibraryCategory('tracks', LibraryKind.track),
    LibraryCategory('artists', LibraryKind.artist),
  ];

  @override
  List<LibrarySort> get sorts => LibrarySort.values;

  @override
  bool get hasAlbumArtists => true;

  /// Each list asked for: the category, the order and album artists only.
  final listed = <(String, LibrarySort?, bool)>[];

  /// How many pages a list has.
  var pages = 1;

  /// The logo of each provider that has one.
  final logos = <String, ProviderLogo>{};
  final _asked = <String>{};

  @override
  Future<ProviderLogo> providerLogo(String provider) async {
    _asked.add(provider);
    return logos[provider] ?? (light: null, dark: null);
  }

  @override
  ProviderLogo? knownProviderLogo(String provider) => _asked.contains(provider)
      ? logos[provider] ?? (light: null, dark: null)
      : null;

  @override
  Future<LibraryPage> list(
    LibraryCategory category, {
    int offset = 0,
    bool favorites = false,
    LibrarySort? sort,
    bool albumArtists = false,
  }) async {
    listed.add((category.key, sort, albumArtists));
    return LibraryPage(items: [album], more: listed.length < pages);
  }

  @override
  Future<List<LibraryShelf>> discover() async => [
    LibraryShelf(key: 'recent', items: [album]),
    LibraryShelf(
      title: 'From the server',
      items: [
        album,
        const LibraryItem(
          id: 'library://track/9',
          kind: LibraryKind.track,
          title: 'Tidelines',
          subtitle: 'Juniper Lane',
        ),
      ],
    ),
    LibraryShelf(
      key: 'genres',
      items: [
        for (final name in ['Dance', 'Electronic', 'Folk', 'Jazz'])
          LibraryItem(
            id: 'library://genre/$name',
            kind: LibraryKind.genre,
            title: name,
            expandable: true,
          ),

        // A translated name with one long word.
        const LibraryItem(
          id: 'library://genre/electronic_de',
          kind: LibraryKind.genre,
          title: 'Elektronisch',
          expandable: true,
          raw: {'sort_name': 'electronic'},
        ),
      ],
    ),
  ];

  @override
  Future<LibraryDetail> open(LibraryItem item) async => LibraryDetail(
    item: item,
    year: 2024,
    tracks: [
      for (var i = 1; i <= 12; i++)
        LibraryItem(
          id: 't$i',
          kind: LibraryKind.track,
          title: 'Track $i',
          subtitle: 'Juniper Lane',
          durationMs: 200000,
        ),
    ],
  );

  @override
  Future<String?> play(
    LibraryItem item,
    PlayMode mode, {
    required String pick,
    LibraryItem? within,
  }) async => null;
}

class _VoiceSource extends LibrarySource {
  final played = <(String, PlayMode, String)>[];

  @override
  String get key => 'ma';

  @override
  bool get hasSearch => true;

  @override
  Future<List<LibraryShelf>> search(String query) async => [
    LibraryShelf(
      key: 'tracks',
      items: [
        LibraryItem(
          id: 'library://track/1',
          kind: LibraryKind.track,
          title: 'Punisher',
          subtitle: 'Phoebe Bridgers',
        ),
      ],
    ),
  ];

  @override
  Future<LibraryDetail> open(LibraryItem item) async =>
      LibraryDetail(item: item);

  @override
  Future<String?> play(
    LibraryItem item,
    PlayMode mode, {
    required String pick,
    LibraryItem? within,
  }) async {
    played.add((item.title, mode, pick));
    return null;
  }
}
