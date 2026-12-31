import 'dart:async';
import 'dart:collection' show Queue;
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/locale_dates.dart';
import '../../core/manager.dart';
import '../device/device_details.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import 'photo_metadata.dart';
import 'screensaver_manager.dart' show currentScreensaverScheduleEntry;

/// One entry of the Immich screensaver playlist.
class ImmichAsset {
  const ImmichAsset({
    required this.id,
    required this.isVideo,
    this.aspect,
    this.durationSeconds,
    this.edit,
    this.album,
    this.person,
    this.tag,
  });

  final String id;
  final bool isVideo;

  /// Which edit of a photo edited in Immich's editor the server holds,
  /// or null for a photo shown as it was taken. Part of the cache file
  /// name, so a photo edited again, or edited after it was cached, is
  /// downloaded again instead of showing the copy kept from before.
  final String? edit;

  /// A video's length from the listing, or null for a photo or when the
  /// server did not say. With the stream's size it says how much of the
  /// video the player would buffer at once.
  final double? durationSeconds;

  /// Width over height as the photo will appear, after any edit made in
  /// Immich, or null when the server did not say. Known up front, it lets the
  /// playlist be arranged into pairs without downloading anything.
  final double? aspect;

  /// The picked album, person and tag whose listing brought the asset in,
  /// each null when the source is not limited to one. An asset several
  /// picks match has the first. Kept with the asset since a running
  /// slideshow keeps its playlist when the picks change (issue #2113).
  final ImmichNamed? album;
  final ImmichNamed? person;
  final ImmichNamed? tag;
}

/// One person or tag picked by name for a filter (issue #345). This is
/// what the setting stores, so both UIs can show the names without asking
/// the server again, the same shape the launcher keeps its apps in.
class ImmichNamed {
  const ImmichNamed({required this.id, required this.name});

  final String id;
  final String name;

  Map<String, String> toJson() => {'id': id, 'name': name};
}

/// Whether [raw] asks for every shared album on the account alongside
/// All media (issue #2183).
bool immichAllSharedAlbums(String raw) =>
    raw.trim() == defs.immichSharedAlbumsAll;

/// The `[{id, name}]` list a filter setting holds. Anything malformed reads
/// as empty: a filter that cannot be parsed must not take the slideshow
/// down with it.
List<ImmichNamed> decodeImmichNamed(String json) {
  try {
    final decoded = jsonDecode(json);
    if (decoded is! List) return const [];
    return decodeImmichNamedList(decoded);
  } catch (_) {
    return const [];
  }
}

/// Decodes an already-parsed JSON list of `{id, name}` maps.
List<ImmichNamed> decodeImmichNamedList(List raw) => [
  for (final item in raw)
    if (item is Map && '${item['id'] ?? ''}'.trim().isNotEmpty)
      ImmichNamed(
        id: '${item['id']}'.trim(),
        name: '${item['name'] ?? ''}',
      ),
];

/// Whether any filter narrows the playlist beyond the chosen source, so an
/// empty playlist can say which of the two to look at.
bool immichFiltersActive(SettingsManager settings) =>
    decodeImmichNamed(settings.get(defs.screensaverImmichPeople)).isNotEmpty ||
    decodeImmichNamed(
      settings.get(defs.screensaverImmichExcludePeople),
    ).isNotEmpty ||
    decodeImmichNamed(settings.get(defs.screensaverImmichTags)).isNotEmpty ||
    decodeImmichNamed(
      settings.get(defs.screensaverImmichExcludeTags),
    ).isNotEmpty ||
    settings.get(defs.screensaverImmichFavoritesOnly) ||
    immichTakenAfter(settings) != null ||
    immichTakenBefore(settings) != null;

/// The oldest capture date the Taken within filter admits, or null for no
/// limit. A rolling window is computed at listing time, so a playlist
/// refreshed tonight moves along with it; Since and Timeframe read the
/// From date instead and stay where they were put (issue #383).
DateTime? immichTakenAfter(SettingsManager settings, {DateTime? now}) {
  final within = settings.get(defs.screensaverImmichTakenWithin);
  if (within == defs.immichTakenSince || within == defs.immichTakenRange) {
    return _immichDay(settings.get(defs.screensaverImmichTakenFrom));
  }
  final days = int.tryParse(within);
  if (days == null || days <= 0) return null;
  return (now ?? DateTime.now()).toUtc().subtract(Duration(days: days));
}

/// The newest capture date admitted, or null for no limit. Only Timeframe
/// sets one, and the To day counts whole: a photo taken that afternoon is
/// in, which is what picking the day means (issue #383).
DateTime? immichTakenBefore(SettingsManager settings) {
  if (settings.get(defs.screensaverImmichTakenWithin) !=
      defs.immichTakenRange) {
    return null;
  }
  final day = _immichDay(settings.get(defs.screensaverImmichTakenTo));
  return day?.add(const Duration(days: 1, microseconds: -1));
}

/// "YYYY-MM-DD" as the start of that day, UTC. Empty or malformed reads as
/// no bound: a filter that cannot be parsed must not empty the frame.
DateTime? _immichDay(String value) {
  if (value.isEmpty) return null;
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return null;
  return DateTime.utc(parsed.year, parsed.month, parsed.day);
}

/// The metadata overlay's lines and the setting that carries each, in the
/// order they are drawn (issue #268). The panel, the corner bookkeeping and
/// the detail lookup all read the same map, so a line that is off is a line
/// nobody works for. The panel is shared with the EXIF modes, so the map
/// lives with theirs in photo_metadata.dart.
final immichMetadataFields = photoMetadataDefs['immich']!.fields;

/// Whether one metadata line is on. Lines the overlay itself is off for
/// never count.
bool immichMetadataFieldOn(SettingsManager settings, String field) =>
    photoMetadataFieldOn(settings, 'immich', field);

/// Whether the overlay has anything left to say: the master toggle on and
/// at least one line kept.
bool immichMetadataVisible(SettingsManager settings) =>
    photoMetadataVisible(settings, 'immich');

/// Whether the overlay draws anything at all: the panel, the caption or
/// both, which is when the slide's details are worth fetching.
bool immichMetadataShown(SettingsManager settings) =>
    photoMetadataShown(settings, 'immich');

/// The corner the single-photo metadata panel settles in. See
/// [photoMetadataCorner].
String? immichMetadataCorner(SettingsManager settings) =>
    photoMetadataCorner(settings, 'immich');

/// An aspect ratio (width over height) counts as portrait below this. Not
/// 1.0: a square photo pairs badly, reading as two small pictures rather
/// than one full screen.
const _portraitAspect = 0.95;

/// A screen this wide (or wider) has room for two portrait photos. Narrower
/// panels would halve into slivers, which is worse than the empty sides the
/// pairing exists to avoid.
const _pairableScreenAspect = 1.2;

/// The mirror image for a portrait panel: a photo counts as landscape
/// above this (the square band excluded for the same reason), and a screen
/// this tall (or taller) has room for two landscape photos one above the
/// other (issue #644).
const _landscapeAspect = 1 / _portraitAspect;
const _stackableScreenAspect = 1 / _pairableScreenAspect;

/// Whether a photo of this shape (width over height, null when the decoder
/// could not say) is portrait. An unmeasurable photo never pairs.
bool immichPortraitPhoto(double? aspect) =>
    aspect != null && aspect < _portraitAspect;

/// Whether a photo of this shape is landscape, square excluded.
bool immichLandscapePhoto(double? aspect) =>
    aspect != null && aspect > _landscapeAspect;

/// Whether a panel of this shape has room for a pair.
bool immichPairableScreen(double screenAspect) =>
    screenAspect >= _pairableScreenAspect;

/// Whether a panel of this shape has room for two landscape photos stacked.
bool immichStackableScreen(double screenAspect) =>
    screenAspect > 0 && screenAspect <= _stackableScreenAspect;

/// How two photos share a screen: side by side (two portrait photos on a
/// landscape panel) or one above the other (two landscape photos on a
/// portrait panel).
enum ImmichPairing { sideBySide, stacked }

/// The pairing a panel of this shape gets, with "Pair portrait photos" and
/// "Pair landscape photos" as given, or null when neither applies: the
/// panel decides which of the two can fill it, and a squarish one takes
/// neither, since two halves of it would be slivers either way.
ImmichPairing? immichPairingFor(
  double screenAspect, {
  required bool portrait,
  required bool landscape,
}) {
  if (portrait && immichPairableScreen(screenAspect)) {
    return ImmichPairing.sideBySide;
  }
  if (landscape && immichStackableScreen(screenAspect)) {
    return ImmichPairing.stacked;
  }
  return null;
}

/// Whether a photo of this shape takes part in [pairing].
bool immichPairPhoto(ImmichPairing pairing, double? aspect) =>
    switch (pairing) {
      ImmichPairing.sideBySide => immichPortraitPhoto(aspect),
      ImmichPairing.stacked => immichLandscapePhoto(aspect),
    };

/// Whether two consecutive photos should share the screen: both portrait,
/// on a landscape panel.
bool immichPairsPortrait({
  required double screenAspect,
  required double? first,
  required double? second,
}) =>
    immichPairableScreen(screenAspect) &&
    immichPortraitPhoto(first) &&
    immichPortraitPhoto(second);

/// Whether two consecutive photos should share the screen one above the
/// other: both landscape, on a portrait panel.
bool immichPairsLandscape({
  required double screenAspect,
  required double? first,
  required double? second,
}) =>
    immichStackableScreen(screenAspect) &&
    immichLandscapePhoto(first) &&
    immichLandscapePhoto(second);

/// The shape a photo will appear in, from an Immich `exifInfo` block:
/// width over height, with the axes swapped when the orientation tag says
/// the picture is turned a quarter circle (a portrait phone photo is
/// commonly stored as a landscape frame plus that tag). Null when the
/// server reported no usable dimensions.
double? exifAspect(Object? exifInfo) {
  if (exifInfo is! Map) return null;
  final width = (exifInfo['exifImageWidth'] as num?)?.toDouble();
  final height = (exifInfo['exifImageHeight'] as num?)?.toDouble();
  if (width == null || height == null || width <= 0 || height <= 0) {
    return null;
  }
  // Immich passes the tag through as the string exiftool read, so "6" and
  // 6 both turn up depending on the version.
  final orientation = int.tryParse('${exifInfo['orientation'] ?? ''}') ?? 1;
  final turned = orientation >= 5 && orientation <= 8;
  return turned ? height / width : width / height;
}

/// The shape a photo will appear in, from one asset of an Immich listing:
/// the asset's own width and height, which Immich keeps upright and
/// updates when the photo is cropped or rotated in its editor. Servers
/// that do not report them fall back to the camera's EXIF, which knows
/// nothing of edits.
double? immichAspect(Map item) {
  final width = (item['width'] as num?)?.toDouble();
  final height = (item['height'] as num?)?.toDouble();
  if (width != null && height != null && width > 0 && height > 0) {
    return width / height;
  }
  // A timeline bucket answers the shape alone, and 1 for a photo whose
  // shape the server does not know.
  final ratio = (item['ratio'] as num?)?.toDouble();
  if (ratio != null && ratio > 0 && ratio != 1) return ratio;
  return exifAspect(item['exifInfo']);
}

/// A timestamp from an Immich listing as a moment in UTC, or null when it
/// is missing or unreadable. A timeline bucket writes its times in UTC
/// with no zone, which would otherwise read as local time.
DateTime? immichUtc(Object? raw) {
  if (raw is! String) return null;
  final at = DateTime.tryParse(raw);
  if (at == null || at.isUtc) return at;
  return DateTime.utc(
    at.year,
    at.month,
    at.day,
    at.hour,
    at.minute,
    at.second,
    at.millisecond,
    at.microsecond,
  );
}

/// The assets in an answer from Immich's `GET /api/timeline/bucket`, each
/// with the fields a search answers for it. A bucket is one list for each
/// field, read here an asset at a time.
List<Map> immichBucketItems(Object? bucket) {
  if (bucket is! Map) return const [];
  final ids = bucket['id'];
  if (ids is! List) return const [];
  Object? at(String field, int index) {
    final column = bucket[field];
    return column is List && index < column.length ? column[index] : null;
  }

  return [
    for (var i = 0; i < ids.length; i++)
      {
        'id': '${ids[i]}',
        'type': at('isImage', i) == false ? 'VIDEO' : 'IMAGE',
        'duration': at('duration', i),
        'visibility': at('visibility', i),
        'ratio': at('ratio', i),
        // In the form a search writes it, since the playlist sorts on it.
        'fileCreatedAt': immichUtc(at('fileCreatedAt', i))?.toIso8601String(),
      },
  ];
}

