import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../managers/native_dashboards/plugin_cards.dart';
import '../../managers/plugins/plugin_views.dart';

export '../../managers/settings/definitions.dart' show isPluginDashboardSkin;

/// Native dashboard skins that plugins bring, by the Skin setting's value
/// (`plugin:<pluginId>/<key>`), with the fonts and images they draw with.
/// The app fills it from the plugins that are on, and a dashboard asks it
/// for the skin it wears. A skin no plugin brings any more is gone, and the
/// dashboard wears the Default skin.
class DashboardSkinRegistry extends ChangeNotifier {
  final _skins = <String, DashboardSkin>{};

  /// Bumped with each change, for what caches a built view by its skin.
  int version = 0;

  DashboardSkin? operator [](String id) => _skins[id];

  /// The skins by the Skin setting's value, with their names.
  Map<String, String> get names => {
    for (final e in _skins.entries) e.key: e.value.name,
  };

  /// The card types a skin draws from a template of its own, in either
  /// mode. Such a template reads any key its author gives the card.
  Set<String> get cardTypes => {
    for (final skin in _skins.values) ...[
      ...skin.light.cards.keys,
      ...skin.dark.cards.keys,
    ],
  };

  void _touch() {
    version++;
    notifyListeners();
  }

  /// Replaces every plugin skin with [skins].
  void replaceAll(Map<String, DashboardSkin> skins) {
    if (mapEquals(_skins, skins)) return;
    _skins
      ..clear()
      ..addAll(skins);
    version++;
    notifyListeners();
  }
}

/// The skins plugins bring.
final dashboardSkins = DashboardSkinRegistry();

/// One plugin skin: its name and a look for the app's light and dark.
@immutable
class DashboardSkin {
  const DashboardSkin({
    required this.name,
    required this.light,
    required this.dark,
  });

  final String name;
  final SkinMode light;
  final SkinMode dark;

  SkinMode of({required bool dark}) => dark ? this.dark : light;
}

/// A skin in one of the app's modes: its colors, font, corners, controls,
/// card material and background. A color it leaves out comes from the
/// Default skin of that mode.
@immutable
class SkinMode {
  const SkinMode({
    required this.dark,
    this.colors = const {},
    this.fontFamily,
    this.radius,
    this.stateColors = false,
    this.controls,
    this.material,
    this.background,
    this.textShadow,
    this.tapSound,
    this.cards = const {},
    this.asset,
    this.plugin,
  });

  /// Light text on a dark page, whatever the app's mode, as Glass is.
  final bool dark;

  /// `background`, `card`, `border`, `box`, `text`, `muted`, `primary`,
  /// `fill`, `inactive`, `dialog`.
  final Map<String, Color> colors;

  /// The family a font the plugin brings was loaded under, or null.
  final String? fontFamily;

  /// The card corners, or null for the metrics' own.
  final double? radius;

  /// Home Assistant's state colors and solid controls, as Default draws.
  final bool stateColors;

  final SkinControls? controls;
  final SkinMaterial? material;
  final SkinBackground? background;

  /// A shadow under all text, so it reads on a busy background.
  final Shadow? textShadow;

  /// `tock`, the At a Glance sound, or null for it.
  final String? tapSound;

  /// The looks the skin gives built-in cards, by card type: templates the
  /// app draws in place of its own, keeping the card's behavior.
  final Map<String, Map<String, Object?>> cards;

  /// The registry key of an image under the plugin's assets, for the
  /// images its templates show.
  final String Function(String name)? asset;

  /// The plugin that brings the skin, whose published data its card
  /// templates read as `data`.
  final String? plugin;
}

/// How a skin draws the buttons and sliders inside its cards.
@immutable
class SkinControls {
  const SkinControls({this.roundness, this.maxRadius, this.rim, this.rimWidth});

  final double? roundness;
  final double? maxRadius;
  final Color? rim;
  final double? rimWidth;
}

/// A card's material: layers the app draws, from the shadows under the card
/// up to its border, plus how they change while the card is on, pressed
/// or unavailable. Plugins cannot bring shaders, so this is how a skin
/// draws its own cards without code.
@immutable
class SkinMaterial {
  const SkinMaterial({
    this.corners,
    this.squircle = false,
    this.fill,
    this.blur,
    this.tint,
    this.border,
    this.shadows = const [],
    this.highlights = const [],
    this.on,
    this.pressed,
    this.unavailable,
    this.opacity = 1,
  });

