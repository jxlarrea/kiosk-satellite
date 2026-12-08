import 'dart:async';
import 'dart:math' as math;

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

/// The letters a marker shows for [name] with no picture, as Home
/// Assistant's: the first letter of up to three words.
String mapInitials(String name) => [
  for (final w in name.trim().split(RegExp(r'\s+')))
    if (w.isNotEmpty) w.characters.first,
].take(3).join().toUpperCase();

num? _number(Object? v) => v is num ? v : num.tryParse('${v ?? ''}');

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
}

/// The places a Map card's [rows] are at now: each row's entity with a
/// `latitude` and `longitude`, a zone with its radius. A row can name its
/// marker's `name`, `label`, `icon` and `color`, and `focus: false` keeps
/// it out of the fit.
List<MapPlace> mapPlaces(
  List<Map<String, Object?>> rows,
  EntityState? Function(String id) state,
) => [
  for (final row in rows)
    if (state('${row['entity']}') case final s?)
      if ((
            _number(s.attributes['latitude']),
            _number(s.attributes['longitude']),
          )
          case (final num lat, final num lon))
        _place(row, s, lat.toDouble(), lon.toDouble()),
];

MapPlace _place(
  Map<String, Object?> row,
  EntityState s,
  double lat,
  double lon,
) {
  final zone = s.domain == 'zone';
  final passive = s.attributes['passive'] == true;
  final name =
      (row['name'] is String && (row['name'] as String).trim().isNotEmpty
          ? row['name'] as String
          : null) ??
      s.friendlyName;
  final label = row['label'];
  return MapPlace(
    id: s.entityId,
    lat: lat,
    lon: lon,
    name: name,
    label: label is String && label.isNotEmpty ? label : mapInitials(name),
    icon:
        row['icon'] as String? ??
        s.icon ??
        (zone ? 'mdi:map-marker-radius' : domainIcon(s)),
    color:
        settingColor(row['color']) ??
        (zone
            ? (passive ? mapPassiveZoneColor : mapZoneColor)
            : mapMarkerColor),
    picture: s.attributes['entity_picture'] as String?,
    zone: zone,
    radius: _number(s.attributes['radius'])?.toDouble() ?? 0,
    passive: passive,
    accuracy: _number(s.attributes['gps_accuracy'])?.toDouble(),
    focus: row['focus'] != false,
  );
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
      // Under a title, only its foot meets the card's corners.
      borderRadius: titled
          ? BorderRadius.vertical(bottom: Radius.circular(m.radius))
          : BorderRadius.circular(m.radius),
      child: MapView(
        card: card,
        scope: scope,
        interactive: !editing && card.config['interactive'] != false,
        tappable: !editing,
        onFullscreen: editing || card.config['show_fullscreen'] == false
            ? null
            : () => unawaited(showFullscreenMap(context, card, scope)),
      ),
    );
    return CardShell(
      scope: scope,
      child: titled
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    m.inset,
                    m.inset - 4,
                    m.inset,
                    8,
                  ),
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
/// with a button that closes it.
Future<void> showFullscreenMap(
  BuildContext context,
  DashboardCard card,
  CardScope scope,
) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: false,
  transitionDuration: const Duration(milliseconds: 180),
  pageBuilder: (dialog, _, _) => Theme(
    data: dashboardMaterialTheme(Theme.of(context), scope.theme),
    child: Material(
      color: scope.theme.background,
      child: MapView(
        card: card,
        scope: scope,
        interactive: true,
        tappable: true,
        onClose: () => Navigator.of(dialog).maybePop(),
      ),
    ),
  ),
  transitionBuilder: (_, animation, _, child) =>
      FadeTransition(opacity: animation, child: child),
);

/// The map itself, filling its box.
class MapView extends StatefulWidget {
  const MapView({
    super.key,
    required this.card,
    required this.scope,
    required this.interactive,
    required this.tappable,
    this.onFullscreen,
    this.onClose,
  });

  final DashboardCard card;
  final CardScope scope;