/// Whether the month a timeline bucket is named for can hold anything
/// taken from [after] to [before]. The month is the one on each photo's
/// own clock and the window is in moments, so a day on either side still
/// counts. A name that does not read as a date is never ruled out.
bool immichBucketInWindow(String bucket, DateTime? after, DateTime? before) {
  final start = immichUtc(bucket);
  if (start == null) return true;
  final end = DateTime.utc(start.year, start.month + 1, 2);
  if (after != null && end.isBefore(after)) return false;
  if (before != null &&
      start.subtract(const Duration(days: 1)).isAfter(before)) {
    return false;
  }
  return true;
}

/// [ImmichAsset.edit] for one asset of an Immich listing: the thumbhash of
/// an edited photo, which Immich replaces once the edited preview is
/// ready, in a form safe for a file name. Null for an unedited photo, so
/// its cached copy keeps the name it always had.
String? immichEdit(Map item) {
  if (item['isEdited'] != true) return null;
  final hash = item['thumbhash'];
  if (hash is! String || hash.isEmpty) return null;
  return hash.replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
}

/// The face boxes in an answer from Immich's `GET /api/faces?id=`, each as
/// fractions of the picture it was measured on, so they hold for the
/// preview the slideshow decodes at any size. Immich detects faces on that
/// upright preview, so no orientation tag needs undoing. For a photo edited
/// in Immich the server moves the boxes onto the edited picture, the one
/// the slideshow shows. Entries without usable dimensions are dropped.
List<Rect> immichFaceBoxes(Object? answer) {
  if (answer is! List) return const [];
  final boxes = <Rect>[];
  for (final face in answer) {
    if (face is! Map) continue;
    double? read(String field) => (face[field] as num?)?.toDouble();
    final width = read('imageWidth');
    final height = read('imageHeight');
    final x1 = read('boundingBoxX1');
    final y1 = read('boundingBoxY1');
    final x2 = read('boundingBoxX2');
    final y2 = read('boundingBoxY2');
    if (width == null || height == null || width <= 0 || height <= 0) {
      continue;
    }
    if (x1 == null || y1 == null || x2 == null || y2 == null) continue;
    final box = Rect.fromLTRB(
      x1 / width,
      y1 / height,
      x2 / width,
      y2 / height,
    ).intersect(const Rect.fromLTRB(0, 0, 1, 1));
    if (box.width <= 0 || box.height <= 0) continue;
    boxes.add(box);
  }
  return boxes;
}

/// [assets] reordered so every photo that pairs on this panel is followed
/// by the photo that will share the screen with it: portrait photos on a
/// landscape panel, landscape photos on a portrait one when [landscape]
/// asks for it.
///
/// Pairing at display time can only look at the next entry, so a portrait
/// photo between two landscape ones would never find a partner however many
/// other portrait shots the album holds. Here the whole playlist is known,
/// so each portrait photo reaches forward for the next one and brings it
/// back to sit beside it. Everything else keeps its order, and no photo is
/// shown twice or dropped: this is a reordering, nothing more.
///
/// A photo whose shape the server did not report stays where it is and
/// takes its chances with the display-time check, which measures the file
/// itself.
/// Non-zero 64-bit hash of an Immich asset id for [ImmichSeenSet].
int immichAssetHash(String id) {
  var h = -0x340d631b7bdddcdb; // FNV-1a 64-bit offset basis
  for (var i = 0; i < id.length; i++) {
    h ^= id.codeUnitAt(i);
    h *= 0x100000001b3;
  }
  // SplitMix64 finalizer so low bits index power-of-two tables uniformly.
  h = (h ^ (h >>> 30)) * -0x40a7b892e31b1a47;
  h = (h ^ (h >>> 27)) * -0x6b2fb644ecceee15;
  h = h ^ (h >>> 31);
  return h == 0 ? 1 : h;
}

/// Compact open-addressed 64-bit hash set backed by unboxed [Int64List]
/// storage so the Dart garbage collector never scans its entries and a
/// 100,000-asset lap fits in 1 to 2 MB instead of boxed Strings.
class ImmichSeenSet {
  ImmichSeenSet({this.maxEntries = defaultMaxEntries});

  static const defaultMaxEntries = 131072;
  static const _minSlots = 256;

  final int maxEntries;
  Int64List _slots = Int64List(_minSlots);
  int _length = 0;

  int get length => _length;
  bool get isEmpty => _length == 0;
  bool get isNotEmpty => _length > 0;
  int get byteLength => _slots.lengthInBytes;

  bool contains(String id) => containsHash(immichAssetHash(id));

  bool containsHash(int hash) {
    final h = hash == 0 ? 1 : hash;
    final mask = _slots.length - 1;
    var i = h & mask;
    while (true) {
      final v = _slots[i];
      if (v == 0) return false;
      if (v == h) return true;
      i = (i + 1) & mask;
    }
  }

  /// Adds [id] and answers whether it was new. Clears the table first if
  /// [maxEntries] is full so memory stays bounded on any library size.
  bool add(String id) => addHash(immichAssetHash(id));

  bool addHash(int hash) {
    final h = hash == 0 ? 1 : hash;
    if (_length >= maxEntries) {
      if (containsHash(h)) return false;
      clear();
    }
    if ((_length + 1) * 2 > _slots.length) {
      _grow();
    }
    final mask = _slots.length - 1;
    var i = h & mask;
    while (true) {
      final v = _slots[i];
      if (v == 0) {
        _slots[i] = h;
        _length++;
        return true;
      }
      if (v == h) return false;
      i = (i + 1) & mask;
    }
  }

  void clear() {
    if (_slots.length != _minSlots) {
      _slots = Int64List(_minSlots);
    } else {
      _slots.fillRange(0, _slots.length, 0);
    }
    _length = 0;
  }

  void retainIds(Iterable<String> keep) {
    if (_length == 0) return;
    final kept = <int>[];
    for (final id in keep) {
      final h = immichAssetHash(id);
      if (containsHash(h)) kept.add(h);
    }
    clear();
    for (final h in kept) {
      addHash(h);
    }
  }

  void _grow() {
    final old = _slots;
    _slots = Int64List(old.length * 2);
    final mask = _slots.length - 1;
    for (var j = 0; j < old.length; j++) {
      final v = old[j];
      if (v == 0) continue;
      var i = v & mask;
      while (_slots[i] != 0) {
        i = (i + 1) & mask;
      }
      _slots[i] = v;
    }
  }
}

List<ImmichAsset> arrangeImmichPairs(
  List<ImmichAsset> assets, {
  required double screenAspect,
  bool portrait = true,
  bool landscape = false,
}) {
  final pairing = immichPairingFor(
    screenAspect,
    portrait: portrait,
    landscape: landscape,
  );
  if (pairing == null || assets.length < 2) return assets;
  bool pairs(ImmichAsset a) => !a.isVideo && immichPairPhoto(pairing, a.aspect);
  final count = assets.length;
  final taken = Uint8List(count);
  final out = <ImmichAsset>[];
  var partner = 1;
  for (var i = 0; i < count; i++) {
    if (taken[i] != 0) continue;
    final asset = assets[i];
    out.add(asset);
    if (!pairs(asset)) continue;
    // Monotonic forward cursor so pairing the whole window stays O(N)
    // without copying or shifting lists.
    if (partner <= i) partner = i + 1;
    while (partner < count &&
        (taken[partner] != 0 || !pairs(assets[partner]))) {
      partner++;
    }
    if (partner < count) {
      taken[partner] = 1;
      out.add(assets[partner]);
      partner++;
    }
  }
  return out;
}

/// One album, person and tag combination of the playlist's listing: how
/// far it has been read across rolling windows and what it read that the
/// current window has yet to take.
class _Listing {
  _Listing(
    this.albumId,
    this.personId,
    this.tagId, {
    this.sharedAlbum = false,
  });

  final String? albumId;
  final String? personId;
  final String? tagId;
  final bool sharedAlbum;

  /// Next metadata search page, null once the search answered its last.
  int? page = 1;

  /// Monotonic page counter for mock servers that ignore takenBefore.
  int fallbackNextPage = 1;

  /// Keyset timestamp cursor for chronological paging without deep OFFSET.
  DateTime? cursorBefore;
  Set<String> boundaryIds = const {};

  /// How many assets the search answered so far in this lap.
  int found = 0;

  /// Album timeline months left to read (pre-3.0 fallback or large shared
  /// album random month sampling).
  Queue<String>? months;

  /// Read from the server and not offered to a window yet.
  final held = Queue<Map>();

  /// How many assets the playlist took from the timeline in this batch.
  int fromTimeline = 0;

  /// True once this combination has no more unseen assets in this lap.
  bool exhausted = false;

  void resetLap() {
    page = 1;
    fallbackNextPage = 1;
    cursorBefore = null;
    boundaryIds = const {};
    found = 0;
    months = null;
    held.clear();
    fromTimeline = 0;
    exhausted = false;
  }
}

/// Active multi-window cursor and filter snapshot for a library larger than
/// [ImmichManager.windowSize].
class _WindowStream {
  _WindowStream({
    required this.shuffle,
    required this.trackSeen,
    required this.photosOnly,
    required this.withExif,
    required this.excluded,
    required this.favorite,
    required this.takenAfter,
    required this.takenBefore,
    required this.hiddenByTag,
    required this.ownedOnly,
    required this.albumsById,
    required this.peopleById,
    required this.tagsById,
    required this.listings,
  });

  final bool shuffle;
  final bool trackSeen;
  final bool photosOnly;
  final bool withExif;
  final Set<String> excluded;
  final bool favorite;
  final DateTime? takenAfter;
  final DateTime? takenBefore;
  final ImmichSeenSet hiddenByTag;
  final bool ownedOnly;
  final Map<String, ImmichNamed> albumsById;
  final Map<String, ImmichNamed> peopleById;
  final Map<String, ImmichNamed> tagsById;
  final List<_Listing> listings;

  int batchesRead = 0;
  bool singleWindowComplete = true;
}

/// The Immich Media screensaver's server side: connection validation, album
/// listing, the asset playlist, and the local image cache.
///
/// The API surface is deliberately small — albums, a paged metadata search
/// for the playlist, and the per-asset content endpoints. Images are fetched
/// as Immich's `preview` thumbnails (screen-sized, a few hundred KB) rather
/// than originals, which can be 50 MB RAWs a tablet has no business
/// decoding. Videos stream from the `video/playback` endpoint and are never
/// cached: the cache cap counts items, and a single long video would blow
/// through any byte budget the count implies.
class ImmichManager extends Manager {
  ImmichManager(super.bus, super.commands, super.log, this._settings);

  final SettingsManager _settings;

  @override
  String get name => 'immich';

  /// Default rolling window size kept in memory at once (~3 hours at 10s
  /// per slide). Large libraries stream or sample further windows on demand
  /// instead of holding 60,000 to 100,000 assets on a 1 GB device.
  static const defaultWindowSize = 1000;

  @visibleForTesting
  int windowSize = defaultWindowSize;

  /// Minimum unshown slides a large-library window keeps before a new
  /// session tops it up ahead of playback.
  int get _minSessionLead => windowSize < 100 ? (windowSize ~/ 2).clamp(1, 50) : 100;