  /// Each corner's radius, top left, top right, bottom right, bottom left,
  /// or null for the card radius.
  final List<double>? corners;

  /// The smooth corners of a superellipse instead of circular arcs.
  final bool squircle;

  final SkinPaint? fill;

  /// Blur behind the card, and the tint over it. Off on slow devices.
  final double? blur;
  final Color? tint;

  final SkinBorder? border;
  final List<SkinShadow> shadows;

  /// Gradients and textures over the fill, such as a bevel, a gloss or a
  /// noise image.
  final List<SkinPaint> highlights;

  /// The material while the card is on, pressed or unavailable: the layers
  /// they set over the card's own.
  final SkinMaterial? on;
  final SkinMaterial? pressed;
  final SkinMaterial? unavailable;

  /// The whole card's opacity, as an unavailable card's.
  final double opacity;

  /// This material with [over]'s layers in place of its own.
  SkinMaterial merge(SkinMaterial? over) => over == null
      ? this
      : SkinMaterial(
          corners: over.corners ?? corners,
          squircle: squircle,
          fill: over.fill ?? fill,
          blur: over.blur ?? blur,
          tint: over.tint ?? tint,
          border: over.border ?? border,
          shadows: over.shadows.isEmpty ? shadows : over.shadows,
          highlights: over.highlights.isEmpty ? highlights : over.highlights,
          opacity: over.opacity == 1 ? opacity : over.opacity,
        );

  /// This material with round corners in place of superellipse ones.
  SkinMaterial rounded() => SkinMaterial(
    corners: corners,
    fill: fill,
    blur: blur,
    tint: tint,
    border: border,
    shadows: shadows,
    highlights: highlights,
    on: on,
    pressed: pressed,
    unavailable: unavailable,
    opacity: opacity,
  );

  /// The material for a card's state.
  SkinMaterial forState({
    bool on = false,
    bool pressed = false,
    bool unavailable = false,
  }) {
    var m = this;
    if (on) m = m.merge(this.on);
    if (unavailable) m = m.merge(this.unavailable);
    if (pressed) m = m.merge(this.pressed);
    return m;
  }

  /// Whether a press changes anything, so the card tracks its presses.
  bool get reactsToPress => pressed != null;

  /// The card's corners at [radius] when the skin names none.
  BorderRadius radii(double radius) {
    final c = corners;
    if (c == null) return BorderRadius.circular(radius);
    return BorderRadius.only(
      topLeft: Radius.circular(c[0]),
      topRight: Radius.circular(c[1]),
      bottomRight: Radius.circular(c[2]),
      bottomLeft: Radius.circular(c[3]),
    );
  }
}

/// A color, a gradient or an image, filling a card, a highlight over it or
/// the background.
@immutable
class SkinPaint {
  const SkinPaint({
    this.color,
    this.gradient,
    this.image,
    this.tile = false,
    this.opacity = 1,
    this.blend,
  });

  final Color? color;
  final Gradient? gradient;

  /// An image under the plugin's assets, by its registry key.
  final String? image;

  /// The image repeated at its own size rather than covering the card.
  final bool tile;
  final double opacity;
  final BlendMode? blend;
}

@immutable
class SkinBorder {
  const SkinBorder({required this.width, this.color, this.gradient});
  final double width;
  final Color? color;
  final Gradient? gradient;
}

@immutable
class SkinShadow {
  const SkinShadow({
    required this.color,
    this.blur = 0,
    this.offset = Offset.zero,
    this.spread = 0,
    this.inset = false,
  });
  final Color color;
  final double blur;
  final Offset offset;
  final double spread;

  /// Inside the card, along its edges, as a pressed-in look.
  final bool inset;
}

/// What lies behind a skin's cards: a fill, an optional blur of its image
/// drawn once, glows over it and a tint over all.
@immutable
class SkinBackground {
  const SkinBackground({
    required this.fill,
    this.blur = 0,
    this.glows = const [],
    this.tint,
  });

  final SkinPaint fill;
  final double blur;
  final List<({Alignment at, double radius, Color color})> glows;
  final Color? tint;
}

