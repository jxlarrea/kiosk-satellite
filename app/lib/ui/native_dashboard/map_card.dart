import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show kDoubleTapSlop, kDoubleTapTimeout;
import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../compass/compass_touch_claims.dart';
import '../mdi_icon.dart';
import '../resized_image.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'settings_schema.dart' show settingColor;

/// A map tile's size in logical pixels at its own zoom.
const mapTileSize = 256.0;

/// The zooms a map goes between: the whole world to a street.
const mapMinZoom = 1.0;
const mapMaxZoom = 19.0;

/// The zoom a map shows one place at, and the closest it fits several, as
/// Home Assistant's map card.
const mapDefaultZoom = 14.0;

/// A marker's color when its entity names none: Home Assistant's blue.
const mapMarkerColor = Color(0xFF03A9F4);

/// A zone's color when it names none: orange, gray for a passive zone.
const mapZoneColor = Color(0xFFFF9800);
const mapPassiveZoneColor = Color(0xFF9E9E9E);

/// The earth's circumference at the equator, in meters.
const _earth = 40075016.686;

/// [lat] and [lon] in Web Mercator: both 0 to 1, from the top left of the
/// world map.
Offset mapWorld(double lat, double lon) {
  final l = lat.clamp(-85.05112878, 85.05112878) * math.pi / 180;
  return Offset(
    (lon + 180) / 360,
    (1 - math.log(math.tan(l) + 1 / math.cos(l)) / math.pi) / 2,
  );
}

/// [meters] at latitude [lat] in world units, the width of the world map
/// being 1.
double mapMetersToWorld(double meters, double lat) =>
    meters / (_earth * math.cos(lat * math.pi / 180).abs().clamp(.01, 1));

/// The center and zoom that show every box of [boxes], in world units, in
/// a map [size] across with [pad] around them, no closer than [maxZoom].
({Offset center, double zoom}) mapFit(
  List<Rect> boxes,
  Size size, {
  double pad = 56,
  double maxZoom = mapDefaultZoom,
}) {
  final all = boxes.reduce((a, b) => a.expandToInclude(b));
  final w = math.max(size.width - pad * 2, 32.0);
  final h = math.max(size.height - pad * 2, 32.0);
  double log2(double v) => math.log(v) / math.ln2;
  var zoom = maxZoom;
  if (all.width > 0) zoom = math.min(zoom, log2(w / (all.width * mapTileSize)));
  if (all.height > 0) {
    zoom = math.min(zoom, log2(h / (all.height * mapTileSize)));
  }
  return (center: all.center, zoom: zoom.clamp(mapMinZoom, mapMaxZoom));
}

/// The map style a card draws: OpenStreetMap's map as it is (`light`),
/// turned dark (`dark`), gray (`gray`) or softened (`muted`), or `custom`,
/// a tile server of the user's own. `auto`, the default, is light or dark
/// as the skin. Home Assistant's `theme_mode`, with its older `dark_mode`.
String mapStyle(Map<String, Object?> config, {required bool dark}) =>
    switch (config['theme_mode']) {
      'light' => 'light',
      'dark' => 'dark',
      'gray' => 'gray',
      'muted' => 'muted',
      'custom' when '${config['tile_url'] ?? ''}'.contains('{z}') => 'custom',
      _ => config['dark_mode'] == true || dark ? 'dark' : 'light',
    };

/// Where the tile [x], [y] at zoom [z] comes from: Home Assistant's own
/// OpenStreetMap tiles, a path on Home Assistant (2026.9 and later), as
/// its map uses them, or the card's own `tile_url` with `{z}`, `{x}`,
/// `{y}`, and `{r}` for `@2x` on sharp screens and `{s}` for a server.
String mapTileUrl(
  Map<String, Object?> config, {
  required bool dark,
  required bool retina,
  required int z,
  required int x,
  required int y,
}) {
  if (mapStyle(config, dark: dark) == 'custom') {
    return '${config['tile_url']}'
        .replaceAll('{z}', '$z')
        .replaceAll('{x}', '$x')
        .replaceAll('{y}', '$y')
        .replaceAll('{r}', retina ? '@2x' : '')
        .replaceAll('{s}', 'abc'[(x + y) % 3]);
  }
  return '/api/map_tiles/raster/$z/$x/$y.png';
}

/// The colors a map [style] turns OpenStreetMap's tiles into, as a color
/// matrix, or null to draw them as they are. Dark is the map inverted with
/// its hues turned back, as Home Assistant darkens it.
List<double>? mapStyleMatrix(String style) => switch (style) {
  'dark' => _multiply(_brightness(.85), _multiply(_hueRotate(180), _invert)),
  'gray' => _multiply(_brightness(1.02), _saturation(0)),
  'muted' => _multiply(_lighten(.18), _saturation(.35)),
  _ => null,
};

const _invert = <double>[
  -1, 0, 0, 0, 255, //
  0, -1, 0, 0, 255, //
  0, 0, -1, 0, 255, //
  0, 0, 0, 1, 0,
];

List<double> _brightness(double k) => [
  k, 0, 0, 0, 0, //
  0, k, 0, 0, 0, //
  0, 0, k, 0, 0, //
  0, 0, 0, 1, 0,
];

/// Towards white by [k], 0 to 1.
List<double> _lighten(double k) => [
  1 - k, 0, 0, 0, 255 * k, //
  0, 1 - k, 0, 0, 255 * k, //
  0, 0, 1 - k, 0, 255 * k, //
  0, 0, 0, 1, 0,
];

List<double> _saturation(double s) {
  const r = .2126, g = .7152, b = .0722;
  return [
    r + (1 - r) * s, g - g * s, b - b * s, 0, 0, //
    r - r * s, g + (1 - g) * s, b - b * s, 0, 0, //
    r - r * s, g - g * s, b + (1 - b) * s, 0, 0, //
    0, 0, 0, 1, 0,
  ];
}