  String get _base {
    var url = _settings.get(defs.screensaverImmichUrl).trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  Map<String, String> get _headers => {
    'x-api-key': _settings.get(defs.screensaverImmichApiKey),
  };

  bool get configured =>
      _base.isNotEmpty &&
      _settings.get(defs.screensaverImmichApiKey).isNotEmpty;

  /// Wall clock for the playlist's age and the warm-up lead.
  DateTime Function() clock = DateTime.now;

  /// The playlist as the server last answered it, kept between sessions so
  /// a start does not wait on the listing: on a large library that is
  /// seconds of paged searches behind a black screen. Ids only, and capped
  /// by [_maxPlaylist]. An empty answer is never kept, so an album that
  /// gets its first photos is seen on the next start.
  List<ImmichAsset>? _playlist;
  DateTime? _playlistAt;
  Future<List<ImmichAsset>>? _playlistRefresh;

  /// Moves on every [_forgetPlaylist]. A listing that finishes after a
  /// move ran on settings that no longer apply, so it lists again.
  int _playlistGeneration = 0;

  /// Signature of the effective media source [_playlist] and [_warmOrder]
  /// were built for, so schedule boundaries invalidate stale playlists.
  String? _playlistAlbumScope;

  /// How old the kept playlist may get before a start refreshes it in the
  /// background for the one after: the session in hand still starts on the
  /// kept list. New uploads show within this plus one session.
  static const playlistTtl = Duration(minutes: 10);

  /// The next session, readied ahead of the idle clock (issue #659): the
  /// order it will run in and the bytes of its first photo, so the start
  /// pays only the decode. One photo, a preview of a few hundred KB, which
  /// a 1 GB device can afford to hold between sessions.
  List<ImmichAsset>? _warmOrder;
  (String, Uint8List)? _warmImage;
  Future<void>? _warming;
  Timer? _warmTimer;

  /// How long before the idle clock fires the warm-up starts. Long enough
  /// for a listing and a preview fetch on a slow link; a shorter idle
  /// timeout warms as soon as the clock arms.
  @visibleForTesting
  Duration warmLead = const Duration(seconds: 15);

  /// The order sessions walk the playlist in, and the entries that had
  /// their turn in this lap of it (issue #699). Every session used to
  /// shuffle the whole playlist again and start at the top, so a frame that
  /// goes in and out of the screensaver all day drew from the pool with
  /// replacement and brought photos back long before the rest had shown.
  /// A start now leads with the entries this lap has not reached, and the
  /// next lap, shuffled again, begins once every entry had its turn.
  List<ImmichAsset>? _deck;
  List<ImmichAsset>? _deckSource;
  Set<String> _deckIds = const {};
  final _shown = ImmichSeenSet();
  final _random = Random();

  /// True when the entire matching library fit inside a single window, so
  /// sessions can reuse [_playlist] without paging or sampling further.
  bool _complete = true;

  /// Whether the server holds more assets beyond the current window.
  bool get hasMoreWindow => !_complete;

  /// Persistent cursor state across windows for libraries larger than
  /// [windowSize], cleared on [_forgetDeck].
  _WindowStream? _stream;
  Future<List<ImmichAsset>>? _windowRefill;

  /// Whether the configured server supports POST /api/search/random and
  /// honors takenBefore on POST /api/search/metadata. Reset on URL change.
  bool _randomSupported = true;
  bool _honorsTakenBefore = true;

  /// The settings whose change makes the kept playlist and the warm start
  /// wrong. The rest (transition, fill, metadata, cache size) leave the
  /// listing and its order alone.
  static final _playlistKeys = {
    defs.screensaverImmichUrl.key,
    defs.screensaverImmichApiKey.key,
    defs.screensaverImmichValidated.key,
    defs.screensaverImmichAlbum.key,
    defs.screensaverImmichAlbumName.key,
    defs.screensaverImmichSharedAlbums.key,
    defs.screensaverImmichPhotosOnly.key,
    defs.screensaverImmichShuffle.key,
    defs.screensaverImmichPairPortrait.key,
    defs.screensaverImmichPairLandscape.key,
    defs.screensaverImmichPeople.key,
    defs.screensaverImmichExcludePeople.key,
    defs.screensaverImmichTags.key,
    defs.screensaverImmichExcludeTags.key,
    defs.screensaverImmichFavoritesOnly.key,
    defs.screensaverImmichTakenWithin.key,
    defs.screensaverImmichTakenFrom.key,
    defs.screensaverImmichTakenTo.key,
  };

  @override
  Future<void> init() async {
    bus.on<ScreensaverCountdownChanged>().listen(_onCountdown);
    bus.on<SettingChanged>().listen((e) {
      if (_playlistKeys.contains(e.key)) {
        _playlistAlbumScope = effectiveAlbumScope();
        _forgetPlaylist();
        _forgetDeck();
      }
      if (e.key == defs.screensaverSchedule.key ||
          e.key == defs.screensaverScheduleEnabled.key) {
        _syncAlbumScope();
      }
      // A changed server or key invalidates the validation — and with it
      // every dependent row, until the user validates again. NOT during an
      // import: the backup's validated flag arrives together with the very
      // credentials it validated, and resetting after the fact forced a
      // pointless re-validate on every restored device.
      if ((e.key == defs.screensaverImmichUrl.key ||
              e.key == defs.screensaverImmichApiKey.key) &&
          !_settings.importing) {
        _randomSupported = true;
        _honorsTakenBefore = true;
        if (_settings.get(defs.screensaverImmichValidated)) {
          unawaited(_settings.set(defs.screensaverImmichValidated, false));
        }
      }
      // A lowered cap prunes immediately. Writes evict too, but a fully
      // cached playlist never writes again, and "oldest deleted once the
      // cache is full" must hold even then.
      if (e.key == defs.screensaverImmichCacheMax.key) {
        unawaited(_evict());
      }
      // Turning the cache off deletes what it kept, so the space comes
      // back without a separate clear step (issue #895).
      if (e.key == defs.screensaverImmichCache.key &&
          !_settings.get(defs.screensaverImmichCache)) {
        unawaited(_clearCache());
      }
      // A one-album pick from an older install or backup arrives as a bare
      // id with its name in a setting of its own, in either order.
      if (e.key == defs.screensaverImmichAlbum.key ||
          e.key == defs.screensaverImmichAlbumName.key) {
        unawaited(_migrateAlbums());
      }
    });
    await _migrateAlbums();
    // Copies left from before the cache was turned off, on an install
    // that predates deleting them with the toggle.
    if (!_settings.get(defs.screensaverImmichCache)) {
      unawaited(_clearCache());
    }

    commands.register(
      Command(
        name: 'immichValidate',
        description:
            'Validate the configured Immich server and API key, and mark '
            'the connection validated on success. Checks the calls the '
            'screensaver actually needs: album listing, asset search, and '
            'one preview fetch.',
        handler: (_) async {
          final error = await _validate();
          await _settings.set(defs.screensaverImmichValidated, error == null);
          if (error != null) return CommandResult.fail(error);
          return const CommandResult.ok();
        },
      ),
    );

    commands.register(
      Command(
        name: 'immichAlbums',
        description:
            'The Immich albums, alphabetical: [{id, name, count, shared}]. '
            'The "All media" choice is the UIs\' own first entry, not an '
            'album.',
        handler: (_) async {
          try {
            final albums = await _albums();
            return CommandResult.ok(albums);
          } catch (e) {
            return CommandResult.fail(readableError(e));
          }
        },
      ),
    );

    commands.register(
      Command(
        name: 'immichPeople',
        description:
            'The named people Immich recognizes, alphabetical: '
            '[{id, name, hidden}]. Unnamed face clusters are left out, since '
            'the filters pick by name. People hidden in Immich come along '
            'with hidden: true, since the filters still work on them.',
        handler: (_) async {
          try {
            return CommandResult.ok(await _people());
          } catch (e) {
            return CommandResult.fail(readableError(e));
          }
        },
      ),
    );

    commands.register(
      Command(
        name: 'immichTags',
        description:
            'The Immich tags, alphabetical by full path: [{id, name}].',
        handler: (_) async {
          try {
            return CommandResult.ok(await _tags());
          } catch (e) {
            return CommandResult.fail(readableError(e));
          }
        },
      ),
    );

    commands.register(
      Command(
        name: 'immichCacheStats',
        description: 'Local Immich cache usage: {items, bytes}',
        handler: (_) async => CommandResult.ok(await cacheStats()),
      ),
    );

    commands.register(
      Command(
        name: 'immichClearCache',
        description: 'Delete every locally cached Immich item',
        handler: (_) async {
          await _clearCache();
          return const CommandResult.ok();
        },
      ),
    );
  }

  @override
  Future<void> dispose() async {
    _warmTimer?.cancel();
    _warmTimer = null;
  }

  void _forgetPlaylist() {
    _playlistGeneration++;
    _playlist = null;
    _playlistAt = null;
    _warmOrder = null;
    _warmImage = null;
    // Drop cached window state on fresh retries while preserving _shown and
    // _stream cursors so a retry after an outage keeps lap progress.
    if (!_complete) {
      _deck = null;
      _deckSource = null;
      _deckIds = const {};
    }
  }

  /// A different pool or order: the lap starts over on the next listing.
  /// A fresh listing of the same settings keeps it, so a retry after an
  /// outage does not bring back what already showed.
  void _forgetDeck() {
    _deck = null;
    _deckSource = null;
    _deckIds = const {};
    _shown.clear();
    _complete = true;
    _stream = null;
  }

  /// The idle clock moved. With the Immich slideshow due, get the next
  /// session ready [warmLead] ahead of it; a clock that is closer than that
  /// or already past warms right away. Any other mode due drops what was
  /// readied, so a device switched to the clock does not keep a photo in
  /// memory for nothing.
  void _onCountdown(ScreensaverCountdownChanged e) {
    _warmTimer?.cancel();
    _warmTimer = null;
    final due = e.due;
    if (due == null) return;
    if (e.mode != 'immich') {
      _warmOrder = null;
      _warmImage = null;
      return;
    }
    final wait = due.difference(clock()) - warmLead;
    if (wait <= Duration.zero) {
      unawaited(warmUp(at: due));
    } else {
      _warmTimer = Timer(wait, () {
        _warmTimer = null;
        unawaited(warmUp(at: due));
      });
    }
  }

  /// Ready the next session: the playlist (listed if not kept), its start
  /// order and the first photo's bytes. Idempotent while a readied start is
  /// waiting. Never throws: a warm-up that fails leaves the start to the
  /// slideshow's own path, which reports the failure.
  Future<void> warmUp({DateTime? at}) {
    if (!configured || !_settings.get(defs.screensaverImmichValidated)) {
      return Future.value();
    }
    _syncAlbumScope(at: at);
    return _warming ??= _warm(at: at).whenComplete(() => _warming = null);
  }

  Future<void> _warm({DateTime? at}) async {
    try {
      final order = _warmOrder ?? await _startOrder(at: at);
      if (order.isEmpty) return;
      _warmOrder = order;
      final first = order.first;
      if (first.isVideo || _warmImage?.$1 == first.id) return;
      final bytes = await imageBytes(first);
      // The settings may have moved while the fetch ran; a start readied
      // for the old ones was dropped, and this photo goes with it.
      if (!identical(_warmOrder, order)) return;
      _warmImage = (first.id, bytes);
      log.debug(
        name,
        'warm-up ready: ${order.length} assets, first ${first.id}',
      );
    } catch (e) {
      log.debug(name, 'warm-up skipped: $e');
    }
  }

  /// The playlist in the order the next session runs it: the readied start
  /// when one is waiting, else the kept playlist (listed when there is
  /// none), shuffled when the setting says so, with the entries this lap
  /// has not shown yet first. The readied start is consumed: the session
  /// after this one gets its own. [fresh] drops the kept playlist and the
  /// readied start first and lists again.
  Future<List<ImmichAsset>> startOrder({bool fresh = false}) {
    _syncAlbumScope();
    if (fresh) _forgetPlaylist();
    final warm = _warmOrder;
    _warmOrder = null;
    if (warm != null) return Future.value(warm);
    return _startOrder();
  }

  Future<List<ImmichAsset>> _startOrder({DateTime? at}) async {
    final current = await playlist(at: at);
    if (_complete) {
      final deck = _dealt(current);
      return [
        for (final a in deck)
          if (!_shown.contains(a.id)) a,
        for (final a in deck)
          if (_shown.contains(a.id)) a,
      ];
    }
    var unshown = [
      for (final a in current)
        if (!_shown.contains(a.id)) a,
    ];
    if (unshown.length < _minSessionLead) {
      final more = await nextWindow();
      final seenInOrder = {for (final a in unshown) a.id};
      unshown = [
        ...unshown,
        for (final a in more)
          if (seenInOrder.add(a.id)) a,
      ];
    }
    return unshown.isEmpty ? current : unshown;
  }

  /// The deck for [assets], kept while the listing is the same one. A new
  /// listing keeps the lap's order and progress: entries the server no
  /// longer lists leave, and new uploads land at random places in it when
  /// shuffling, so they do not wait for the end of the lap.
  List<ImmichAsset> _dealt(List<ImmichAsset> assets) {
    final deck = _deck;
    if (deck != null && identical(_deckSource, assets)) return deck;
    final shuffle = _settings.get(defs.screensaverImmichShuffle);
    final List<ImmichAsset> next;
    if (!shuffle) {
      next = assets;
    } else if (deck == null) {
      next = [...assets]..shuffle(_random);
    } else {
      final listed = {for (final a in assets) a.id: a};
      next = [for (final a in deck) ?listed[a.id]];
      for (final a in assets) {
        if (_deckIds.contains(a.id)) continue;
        next.insert(_random.nextInt(next.length + 1), a);
      }
    }
    _deck = next;
    _deckSource = assets;
    _deckIds = {for (final a in next) a.id};
    _shown.retainIds(_deckIds);
    return next;
  }

  /// [asset] had its turn in this lap: shown, or passed over because it
  /// could not be. Once every entry had one the next lap starts, shuffled
  /// again when the setting says so.
  void markShown(ImmichAsset asset) {
    if (_complete) {
      final deck = _deck;
      if (deck == null || !_deckIds.contains(asset.id)) return;
      if (!_shown.add(asset.id)) return;
      if (_warmOrder != null) {
        _warmOrder = null;
        _warmImage = null;
      }
      if (_shown.length < _deckIds.length) return;
      _shown.clear();
      if (_settings.get(defs.screensaverImmichShuffle)) {
        _deck = [...deck]..shuffle(_random);
      }
      return;
    }
    if (!_deckIds.contains(asset.id)) return;
    if (!_shown.add(asset.id)) return;
    if (_warmOrder != null) {
      _warmOrder = null;
      _warmImage = null;
    }
  }

  /// Fetches the next rolling window for a library larger than
  /// [windowSize], advancing chronological cursors or sampling unseen
  /// random items across the full library. Empty when the whole library
  /// already fits in [_playlist].
  Future<List<ImmichAsset>> nextWindow() {
    if (_complete) return Future.value(const []);
    return _windowRefill ??= () async {
      try {
        final generation = _playlistGeneration;
        final stream = _stream;
        if (stream == null) return const <ImmichAsset>[];
        final more = await _readStreamWindow(stream, windowSize);
        if (generation != _playlistGeneration || more.isEmpty) {
          return const <ImmichAsset>[];
        }
        final keptUnshown = [
          for (final a in _playlist ?? const <ImmichAsset>[])
            if (!_shown.contains(a.id)) a,
        ];
        final ids = <String>{};
        final combined = <ImmichAsset>[
          for (final a in keptUnshown)
            if (ids.add(a.id)) a,
          for (final a in more)
            if (ids.add(a.id)) a,
        ];
        _playlist = List.unmodifiable(combined);
        _playlistAt = clock();
        _deckIds = ids;
        return more;
      } finally {
        _windowRefill = null;
      }
    }();
  }

  /// The kept playlist, listed from the server when there is none. A kept
  /// list older than [playlistTtl] is answered as it is and refreshed in
  /// the background for the next start when the whole library fits in one
  /// window; larger libraries advance window by window instead of resetting
  /// back to page 1 every ten minutes.
  Future<List<ImmichAsset>> playlist({DateTime? at}) {
    _syncAlbumScope(at: at);
    final kept = _playlist;
    final atTime = _playlistAt;
    if (kept != null && atTime != null) {
      if (_complete && clock().difference(atTime) > playlistTtl) {
        unawaited(
          _refreshPlaylist(
            at: at,
          ).catchError((_) => const <ImmichAsset>[]),
        );
      }
      return Future.value(kept);
    }
    return _refreshPlaylist(at: at);
  }

  Future<List<ImmichAsset>> _refreshPlaylist({DateTime? at}) =>
      _playlistRefresh ??= () async {
        try {
          while (true) {
            final generation = _playlistGeneration;
            final shuffle = _settings.get(defs.screensaverImmichShuffle);
            final stream =
                (!_complete && _stream != null && _stream!.shuffle == shuffle)
                ? _stream!
                : await _openWindowStream(shuffle: shuffle, at: at);
            final assets = await _readStreamWindow(stream, windowSize);
            if (generation != _playlistGeneration) continue;
            _complete = stream.singleWindowComplete;
            _stream = _complete ? null : stream;
            if (assets.isNotEmpty) {
              _playlist = List.unmodifiable(assets);
              _playlistAt = clock();
              if (!_complete) {
                _deckIds = {for (final a in assets) a.id};
              }
            }
            return assets;
          }
        } finally {
          _playlistRefresh = null;
        }
      }();

  /// The chosen albums on the Immich Media page, none meaning the whole
  /// library.
  List<ImmichNamed> get _albumPicks =>
      decodeImmichNamed(_settings.get(defs.screensaverImmichAlbum));

  /// The albums in force at [at] (or [clock] now): the active schedule
  /// entry's override when set on an Immich entry, else [_albumPicks].
  List<ImmichNamed> _effectiveAlbumPicks({DateTime? at}) {
    final entry = currentScreensaverScheduleEntry(
      _settings,
      now: at ?? clock(),
    );
    if (entry != null &&
        entry['mode'] == 'immich' &&
        entry['immich_album'] is List) {
      return decodeImmichNamedList(entry['immich_album'] as List);
    }
    return _albumPicks;
  }

  /// Signature of the effective media source at [at] (picked albums or All
  /// media plus shared-album picks), used to invalidate kept playlists and
  /// reload a running slideshow across schedule boundaries.
  String effectiveAlbumScope({DateTime? at}) {
    final picks = _effectiveAlbumPicks(at: at);
    if (picks.isNotEmpty) {
      return 'albums:${jsonEncode([for (final p in picks) p.toJson()])}';
    }
    return 'all:${_settings.get(defs.screensaverImmichSharedAlbums)}';
  }

  void _syncAlbumScope({DateTime? at}) {
    final scope = effectiveAlbumScope(at: at);
    if (_playlistAlbumScope == scope) return;
    final hadScope = _playlistAlbumScope != null;
    _playlistAlbumScope = scope;
    if (hadScope) {
      _forgetPlaylist();
      _forgetDeck();
    }
  }

  /// Fold the shape older installs stored, one bare album id plus its name
  /// in immich_album_name, into the [{id, name}] list. The write runs the
  /// normalizer, which makes the list; the name is filled here, since only
  /// this side knows the setting it shipped in.
  Future<void> _migrateAlbums() async {
    final raw = _settings.get(defs.screensaverImmichAlbum);
    if (raw.trim().isNotEmpty && !raw.trim().startsWith('[')) {
      await _settings.set(defs.screensaverImmichAlbum, raw);
      return; // the change comes back through the listener for the name
    }
    final picks = _albumPicks;
    final legacyName = _settings.get(defs.screensaverImmichAlbumName);
    if (picks.length == 1 &&
        picks.single.name.isEmpty &&
        legacyName.isNotEmpty) {
      await _settings.set(
        defs.screensaverImmichAlbum,
        jsonEncode([ImmichNamed(id: picks.single.id, name: legacyName)]),
      );
    }
  }

  /// Null when the connection works, a user-readable reason when it does not.
  Future<String?> _validate() async {
    if (_base.isEmpty) return 'Enter the server address first.';
    if (_settings.get(defs.screensaverImmichApiKey).isEmpty) {
      return 'Enter an API key first.';
    }
    if (Uri.tryParse(_base)?.host.isEmpty ?? true) {
      return 'The server address is not a valid URL.';
    }
    try {
      // Every call the screensaver depends on, so a key that can list
      // albums but not read assets, or search them but not fetch their
      // previews (Immich's asset.view is a separate permission from
      // asset.download, issue #222), fails here at the button, not at 2am.
      final picks = await _dropMissingAlbums(await _albums());
      final found = await _search(
        page: 1,
        size: _probeAssets,
        albumId: picks.firstOrNull?.id,
      );
      final items = ((found['items'] as List?) ?? const []).cast<Map>();
      // Several assets, not one: the search answers newest first, and the
      // newest asset in a library taking phone backups is routinely the one
      // Immich has not generated a preview for yet. One 200 proves the key
      // may view previews, which is all this probe is here to establish.
      _ApiException? lastMissing;
      for (final item in items) {
        final id = '${item['id']}';
        final response = await http
            .get(
              _imageUri(ImmichAsset(id: id, isVideo: false)),
              headers: _headers,
            )
            .timeout(const Duration(seconds: 30));
        try {
          _throwUnlessOk(response, scope: 'asset.view');
          return null;
        } on _ApiException catch (e) {
          // A 404 is the server saying this one asset has no preview file
          // (still processing, generation failed, external library not
          // scanned, file offline) — a per-asset condition that says
          // nothing about the key, so try the next asset (issue #285).
          // Anything else is about the credentials and fails the button.
          if (e.status != 404) rethrow;
          lastMissing = e;
          log.warn(name, 'validate: preview probe skipped ($e)');
        }
      }
      // Every asset tried came back without a preview. The screensaver
      // would have nothing to show, but the connection itself is sound, so
      // this passes with the reason in the log rather than blocking every
      // setting below the button on the server's processing queue.
      if (lastMissing != null) {
        log.warn(
          name,
          'validate: no asset had a preview to fetch; passing on '
          'albums and search alone',
        );
      }
      return null;
    } catch (e) {
      log.warn(name, 'validate failed: $e');
      return readableError(e);
    }
  }

  /// How many assets the validation preview probe may try before giving up
  /// on finding one with a preview.
  static const _probeAssets = 5;

  /// The album picks the server still lists, with the rest removed from
  /// the setting. The search answers 400 for an album id the server does
  /// not know (issue #514), and a server rebuilt from scratch knows none
  /// of the old ids, so probing with a stale pick failed the Validate
  /// button forever, and the button is what unlocks the row where the
  /// pick could have been changed.
  Future<List<ImmichNamed>> _dropMissingAlbums(
    List<Map<String, Object?>> albums,
  ) async {
    final known = {for (final album in albums) '${album['id']}'};
    final sharedKnown = {
      for (final album in albums)
        if (album['shared'] == true) '${album['id']}',
    };
    final sharedRaw = _settings.get(defs.screensaverImmichSharedAlbums);
    if (!immichAllSharedAlbums(sharedRaw)) {
      final sharedPicks = decodeImmichNamed(sharedRaw);
      final keptShared = [
        for (final pick in sharedPicks)
          if (sharedKnown.contains(pick.id)) pick,
      ];
      if (keptShared.length != sharedPicks.length) {
        final gone = [
          for (final pick in sharedPicks)
            if (!sharedKnown.contains(pick.id))
              pick.name.isEmpty ? pick.id : pick.name,
        ];
        log.warn(
          name,
          'validate: dropped shared albums the server no longer lists: '
          '${gone.join(', ')}',
        );
        await _settings.set(
          defs.screensaverImmichSharedAlbums,
          jsonEncode([for (final pick in keptShared) pick.toJson()]),
        );
      }
    }
    final picks = _albumPicks;
    final kept = [
      for (final pick in picks)
        if (known.contains(pick.id)) pick,
    ];
    await _dropMissingScheduledAlbums(known);
    if (kept.length == picks.length) return picks;
    final gone = [
      for (final pick in picks)
        if (!known.contains(pick.id)) pick.name.isEmpty ? pick.id : pick.name,
    ];
    log.warn(
      name,
      'validate: dropped albums the server no longer lists: '
      '${gone.join(', ')}',
    );
    await _settings.set(
      defs.screensaverImmichAlbum,
      jsonEncode([for (final pick in kept) pick.toJson()]),
    );
    return kept;
  }

  Future<void> _dropMissingScheduledAlbums(Set<String> known) async {
    final raw = _settings.get(defs.screensaverSchedule);
    List<dynamic> decoded;
    try {
      final parsed = jsonDecode(raw);
      if (parsed is! List) return;
      decoded = parsed;
    } catch (_) {
      return;
    }
    final gone = <String>[];
    var changed = false;
    final updated = <Object?>[];
    for (final item in decoded) {
      if (item is! Map || item['immich_album'] is! List) {
        updated.add(item);
        continue;
      }
      final entryAlbums = decodeImmichNamedList(item['immich_album'] as List);
      final keptAlbums = <ImmichNamed>[];
      for (final pick in entryAlbums) {
        if (known.contains(pick.id)) {
          keptAlbums.add(pick);
        } else {
          gone.add(pick.name.isEmpty ? pick.id : pick.name);
        }
      }
      if (keptAlbums.length == entryAlbums.length) {
        updated.add(item);
      } else {
        changed = true;
        updated.add({
          ...item,
          'immich_album': [for (final pick in keptAlbums) pick.toJson()],
        });
      }
    }
    if (!changed) return;
    log.warn(
      name,
      'validate: dropped scheduled albums the server no longer lists: '
      '${gone.join(', ')}',
    );
    await _settings.set(defs.screensaverSchedule, jsonEncode(updated));
  }

  /// [e] as a message a settings page or the screensaver can show. An HTTP
  /// rejection and an unreachable host are different problems (issue #222):
  /// only genuine transport failures read as "could not reach".
  String readableError(Object e) {
    if (e is _ApiException) {
      if (e.status == 401) return 'The API key was rejected.';
      if (e.status == 403) {
        if (e.scope != null) {
          return 'The API key is missing the ${e.scope} permission.';
        }
        return 'The API key is missing a permission: ${e.message}';
      }
      return 'The server answered ${e.status}: ${e.message}';
    }
    if (e is SocketException || e is TimeoutException) {
      return 'Could not reach $_base.';
    }
    return 'Could not talk to the server: $e';
  }

  Future<List<Map<String, Object?>>> _albums() async {
    // Two calls, not one: on Immich before 3.0 /api/albums returns only the
    // key owner's own albums and albums shared WITH the user come from the
    // same endpoint with ?shared=true (discussion #109). Immich 3.0 ignores
    // shared=true and answers every album on both calls with a boolean
    // shared field on each entry. Merging dedupes by id and reads shared
    // from the entry when present.
    final responses = await Future.wait([
      http
          .get(Uri.parse('$_base/api/albums'), headers: _headers)
          .timeout(const Duration(seconds: 10)),
      http
          .get(Uri.parse('$_base/api/albums?shared=true'), headers: _headers)
          .timeout(const Duration(seconds: 10)),
    ]);
    final merged = <String, Map<String, Object?>>{};
    for (var i = 0; i < responses.length; i++) {
      final response = responses[i];
      _throwUnlessOk(response, scope: 'album.read');
      final list = jsonDecode(response.body) as List;
      for (final album in list.cast<Map<String, dynamic>>()) {
        final id = '${album['id']}';
        final shared = album['shared'] is bool
            ? album['shared'] as bool
            : (i == 1 && !merged.containsKey(id));
        final wasShared = merged[id]?['shared'] == true;
        merged[id] = {
          'id': album['id'],
          'name': album['albumName'] ?? '',
          'count': album['assetCount'] ?? 0,
          if (shared || wasShared) 'shared': true,
        };
      }
    }
    final albums = merged.values.toList();
    albums.sort(
      (a, b) =>
          '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase()),
    );
    return albums;
  }

  /// The shared albums to list alongside All media (issue #2183), resolved
  /// against the server's current album list so an unshared or deleted
  /// pick is skipped rather than failing the listing with a 400.
  Future<List<ImmichNamed>> _sharedAlbumsForLibrary() async {
    final raw = _settings.get(defs.screensaverImmichSharedAlbums);
    final all = immichAllSharedAlbums(raw);
    final picks = all ? const <ImmichNamed>[] : decodeImmichNamed(raw);
    if (!all && picks.isEmpty) return const [];
    final sharedById = {
      for (final album in await _albums())
        if (album['shared'] == true)
          '${album['id']}': ImmichNamed(
            id: '${album['id']}',
            name: '${album['name'] ?? ''}',
          ),
    };
    if (all) return sharedById.values.toList();
    return [
      for (final pick in picks)
        if (sharedById[pick.id] case final known?)
          ImmichNamed(
            id: known.id,
            name: known.name.isEmpty ? pick.name : known.name,
          ),
    ];
  }

  /// Every named person, alphabetical. Immich pages this endpoint on newer
  /// servers and answers the lot on older ones; both shapes are read.
  /// Unnamed clusters are skipped: a filter picked by name has nothing to
  /// show for them, and skipping them keeps the hidden ones (mostly
  /// background faces) out of the picker.
  ///
  /// People hidden in Immich come along, marked `hidden` so the pickers can
  /// say so (issue #382). Hiding a person only takes them out of Immich's
  /// own listings: their faces stay on the assets, so both filters keep
  /// working on them, and a person hidden after being picked no longer
  /// vanishes from the filter the next time the row is saved.
  Future<List<Map<String, Object?>>> _people() async {
    final people = <Map<String, Object?>>[];
    for (var page = 1; page <= _maxPeoplePages; page++) {
      final response = await http
          .get(
            Uri.parse('$_base/api/people?withHidden=true&page=$page&size=1000'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 10));
      _throwUnlessOk(response, scope: 'person.read');
      final decoded = jsonDecode(response.body);
      final list = decoded is Map ? decoded['people'] : decoded;
      for (final person in (list as List? ?? const []).cast<Map>()) {
        final name = '${person['name'] ?? ''}'.trim();
        if (name.isEmpty) continue;
        people.add({
          'id': person['id'],
          'name': name,
          if (person['isHidden'] == true) 'hidden': true,
        });
      }
      if (decoded is! Map || decoded['hasNextPage'] != true) break;
    }
    people.sort(
      (a, b) =>
          '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase()),
    );
    return people;
  }

  /// The people listing stops after this many pages of a thousand; a
  /// library naming more people than that is not a photo frame's problem.
  static const _maxPeoplePages = 20;

  /// Every tag, alphabetical by full path ("Family/Kids"), which is what
  /// Immich shows in its own tag picker and what tells two "Kids" apart.
  Future<List<Map<String, Object?>>> _tags() async {
    final response = await http
        .get(Uri.parse('$_base/api/tags'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    _throwUnlessOk(response, scope: 'tag.read');
    final tags = [
      for (final tag in (jsonDecode(response.body) as List).cast<Map>())
        {'id': tag['id'], 'name': '${tag['value'] ?? tag['name'] ?? ''}'},
    ];
    tags.sort(
      (a, b) =>
          '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase()),
    );
    return tags;
  }

  /// One page of the metadata search. The filters are the search's own
  /// fields, sent one person and one tag at a time: Immich reads a list of
  /// several as "all of them in the same photo", and a frame set to show
  /// the kids wants either of them. [withPeople] asks for each asset's
  /// people, which the exclusion filter reads.
  ///
  /// Archived media never shows (issue #681): Immich keeps it out of the
  /// timeline, and a frame should respect that. `visibility` is how
  /// Immich asks for it today and `isArchived` is how older servers did.
  /// Each generation drops the field it does not know, so both go along.
  Future<Map<String, dynamic>> _search({
    required int page,
    required int size,
    String? albumId,
    bool withExif = false,
    String? personId,
    String? tagId,
    bool favorite = false,
    DateTime? takenAfter,
    DateTime? takenBefore,
    bool withPeople = false,
    bool photosOnly = false,
  }) async {
    final response = await http
        .post(
          Uri.parse('$_base/api/search/metadata'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'page': page,
            'size': size,
            'withExif': withExif,
            'visibility': 'timeline',
            'isArchived': false,
            if (photosOnly) 'type': 'IMAGE',
            if (withPeople) 'withPeople': true,
            if (albumId != null && albumId.isNotEmpty) 'albumIds': [albumId],
            if (personId != null) 'personIds': [personId],
            if (tagId != null) 'tagIds': [tagId],
            if (favorite) 'isFavorite': true,
            if (takenAfter != null) 'takenAfter': takenAfter.toIso8601String(),
            if (takenBefore != null)
              'takenBefore': takenBefore.toIso8601String(),
          }),
        )
        .timeout(const Duration(seconds: 20));
    _throwUnlessOk(response, scope: 'asset.read');
    return (jsonDecode(response.body) as Map<String, dynamic>)['assets']
        as Map<String, dynamic>;
  }

  /// Uniform random sample across the entire matching pool via Immich's
  /// `POST /api/search/random` (needs only `asset.read`). Returns null when
  /// the server does not implement the endpoint so callers fall back to
  /// `/api/search/metadata`.
  Future<List<Map>?> _searchRandom({
    required int size,
    String? albumId,
    bool withExif = false,
    String? personId,
    String? tagId,
    bool favorite = false,
    DateTime? takenAfter,
    DateTime? takenBefore,
    bool withPeople = false,
    bool photosOnly = false,
  }) async {
    if (!_randomSupported) return null;
    final response = await http
        .post(
          Uri.parse('$_base/api/search/random'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'size': size.clamp(1, 1000),
            'withExif': withExif,
            'visibility': 'timeline',
            'isArchived': false,
            if (photosOnly) 'type': 'IMAGE',
            if (withPeople) 'withPeople': true,
            if (albumId != null && albumId.isNotEmpty) 'albumIds': [albumId],
            if (personId != null) 'personIds': [personId],
            if (tagId != null) 'tagIds': [tagId],
            if (favorite) 'isFavorite': true,
            if (takenAfter != null) 'takenAfter': takenAfter.toIso8601String(),
            if (takenBefore != null)
              'takenBefore': takenBefore.toIso8601String(),
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 404) {
      _randomSupported = false;
      return null;
    }
    _throwUnlessOk(response, scope: 'asset.read');
    final decoded = jsonDecode(response.body);
    if (decoded is List) return decoded.cast<Map>();
    if (decoded is Map) {
      final items =
          (decoded['assets'] is Map
              ? (decoded['assets'] as Map)['items']
              : decoded['items'])
          as List?;
      if (items != null) return items.cast<Map>();
    }
    return const [];
  }

  /// [scope] is the Immich permission the endpoint checks, so a 403 can
  /// name what the key is missing instead of parroting the server's
  /// generic denial (issue #222).
  void _throwUnlessOk(http.Response response, {String? scope}) {
    if (response.statusCode == 200) return;
    String message = response.reasonPhrase ?? '';
    try {
      message = (jsonDecode(response.body) as Map)['message'] as String;
    } catch (_) {}
    throw _ApiException(
      response.statusCode,
      message,
      path: response.request?.url.path,
      scope: scope,
    );
  }

  /// One chronological window of the configured source and filters (newest
  /// first), capped at [limit] (defaults to [windowSize]). Direct callers
  /// get a deterministic chronological slice while [startOrder] and
  /// [nextWindow] stream or sample further windows across the full library.
  Future<List<ImmichAsset>> listAssets({int? limit}) async {
    final stream = await _openWindowStream(shuffle: false, trackSeen: false);
    return _readStreamWindow(stream, limit ?? windowSize);
  }

  Future<_WindowStream> _openWindowStream({
    required bool shuffle,
    bool trackSeen = true,
    DateTime? at,
  }) async {
    final albums = _effectiveAlbumPicks(at: at);
    final sharedIds = <String>{};
    List<ImmichNamed> sharedAlbums = const [];
    if (albums.isEmpty) {
      sharedAlbums = await _sharedAlbumsForLibrary();
      for (final a in sharedAlbums) {
        sharedIds.add(a.id);
      }
    } else if (shuffle) {
      // Check which picked albums are shared so Shuffle avoids flat
      // /api/search/random on shared albums where Immich filters by userIds.
      try {
        for (final album in await _albums()) {
          if (album['shared'] == true) sharedIds.add('${album['id']}');
        }
      } catch (_) {
        for (final a in albums) {
          sharedIds.add(a.id);
        }
      }
    }
    final sourceAlbums = albums.isEmpty ? sharedAlbums : albums;
    final photosOnly = _settings.get(defs.screensaverImmichPhotosOnly);
    final withExif =
        _settings.get(defs.screensaverImmichPairPortrait) ||
        _settings.get(defs.screensaverImmichPairLandscape);
    final people = decodeImmichNamed(
      _settings.get(defs.screensaverImmichPeople),
    );
    final excluded = {
      for (final p in decodeImmichNamed(
        _settings.get(defs.screensaverImmichExcludePeople),
      ))
        p.id,
    };
    final tags = decodeImmichNamed(_settings.get(defs.screensaverImmichTags));
    final excludedTags = decodeImmichNamed(
      _settings.get(defs.screensaverImmichExcludeTags),
    );
    final favorite = _settings.get(defs.screensaverImmichFavoritesOnly);
    final takenAfter = immichTakenAfter(_settings);
    final takenBefore = immichTakenBefore(_settings);
    final hiddenByTag = await _assetsTagged(
      excludedTags,
      favorite: favorite,
      takenAfter: takenAfter,
      takenBefore: takenBefore,
    );
    final albumIds = albums.isEmpty
        ? <String?>[null, for (final a in sharedAlbums) a.id]
        : <String?>[for (final a in albums) a.id];
    final personIds = people.isEmpty
        ? <String?>[null]
        : <String?>[for (final p in people) p.id];
    final tagIds = tags.isEmpty
        ? <String?>[null]
        : <String?>[for (final t in tags) t.id];
    final ownedOnly = sourceAlbums.isNotEmpty && await _searchIsOwnedOnly();
    return _WindowStream(
      shuffle: shuffle,
      trackSeen: trackSeen,
      photosOnly: photosOnly,
      withExif: withExif,
      excluded: excluded,
      favorite: favorite,
      takenAfter: takenAfter,
      takenBefore: takenBefore,
      hiddenByTag: hiddenByTag,
      ownedOnly: ownedOnly,
      albumsById: {for (final a in sourceAlbums) a.id: a},
      peopleById: {for (final p in people) p.id: p},
      tagsById: {for (final t in tags) t.id: t},
      listings: [
        for (final albumId in albumIds)
          for (final personId in personIds)
            for (final tagId in tagIds)
              _Listing(
                albumId,
                personId,
                tagId,
                sharedAlbum: albumId != null && sharedIds.contains(albumId),
              ),
      ],
    );
  }

  Future<List<ImmichAsset>> _readStreamWindow(
    _WindowStream stream,
    int target,
  ) async {
    if (target <= 0) return const [];
    final assets = <ImmichAsset>[];
    final created = <String, String>{};

    bool passesFilters(Map item, String id) {
      if (created.containsKey(id)) return false;
      if (stream.hiddenByTag.contains(id)) return false;
      if (_isArchived(item)) return false;
      final isVideo = item['type'] == 'VIDEO';
      if (stream.photosOnly && isVideo) return false;
      if (stream.excluded.isNotEmpty &&
          _carriesAnyOf(item['people'], stream.excluded)) {
        return false;
      }
      return true;
    }

    bool take(Map item, _Listing listing, {required bool skipSeen}) {
      final id = '${item['id']}';
      if (!passesFilters(item, id)) return false;
      if (skipSeen && stream.trackSeen && _shown.contains(id)) return false;
      final isVideo = item['type'] == 'VIDEO';
      created[id] = '${item['fileCreatedAt'] ?? ''}';
      assets.add(
        ImmichAsset(
          id: id,
          isVideo: isVideo,
          aspect: isVideo ? null : immichAspect(item),
          durationSeconds: isVideo
              ? immichDurationSeconds(item['duration'])
              : null,
          edit: isVideo ? null : immichEdit(item),
          album: stream.albumsById[listing.albumId],
          person: stream.peopleById[listing.personId],
          tag: stream.tagsById[listing.tagId],
        ),
      );
      return true;
    }

    DateTime? effectiveBefore(_Listing listing) {
      final cursor = _honorsTakenBefore ? listing.cursorBefore : null;
      final bound = stream.takenBefore;
      if (cursor == null) return bound;
      if (bound == null) return cursor;
      return bound.isBefore(cursor) ? bound : cursor;
    }

    Future<bool> moreChronological(_Listing listing) async {
      final page = listing.page;
      if (page != null) {
        final pageSize = (_honorsTakenBefore
                ? 500 + listing.boundaryIds.length
                : 500)
            .clamp(1, 1000);
        final result = await _search(
          page: page,
          size: pageSize,
          albumId: listing.albumId,
          withExif: stream.withExif,
          personId: listing.personId,
          tagId: listing.tagId,
          favorite: stream.favorite,
          takenAfter: stream.takenAfter,
          takenBefore: effectiveBefore(listing),
          withPeople: stream.excluded.isNotEmpty,
          photosOnly: stream.photosOnly,
        );
        final items = (result['items'] as List).cast<Map>();
        if (_honorsTakenBefore &&
            listing.cursorBefore != null &&
            page == 1 &&
            items.isNotEmpty) {
          final firstAt = immichUtc(items.first['fileCreatedAt']);
          if (firstAt != null && firstAt.isAfter(listing.cursorBefore!)) {
            // A mock server that ignores takenBefore: fall back to page
            // numbers so tests that slice by page still walk forward.
            _honorsTakenBefore = false;
            listing.page = listing.fallbackNextPage;
            listing.cursorBefore = null;
            listing.boundaryIds = const {};
            return moreChronological(listing);
          }
        }
        var added = 0;
        for (final item in items) {
          if (listing.boundaryIds.contains('${item['id']}')) continue;
          listing.held.add(item);
          added++;
        }
        listing.found += added;
        final next = result['nextPage'];
        if (next == null || items.isEmpty) {
          listing.page = null;
        } else {
          final nextPage = next is num
              ? next.toInt()
              : int.tryParse('$next') ?? (page + 1);
          listing.fallbackNextPage++;
          final firstAt = immichUtc(items.first['fileCreatedAt']);
          final lastAt = immichUtc(items.last['fileCreatedAt']);
          if (_honorsTakenBefore &&
              firstAt != null &&
              lastAt != null &&
              lastAt.isBefore(firstAt)) {
            listing.cursorBefore = lastAt;
            listing.page = 1;
            listing.boundaryIds = {
              for (final item in items)
                if (immichUtc(item['fileCreatedAt']) == lastAt)
                  '${item['id']}',
            };
          } else {
            listing.page = nextPage;
          }
        }
        return true;
      }
      final albumId = listing.albumId;
      if (albumId == null || !stream.ownedOnly) {
        listing.exhausted = true;
        return false;
      }
      try {
        final months = listing.months ??= Queue.of(
          await _timelineMonths(
            listing,
            favorite: stream.favorite,
            takenAfter: stream.takenAfter,
            takenBefore: stream.takenBefore,
          ),
        );
        if (months.isEmpty) {
          listing.exhausted = true;
          return false;
        }
        listing.held.addAll(
          await _timelineMonth(
            listing,
            months.removeFirst(),
            favorite: stream.favorite,
            takenAfter: stream.takenAfter,
            takenBefore: stream.takenBefore,
          ),
        );
        return true;
      } catch (e) {
        log.warn(name, 'album $albumId: timeline not read ($e)');
        listing.exhausted = true;
        return false;
      }
    }

    Future<bool> moreShuffled(_Listing listing, int want) async {
      if (!listing.sharedAlbum && _randomSupported) {
        final askSize = (want * 2).clamp(200, 1000);
        for (var attempt = 0; attempt < 2; attempt++) {
          final sample = await _searchRandom(
            size: askSize,
            albumId: listing.albumId,
            withExif: stream.withExif,
            personId: listing.personId,
            tagId: listing.tagId,
            favorite: stream.favorite,
            takenAfter: stream.takenAfter,
            takenBefore: stream.takenBefore,
            withPeople: stream.excluded.isNotEmpty,
            photosOnly: stream.photosOnly,
          );
          if (sample == null) break; // 404: fall through to metadata path
          if (sample.length < askSize) {
            // The server returned its entire matching pool in one call.
            final copy = [...sample]..shuffle(_random);
            listing.held.addAll(copy);
            listing.page = null;
            listing.exhausted = true;
            return listing.held.isNotEmpty;
          }
          var valid = 0;
          final unseen = <Map>[];
          for (final item in sample) {
            final id = '${item['id']}';
            if (!passesFilters(item, id)) continue;
            valid++;
            if (!stream.trackSeen || !_shown.contains(id)) {
              unseen.add(item);
            }
          }
          listing.held.addAll(unseen);
          // Once >90% of the matching pool has already shown in this lap,
          // mark this listing done for the lap rather than oversampling.
          if (valid == 0 || unseen.length * 10 < valid) {
            listing.exhausted = true;
            return listing.held.isNotEmpty;
          }
          if (listing.held.length >= want) return true;
        }
        if (_randomSupported) {
          if (listing.held.isEmpty) listing.exhausted = true;
          return listing.held.isNotEmpty;
        }
      }

      // Shared album (or a server without /api/search/random): read page 1
      // first so small albums finish in one call, and sample random months
      // when a shared album exceeds a single page.
      if (listing.albumId != null &&
          listing.sharedAlbum &&
          listing.page == 1 &&
          listing.months == null) {
        final result = await _search(
          page: 1,
          size: 500,
          albumId: listing.albumId,
          withExif: stream.withExif,
          personId: listing.personId,
          tagId: listing.tagId,
          favorite: stream.favorite,
          takenAfter: stream.takenAfter,
          takenBefore: stream.takenBefore,
          withPeople: stream.excluded.isNotEmpty,
          photosOnly: stream.photosOnly,
        );
        final items = (result['items'] as List).cast<Map>();
        listing.found += items.length;
        final hasMoreSearch = result['nextPage'] != null;
        if (!hasMoreSearch && !stream.ownedOnly) {
          final copy = [...items]..shuffle(_random);
          listing.held.addAll(copy);
          listing.page = null;
          listing.exhausted = true;
          return listing.held.isNotEmpty;
        }
        try {
          final months = await _allTimelineMonths(
            listing,
            favorite: stream.favorite,
            takenAfter: stream.takenAfter,
            takenBefore: stream.takenBefore,
          );
          months.shuffle(_random);
          listing.months = Queue.of(months);
          listing.page = null;
        } catch (_) {
          listing.held.addAll([...items]..shuffle(_random));
          listing.page = result['nextPage'] == null ? null : 2;
          if (listing.page == null) listing.exhausted = true;
          return listing.held.isNotEmpty;
        }
      }

      if (listing.albumId != null &&
          listing.sharedAlbum &&
          listing.months != null) {
        while (listing.months!.isNotEmpty) {
          final month = listing.months!.removeFirst();
          final monthItems = await _sharedAlbumMonthItems(
            listing,
            month,
            stream: stream,
          );
          if (monthItems.isEmpty) continue;
          monthItems.shuffle(_random);
          listing.held.addAll(monthItems);
          if (listing.months!.isEmpty) listing.exhausted = true;
          return true;
        }
        listing.exhausted = true;
        return false;
      }

      return moreChronological(listing);
    }

    Future<void> fillPass({required bool skipSeen}) async {
      for (final listing in stream.listings) {
        listing.fromTimeline = 0;
      }
      final open = [
        for (final listing in stream.listings)
          if (!listing.exhausted || listing.held.isNotEmpty) listing,
      ];
      while (open.isNotEmpty && assets.length < target) {
        final room = target - assets.length;
        final share = room < open.length ? 1 : room ~/ open.length;
        for (final listing in [...open]) {
          var taken = 0;
          while (taken < share && assets.length < target) {
            if (listing.held.isEmpty) {
              if (listing.exhausted) {
                open.remove(listing);
                break;
              }
              final hasMore = stream.shuffle
                  ? await moreShuffled(listing, share - taken)
                  : await moreChronological(listing);
              if (hasMore) continue;
              listing.exhausted = true;
              open.remove(listing);
              break;
            }
            if (!take(
              listing.held.removeFirst(),
              listing,
              skipSeen: skipSeen,
            )) {
              continue;
            }
            taken++;
            if (listing.months != null && stream.ownedOnly) {
              listing.fromTimeline++;
            }
          }
        }
      }
    }

    final firstBatch = stream.batchesRead == 0;
    await fillPass(skipSeen: !firstBatch);
    stream.batchesRead++;

    final allDrained = stream.listings.every(
      (l) => l.exhausted && l.held.isEmpty,
    );
    if (firstBatch && allDrained) {
      stream.singleWindowComplete = true;
    } else {
      stream.singleWindowComplete = false;
      if (allDrained) {
        // Reached the end of a multi-window lap across the full library:
        // start a fresh lap and top up the remaining slots of this window.
        if (stream.trackSeen) {
          _shown.clear();
          for (final a in assets) {
            _shown.add(a.id);
          }
        }
        for (final l in stream.listings) {
          l.resetLap();
        }
        stream.batchesRead = 1;
        if (assets.length < target) {
          await fillPass(skipSeen: true);
        }
      }
    }

    var merged = stream.listings.length > 1;
    for (final listing in stream.listings) {
      if (listing.fromTimeline == 0) continue;
      merged = true;
      log.debug(
        name,
        'album ${listing.albumId}: ${listing.fromTimeline} assets the '
        'search left out, read from its timeline',
      );
    }
    if (stream.shuffle && !stream.singleWindowComplete) {
      assets.shuffle(_random);
    } else if (!stream.shuffle && merged) {
      assets.sort((a, b) => created[b.id]!.compareTo(created[a.id]!));
    }
    return assets;
  }

  /// Every month bucket of an album's timeline inside the date window,
  /// regardless of how many assets the owner search found, for random
  /// month sampling across large shared albums.
  Future<List<String>> _allTimelineMonths(
    _Listing listing, {
    required bool favorite,
    required DateTime? takenAfter,
    required DateTime? takenBefore,
  }) async {
    final buckets = [
      for (final bucket
          in await _timeline(
                'buckets',
                albumId: listing.albumId!,
                personId: listing.personId,
                tagId: listing.tagId,
                favorite: favorite,
              )
              as List)
        if (bucket is Map) bucket,
    ];
    return [
      for (final bucket in buckets)
        if (immichBucketInWindow(
          '${bucket['timeBucket']}',
          takenAfter,
          takenBefore,
        ))
          '${bucket['timeBucket']}',
    ];
  }

  /// One month of a large shared album for shuffled sampling: full search
  /// metadata on Immich 3+ (carrying edits and people), timeline bucket on
  /// Immich before 3.0.
  Future<List<Map>> _sharedAlbumMonthItems(
    _Listing listing,
    String month, {
    required _WindowStream stream,
  }) async {
    if (stream.ownedOnly) {
      final items = await _timelineMonth(
        listing,
        month,
        favorite: stream.favorite,
        takenAfter: stream.takenAfter,
        takenBefore: stream.takenBefore,
      );
      return [...items];
    }
    final start = immichUtc(month);
    if (start == null) return const [];
    final monthStart = start.subtract(const Duration(days: 1));
    final monthEnd = DateTime.utc(start.year, start.month + 1, 2);
    final after =
        stream.takenAfter != null && stream.takenAfter!.isAfter(monthStart)
        ? stream.takenAfter
        : monthStart;
    final before =
        stream.takenBefore != null && stream.takenBefore!.isBefore(monthEnd)
        ? stream.takenBefore
        : monthEnd;
    final out = <Map>[];
    var page = 1;
    while (page <= 20) {
      final res = await _search(
        page: page,
        size: 500,
        albumId: listing.albumId,
        withExif: stream.withExif,
        personId: listing.personId,
        tagId: listing.tagId,
        favorite: stream.favorite,
        takenAfter: after,
        takenBefore: before,
        withPeople: stream.excluded.isNotEmpty,
        photosOnly: stream.photosOnly,
      );
      out.addAll((res['items'] as List).cast<Map>());
      final next = res['nextPage'];
      if (next == null) break;
      page = next is num ? next.toInt() : int.tryParse('$next') ?? (page + 1);
    }
    return out;
  }

  /// Whether an album's search answers only what the key's user and their
  /// partners own. Immich before 3.0 searched no further, so a shared
  /// album showed without the photos anyone else added to it (issue
  /// #1827). Immich before 1.135 is left alone: its search does not know
  /// albums at all, so there is no album listing to complete. A server
  /// that does not say its version counts as one that needs the timeline:
  /// reading it for nothing costs one request for each album.
  Future<bool> _searchIsOwnedOnly() async {
    try {
      final response = await http
          .get(Uri.parse('$_base/api/server/version'), headers: _headers)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return true;
      final version = jsonDecode(response.body) as Map;
      final major = version['major'];
      final minor = version['minor'];
      if (major is! num || minor is! num) return true;
      return major == 2 || (major == 1 && minor >= 135);
    } catch (_) {
      return true;
    }
  }

  /// The months of an album's timeline to read for what its search left
  /// out. The timeline lists every asset in the album whoever owns it, a
  /// month at a time, and takes the same person, tag and favorite filters
  /// as the search. It has no date filter, so the months outside the
  /// window are skipped here and the rest checked in [_timelineMonth].
  ///
  /// With no date window the timeline's own count says whether it holds
  /// more than the search answered, and an album with nothing missing
  /// costs this one request.
  Future<List<String>> _timelineMonths(
    _Listing listing, {
    required bool favorite,
    required DateTime? takenAfter,
    required DateTime? takenBefore,
  }) async {
    final buckets = [
      for (final bucket
          in await _timeline(
                'buckets',
                albumId: listing.albumId!,
                personId: listing.personId,
                tagId: listing.tagId,
                favorite: favorite,
              )
              as List)
        if (bucket is Map) bucket,
    ];
    if (takenAfter == null && takenBefore == null) {
      var held = 0;
      for (final bucket in buckets) {
        held += (bucket['count'] as num?)?.toInt() ?? 0;
      }
      if (held <= listing.found) return const [];
    }
    return [
      for (final bucket in buckets)
        if (immichBucketInWindow(
          '${bucket['timeBucket']}',
          takenAfter,
          takenBefore,
        ))
          '${bucket['timeBucket']}',
    ];
  }

  /// The assets of one [month] of an album's timeline, inside the date
  /// window.
  Future<List<Map>> _timelineMonth(
    _Listing listing,
    String month, {
    required bool favorite,
    required DateTime? takenAfter,
    required DateTime? takenBefore,
  }) async {
    final items = immichBucketItems(
      await _timeline(
        'bucket',
        albumId: listing.albumId!,
        personId: listing.personId,
        tagId: listing.tagId,
        favorite: favorite,
        bucket: month,
      ),
    );
    if (takenAfter == null && takenBefore == null) return items;
    return [
      for (final item in items)
        if (immichUtc(item['fileCreatedAt']) case final at?)
          if ((takenAfter == null || !at.isBefore(takenAfter)) &&
              (takenBefore == null || !at.isAfter(takenBefore)))
            item,
    ];
  }

  /// One answer from an album's timeline: its months with `buckets`, or
  /// the assets of the month [bucket] with `bucket`.
  Future<Object?> _timeline(
    String path, {
    required String albumId,
    String? personId,
    String? tagId,
    bool favorite = false,
    String? bucket,
  }) async {
    final response = await http
        .get(
          Uri.parse('$_base/api/timeline/$path').replace(
            queryParameters: {
              'albumId': albumId,
              'visibility': 'timeline',
              'personId': ?personId,
              'tagId': ?tagId,
              if (favorite) 'isFavorite': 'true',
              'timeBucket': ?bucket,
            },
          ),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    _throwUnlessOk(response, scope: 'asset.read');
    return jsonDecode(response.body);
  }

  /// The ids of every asset carrying any of [tags]: one search per tag,
  /// which Immich answers for the tag and its children alike, so excluding
  /// a parent tag covers the whole branch. The searches take the same
  /// favorite and date window as the playlist's own, since an asset outside
  /// it is never shown anyway. The album, people and tag picks are OR-ed
  /// combinations that cannot narrow a single search, and exclusion has to
  /// win over all of them regardless.
  Future<ImmichSeenSet> _assetsTagged(
    List<ImmichNamed> tags, {
    required bool favorite,
    DateTime? takenAfter,
    DateTime? takenBefore,
  }) async {
    final ids = ImmichSeenSet();
    for (final tag in tags) {
      var page = 1;
      for (var pages = 0; pages < _maxExcludedPages; pages++) {
        final result = await _search(
          page: page,
          size: 500,
          tagId: tag.id,
          favorite: favorite,
          takenAfter: takenAfter,
          takenBefore: takenBefore,
        );
        for (final item in (result['items'] as List).cast<Map>()) {
          ids.add(item['id'] as String);
        }
        final next = result['nextPage'];
        if (next == null) break;
        page = next is num ? next.toInt() : int.tryParse('$next') ?? page + 1;
        if (pages == _maxExcludedPages - 1) {
          log.warn(
            name,
            'excluded tag "${tag.name}" has more assets than the '
            '${_maxExcludedPages * 500} the exclusion reads, so the rest '
            'may still show',
          );
        }
      }
    }
    return ids;
  }

  /// Pages of five hundred an excluded tag's listing stops after. That is
  /// the playlist's own ceiling, and a tag meant to hide a few unsuitable
  /// photos never comes close.
  static const _maxExcludedPages = 20;

  /// Whether a search answer marks the asset as archived, in either
  /// generation's field, for a server that ignored the search's own ask.
  static bool _isArchived(Map item) =>
      item['visibility'] == 'archive' || item['isArchived'] == true;

  /// Whether an asset's `people` list (present with `withPeople`) names
  /// anyone in [ids].
  static bool _carriesAnyOf(Object? people, Set<String> ids) {
    if (people is! List) return false;
    for (final person in people) {
      if (person is Map && ids.contains('${person['id']}')) return true;
    }
    return false;
  }

  /// The streaming URL and headers for a video asset — playback goes
  /// straight to the player, disk never involved.
  Uri videoUri(ImmichAsset asset) =>
      Uri.parse('$_base/api/assets/${asset.id}/video/playback');

  /// The Java heap ceiling to judge videos against; a test sets it.
  @visibleForTesting
  int? javaHeapMaxOverride;
  Future<int?>? _javaHeapMax;

  final _videoFits = <String, bool>{};

  /// Whether this device can afford to play [asset]. The video player
  /// buffers up to fifty seconds of the stream into Java byte arrays, and
  /// on an Echo Show the whole Java heap is 80 MB: one long phone video
  /// ran the heap into the wall and killed the app, for every Immich user
  /// who ever hit one (the crash landed on whatever thread allocated
  /// next, the microphone reader most often). A HEAD on the playback
  /// stream gives its exact size, the listing gave its length, and a
  /// video whose first fifty seconds would not fit the budget is skipped
  /// rather than played. Answered once per video per session; a server
  /// that states no size, or a platform with no heap figure, gets the
  /// benefit of the doubt.
  Future<int?> _videoBytes(ImmichAsset asset) async {
    try {
      return await _videoBytesOf(videoUri(asset), _headers);
    } catch (e) {
      log.warn(name, 'video size unknown for ${asset.id}: $e');
      return null;
    }
  }

  Future<bool> videoFits(ImmichAsset asset) async {
    final known = _videoFits[asset.id];
    if (known != null) return known;
    final heapMax =
        javaHeapMaxOverride ??
        await (_javaHeapMax ??= DeviceDetails.javaHeapMax());
    if (heapMax == null || heapMax <= 0) return true;
    final bytes = await _videoBytes(asset);
    if (bytes == null) return true;
    final fits = immichVideoFits(
      bytes: bytes,
      durationSeconds: asset.durationSeconds,
      heapMax: heapMax,
    );
    _videoFits[asset.id] = fits;
    final mb =
        (immichVideoBufferBytes(bytes, asset.durationSeconds) / (1024 * 1024))
            .round();
    final budgetMb = (immichVideoBudget(heapMax) / (1024 * 1024)).round();
    log.info(
      name,
      fits
          ? 'video ${asset.id}: ~$mb MB buffered of a $budgetMb MB budget'
          : 'video ${asset.id} skipped: ~$mb MB of buffering would not fit '
                'the $budgetMb MB budget this device\'s Java heap allows',
    );
    return fits;
  }

  Map<String, String> get videoHeaders => _headers;

  /// The photo as Immich shows it. Edits made in Immich's editor never
  /// touch the original, and the preview without `edited` is the unedited
  /// one. Photos without edits answer with their usual preview, and
  /// servers older than the editor ignore the parameter.
  Uri _imageUri(ImmichAsset asset) => Uri.parse(
    '$_base/api/assets/${asset.id}/thumbnail?size=preview&edited=true',
  );

  /// An image, from the cache when enabled and present, from the server
  /// otherwise. Returns the bytes either way; disk is an implementation
  /// detail of the cache, not the contract.
  final _imageRequests = <(String, String, String), Future<Uint8List>>{};

  Future<Uint8List> imageBytes(ImmichAsset asset) {
    final warm = _warmImage;
    if (warm != null && warm.$1 == asset.id) {
      _warmImage = null;
      return Future.value(warm.$2);
    }
    final key = (_base, _settings.get(defs.screensaverImmichApiKey), asset.id);
    return _imageRequests.putIfAbsent(key, () async {
      try {
        return await _readImage(asset, _imageUri(asset), _headers);
      } finally {
        _imageRequests.remove(key);
      }
    });
  }

  Future<Uint8List> _readImage(
    ImmichAsset asset,
    Uri uri,
    Map<String, String> headers,
  ) async {
    final caching = _settings.get(defs.screensaverImmichCache);
    File? cached;
    if (caching) {
      final edit = asset.edit == null ? '' : '_${asset.edit}';
      cached = File('${(await _cacheDir()).path}/${asset.id}$edit.img');
      if (await cached.exists()) {
        // Touch so eviction's "oldest" means least-recently-shown, not
        // first-ever-downloaded.
        unawaited(cached.setLastModified(DateTime.now()).catchError((_) {}));
        return cached.readAsBytes();
      }
    }
    final response = await http
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 30));
    _throwUnlessOk(response, scope: 'asset.view');
    final bytes = response.bodyBytes;
    // Checked again: the cache may have been turned off and cleared while
    // this download ran.
    if (cached != null && _settings.get(defs.screensaverImmichCache)) {
      try {
        // Write-then-rename so a torn download never poses as a cache hit.
        final part = File('${cached.path}.part');
        await part.writeAsBytes(bytes, flush: true);
        await part.rename(cached.path);
        unawaited(_evict());
      } catch (e) {
        log.warn(name, 'cache write failed: $e');
      }
    }
    return bytes;
  }

  /// Per-asset details for the metadata overlay, in display-ready lines.
  /// Small in-memory cache: a looping playlist re-shows the same assets, and
  /// the answers never change mid-session.
  final _details = <String, Map<String, String>>{};

  /// The metadata overlay's lines for [asset]: any of `album`, `date`,
  /// `camera`, `settings` (focal length / aperture / ISO) and `location`,
  /// absent when the asset does not carry them. `fileName` and `taken` (ISO
  /// 8601) come along for the remote API. Errors return what is known
  /// (possibly nothing): the overlay is decoration, and a failed lookup must
  /// never disturb the slideshow.
  int _detailsGeneration = 0;
  Object? _detailsScope;
  final _detailRequests = <(int, String), Future<Map<String, String>>>{};

  Future<Map<String, String>> assetDetails(ImmichAsset asset) {
    // Read settings here too: their event can arrive after a caller requests
    // details for the newly selected connection or metadata configuration.
    final scope = (
      _base,
      _settings.get(defs.screensaverImmichApiKey),
      _settings.get(defs.screensaverImmichMetadata),
      _settings.get(defs.screensaverImmichMetadataAlbum),
      effectiveAlbumScope(),
      _settings.get(defs.screensaverImmichAlbumName),
    );
    if (scope != _detailsScope) {
      _detailsScope = scope;
      _detailsGeneration++;
      _details.clear();
    }
    final generation = _detailsGeneration;
    final key = (generation, asset.id);
    return _detailRequests.putIfAbsent(key, () async {
      try {
        return await _readDetails(asset, generation);
      } finally {
        _detailRequests.remove(key);
      }
    });
  }

  Future<Map<String, String>> _readDetails(
    ImmichAsset asset,
    int generation,
  ) async {
    final cached = _details[asset.id];
    if (cached != null) return cached;
    final out = <String, String>{};
    try {
      final response = await http
          .get(Uri.parse('$_base/api/assets/${asset.id}'), headers: _headers)
          .timeout(const Duration(seconds: 10));
      _throwUnlessOk(response, scope: 'asset.read');
      final detail = jsonDecode(response.body) as Map<String, dynamic>;
      final exif = (detail['exifInfo'] as Map<String, dynamic>?) ?? const {};

      final when = exif['dateTimeOriginal'] ?? detail['localDateTime'] ?? '';
      final date = DateTime.tryParse('$when');
      if (date != null) {
        out['date'] = _formatDate(date);
        // localDateTime is the camera's clock with a UTC mark that is not
        // true, so the mark goes.
        out['taken'] = exif['dateTimeOriginal'] == null
            ? date.toIso8601String().replaceFirst(RegExp(r'Z$'), '')
            : date.toIso8601String();
      }
      final fileName = '${detail['originalFileName'] ?? ''}';
      if (fileName.isNotEmpty) out['fileName'] = fileName;

      final camera = photoCameraLine(
        '${exif['make'] ?? ''}',
        '${exif['model'] ?? ''}',
      );
      if (camera != null) out['camera'] = camera;
      final shot = photoExposureLine(
        focalLength: exif['focalLength'] is num
            ? exif['focalLength'] as num
            : null,
        fNumber: exif['fNumber'] is num ? exif['fNumber'] as num : null,
        iso: exif['iso'] is num ? exif['iso'] as num : null,
      );
      if (shot != null) out['settings'] = shot;

      final location = <String>[
        for (final key in ['city', 'state', 'country'])
          if ('${exif[key] ?? ''}'.trim().isNotEmpty) '${exif[key]}'.trim(),
      ];
      if (location.isNotEmpty) out['location'] = location.join(', ');

      // The caption (issue #1290) rides in the same response, so turning
      // it on costs no request of its own.
      final description = '${exif['description'] ?? ''}'.trim();
      if (description.isNotEmpty) out['description'] = description;

      // The album line: the one configured album when exactly one is
      // picked, else the album the asset belongs to, its own request, with
      // a picked album preferred over any other it is also in. Turned off,
      // the line costs nothing at all: the extra request is never made.
      if (immichMetadataFieldOn(_settings, 'album')) {
        final picks = _effectiveAlbumPicks();
        if (picks.length == 1 && picks.single.name.isNotEmpty) {
          out['album'] = picks.single.name;
        } else {
          final albums = await http
              .get(
                Uri.parse('$_base/api/albums?assetId=${asset.id}'),
                headers: _headers,
              )
              .timeout(const Duration(seconds: 10));
          if (albums.statusCode == 200) {
            final list = (jsonDecode(albums.body) as List).cast<Map>();
            final picked = {
              for (final p in picks) p.id,
              if (picks.isEmpty)
                for (final p in decodeImmichNamed(
                  _settings.get(defs.screensaverImmichSharedAlbums),
                ))
                  p.id,
            };
            final album = list.firstWhere(
              (a) => picked.contains('${a['id']}'),
              orElse: () => list.isEmpty ? const {} : list.first,
            );
            if (album.isNotEmpty) {
              out['album'] = '${album['albumName'] ?? ''}';
            }
          }
        }
      }
    } catch (e) {
      log.debug(name, 'asset details failed (${asset.id}): $e');
      return out; // uncached, so a transient failure retries next loop
    }
    if (_details.length > 300) _details.clear();
    if (generation == _detailsGeneration) _details[asset.id] = out;
    return out;
  }

  /// Faces found in each asset, kept for the session: a looping playlist
  /// shows the same photos again and their faces rarely change. Only
  /// answers that found faces are kept here. A photo without faces goes in
  /// [_facelessAt] instead, so a face detected later is still picked up.
  final _faces = <String, List<Rect>>{};
  final _facelessAt = <String, DateTime>{};

  /// When the key was last refused face.read. Until [faceRetry] passes no
  /// slide asks again, and a permission granted later is picked up after.
  DateTime? _facesRefusedAt;
  Object? _facesScope;
  int _facesGeneration = 0;
  final _faceRequests = <(int, String), Future<List<Rect>>>{};

  /// How long a photo without faces, or a key without face.read, waits
  /// before it is asked about again.
  static const faceRetry = Duration(minutes: 30);

  /// The faces Immich detected in [asset], each as fractions of the photo
  /// (0 to 1 across and down), for Crop around faces. Empty when the photo
  /// has none, the key lacks face.read or the server did not answer: the
  /// crop then stays centered. Never throws.
  Future<List<Rect>> faces(ImmichAsset asset) {
    final scope = (_base, _settings.get(defs.screensaverImmichApiKey));
    if (scope != _facesScope) {
      _facesScope = scope;
      _facesGeneration++;
      _faces.clear();
      _facelessAt.clear();
      _facesRefusedAt = null;
    }
    final known = _faces[asset.id];
    if (known != null) return Future.value(known);
    final now = clock();
    bool recent(DateTime? at) => at != null && now.difference(at) < faceRetry;
    if (recent(_facesRefusedAt) || recent(_facelessAt[asset.id])) {
      return Future.value(const []);
    }
    final generation = _facesGeneration;
    final key = (generation, asset.id);
    return _faceRequests.putIfAbsent(key, () async {
      try {
        return await _readFaces(asset, generation);
      } finally {
        _faceRequests.remove(key);
      }
    });
  }

  Future<List<Rect>> _readFaces(ImmichAsset asset, int generation) async {
    final List<Rect> found;
    try {
      final response = await http
          .get(Uri.parse('$_base/api/faces?id=${asset.id}'), headers: _headers)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 403) {
        if (generation == _facesGeneration) {
          if (_facesRefusedAt == null) {
            log.info(
              name,
              'the API key lacks face.read, so photos crop around the '
              'center',
            );
          }
          _facesRefusedAt = clock();
        }
        return const [];
      }
      _throwUnlessOk(response, scope: 'face.read');
      found = immichFaceBoxes(jsonDecode(response.body));
    } catch (e) {
      // Uncached: a server that was slow or away is asked on the next lap.
      log.debug(name, 'faces failed (${asset.id}): $e');
      return const [];
    }
    if (generation != _facesGeneration) return found;
    _facesRefusedAt = null;
    if (found.isEmpty) {
      if (_facelessAt.length > 2000) _facelessAt.clear();
      _facelessAt[asset.id] = clock();
    } else {
      if (_faces.length > 2000) _faces.clear();
      _faces[asset.id] = found;
    }
    return found;
  }

  // Localized via the device locale (issue #108): "August 2, 2026" on an
  // American device, "2 augustus 2026" on a Dutch one.
  static String _formatDate(DateTime date) => longDate(date);

  Directory? _cacheDirMemo;

  Future<Directory> _cacheDir() async {
    if (_cacheDirMemo != null) return _cacheDirMemo!;
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/immich_cache');
    await dir.create(recursive: true);
    return _cacheDirMemo = dir;
  }

  /// Delete every cached item. The memo goes too, so the next write
  /// creates the folder again instead of failing on the deleted one.
  Future<void> _clearCache() async {
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory('${support.path}/immich_cache');
      _cacheDirMemo = null;
      if (await dir.exists()) {
        await dir.delete(recursive: true);
        log.info(name, 'local cache cleared');
      }
    } catch (e) {
      log.warn(name, 'cache clear failed: $e');
    }
  }