// ── Reading a skin ──────────────────────────────────────────────────

/// The images and font files a skin file names, under the plugin's assets.
({Set<String> images, Set<String> fonts}) skinFiles(Map<String, Object?> json) {
  final images = <String>{};
  void walk(Object? node) {
    if (node is Map) {
      for (final e in node.entries) {
        if (e.key == 'image' && e.value is String) {
          images.add(e.value as String);
        }
        walk(e.value);
      }
    } else if (node is List) {
      for (final v in node) {
        walk(v);
      }
    }
  }

  walk(json);
  return (images: images, fonts: const {});
}

/// The images a card template shows from the plugin's assets: each
/// `src` that starts with `asset:`.
Set<String> templateImages(Object? template) {
  final images = <String>{};
  final exprAssets = RegExp(r'asset:([A-Za-z0-9_./-]+)');
  void walk(Object? node) {
    if (node is Map) {
      for (final e in node.entries) {
        final v = e.value;
        if (e.key == 'src' && v is String && v.startsWith('asset:')) {
          images.add(v.substring(6));
        } else if (v is String && v.startsWith('=')) {
          for (final match in exprAssets.allMatches(v)) {
            final found = match.group(1);
            if (found != null && found.isNotEmpty) images.add(found);
          }
        }
        walk(v);
      }
    } else if (node is List) {
      node.forEach(walk);
    }
  }

  walk(template);
  return images;
}

/// [json], a skin file, read: `light` and `dark` looks, each over what the
/// file sets for both. [image] keys an asset name for the registry, and
/// [font] names the family a font the plugin brings was loaded under.
/// Values it cannot read are left out, and the Default skin's stand in.
DashboardSkin parseSkin(
  String name,
  Map<String, Object?> json, {
  required String Function(String asset) image,
  required String? Function(String font) font,
  Map<String, Map<String, Object?>> cards = const {},
  String? plugin,
}) {
  Map<String, Object?> part(String mode) {
    final own = json[mode];
    return {
      ...json,
      if (own is Map) ...own.cast<String, Object?>(),
      if (own is Map && json['colors'] is Map && own['colors'] is Map)
        'colors': {
          ...(json['colors'] as Map).cast<String, Object?>(),
          ...(own['colors'] as Map).cast<String, Object?>(),
        },
    };
  }

  SkinMode mode(String which) {
    final j = part(which);
    final colors = <String, Color>{};
    if (j['colors'] case final Map c) {
      for (final e in c.entries) {
        final color = parseSkinColor(e.value);
        if (color != null) colors['${e.key}'] = color;
      }
    }
    return SkinMode(
      dark:
          j['textOnDark'] == true ||
          (j['textOnDark'] == null && which == 'dark'),
      colors: colors,
      fontFamily: j['font'] is String ? font(j['font'] as String) : null,
      radius: _number(j['radius']),
      stateColors: j['stateColors'] == 'home-assistant',
      controls: j['controls'] is Map
          ? _controls((j['controls'] as Map).cast<String, Object?>())
          : null,
      material: j['material'] is Map
          ? _material((j['material'] as Map).cast<String, Object?>(), image)
          : null,
      background: _background(j['background'], image),
      textShadow: j['textShadow'] is Map
          ? _textShadow((j['textShadow'] as Map).cast<String, Object?>())
          : null,
      tapSound: j['tapSound'] == 'tock' ? 'tock' : null,
      cards: cards,
      asset: image,
      plugin: plugin,
    );
  }

  return DashboardSkin(name: name, light: mode('light'), dark: mode('dark'));
}

double? _number(Object? v) => v is num && v.isFinite ? v.toDouble() : null;

/// A color as CSS writes it: `#rgb`, `#rrggbb`, `#rrggbbaa`, `rgb(...)` or
/// `rgba(...)`. Null for anything else.
Color? parseSkinColor(Object? v) {
  if (v is! String) return null;
  final s = v.trim().toLowerCase();
  if (s.startsWith('#')) {
    var hex = s.substring(1);
    if (hex.length == 3) hex = hex.split('').map((c) => '$c$c').join();
    if (hex.length == 6) hex = '${hex}ff';
    if (hex.length != 8) return null;
    final n = int.tryParse(hex, radix: 16);
    if (n == null) return null;
    return Color((n & 0xff) << 24 | (n >> 8));
  }
  final m = RegExp(
    r'^rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)\s*(?:,\s*([\d.]+)\s*)?\)$',
  ).firstMatch(s);
  if (m == null) return null;
  int c(int i) => double.parse(m[i]!).round().clamp(0, 255);
  final a = m[4] == null ? 1.0 : double.parse(m[4]!).clamp(0.0, 1.0);
  return Color.fromARGB((a * 255).round(), c(1), c(2), c(3));
}