/// The SVG `hueRotate` matrix.
List<double> _hueRotate(double degrees) {
  final a = degrees * math.pi / 180, c = math.cos(a), s = math.sin(a);
  return [
    .213 + c * .787 - s * .213,
    .715 - c * .715 - s * .715,
    .072 - c * .072 + s * .928,
    0,
    0,
    .213 - c * .213 + s * .143,
    .715 + c * .285 + s * .140,
    .072 - c * .072 - s * .283,
    0,
    0,
    .213 - c * .213 - s * .787,
    .715 - c * .715 + s * .715,
    .072 + c * .928 + s * .072,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ];
}

/// [a] applied after [b], both 4 by 5 color matrices.
List<double> _multiply(List<double> a, List<double> b) => [
  for (var row = 0; row < 4; row++)
    for (var col = 0; col < 5; col++)
      a[row * 5] * b[col] +
          a[row * 5 + 1] * b[5 + col] +
          a[row * 5 + 2] * b[10 + col] +
          a[row * 5 + 3] * b[15 + col] +
          (col == 4 ? a[row * 5 + 4] : 0),
];

final _mapWhitespace = RegExp(r'\s+');

/// The letters a marker shows for [name] with no picture, as Home
/// Assistant's: the first letter of up to three words.
String mapInitials(String name) => [
  for (final w in name.trim().split(_mapWhitespace))
    if (w.isNotEmpty) w.characters.first,
].take(3).join().toUpperCase();

num? _number(Object? v) {
  final n = v is num ? v : num.tryParse('${v ?? ''}');
  return n != null && n.isFinite ? n : null;
}

/// Whether [s] says where it is: a `latitude` and a `longitude`.
bool mapHasPosition(EntityState? s) =>
    s != null &&
    _number(s.attributes['latitude']) != null &&
    _number(s.attributes['longitude']) != null;

/// One entity on a map: where it is, and how it draws.
class MapPlace {
  MapPlace({
    required this.id,
    required this.lat,
    required this.lon,
    required this.name,
    required this.label,
    required this.icon,
    required this.color,
    this.picture,
    this.zone = false,
    this.radius = 0,
    this.passive = false,
    this.accuracy,
    this.focus = true,
  }) : world = mapWorld(lat, lon);

  final String id;
  final double lat;
  final double lon;
  final Offset world;
  final String name;
  final String label;
  final String icon;
  final Color color;
  final String? picture;
  final bool zone;

  /// A zone's radius, in meters.
  final double radius;
  final bool passive;

  /// How far off a tracker's position may be, in meters.
  final double? accuracy;

  /// Whether the map fits it in view.
  final bool focus;

  /// What the map fits in view for it: its spot, or a zone's whole circle.
  Rect get box => zone && radius > 0
      ? Rect.fromCircle(center: world, radius: mapMetersToWorld(radius, lat))
      : Rect.fromLTWH(world.dx, world.dy, 0, 0);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MapPlace &&
          other.id == id &&
          other.lat == lat &&
          other.lon == lon &&
          other.name == name &&
          other.label == label &&
          other.icon == icon &&
          other.color == color &&
          other.picture == picture &&
          other.zone == zone &&
          other.radius == radius &&
          other.passive == passive &&
          other.accuracy == accuracy &&
          other.focus == focus;

  @override
  int get hashCode => Object.hash(
    id,
    lat,
    lon,
    name,
    label,
    icon,
    color,
    picture,
    zone,
    radius,
    passive,
    accuracy,
    focus,
  );
}

/// The places a Map card's [rows] are at now: each row's entity with a
/// `latitude` and `longitude`, a zone with its radius. A row can name its
/// marker's `name`, `label`, `icon` and `color`, and `focus: false` keeps
/// it out of the fit. A marker with no name of its own takes [nameOf]'s
/// for its entity, Home Assistant's full name when there is none.
List<MapPlace> mapPlaces(
  List<Map<String, Object?>> rows,
  EntityState? Function(String id) state, {
  String? Function(EntityState state)? nameOf,
}) => [
  for (final row in rows)
    if (state('${row['entity']}') case final s?)
      if ((
            _number(s.attributes['latitude']),
            _number(s.attributes['longitude']),
          )
          case (final num lat, final num lon))
        _place(row, s, lat.toDouble(), lon.toDouble(), nameOf),
];

MapPlace _place(
  Map<String, Object?> row,
  EntityState s,
  double lat,
  double lon,
  String? Function(EntityState state)? nameOf,
) {
  final zone = s.domain == 'zone';
  final passive = s.attributes['passive'] == true;
  final name =
      (row['name'] is String && (row['name'] as String).trim().isNotEmpty
          ? row['name'] as String
          : null) ??
      nameOf?.call(s) ??
      s.friendlyName;
  final label = row['label'];
  return MapPlace(
    id: s.entityId,
    lat: lat,
    lon: lon,
    name: name,
    label: label is String && label.isNotEmpty ? label : mapInitials(name),
    icon:
        textOf(row['icon']) ??
        s.icon ??
        (zone ? 'mdi:map-marker-radius' : domainIcon(s)),
    color:
        settingColor(row['color']) ??
        (zone
            ? (passive ? mapPassiveZoneColor : mapZoneColor)
            : mapMarkerColor),
    picture: s.entityPicture,
    zone: zone,
    radius: _number(s.attributes['radius'])?.toDouble() ?? 0,
    passive: passive,
    accuracy: _number(s.attributes['gps_accuracy'])?.toDouble(),
    focus: row['focus'] != false,
  );
}

/// The level a map at [zoom] takes its tiles from: the nearest one.
int mapTileLevel(double zoom) =>
    zoom.round().clamp(mapMinZoom.toInt(), mapMaxZoom.toInt());