  Future<List<File>> _cacheFiles() async {
    final dir = await _cacheDir();
    if (!await dir.exists()) return const [];
    return [
      await for (final entry in dir.list())
        if (entry is File && entry.path.endsWith('.img')) entry,
    ];
  }

  Future<Map<String, Object?>> cacheStats() async {
    var bytes = 0;
    final files = await _cacheFiles();
    for (final file in files) {
      try {
        bytes += await file.length();
      } catch (_) {}
    }
    return {'items': files.length, 'bytes': bytes};
  }

  /// Drop the oldest items until the cache fits the configured cap.
  Future<void> _evict() async {
    final max = _settings.get(defs.screensaverImmichCacheMax).toInt();
    if (max <= 0) return;
    final files = await _cacheFiles();
    if (files.length <= max) return;
    final dated = <(File, DateTime)>[];
    for (final file in files) {
      try {
        dated.add((file, (await file.stat()).modified));
      } catch (_) {}
    }
    dated.sort((a, b) => a.$2.compareTo(b.$2));
    for (final (file, _) in dated.take(dated.length - max)) {
      try {
        await file.delete();
      } catch (_) {}
    }
  }
}

class _ApiException implements Exception {
  const _ApiException(this.status, this.message, {this.path, this.scope});

  final int status;
  final String message;