  /// Whether a finger pans and zooms it.
  final bool interactive;

  /// Whether a tap on a marker opens its more info: not in the editor.
  final bool tappable;

  /// Opens it full screen, or null for no button.
  final VoidCallback? onFullscreen;

  /// Closes it when full screen, or null for no button.
  final VoidCallback? onClose;

  @override
  State<MapView> createState() => _MapViewState();
}

class _MapViewState extends State<MapView> {
  /// Where the map is centered, in world units, and its zoom. Null until
  /// the first fit.
  Offset? _center;
  double _zoom = mapDefaultZoom;

  /// Moved by hand: it no longer fits or follows the entities until
  /// Recenter.
  bool _moved = false;

  /// The last fit had nothing to fit, so the next places to come in fit.
  bool _fitEmpty = true;

  Offset _startWorld = Offset.zero;
  double _startZoom = 0;
  Offset _doubleTapAt = Offset.zero;

  /// Where each tracker went over `hours_to_show`, in world units.
  Map<String, List<Offset>> _trails = const {};
  Timer? _trailTimer;
  String _trailKey = '';

  Map<String, Object?> get _config => widget.card.config;

  int get _hours => _number(_config['hours_to_show'])?.round() ?? 0;

  List<String> get _trackIds => [
    for (final row in widget.card.entityRows)
      if (!'${row['entity']}'.startsWith('zone.')) '${row['entity']}',
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_loadTrails());
  }

  @override
  void didUpdateWidget(MapView old) {
    super.didUpdateWidget(old);
    if ('$_hours|$_trackIds' != _trailKey) unawaited(_loadTrails());
  }

  @override
  void dispose() {
    _trailTimer?.cancel();
    super.dispose();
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
    _trailTimer = Timer(
      got.isEmpty ? const Duration(minutes: 1) : const Duration(minutes: 5),
      () => unawaited(_loadTrails()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final manager = widget.scope.manager;
    final ids = {
      for (final row in widget.card.entityRows) '${row['entity']}',
      'zone.home',
    };
    return ListenableBuilder(
      listenable: Listenable.merge([
        for (final id in ids) manager.entities.watch(id),
      ]),
      builder: (context, _) =>
          LayoutBuilder(builder: (context, box) => _map(context, box.biggest)),
    );
  }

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
    if (_center != null && !follow && !(_fitEmpty && boxes.isNotEmpty)) return;
    final most =
        (_number(_config['default_zoom'])?.toDouble() ?? mapDefaultZoom).clamp(
          mapMinZoom,
          mapMaxZoom,
        );
    _fitEmpty = boxes.isEmpty;
    if (boxes.isEmpty) {
      // Nothing to show yet: home, from Home Assistant's home zone.
      final home = widget.scope.manager.entities['zone.home'];
      final lat = _number(home?.attributes['latitude']);
      final lon = _number(home?.attributes['longitude']);
      if (lat != null && lon != null) {
        _center = mapWorld(lat.toDouble(), lon.toDouble());
        _zoom = most;
      } else {
        _center ??= const Offset(.5, .5);
        _zoom = mapMinZoom + 1;
      }
      return;
    }
    final fit = mapFit(boxes, size, maxZoom: most);
    _center = fit.center;
    _zoom = fit.zoom;
  }

  static Offset _clampWorld(Offset w) =>
      Offset(w.dx.clamp(0.0, 1.0), w.dy.clamp(0.0, 1.0));

  Widget _map(BuildContext context, Size size) {
    final scope = widget.scope, t = scope.theme;
    if (size.isEmpty) return const SizedBox.shrink();
    final places = mapPlaces(
      widget.card.entityRows,
      (id) => scope.manager.entities[id],
    );
    _fit(places, size);
    final center = _center!;
    final zoom = _zoom;
    final scale = mapTileSize * math.pow(2, zoom);
    final half = Offset(size.width / 2, size.height / 2);
    Offset screen(Offset world) => half + (world - center) * scale;

    final dark = t.dark;
    final style = mapStyle(_config, dark: dark);
    // Home Assistant's tiles come in one size. A server of the user's own
    // can send sharper ones where the screen and memory allow.
    final retina =
        style == 'custom' &&
        MediaQuery.devicePixelRatioOf(context) >= 1.5 &&
        !scope.manager.smallDevice;
    Widget tile(int z, int x, int y, double px, Offset at) {
      final n = 1 << z;
      final at0 = scope.manager.haImage(
        mapTileUrl(
          _config,
          dark: dark,
          retina: retina,
          z: z,
          x: ((x % n) + n) % n,
          y: y,
        ),
      );
      return Positioned(
        key: ValueKey('$z/$x/$y'),
        left: at.dx,
        top: at.dy,
        // A hair over, so no seam shows between tiles.
        width: px + .6,
        height: px + .6,
        child: at0 == null
            ? const SizedBox.shrink()
            : Image.network(
                at0.uri.toString(),
                headers: at0.headers,
                fit: BoxFit.fill,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
      );
    }

    List<Widget> layer(int z) {
      final n = 1 << z;
      final px = scale / n;
      final left = center.dx - half.dx / scale;
      final right = center.dx + half.dx / scale;
      final top = center.dy - half.dy / scale;
      final bottom = center.dy + half.dy / scale;
      final x0 = (left * n).floor(), x1 = (right * n).floor();
      final y0 = math.max(0, (top * n).floor());
      final y1 = math.min(n - 1, (bottom * n).floor());
      return [
        for (var y = y0; y <= y1; y++)
          for (var x = x0; x <= x1; x++)
            tile(z, x, y, px, screen(Offset(x / n, y / n))),
      ];
    }

    final z = zoom.round().clamp(mapMinZoom.toInt(), mapMaxZoom.toInt());
    final markerStyle = switch (_config['marker_style']) {
      'pin' => 'pin',
      'dot' => 'dot',
      _ => 'picture',
    };
    final names = _config['show_names'] == true;
    final edges = Rect.fromLTWH(-60, -60, size.width + 120, size.height + 120);
    final shown = [
      for (final p in places)
        if (!p.zone && edges.contains(screen(p.world))) p,
    ];
    final zones = [
      for (final p in places)
        if (p.zone) p,
    ];
    final matrix = mapStyleMatrix(style);
    final background = style == 'dark'
        ? const Color(0xFF262626)
        : const Color(0xFFF2EFE9);
    Widget tiles = Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        // The level above, drawn under, so the map never shows a hole while
        // this level's tiles come in.
        if (z > 1) ...layer(z - 1),
        ...layer(z),
      ],
    );
    if (matrix != null) {
      tiles = ColorFiltered(
        colorFilter: ColorFilter.matrix(matrix),
        child: tiles,
      );
    }

    final map = Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned.fill(child: ColoredBox(color: background)),
        Positioned.fill(child: tiles),
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _MapPainter(
                places: places,
                trails: {
                  for (final p in shown)
                    if (_trails[p.id] case final trail? when trail.isNotEmpty)
                      p.id: (trail, p.color, p.world),
                },
                screen: screen,
                scale: scale,
                accuracy: _config['show_accuracy'] != false,
              ),
            ),
          ),
        ),
        for (final p in zones)
          if (edges.contains(screen(p.world)))
            _at(screen(p.world), const Size(30, 30), _ZoneMarker(place: p), p),
        for (final p in shown)
          _at(
            screen(p.world),
            _markerSize(markerStyle),
            _Marker(place: p, style: markerStyle, scope: scope),
            p,
            pin: markerStyle == 'pin',
            name: names ? p.name : null,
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
              else if (widget.onFullscreen != null)
                _MapButton(
                  icon: Icons.fullscreen,
                  label: l10n(context).nativeDashboardsFullScreen,
                  onTap: widget.onFullscreen!,
                ),
              if (_moved && widget.interactive) ...[
                const SizedBox(height: 8),
                _MapButton(
                  icon: Icons.my_location,
                  label: l10n(context).nativeDashboardsMapRecenter,
                  onTap: () => setState(() {
                    _moved = false;
                    _center = null;
                  }),
                ),
              ],
            ],
          ),
        ),
      ],
    );
    if (!widget.interactive) return map;
    double log2(double v) => math.log(v) / math.ln2;
    return CompassClaimTouches(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: (d) {
          _startZoom = _zoom;
          _startWorld = center + (d.localFocalPoint - half) / scale;
        },
        onScaleUpdate: (d) {
          final next = (_startZoom + log2(d.scale)).clamp(
            mapMinZoom,
            mapMaxZoom,
          );
          final s = mapTileSize * math.pow(2, next);
          setState(() {
            _moved = true;
            _zoom = next;
            _center = _clampWorld(_startWorld - (d.localFocalPoint - half) / s);
          });
        },
        onDoubleTapDown: (d) => _doubleTapAt = d.localPosition,
        // One step closer, around the spot tapped.
        onDoubleTap: () {
          final at = center + (_doubleTapAt - half) / scale;
          final next = math.min(_zoom + 1, mapMaxZoom);
          final s = mapTileSize * math.pow(2, next);
          setState(() {
            _moved = true;
            _zoom = next;
            _center = _clampWorld(at - (_doubleTapAt - half) / s);
          });
        },
        child: map,
      ),
    );
  }

  Size _markerSize(String style) => switch (style) {
    'pin' => const Size(36, 46),
    'dot' => const Size(18, 18),
    _ => const Size(42, 42),
  };

  /// [child] of [size] at [at]: centered there, or standing on it for a
  /// pin, with its [name] under it, and a tap that opens its more info.
  Widget _at(
    Offset at,
    Size size,
    Widget child,
    MapPlace place, {
    bool pin = false,
    String? name,
  }) {
    final top = pin ? at.dy - size.height : at.dy - size.height / 2;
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
    return Positioned(
      left: at.dx - 70,
      top: top,
      width: 140,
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

/// Zones, accuracy circles and trails, under the markers.
class _MapPainter extends CustomPainter {
  _MapPainter({
    required this.places,
    required this.trails,
    required this.screen,
    required this.scale,
    required this.accuracy,
  });

  final List<MapPlace> places;

  /// Each tracker's trail, its color and where it is now.
  final Map<String, (List<Offset>, Color, Offset)> trails;
  final Offset Function(Offset world) screen;
  final double scale;
  final bool accuracy;

  @override
  void paint(Canvas canvas, Size size) {
    void circle(Offset world, double meters, double lat, Color color) {
      final r = mapMetersToWorld(meters, lat) * scale;
      if (r < 2) return;
      final at = screen(world);
      canvas.drawCircle(at, r, Paint()..color = color.withValues(alpha: .16));
      canvas.drawCircle(
        at,
        r,
        Paint()
          ..color = color.withValues(alpha: .7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    for (final p in places) {
      if (p.zone && p.radius > 0) circle(p.world, p.radius, p.lat, p.color);
      if (!p.zone && accuracy && (p.accuracy ?? 0) > 0) {
        circle(p.world, p.accuracy!, p.lat, p.color);
      }
    }
    // Older stretches fainter, as Home Assistant draws them.
    for (final (trail, color, now) in trails.values) {
      final points = [...trail.map(screen), screen(now)];
      for (var i = 1; i < points.length; i++) {
        if ((points[i] - points[i - 1]).distanceSquared < .25) continue;
        canvas.drawLine(
          points[i - 1],
          points[i],
          Paint()
            ..color = color.withValues(alpha: .15 + .7 * i / points.length)
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_MapPainter old) => true;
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

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final r = w / 2 - 2;
    final head = Offset(w / 2, r + 2);
    // The sides leave the circle where the lines to the tip touch it.
    final tip = Offset(w / 2, h - 1);
    final d = (tip - head).distance;
    final a = math.acos(r / d);
    final down = math.pi / 2;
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