Alignment? _alignment(Object? v) {
  if (v is List && v.length == 2 && v.every((e) => e is num)) {
    return Alignment((v[0] as num).toDouble(), (v[1] as num).toDouble());
  }
  return switch (v) {
    'top-left' => Alignment.topLeft,
    'top' => Alignment.topCenter,
    'top-right' => Alignment.topRight,
    'left' => Alignment.centerLeft,
    'center' => Alignment.center,
    'right' => Alignment.centerRight,
    'bottom-left' => Alignment.bottomLeft,
    'bottom' => Alignment.bottomCenter,
    'bottom-right' => Alignment.bottomRight,
    _ => null,
  };
}

Gradient? _gradient(Object? v) {
  if (v is! Map) return null;
  final colors = [
    for (final c in (v['colors'] as List? ?? const [])) ?parseSkinColor(c),
  ];
  if (colors.length < 2) return null;
  final stops =
      v['stops'] is List &&
          (v['stops'] as List).length == colors.length &&
          (v['stops'] as List).every((s) => s is num && s.isFinite)
      ? [
          for (final s in v['stops'] as List)
            (s as num).toDouble().clamp(0.0, 1.0),
        ]
      : null;
  switch (v['type'] ?? 'linear') {
    case 'radial':
      return RadialGradient(
        center: _alignment(v['center']) ?? Alignment.center,
        radius: _number(v['radius']) ?? .5,
        colors: colors,
        stops: stops,
      );
    case 'sweep':
      return SweepGradient(
        center: _alignment(v['center']) ?? Alignment.center,
        startAngle: (_number(v['startAngle']) ?? 0) * math.pi / 180,
        endAngle: (_number(v['endAngle']) ?? 360) * math.pi / 180,
        colors: colors,
        stops: stops,
      );
    default:
      return LinearGradient(
        begin: _alignment(v['begin']) ?? Alignment.topCenter,
        end: _alignment(v['end']) ?? Alignment.bottomCenter,
        colors: colors,
        stops: stops,
      );
  }
}

SkinPaint? _paint(Object? v, String Function(String) image) {
  final color = parseSkinColor(v);
  if (color != null) return SkinPaint(color: color);
  if (v is! Map) return null;
  final blend = switch (v['blend']) {
    'screen' => BlendMode.screen,
    'overlay' => BlendMode.overlay,
    'multiply' => BlendMode.multiply,
    'soft-light' => BlendMode.softLight,
    'plus' => BlendMode.plus,
    _ => null,
  };
  final opacity = (_number(v['opacity']) ?? 1).clamp(0.0, 1.0);
  if (v['image'] is String) {
    return SkinPaint(
      image: image(v['image'] as String),
      tile: v['fit'] == 'tile',
      opacity: opacity,
      blend: blend,
    );
  }
  final gradient = _gradient(v['gradient']);
  final c = parseSkinColor(v['color']);
  if (gradient == null && c == null) return null;
  return SkinPaint(
    color: c,
    gradient: gradient,
    opacity: opacity,
    blend: blend,
  );
}

SkinShadow? _shadow(Map<String, Object?> v) {
  final color = parseSkinColor(v['color']);
  if (color == null) return null;
  final o = v['offset'];
  return SkinShadow(
    color: color,
    blur: (_number(v['blur']) ?? 0).clamp(0, 48),
    offset: o is List && o.length == 2 && o.every((e) => e is num)
        ? Offset((o[0] as num).toDouble(), (o[1] as num).toDouble())
        : Offset.zero,
    spread: (_number(v['spread']) ?? 0).clamp(-24, 24),
    inset: v['inset'] == true,
  );
}