  /// The endpoint that answered, so a logged failure identifies itself
  /// without instrumenting a reverse proxy (issue #222).
  final String? path;

  /// The Immich permission the endpoint checks, when known.
  final String? scope;

  @override
  String toString() =>
      'HTTP $status${path == null ? '' : ' on $path'}: $message';
}

/// The stream's total size in bytes. Asked with a one byte range: the
/// 206 answer's Content-Range carries the total and costs one byte,
/// where a HEAD comes back through the Dart HTTP client with its length
/// zeroed. A server that ignores the range answers 200 with the length
/// in Content-Length, and the body is dropped unread either way. Null
/// when the server did not say.
Future<int?> _videoBytesOf(Uri uri, Map<String, String> headers) async {
  final client = http.Client();
  try {
    final request = http.Request('GET', uri)
      ..headers.addAll(headers)
      ..headers['range'] = 'bytes=0-0';
    final response = await client
        .send(request)
        .timeout(const Duration(seconds: 10));
    final total = immichContentRangeTotal(response.headers['content-range']);
    if (total != null) return total;
    if (response.statusCode == 200) {
      final length = int.tryParse(response.headers['content-length'] ?? '');
      if (length != null && length > 0) return length;
    }
    return null;
  } finally {
    client.close();
  }
}

/// The total behind a Content-Range header ("bytes 0-0/7567107"), or null
/// when absent, unknown ("*") or not a positive number.
int? immichContentRangeTotal(String? header) {
  if (header == null) return null;
  final slash = header.lastIndexOf('/');
  if (slash < 0) return null;
  final total = int.tryParse(header.substring(slash + 1).trim());
  return total != null && total > 0 ? total : null;
}