/// The columns and rows of level [z] a map [size] across shows around
/// [center] at [zoom]. Columns run past the world's edges, where the map
/// repeats. Rows stop at them.
({int x0, int x1, int y0, int y1}) mapTileRange(
  Offset center,
  double zoom,
  Size size,
  int z,
) {
  final n = 1 << z;
  final scale = mapTileSize * math.pow(2, zoom);
  final w = size.width / 2 / scale, h = size.height / 2 / scale;
  return (
    x0: ((center.dx - w) * n).floor(),
    x1: ((center.dx + w) * n).floor(),
    y0: math.max(0, ((center.dy - h) * n).floor()),
    y1: math.min(n - 1, ((center.dy + h) * n).floor()),
  );
}

/// Where a map looks: its center, in world units, and its zoom. What draws
/// the map listens to it, so a finger moving the map paints it again
/// without building it again.
class MapCamera extends ChangeNotifier {
  Offset get center => _center;
  Offset _center = const Offset(.5, .5);

  double get zoom => _zoom;
  double _zoom = mapDefaultZoom;

  int get revision => _revision;
  int _revision = 0;

  /// A world unit in logical pixels.
  double get scale => mapTileSize * math.pow(2, _zoom).toDouble();

  /// Looks at [center] with [zoom]. [quiet] tells no listener, for a move
  /// made while the map builds, which draws it anyway.
  void move(Offset center, double zoom, {bool quiet = false}) {
    if (center == _center && zoom == _zoom) return;
    _center = center;
    _zoom = zoom;
    _revision++;
    if (!quiet) notifyListeners();
  }
}

class _MapTile {
  _MapTile(this.z, this.x, this.y);

  final int z, x, y;
  ImageProvider? provider;
  ImageInfo? info;
  bool wanted = false;
  bool loading = false;

  /// The last try failed. It is tried again a few times while in view.
  bool failed = false;
  int failures = 0;

  /// Its turn to load: lower goes first.
  double order = 0;
}

/// The tiles of one map: the ones in view, loaded in order, and let go as
/// they leave it.
///
/// The level above loads first, whose few tiles cover the map, then the
/// map's own level from the middle out. Only so many load at once, so a
/// tile that left the view before its turn, as in a fling or a pinch
/// through several levels, is never asked for. Requests are cheap side by
/// side even on a slow kiosk, so the limit is high enough to fill a small
/// screen in two rounds.
class MapTiles extends ChangeNotifier {
  MapTiles({required this.source, this.parallel = 16});

  /// The picture of tile [x], [y] of level [z], or null with none to load.
  final ImageProvider? Function(int z, int x, int y) source;

  /// How many tiles load at once.
  final int parallel;

  /// How often a tile is tried before it is left out.
  static const _tries = 3;

  final _tiles = <int, _MapTile>{};
  var _queue = <_MapTile>[];
  int _loading = 0;
  int _revision = 0;
  bool _pumping = false;
  bool _quiet = false;
  bool _disposed = false;
  Timer? _retry;
  ({Offset center, double zoom, Size size})? _view;

  static int _key(int z, int x, int y) => (z * 0x100000 + x) * 0x100000 + y;

  /// Monotonic counter bumped whenever loaded tiles change.
  int get revision => _revision;

  /// How many tiles are loading now.
  int get loading => _loading;

  /// How many tiles it holds: in view, or on their way.
  int get held => _tiles.length;

  /// The tile [x], [y] of level [z] when it is loaded.
  ui.Image? image(int z, int x, int y) => _tiles[_key(z, x, y)]?.info?.image;

  /// Takes the tiles a map [size] across shows around [center] at [zoom]:
  /// its level's and the level above's, which draws while they load. The
  /// rest are let go. Tells no listener: whoever moves the map draws it.
  void show(Offset center, double zoom, Size size) {
    if (_disposed || size.isEmpty) return;
    _view = (center: center, zoom: zoom, size: size);
    for (final t in _tiles.values) {
      t.wanted = false;
    }
    final queue = <_MapTile>[];
    final z = mapTileLevel(zoom);
    for (final level in [if (z > 1) z - 1, z]) {
      final n = 1 << level;
      final r = mapTileRange(center, zoom, size, level);
      final mx = center.dx * n - .5, my = center.dy * n - .5;
      for (var y = r.y0; y <= r.y1; y++) {
        for (var x = r.x0; x <= r.x1; x++) {
          final wx = ((x % n) + n) % n;
          final t = _tiles.putIfAbsent(
            _key(level, wx, y),
            () => _MapTile(level, wx, y),
          );
          if (t.wanted) continue;
          t.wanted = true;
          if (t.info != null || t.loading || t.failed) continue;
          final dx = x - mx, dy = y - my;
          t.order = (level == z ? 1e9 : 0) + dx * dx + dy * dy;
          queue.add(t);
        }
      }
    }
    _tiles.removeWhere((_, t) {
      // One on its way stays until it lands, so the count of loads holds.
      if (t.wanted || t.loading) return false;
      t.info?.dispose();
      t.info = null;
      return true;
    });
    // What the image cache holds shows at once, ahead of the line.
    final cache = PaintingBinding.instance.imageCache;
    final held = <_MapTile>[];
    queue.removeWhere((t) {
      final provider = t.provider ??= source(t.z, t.x, t.y);
      if (provider == null) {
        t.failed = true;
        t.failures = _tries;
        return true;
      }
      final status = cache.statusForKey(provider);
      if (!status.tracked || status.pending) return false;
      held.add(t);
      return true;
    });
    // The next to load is the last, which is cheap to take.
    queue.sort((a, b) => b.order.compareTo(a.order));
    _queue = queue;
    _quiet = true;
    held.forEach(_load);
    _pump();
    _quiet = false;
  }