Shadow? _textShadow(Map<String, Object?> v) {
  final s = _shadow(v);
  return s == null
      ? null
      : Shadow(color: s.color, offset: s.offset, blurRadius: s.blur);
}

SkinControls _controls(Map<String, Object?> v) => SkinControls(
  roundness: _number(v['roundness'])?.clamp(0, .5),
  maxRadius: _number(v['maxRadius'])?.clamp(0, 64),
  rim: parseSkinColor(v['rim']),
  rimWidth: _number(v['rimWidth'])?.clamp(0, 4),
);

SkinMaterial? _material(
  Map<String, Object?> v,
  String Function(String) image, {
  bool state = false,
}) {
  final shape = v['shape'];
  List<double>? corners;
  var squircle = false;
  if (shape is Map) {
    final r = shape['radius'];
    if (r is List && r.length == 4 && r.every((e) => e is num)) {
      corners = [for (final e in r) (e as num).toDouble().clamp(0, 64)];
    }
    squircle = shape['squircle'] == true;
  }
  final blur = v['blur'];
  SkinMaterial? sub(String key) => !state && v[key] is Map
      ? _material((v[key] as Map).cast<String, Object?>(), image, state: true)
      : null;
  final border = v['border'];
  return SkinMaterial(
    corners: corners,
    squircle: squircle,
    fill: _paint(v['fill'], image),
    blur: blur is Map ? _number(blur['sigma'])?.clamp(0, 40) : null,
    tint: blur is Map ? parseSkinColor(blur['tint']) : null,
    border: border is Map && _number(border['width']) != null
        ? SkinBorder(
            width: _number(border['width'])!.clamp(0, 8),
            color: parseSkinColor(border['color']),
            gradient: _gradient(border['gradient']),
          )
        : null,
    shadows: [
      for (final s in (v['shadows'] as List? ?? const []).take(4))
        if (s is Map) ?_shadow(s.cast<String, Object?>()),
    ],
    highlights: [
      for (final h in (v['highlights'] as List? ?? const []).take(4))
        ?_paint(h, image),
    ],
    on: sub('on'),
    pressed: sub('pressed'),
    unavailable: sub('unavailable'),
    opacity: (_number(v['opacity']) ?? 1).clamp(0.0, 1.0),
  );
}

SkinBackground? _background(Object? v, String Function(String) image) {
  final fill = _paint(v, image);
  if (fill == null) return null;
  final glows = <({Alignment at, double radius, Color color})>[];
  if (v is Map && v['glows'] is List) {
    for (final g in (v['glows'] as List).take(6)) {
      if (g is! Map) continue;
      final at = _alignment(g['at']);
      final color = parseSkinColor(g['color']);
      if (at == null || color == null) continue;
      glows.add((at: at, radius: _number(g['radius']) ?? .5, color: color));
    }
  }
  return SkinBackground(
    fill: fill,
    blur: v is Map ? (_number(v['blur']) ?? 0).clamp(0, 60) : 0,
    glows: glows,
    tint: v is Map ? parseSkinColor(v['tint']) : null,
  );
}

// ── Loading plugin skins ────────────────────────────────────────────

/// The images skins draw with, as their files, by registry key. Each is
/// decoded the first time a skin draws with it, so the skins that are not
/// worn cost only their files.
final _skinImageFiles = <String, Uint8List>{};
final _skinImagesDecoded = <String, ui.Image>{};
final _skinImagesDecoding = <String>{};

/// The images each skin draws with, by the skin's id, and the ones plugin
/// cards show, which are drawn in every skin.
final _skinImagesOf = <String, Set<String>>{};
final _cardImages = <String>{};

/// Lets go of every decoded skin image.
void forgetSkinImages() {
  for (final image in _skinImagesDecoded.values) {
    image.dispose();
  }
  _skinImagesDecoded.clear();
}

/// Lets go of the decoded images of every skin but those in [worn], as
/// when the last dashboard in a skin closes: a skin worn again decodes its
/// own on its first draw. An image a worn skin or a plugin card also
/// draws with stays.
void forgetSkinImagesExcept(Set<String> worn) {
  final kept = {..._cardImages, for (final id in worn) ...?_skinImagesOf[id]};
  _skinImagesDecoded.removeWhere((key, image) {
    if (kept.contains(key)) return false;
    image.dispose();
    return true;
  });
}