/// The window the video player buffers ahead: ExoPlayer's default of fifty
/// seconds, which it fills as fast as the network delivers.
const immichVideoBufferWindowSeconds = 50;

/// The share of the Java heap a video's buffering may take. The rest is
/// the app's own Java side, and the headroom the crash reports showed it
/// needs.
const immichVideoHeapShare = 0.4;

/// A video's length in seconds from Immich's listing: a count of
/// milliseconds from Immich 3, hours:minutes:seconds.fraction from the
/// releases before it; null when absent or unreadable.
double? immichDurationSeconds(Object? raw) {
  if (raw is num) return raw > 0 ? raw / 1000 : null;
  if (raw is! String || raw.isEmpty) return null;
  final parts = raw.split(':');
  if (parts.length < 2 || parts.length > 3) return null;
  var seconds = 0.0;
  for (final part in parts) {
    final value = double.tryParse(part.trim());
    if (value == null) return null;
    seconds = seconds * 60 + value;
  }
  return seconds > 0 ? seconds : null;
}

/// How many bytes of a [bytes]-long stream the player buffers at once: the
/// whole stream when it is shorter than the window, else the window's
/// share of it, assuming a steady bitrate. No length known means the
/// whole stream, the cautious reading.
double immichVideoBufferBytes(int bytes, double? durationSeconds) {
  if (durationSeconds == null ||
      durationSeconds <= immichVideoBufferWindowSeconds) {
    return bytes.toDouble();
  }
  return bytes * immichVideoBufferWindowSeconds / durationSeconds;
}

/// Heaps this small (an Echo Show's 80 MB) carry the whole app in the
/// other sixty percent already; with the camera, the Bluetooth proxy and
/// the wake word on, a forty percent video ran them into GC thrash and
/// finalizer timeouts. They get a quarter instead.
const immichSmallHeapBytes = 96 * 1024 * 1024;
const immichSmallHeapShare = 0.25;

double immichVideoBudget(int heapMax) =>
    heapMax *
    (heapMax <= immichSmallHeapBytes
        ? immichSmallHeapShare
        : immichVideoHeapShare);

/// Whether a video's buffering fits the heap budget.
bool immichVideoFits({
  required int bytes,
  required double? durationSeconds,
  required int heapMax,
}) =>
    immichVideoBufferBytes(bytes, durationSeconds) <=
    immichVideoBudget(heapMax);