  /// Lets every tile go, for a map whose tiles now come from elsewhere.
  void reset() {
    if (_tiles.isNotEmpty) _revision++;
    for (final t in _tiles.values) {
      t.info?.dispose();
      t.info = null;
    }
    // Those on their way find themselves gone when they land.
    _tiles.clear();
    _queue = [];
  }

  void _pump() {
    if (_pumping || _disposed) return;
    _pumping = true;
    while (_loading < parallel && _queue.isNotEmpty) {
      final t = _queue.removeLast();
      if (t.wanted && !t.loading && !t.failed && t.info == null) _load(t);
    }
    _pumping = false;
  }

  void _load(_MapTile t) {
    final key = _key(t.z, t.x, t.y);
    t.loading = true;
    _loading++;
    final stream = t.provider!.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    void landed() {
      t.loading = false;
      _loading--;
      stream.removeListener(listener);
    }

    listener = ImageStreamListener(
      (info, _) {
        if (!t.loading) {
          info.dispose();
          return;
        }
        landed();
        final mine = identical(_tiles[key], t);
        if (_disposed || !mine || !t.wanted) {
          info.dispose();
          if (mine) _tiles.remove(key);
        } else {
          t.info = info;
          t.failures = 0;
          _revision++;
          if (!_quiet) notifyListeners();
        }
        _pump();
      },
      onError: (error, _) {
        if (!t.loading) return;
        landed();
        t.failed = true;
        // A tile the server does not have stays missing: a Home Assistant
        // older than its map tiles, or a level past a server's last.
        final missing =
            error is NetworkImageLoadException && error.statusCode == 404;
        t.failures = missing ? _tries : t.failures + 1;
        if (!_disposed && identical(_tiles[key], t)) {
          if (!t.wanted) {
            _tiles.remove(key);
          } else if (t.failures < _tries) {
            _retry ??= Timer(const Duration(seconds: 4), _tryAgain);
          }
        }
        _pump();
      },
    );
    stream.addListener(listener);
  }

  /// Asks again for the tiles in view that failed, as when Home Assistant
  /// was not there yet.
  void _tryAgain() {
    _retry = null;
    final view = _view;
    if (_disposed || view == null) return;
    var any = false;
    for (final t in _tiles.values) {
      if (t.failed && t.failures < _tries) {
        t.failed = false;
        any = true;
      }
    }
    if (!any) return;
    show(view.center, view.zoom, view.size);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    reset();
    super.dispose();
  }
}

/// Home Assistant's map card: the card's entities on a street map, zones as
/// circles, with where they went over `hours_to_show`. It pans and zooms
/// with a finger, and opens full screen.
class MapCard extends StatelessWidget {
  const MapCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final m = scope.metrics;
    final title = card.config['title'];
    final titled = title is String && title.trim().isNotEmpty;
    final editing = scope.preview || scope.manager.editor.value != null;
    final map = ClipRRect(
      // Under a title, only its foot meets the card's corners. Notebook's
      // are square and [CardShell] clips to its ink.
      borderRadius: scope.theme.sketch
          ? BorderRadius.zero
          : titled
          ? BorderRadius.vertical(bottom: Radius.circular(m.radius))
          : BorderRadius.circular(m.radius),
      child: MapView(
        card: card,
        scope: scope,
        interactive: !editing && card.config['interactive'] != false,
        tappable: !editing,
        fullscreen: !editing && card.config['show_fullscreen'] != false,
      ),
    );
    return CardShell(
      scope: scope,
      child: titled
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(m.pad, m.pad - 4, m.pad, 8),
                  child: Text(
                    title.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: scope.titleText,
                  ),
                ),
                Expanded(child: map),
              ],
            )
          : map,
    );
  }
}