/// The registry keys of the skin images decoded now, for the tests.
@visibleForTesting
Set<String> get decodedSkinImages => {..._skinImagesDecoded.keys};

/// The image [key] names, decoded, or null while it decodes. The skins
/// registry notifies once it is ready, so what drew without it draws again.
ui.Image? skinImage(String key) {
  final image = _skinImagesDecoded[key];
  if (image != null) return image;
  final file = _skinImageFiles[key];
  if (file != null && _skinImagesDecoding.add(key)) {
    unawaited(() async {
      try {
        final codec = await ui.instantiateImageCodec(file);
        final frame = await codec.getNextFrame();
        codec.dispose();
        if (_skinImageFiles.containsKey(key)) {
          _skinImagesDecoded[key] = frame.image;
          dashboardSkins._touch();
        } else {
          frame.image.dispose();
        }
      } catch (_) {
        // A file that does not decode draws nothing.
      } finally {
        _skinImagesDecoding.remove(key);
      }
    }());
  }
  return null;
}

/// Reads every skin and card the plugins in [plugins] bring and puts them
/// in [dashboardSkins] and [dashboardPluginCards]. [asset] reads a file of
/// a plugin. Fonts load under a family of their own per plugin, and images
/// decode once.
Future<void> loadPluginSkins(
  List<Map<String, Object?>> plugins,
  Future<Uint8List?> Function(String pluginId, String name) asset, {
  void Function(String message)? warn,
}) async {
  final skins = <String, DashboardSkin>{};
  final cards = <String, PluginCard>{};
  final keep = <String>{};
  // Which skin draws with which image, and the ones plugin cards show.
  final imagesOf = <String, Set<String>>{};
  final cardImages = <String>{};
  // An image under a plugin's assets, read once, decoded when first drawn.
  // [skin] is the skin that draws with it, null for a plugin card's.
  Future<void> image(Map plugin, String name, {String? skin}) async {
    final id = '${plugin['id']}';
    final k = '$id/$name@${plugin['sha256']}';
    keep.add(k);
    if (skin == null) {
      cardImages.add(k);
    } else {
      (imagesOf[skin] ??= {}).add(k);
    }
    if (_skinImageFiles.containsKey(k)) return;
    final data = await asset(id, name);
    if (data != null) _skinImageFiles[k] = data;
  }

  final templates = <String, PluginDashboardTemplate>{};
  final viewTemplates = <String, PluginViewTemplate>{};
  for (final plugin in plugins) {
    final id = '${plugin['id']}';
    final dashboard = plugin['dashboard'];
    String key(String name) => '$id/$name@${plugin['sha256']}';
    // Declarative full-screen views the plugin brings.
    final viewList = plugin['views'];
    for (final entry in viewList is List ? viewList : const []) {
      if (entry is! Map ||
          entry['key'] is! String ||
          entry['template'] is! String) {
        continue;
      }
      try {
        final bytes = await asset(id, entry['template'] as String);
        if (bytes == null) continue;
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is! Map) continue;
        final template = decoded.cast<String, Object?>();
        for (final name in templateImages(template)) {
          await image(plugin, name);
        }
        final viewId = '$id/${entry['key']}';
        viewTemplates[viewId] = PluginViewTemplate(
          id: viewId,
          pluginId: id,
          template: template,
          asset: key,
        );
      } catch (e) {
        warn?.call('View ${entry['key']} of $id could not be read: $e');
      }
    }
    // The dashboards it offers to start from.
    final templateList = dashboard is Map ? dashboard['templates'] : null;
    for (final entry in templateList is List ? templateList : const []) {
      if (entry is! Map || entry['key'] is! String) continue;
      try {
        final bytes = await asset(id, '${entry['template']}');
        if (bytes == null) continue;
        final template = jsonDecode(utf8.decode(bytes));
        if (template is! Map) continue;
        final preview = entry['preview'] is String
            ? await asset(id, entry['preview'] as String)
            : null;
        final t = PluginDashboardTemplate(
          id: 'plugin:$id/${entry['key']}',
          name: '${entry['name'] ?? entry['key']}',
          description: '${entry['description'] ?? ''}',
          template: template.cast<String, Object?>(),
          preview: preview,
          skin: entry['skin'] is String ? 'plugin:$id/${entry['skin']}' : null,
          plugin: '${plugin['name'] ?? id}',
        );
        templates[t.id] = t;
      } catch (e) {
        warn?.call('Template ${entry['key']} of $id could not be read: $e');
      }
    }
    // The cards it brings, each drawn from its template.
    final cardList = dashboard is Map ? dashboard['cards'] : null;
    for (final entry in cardList is List ? cardList : const []) {
      if (entry is! Map) continue;
      try {
        final bytes = await asset(id, '${entry['template']}');
        if (bytes == null) continue;
        final template = jsonDecode(utf8.decode(bytes));
        if (template is! Map) continue;
        // The card's own popup, a second template.
        Map<String, Object?>? popup;
        if (entry['popup'] case {'template': final String file}) {
          final popupBytes = await asset(id, file);
          final decoded = popupBytes == null
              ? null
              : jsonDecode(utf8.decode(popupBytes));
          if (decoded is Map) popup = decoded.cast<String, Object?>();
        }
        final card = PluginCard.fromManifest(
          id,
          entry,
          template.cast<String, Object?>(),
          asset: key,
          popupTemplate: popup,
        );
        if (card == null) continue;
        for (final name in [
          ...templateImages(template),
          ...templateImages(popup),
        ]) {
          await image(plugin, name);
        }
        cards[card.type] = card;
      } catch (e) {
        warn?.call('Card ${entry['key']} of $id could not be read: $e');
      }
    }
    final list = dashboard is Map ? dashboard['skins'] : null;
    if (list is! List) continue;
    for (final entry in list.whereType<Map>()) {
      final key = '${entry['key']}';
      final skinId = 'plugin:$id/$key';
      try {
        final bytes = await asset(id, '${entry['skin']}');
        if (bytes == null) continue;
        final json = (jsonDecode(utf8.decode(bytes)) as Map)
            .cast<String, Object?>();
        // Fonts by their file's name without folder or extension.
        final fonts = <String, String>{};
        for (final file in (entry['fonts'] as List? ?? const [])) {
          final path = '$file';
          final base = path.split('/').last.split('.').first;
          final family = 'skin-$id-$base';
          fonts[base] = family;
          if (_loadedFonts.add('$family@${plugin['sha256']}')) {
            final data = await asset(id, path);
            if (data != null) {
              final loader = FontLoader(family)
                ..addFont(Future.value(ByteData.sublistView(data)));
              await loader.load();
            }
          }
        }
        // The looks it gives built-in cards, each template its own file.
        final cards = <String, Map<String, Object?>>{};
        if (json['cards'] case final Map named) {
          for (final e in named.entries) {
            final data = await asset(id, '${e.value}');
            if (data == null) continue;
            final template = jsonDecode(utf8.decode(data));
            if (template is Map) {
              cards['${e.key}'] = template.cast<String, Object?>();
            }
          }
        }
        final images = {
          ...skinFiles(json).images,
          for (final t in cards.values) ...templateImages(t),
        };
        for (final name in images) {
          await image(plugin, name, skin: skinId);
        }
        skins[skinId] = parseSkin(
          '${entry['name'] ?? key}',
          json,
          image: (name) => '$id/$name@${plugin['sha256']}',
          font: (name) => fonts[name],
          cards: cards,
          plugin: id,
        );
      } catch (e) {
        warn?.call('Skin $skinId could not be read: $e');
      }
    }
  }
  for (final k in [..._skinImageFiles.keys]) {
    if (keep.contains(k)) continue;
    _skinImageFiles.remove(k);
    _skinImagesDecoded.remove(k)?.dispose();
  }
  _skinImagesOf
    ..clear()
    ..addAll(imagesOf);
  _cardImages
    ..clear()
    ..addAll(cardImages);
  pluginDashboardTemplates.value = Map.unmodifiable(templates);
  pluginViewTemplates.replaceAll(viewTemplates);
  final cardsChanged = cards.isNotEmpty || dashboardPluginCards.all.isNotEmpty;
  dashboardPluginCards.replaceAll(cards);
  dashboardSkins.replaceAll(skins);
  // What draws a plugin card draws again with its new template.
  if (cardsChanged) dashboardSkins._touch();
}

final _loadedFonts = <String>{};