/// [card]'s map over the whole screen, always panned and zoomed by hand,
/// with a button that closes it. It starts with the [trails] its card drew.
/// [tappable] is whether a tap on a marker opens its more info.
Future<void> showFullscreenMap(
  BuildContext context,
  DashboardCard card,
  CardScope scope, {
  Map<String, List<Offset>>? trails,
  bool tappable = true,
}) {
  final theme = dashboardMaterialTheme(Theme.of(context), scope.theme);
  return Navigator.of(context, rootNavigator: true).push<void>(
    PageRouteBuilder<void>(
      // The map covers the dashboard, which is not drawn under it: a pan
      // draws the map alone.
      opaque: true,
      transitionDuration: const Duration(milliseconds: 180),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (route, _, _) => Theme(
        data: theme,
        child: Material(
          color: scope.theme.background,
          child: MapView(
            card: card,
            scope: scope,
            interactive: true,
            tappable: tappable,
            trails: trails,
            onClose: () => Navigator.of(route).maybePop(),
          ),
        ),
      ),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

/// The map itself, filling its box.
class MapView extends StatefulWidget {
  const MapView({
    super.key,
    required this.card,
    required this.scope,
    required this.interactive,
    required this.tappable,
    this.fullscreen = false,
    this.trails,
    this.onClose,
  });

  final DashboardCard card;
  final CardScope scope;

  /// Whether a finger pans and zooms it.
  final bool interactive;

  /// Whether a tap on a marker opens its more info: not in the editor, and
  /// not in the more info that marker would open.
  final bool tappable;

  /// Whether it has a button that opens it full screen.
  final bool fullscreen;

  /// The trails to start with, in world units by entity, for a map opened
  /// from one that has them. Null asks Home Assistant.
  final Map<String, List<Offset>>? trails;

  /// Closes it when full screen, or null for no button.
  final VoidCallback? onClose;

  @override
  State<MapView> createState() => _MapViewState();
}

class _MapViewState extends State<MapView> {
  final _camera = MapCamera();
  late final _tiles = MapTiles(source: _tile);
  late final Listenable _tileRepaint = Listenable.merge([_camera, _tiles]);
  late Listenable _watchedEntities = _buildWatchedEntities();
  bool _shown = true;
  bool _trailsStale = false;

  /// The map's size, from its last layout.
  Size _size = Size.zero;

  /// Fitted once: after that only `auto_fit` moves it with its places.
  bool _fitted = false;

  /// Moved by hand: it no longer fits or follows the entities until
  /// Recenter.
  bool _moved = false;

  /// The last fit had nothing to fit, so the next places to come in fit.
  bool _fitEmpty = true;

  Offset _startWorld = Offset.zero;
  double _startZoom = 0;

  /// Runs after a tap for as long as another one makes a double tap, at
  /// [_tapAt]. Flutter's own double tap holds every tap on the map, its
  /// buttons and markers too, until that time is up.
  Timer? _tapTimer;
  Offset _tapAt = Offset.zero;
  bool _secondTap = false;

  /// What the tiles are drawn from, and what recolors them.
  bool _retina = false;
  String? _tileSource;
  String? _filterStyle;
  ColorFilter? _filter;

  /// Where each tracker went over `hours_to_show`, in world units.
  Map<String, List<Offset>> _trails = const {};
  Timer? _trailTimer;
  String _trailKey = '';

  Map<String, Object?> get _config => widget.card.config;

  int get _hours => (_number(_config['hours_to_show'])?.round() ?? 0).clamp(
    0,
    maxHistoryHours,
  );

  List<String> get _trackIds => [
    for (final row in widget.card.entityRows)
      if (!'${row['entity']}'.startsWith('zone.')) '${row['entity']}',
  ];

  Listenable _buildWatchedEntities() {
    final manager = widget.scope.manager;
    final ids = {
      for (final row in widget.card.entityRows) '${row['entity']}',
      'zone.home',
    };
    return Listenable.merge([
      for (final id in ids) manager.entities.watch(id),
    ]);
  }

  @override
  void initState() {
    super.initState();
    _camera.addListener(_look);
    final trails = widget.trails;
    if (trails == null || _hours <= 0) {
      unawaited(_loadTrails());
    } else {
      _trails = trails;
      _trailKey = '$_hours|$_trackIds';
      _armTrailTimer(const Duration(minutes: 5));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    final back = shown && !_shown;
    _shown = shown;
    if (back && _trailsStale) {
      _trailsStale = false;
      unawaited(_loadTrails());
    }
  }

  @override
  void didUpdateWidget(MapView old) {
    super.didUpdateWidget(old);
    if (!identical(old.card, widget.card) ||
        old.scope.manager != widget.scope.manager) {
      _watchedEntities = _buildWatchedEntities();
    }
    if ('$_hours|$_trackIds' != _trailKey) unawaited(_loadTrails());
  }

  @override
  void dispose() {
    _trailTimer?.cancel();
    _tapTimer?.cancel();
    _camera.dispose();
    _tiles.dispose();
    super.dispose();
  }

  /// The camera moved: the tiles now in view.
  void _look() => _tiles.show(_camera.center, _camera.zoom, _size);

  ImageProvider? _tile(int z, int x, int y) {
    final at = widget.scope.manager.haImage(
      mapTileUrl(_config, dark: false, retina: _retina, z: z, x: x, y: y),
    );
    return at == null
        ? null
        : NetworkImage(at.uri.toString(), headers: at.headers);
  }

  Future<void> _loadTrails() async {
    _trailTimer?.cancel();
    final hours = _hours;
    final ids = _trackIds;
    _trailKey = '$hours|$ids';
    if (hours <= 0 || ids.isEmpty || widget.scope.preview) {
      if (_trails.isNotEmpty) setState(() => _trails = const {});
      return;
    }
    final key = _trailKey;
    final got = await widget.scope.manager.locationHistory(
      ids,
      Duration(hours: hours),
    );
    if (!mounted || key != _trailKey) return;
    setState(() {
      _trails = {
        for (final e in got.entries)
          e.key: [for (final p in e.value) mapWorld(p.lat, p.lon)],
      };
    });
    // Again every few minutes, sooner when Home Assistant did not answer.
    _armTrailTimer(
      got.isEmpty ? const Duration(minutes: 1) : const Duration(minutes: 5),
    );
  }

  void _armTrailTimer(Duration delay) {
    _trailTimer?.cancel();
    _trailTimer = Timer(delay, () {
      if (_shown) {
        unawaited(_loadTrails());
      } else {
        _trailsStale = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _watchedEntities,
    builder: (context, _) =>
        LayoutBuilder(builder: (context, box) => _map(context, box.biggest)),
  );

  /// Fits the map to its places, unless moved by hand: at once, then as
  /// they move when `auto_fit` follows them.
  void _fit(List<MapPlace> places, Size size) {
    if (_moved) return;
    final fitZones = _config['fit_zones'] == true;
    final boxes = [
      for (final p in places)
        if (p.focus && (!p.zone || fitZones || places.every((q) => q.zone)))
          p.box,
    ];
    final follow = _config['auto_fit'] == true;
    if (_fitted && !follow && !(_fitEmpty && boxes.isNotEmpty)) return;
    final most =
        (_number(_config['default_zoom'])?.toDouble() ?? mapDefaultZoom).clamp(
          mapMinZoom,
          mapMaxZoom,
        );
    final first = !_fitted;
    _fitted = true;
    _fitEmpty = boxes.isEmpty;
    if (boxes.isEmpty) {
      // Nothing to show yet: home, from Home Assistant's home zone.
      final home = widget.scope.manager.entities['zone.home'];
      final lat = _number(home?.attributes['latitude']);
      final lon = _number(home?.attributes['longitude']);
      if (lat != null && lon != null) {
        _camera.move(
          mapWorld(lat.toDouble(), lon.toDouble()),
          most,
          quiet: true,
        );
      } else {
        _camera.move(
          first ? const Offset(.5, .5) : _camera.center,
          mapMinZoom + 1,
          quiet: true,
        );
      }
      return;
    }
    final fit = mapFit(boxes, size, maxZoom: most);
    _camera.move(fit.center, fit.zoom, quiet: true);
  }

  static Offset _clampWorld(Offset w) =>
      Offset(w.dx.clamp(0.0, 1.0), w.dy.clamp(0.0, 1.0));

  /// A finger moved the map: it stays where it is put until Recenter.
  void _byHand(Offset center, double zoom) {
    _camera.move(_clampWorld(center), zoom);
    if (!_moved) setState(() => _moved = true);
  }

  Widget _map(BuildContext context, Size size) {
    final scope = widget.scope, t = scope.theme;
    if (size.isEmpty) return const SizedBox.shrink();
    final places = mapPlaces(
      widget.card.entityRows,
      (id) => scope.manager.entities[id],
      nameOf: scope.nameOf,
    );
    _size = size;
    _fit(places, size);

    final style = mapStyle(_config, dark: t.dark);
    // Home Assistant's tiles come in one size. A server of the user's own
    // can send sharper ones where the screen and memory allow.
    _retina =
        style == 'custom' &&
        MediaQuery.devicePixelRatioOf(context) >= 1.5 &&
        !scope.manager.smallDevice;
    final tileSource = style == 'custom'
        ? '${_config['tile_url']}|$_retina'
        : '';
    if (tileSource != _tileSource) {
      if (_tileSource != null) _tiles.reset();
      _tileSource = tileSource;
    }
    if (style != _filterStyle) {
      _filterStyle = style;
      final matrix = mapStyleMatrix(style);
      _filter = matrix == null ? null : ColorFilter.matrix(matrix);
    }
    _tiles.show(_camera.center, _camera.zoom, size);

    final markerStyle = switch (_config['marker_style']) {
      'pin' => 'pin',
      'dot' => 'dot',
      _ => 'picture',
    };
    final names = _config['show_names'] == true;
    // Each marker is built once here. A pan only places them again.
    final markers = [
      for (final p in places)
        if (p.zone) _marker(p, const Size(30, 30), _ZoneMarker(place: p)),
      for (final p in places)
        if (!p.zone)
          _marker(
            p,
            _markerSize(markerStyle),
            _Marker(place: p, style: markerStyle, scope: scope),
            pin: markerStyle == 'pin',
            name: names ? p.name : null,
          ),
    ];
    final edges = Rect.fromLTWH(-60, -60, size.width + 120, size.height + 120);
    final half = size.center(Offset.zero);

    // One layer of its own: a pan paints the map again, not the card or
    // the view around it.
    final map = RepaintBoundary(
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _TilePainter(
                  camera: _camera,
                  tiles: _tiles,
                  repaint: _tileRepaint,
                  background: style == 'dark'
                      ? const Color(0xFF262626)
                      : const Color(0xFFF2EFE9),
                  filter: _filter,
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: RepaintBoundary(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _MapPainter(
                    camera: _camera,
                    places: places,
                    trails: _trails,
                    accuracy: _config['show_accuracy'] != false,
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: ListenableBuilder(
              listenable: _camera,
              builder: (context, _) {
                final center = _camera.center, scale = _camera.scale;
                return Stack(
                  children: [
                    for (final (i, m) in markers.indexed)
                      if (half + (m.place.world - center) * scale case final at
                          when edges.contains(at))
                        Positioned(
                          key: ValueKey(i),
                          left: at.dx - 70,
                          top: at.dy - m.above,
                          width: 140,
                          child: m.child,
                        ),
                  ],
                );
              },
            ),
          ),
          if (style != 'custom')
            const Positioned(right: 4, bottom: 4, child: _Attribution()),
          Positioned(
            right: 8,
            top: 8,
            child: Column(
              children: [
                if (widget.onClose != null)
                  _MapButton(
                    icon: Icons.close,
                    label: MaterialLocalizations.of(context).closeButtonLabel,
                    onTap: widget.onClose!,
                  )
                else if (widget.fullscreen)
                  _MapButton(
                    icon: Icons.fullscreen,
                    label: l10n(context).nativeDashboardsFullScreen,
                    onTap: () => unawaited(
                      showFullscreenMap(
                        context,
                        widget.card,
                        scope,
                        trails: _trails.isEmpty ? null : _trails,
                        tappable: widget.tappable,
                      ),
                    ),
                  ),
                if (_moved && widget.interactive) ...[
                  const SizedBox(height: 8),
                  _MapButton(
                    icon: Icons.my_location,
                    label: l10n(context).nativeDashboardsMapRecenter,
                    onTap: () => setState(() {
                      _moved = false;
                      _fitted = false;
                    }),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    if (!widget.interactive) return map;
    double log2(double v) => math.log(v) / math.ln2;
    Offset middle() => _size.center(Offset.zero);
    return CompassClaimTouches(
      child: Listener(
        // Where the finger lands and when, which a tap tells only once it
        // is over: a second tap counts from its touch.
        onPointerDown: (e) {
          _secondTap =
              (_tapTimer?.isActive ?? false) &&
              (e.localPosition - _tapAt).distance <= kDoubleTapSlop;
          _tapTimer?.cancel();
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: (d) {
            _startZoom = _camera.zoom;
            _startWorld =
                _camera.center + (d.localFocalPoint - middle()) / _camera.scale;
          },
          onScaleUpdate: (d) {
            final next = (_startZoom + log2(d.scale)).clamp(
              mapMinZoom,
              mapMaxZoom,
            );
            final s = mapTileSize * math.pow(2, next);
            _byHand(_startWorld - (d.localFocalPoint - middle()) / s, next);
          },
          onTapCancel: () => _secondTap = false,
          onTapUp: (d) {
            if (!_secondTap) {
              _tapAt = d.localPosition;
              _tapTimer = Timer(kDoubleTapTimeout, () {});
              return;
            }
            // A double tap: one step closer, around the spot tapped.
            _secondTap = false;
            final from = d.localPosition - middle();
            final at = _camera.center + from / _camera.scale;
            final next = math.min(_camera.zoom + 1, mapMaxZoom);
            _byHand(at - from / (mapTileSize * math.pow(2, next)), next);
          },
          child: map,
        ),
      ),
    );
  }

  Size _markerSize(String style) => switch (style) {
    'pin' => const Size(36, 46),
    'dot' => const Size(18, 18),
    _ => const Size(42, 42),
  };

  /// [place]'s marker: [child] of [size], centered on its spot, or standing
  /// on it for a pin, with its [name] under it and a tap that opens its
  /// more info. [above] is how far over the spot it starts.
  ({MapPlace place, double above, Widget child}) _marker(
    MapPlace place,
    Size size,
    Widget child, {
    bool pin = false,
    String? name,
  }) {
    final scope = widget.scope;
    final open = runCardAction(scope, const {'action': 'more-info'}, place.id);
    final close = widget.onClose;
    final tap = open == null
        ? null
        // Full screen, the map closes first: more info shows under it.
        : close == null
        ? open
        : () {
            close();
            open();
          };
    return (
      place: place,
      above: pin ? size.height : size.height / 2,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.tappable ? tap : null,
            child: SizedBox.fromSize(size: size, child: child),
          ),
          if (name != null)
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: const Color(0xE6FFFFFF),
                borderRadius: BorderRadius.circular(8),
                boxShadow: const [
                  BoxShadow(color: Color(0x33000000), blurRadius: 3),
                ],
              ),
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1F1F1F),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The map's tiles, drawn in one pass: each tile of the map's level, and
/// under those still on their way the tile of the level above, so the map
/// never shows a hole. A map style recolors each tile as it is drawn,
/// with no layer of its own.
class _TilePainter extends CustomPainter {
  _TilePainter({
    required this.camera,
    required this.tiles,
    required Listenable repaint,
    required this.background,
    required this.filter,
  }) : cameraRev = camera.revision,
       tilesRev = tiles.revision,
       super(repaint: repaint);

  final MapCamera camera;
  final MapTiles tiles;
  final int cameraRev;
  final int tilesRev;
  final Color background;
  final ColorFilter? filter;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(box)
      ..drawRect(box, Paint()..color = background);
    final center = camera.center, zoom = camera.zoom, scale = camera.scale;
    final half = size.center(Offset.zero);
    // The tiles are drawn larger or smaller by less than half, which
    // needs no more than the plain filter.
    final paint = Paint()
      ..filterQuality = FilterQuality.low
      ..isAntiAlias = false
      ..colorFilter = filter;
    final z = mapTileLevel(zoom);
    final own = mapTileRange(center, zoom, size, z);

    void level(int z, ({int x0, int x1, int y0, int y1}) r, bool under) {
      final n = 1 << z;
      for (var y = r.y0; y <= r.y1; y++) {
        final top = half.dy + (y / n - center.dy) * scale;
        // A hair over, so no seam shows between tiles.
        final bottom = half.dy + ((y + 1) / n - center.dy) * scale + .6;
        for (var x = r.x0; x <= r.x1; x++) {
          if (under && _covered(x, y, z + 1, own)) continue;
          final image = tiles.image(z, ((x % n) + n) % n, y);
          if (image == null) continue;
          canvas.drawImageRect(
            image,
            Rect.fromLTWH(
              0,
              0,
              image.width.toDouble(),
              image.height.toDouble(),
            ),
            Rect.fromLTRB(
              half.dx + (x / n - center.dx) * scale,
              top,
              half.dx + ((x + 1) / n - center.dx) * scale + .6,
              bottom,
            ),
            paint,
          );
        }
      }
    }

    if (z > 1) level(z - 1, mapTileRange(center, zoom, size, z - 1), true);
    level(z, own, false);
    canvas.restore();
  }

  /// Whether the four tiles of level [z] under tile [x], [y] of the level
  /// above are loaded, those in view at least: it is then not seen.
  bool _covered(int x, int y, int z, ({int x0, int x1, int y0, int y1}) own) {
    final n = 1 << z;
    for (var cy = y * 2; cy <= y * 2 + 1; cy++) {
      if (cy < own.y0 || cy > own.y1) continue;
      for (var cx = x * 2; cx <= x * 2 + 1; cx++) {
        if (cx < own.x0 || cx > own.x1) continue;
        if (tiles.image(z, ((cx % n) + n) % n, cy) == null) return false;
      }
    }
    return true;
  }

  @override
  bool shouldRepaint(_TilePainter old) =>
      !identical(camera, old.camera) ||
      !identical(tiles, old.tiles) ||
      cameraRev != old.cameraRev ||
      tilesRev != old.tilesRev ||
      background != old.background ||
      filter != old.filter;
}

/// Zones, accuracy circles and trails, under the markers.
class _MapPainter extends CustomPainter {
  _MapPainter({
    required this.camera,
    required this.places,
    required this.trails,
    required this.accuracy,
  }) : cameraRev = camera.revision,
       super(repaint: camera);

  final MapCamera camera;
  final int cameraRev;
  final List<MapPlace> places;

  /// Where each tracker went, in world units, by entity.
  final Map<String, List<Offset>> trails;
  final bool accuracy;

  @override
  void paint(Canvas canvas, Size size) {
    final center = camera.center, scale = camera.scale;
    final half = size.center(Offset.zero);
    Offset screen(Offset world) => half + (world - center) * scale;
    final fill = Paint();
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    void circle(Offset world, double meters, double lat, Color color) {
      final r = mapMetersToWorld(meters, lat) * scale;
      if (r < 2) return;
      final at = screen(world);
      // Wholly off the map.
      if (at.dx + r < 0 ||
          at.dy + r < 0 ||
          at.dx - r > size.width ||
          at.dy - r > size.height) {
        return;
      }
      canvas
        ..drawCircle(at, r, fill..color = color.withValues(alpha: .16))
        ..drawCircle(at, r, ring..color = color.withValues(alpha: .7));
    }

    for (final p in places) {
      if (p.zone && p.radius > 0) circle(p.world, p.radius, p.lat, p.color);
      if (!p.zone && accuracy && (p.accuracy ?? 0) > 0) {
        circle(p.world, p.accuracy!, p.lat, p.color);
      }
    }
    // Older stretches fainter, as Home Assistant draws them.
    final line = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (final p in places) {
      final trail = p.zone ? null : trails[p.id];
      if (trail == null || trail.isEmpty) continue;
      // The trail, then where the tracker is now.
      final count = trail.length + 1;
      var last = screen(trail.first);
      for (var i = 1; i < count; i++) {
        final next = screen(i < trail.length ? trail[i] : p.world);
        // Steps too short to see add up until one shows.
        if ((next - last).distanceSquared < .25) continue;
        // Not a stretch that lies off one side of the map.
        if (!(last.dx < 0 && next.dx < 0 ||
            last.dy < 0 && next.dy < 0 ||
            last.dx > size.width && next.dx > size.width ||
            last.dy > size.height && next.dy > size.height)) {
          canvas.drawLine(
            last,
            next,
            line..color = p.color.withValues(alpha: .15 + .7 * i / count),
          );
        }
        last = next;
      }
    }
  }

  @override
  bool shouldRepaint(_MapPainter old) =>
      !identical(camera, old.camera) ||
      cameraRev != old.cameraRev ||
      accuracy != old.accuracy ||
      !identical(trails, old.trails) ||
      !listEquals(places, old.places);
}

/// A tracker on the map: its picture or initials in a ring of its color,
/// a pin with its icon, or a dot.
class _Marker extends StatelessWidget {
  const _Marker({
    required this.place,
    required this.style,
    required this.scope,
  });

  final MapPlace place;
  final String style;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final color = place.color;
    final on = color.computeLuminance() > .5
        ? const Color(0xFF1F1F1F)
        : Colors.white;
    switch (style) {
      case 'dot':
        return DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const [
              BoxShadow(color: Color(0x55000000), blurRadius: 4),
            ],
          ),
        );
      case 'pin':
        return CustomPaint(
          painter: _PinPainter(color),
          child: Align(
            alignment: const Alignment(0, -.42),
            child: MdiIcon(
              name: place.icon,
              size: 20,
              color: on,
              fallback: Icons.place,
            ),
          ),
        );
    }
    final at = place.picture == null
        ? null
        : scope.manager.haImage(place.picture);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final px = (42 * ratio).round();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 3),
        boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 4)],
      ),
      child: ClipOval(
        child: at == null
            ? ColoredBox(
                color: color.withValues(alpha: .18),
                child: Center(
                  child: Text(
                    place.label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: place.label.length > 2 ? 12 : 14,
                      fontWeight: FontWeight.w700,
                      color: Color.lerp(color, Colors.black, .35),
                    ),
                  ),
                ),
              )
            : Image(
                image: SizedImage.network(
                  at.uri.toString(),
                  headers: at.headers,
                  width: px,
                  height: px,
                ),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Center(
                  child: Text(
                    place.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// A map pin: a round head over a point, in [color] with a white rim.
class _PinPainter extends CustomPainter {
  const _PinPainter(this.color);

  static final _paths = <Size, Path>{};

  final Color color;

  static Path _pathFor(Size size) {
    if (_paths[size] case final cached?) return cached;
    final w = size.width, h = size.height;
    final r = w / 2 - 2;
    final head = Offset(w / 2, r + 2);
    // The sides leave the circle where the lines to the tip touch it.
    final tip = Offset(w / 2, h - 1);
    final d = (tip - head).distance;
    final a = math.acos(r / d);
    const down = math.pi / 2;
    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(
        head.dx + r * math.cos(down - a),
        head.dy + r * math.sin(down - a),
      )
      ..arcTo(
        Rect.fromCircle(center: head, radius: r),
        down - a,
        -(2 * math.pi - 2 * a),
        false,
      )
      ..close();
    if (_paths.length > 16) _paths.clear();
    return _paths[size] = path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _pathFor(size);
    canvas.drawShadow(path, const Color(0xFF000000), 3, false);
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_PinPainter old) => old.color != color;
}

/// A zone's icon in the middle of its circle.
class _ZoneMarker extends StatelessWidget {
  const _ZoneMarker({required this.place});

  final MapPlace place;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      shape: BoxShape.circle,
      border: Border.all(color: place.color, width: 2),
    ),
    child: Center(
      child: MdiIcon(
        name: place.icon,
        size: 18,
        color: place.color,
        fallback: Icons.place,
      ),
    ),
  );
}

/// A round button over the map.
class _MapButton extends StatelessWidget {
  const _MapButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: Material(
      color: const Color(0xF2FFFFFF),
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox.square(
          dimension: 40,
          child: Icon(icon, size: 22, color: const Color(0xFF1F1F1F)),
        ),
      ),
    ),
  );
}

/// The credit OpenStreetMap's tiles ask for.
class _Attribution extends StatelessWidget {
  const _Attribution();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xB3FFFFFF),
      borderRadius: BorderRadius.circular(4),
    ),
    child: const Padding(
      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      child: Text(
        '© OpenStreetMap contributors',
        style: TextStyle(fontSize: 9, color: Color(0xFF333333)),
      ),
    ),
  );
}
