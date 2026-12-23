import 'dart:math' as math;

/// The gradients a dashboard's background can have by name, each in the
/// two looks it has: [dark] in the dark theme and on Glass, [light] in the
/// light theme. In the order the settings list them.
const gradientPresets = <String, ({String dark, String light})>{
  'aurora': (
    dark:
        'radial-gradient(ellipse 75% 70% at 12% 4%, rgba(47,143,128,0.62), rgba(47,143,128,0) 100%), '
        'radial-gradient(ellipse 60% 75% at 88% 26%, rgba(62,102,156,0.5), rgba(62,102,156,0) 100%), '
        'radial-gradient(ellipse 80% 45% at 58% 104%, rgba(79,138,99,0.36), rgba(79,138,99,0) 100%), '
        'linear-gradient(165deg, #0d1b24, #0a1319)',
    light:
        'radial-gradient(ellipse 75% 70% at 12% 4%, rgba(169,216,205,0.8), rgba(169,216,205,0) 100%), '
        'radial-gradient(ellipse 60% 75% at 88% 26%, rgba(185,206,233,0.8), rgba(185,206,233,0) 100%), '
        'radial-gradient(ellipse 80% 45% at 58% 104%, rgba(207,227,201,0.75), rgba(207,227,201,0) 100%), '
        'linear-gradient(165deg, #eef4f4, #e2ebee)',
  ),
  'tide': (
    dark:
        'radial-gradient(ellipse 90% 65% at 78% 108%, rgba(42,127,148,0.62), rgba(42,127,148,0) 100%), '
        'radial-gradient(ellipse 60% 60% at 8% 58%, rgba(43,84,136,0.55), rgba(43,84,136,0) 100%), '
        'radial-gradient(ellipse 55% 40% at 62% -4%, rgba(85,114,155,0.36), rgba(85,114,155,0) 100%), '
        'linear-gradient(180deg, #0e1a2b, #0a1421)',
    light:
        'radial-gradient(ellipse 90% 65% at 78% 108%, rgba(165,211,220,0.85), rgba(165,211,220,0) 100%), '
        'radial-gradient(ellipse 60% 60% at 8% 58%, rgba(183,205,234,0.8), rgba(183,205,234,0) 100%), '
        'radial-gradient(ellipse 55% 40% at 62% -4%, rgba(223,230,243,0.9), rgba(223,230,243,0) 100%), '
        'linear-gradient(180deg, #edf3f8, #dde8f0)',
  ),
  'ember': (
    dark:
        'radial-gradient(ellipse 75% 65% at 92% 100%, rgba(176,98,58,0.6), rgba(176,98,58,0) 100%), '
        'radial-gradient(ellipse 60% 55% at 10% 84%, rgba(138,63,66,0.46), rgba(138,63,66,0) 100%), '
        'radial-gradient(ellipse 70% 50% at 30% -6%, rgba(143,106,63,0.36), rgba(143,106,63,0) 100%), '
        'linear-gradient(160deg, #241915, #150f0e)',
    light:
        'radial-gradient(ellipse 75% 65% at 92% 100%, rgba(237,191,159,0.85), rgba(237,191,159,0) 100%), '
        'radial-gradient(ellipse 60% 55% at 10% 84%, rgba(235,193,187,0.75), rgba(235,193,187,0) 100%), '
        'radial-gradient(ellipse 70% 50% at 30% -6%, rgba(243,223,185,0.8), rgba(243,223,185,0) 100%), '
        'linear-gradient(160deg, #f8f0e9, #f1e4da)',
  ),
  'dusk': (
    dark:
        'radial-gradient(ellipse 120% 48% at 50% 108%, rgba(176,102,92,0.6), rgba(176,102,92,0) 100%), '
        'radial-gradient(ellipse 80% 60% at 84% 62%, rgba(122,74,117,0.45), rgba(122,74,117,0) 100%), '
        'radial-gradient(ellipse 70% 60% at 10% 10%, rgba(59,74,134,0.48), rgba(59,74,134,0) 100%), '
        'linear-gradient(180deg, #171a30, #1b1626)',
    light:
        'radial-gradient(ellipse 120% 48% at 50% 108%, rgba(240,195,176,0.85), rgba(240,195,176,0) 100%), '
        'radial-gradient(ellipse 80% 60% at 84% 62%, rgba(223,195,220,0.7), rgba(223,195,220,0) 100%), '
        'radial-gradient(ellipse 70% 60% at 10% 10%, rgba(197,205,236,0.8), rgba(197,205,236,0) 100%), '
        'linear-gradient(180deg, #e9ebf5, #f3e8e8)',
  ),
  'orchid': (
    dark:
        'radial-gradient(ellipse 70% 70% at 88% 6%, rgba(141,79,134,0.56), rgba(141,79,134,0) 100%), '
        'radial-gradient(ellipse 70% 60% at 6% 78%, rgba(87,74,148,0.52), rgba(87,74,148,0) 100%), '
        'radial-gradient(ellipse 60% 45% at 72% 104%, rgba(148,80,106,0.4), rgba(148,80,106,0) 100%), '
        'linear-gradient(155deg, #21172a, #150f1b)',
    light:
        'radial-gradient(ellipse 70% 70% at 88% 6%, rgba(228,192,223,0.8), rgba(228,192,223,0) 100%), '
        'radial-gradient(ellipse 70% 60% at 6% 78%, rgba(203,196,234,0.8), rgba(203,196,234,0) 100%), '
        'radial-gradient(ellipse 60% 45% at 72% 104%, rgba(239,201,211,0.75), rgba(239,201,211,0) 100%), '
        'linear-gradient(155deg, #f5eff6, #eae3ee)',
  ),
  'meadow': (
    dark:
        'radial-gradient(ellipse 80% 65% at 14% 102%, rgba(111,138,69,0.52), rgba(111,138,69,0) 100%), '
        'radial-gradient(ellipse 70% 70% at 92% 40%, rgba(47,115,96,0.52), rgba(47,115,96,0) 100%), '
        'radial-gradient(ellipse 60% 45% at 40% -6%, rgba(138,138,79,0.36), rgba(138,138,79,0) 100%), '
        'linear-gradient(170deg, #16201a, #0e1512)',
    light:
        'radial-gradient(ellipse 80% 65% at 14% 102%, rgba(205,221,171,0.85), rgba(205,221,171,0) 100%), '
        'radial-gradient(ellipse 70% 70% at 92% 40%, rgba(180,217,202,0.8), rgba(180,217,202,0) 100%), '
        'radial-gradient(ellipse 60% 45% at 40% -6%, rgba(236,230,189,0.8), rgba(236,230,189,0) 100%), '
        'linear-gradient(170deg, #f1f4eb, #e4ebdf)',
  ),
  'midnight': (
    dark: 'linear-gradient(160deg, #26364f, #0c121d)',
    light: 'linear-gradient(160deg, #e6ecf5, #bfcbdd)',
  ),
  'slate': (
    dark: 'linear-gradient(160deg, #444c57, #1c2026)',
    light: 'linear-gradient(160deg, #f1f2f4, #cdd2d9)',
  ),
  'forest': (
    dark: 'linear-gradient(160deg, #2c4d45, #0f1b19)',
    light: 'linear-gradient(160deg, #e8f0ea, #bbd0c4)',
  ),
  'clay': (
    dark: 'linear-gradient(160deg, #5f4034, #201512)',
    light: 'linear-gradient(160deg, #f7ece4, #ddc0af)',
  ),
  'sand': (
    dark: 'linear-gradient(160deg, #544d3f, #201d17)',
    light: 'linear-gradient(160deg, #f8f4ea, #dccfb4)',
  ),
};

/// The gradient a background starts with when its kind becomes Gradient.
const defaultGradient = 'aurora';

/// The CSS of [value], a `gradient` as a background holds it: the preset it
/// names in the look [dark] asks for, else [value] itself.
String gradientCss(String value, {required bool dark}) =>
    switch (gradientPresets[value.trim()]) {
      final preset? => dark ? preset.dark : preset.light,
      _ => cleanGradient(value),
    };

/// Whether a background can hold [value] as its `gradient`: a preset's name
/// or CSS that [DashboardGradient.parse] reads.
bool isGradient(String value) =>
    gradientPresets.containsKey(value.trim()) ||
    DashboardGradient.parse(value) != null;

/// Typed [css] without what a line copied from a theme or a style sheet
/// has around the gradient: the name of the property and the semicolon.
String cleanGradient(String css) => css
    .trim()
    .replaceFirst(
      RegExp(r'^(lovelace-)?background(-image)?\s*:\s*', caseSensitive: false),
      '',
    )
    .replaceFirst(RegExp(r'\s*;$'), '')
    .replaceFirstMapped(
      RegExp(r'''^(["'])(.*)\1$''', dotAll: true),
      (m) => m[2]!.trim(),
    );

/// A length of a gradient: a share of the side it is measured along and
/// logical pixels, added together, so `right 20px` is all of the side less
/// 20 pixels.
class GradientLength {
  const GradientLength(this.share, [this.px = 0]);

  final double share;
  final double px;

  double of(double side) => share * side + px;

  bool get isShare => px == 0;
}

/// A color of a gradient ([argb]) and where it is along its line. A stop
/// with no place of its own goes between its neighbors.
class GradientStop {
  const GradientStop(this.argb, [this.at]);

  final int argb;
  final GradientLength? at;
}

/// One layer of a gradient, as `linear-gradient()` and `radial-gradient()`
/// describe it. A layer of one color has a single stop.
class GradientLayer {
  const GradientLayer({
    required this.stops,
    this.radial = false,
    this.angle = 180,
    this.corner,
    this.circle = false,
    this.extent = 'farthest-corner',
    this.width,
    this.height,
    this.x = const GradientLength(.5),
    this.y = const GradientLength(.5),
  });

  final List<GradientStop> stops;
  final bool radial;

  /// Where a linear layer runs to, in degrees clockwise from the top.
  final double angle;

  /// The corner a linear layer runs to in place of an [angle], as -1 or 1
  /// across and down.
  final (int, int)? corner;

  /// A radial layer's shape: a circle or an ellipse, as large as [extent]
  /// says unless it has a [width] and a [height] of its own (its radii),
  /// with its center at [x] and [y].
  final bool circle;
  final String extent;
  final GradientLength? width;
  final GradientLength? height;
  final GradientLength x;
  final GradientLength y;

  bool get solid => stops.length == 1;

  /// Where a linear layer starts and ends in a box [w] by [h].
  ({double x0, double y0, double x1, double y1}) line(double w, double h) {
    final double dx, dy;
    if (corner case (final cx, final cy)) {
      // The line to a corner is square to the one through the two corners
      // next to it, so those two have the color halfway.
      final n = math.sqrt(w * w + h * h);
      dx = n == 0 ? 0 : cx * h / n;
      dy = n == 0 ? 1 : cy * w / n;
    } else {
      final a = angle * math.pi / 180;
      dx = math.sin(a);
      dy = -math.cos(a);
    }
    final half = (w * dx.abs() + h * dy.abs()) / 2;
    return (
      x0: w / 2 - dx * half,
      y0: h / 2 - dy * half,
      x1: w / 2 + dx * half,
      y1: h / 2 + dy * half,
    );
  }

  /// A radial layer's center and its two radii in a box [w] by [h].
  ({double x, double y, double rx, double ry}) ellipse(double w, double h) {
    final cx = x.of(w), cy = y.of(h);
    ({double x, double y, double rx, double ry}) sized(double rx, double ry) =>
        (x: cx, y: cy, rx: math.max(rx, .01), ry: math.max(ry, .01));
    if (width case final own?) {
      return sized(own.of(w), (height ?? own).of(height == null ? w : h));
    }
    final near = extent.startsWith('closest');
    double pick(double a, double b) => near ? math.min(a, b) : math.max(a, b);
    final sideX = pick(cx.abs(), (w - cx).abs());
    final sideY = pick(cy.abs(), (h - cy).abs());
    if (extent.endsWith('side')) {
      return circle
          ? sized(pick(sideX, sideY), pick(sideX, sideY))
          : sized(sideX, sideY);
    }
    if (!circle) {
      // Through the corner, in the proportions the side's would have.
      return sized(sideX * math.sqrt2, sideY * math.sqrt2);
    }
    final r = math.sqrt(sideX * sideX + sideY * sideY);
    return sized(r, r);
  }

  /// The stops along a line [length] long, each at its share of the line
  /// and none before the one ahead of it, in steps the canvas blends as CSS
  /// does. They can start before 0 and end after 1.
  List<(double, int)> places(double length) {
    final at = [
      for (final s in stops)
        switch (s.at) {
          final own? => length <= 0 ? own.share : own.of(length) / length,
          _ => null,
        },
    ];
    at.first ??= 0;
    at.last ??= 1;
    double most = at.first!;
    for (var i = 0; i < at.length; i++) {
      if (at[i] case final own?) at[i] = most = math.max(most, own);
    }
    for (var i = 1; i < at.length; i++) {
      if (at[i] != null) continue;
      var next = i;
      while (at[next] == null) {
        next++;
      }
      final from = at[i - 1]!, step = (at[next]! - from) / (next - i + 1);
      for (var k = i; k < next; k++) {
        at[k] = from + step * (k - i + 1);
      }
    }
    final out = <(double, int)>[];
    for (var i = 0; i < stops.length; i++) {
      final here = stops[i].argb;
      if (i == 0) {
        out.add((at[0]!, here));
        continue;
      }
      final before = stops[i - 1].argb;
      // CSS blends a color with how see-through it is, so a fade to
      // `transparent` keeps its color. The canvas blends the two apart and
      // would go through gray, so such a stretch gets steps of its own.
      final fades =
          (before >>> 24) != (here >>> 24) &&
          (before & 0xFFFFFF) != (here & 0xFFFFFF) &&
          at[i]! > at[i - 1]!;
      if (fades) {
        const steps = 8;
        for (var k = 0; k <= steps; k++) {
          // The very ends are clear, so they take the color beside them.
          final t = k == 0
              ? .001
              : k == steps
              ? .999
              : k / steps;
          final c = blendArgb(before, here, t);
          final alpha = k == 0
              ? before >>> 24
              : k == steps
              ? here >>> 24
              : c >>> 24;
          out.add((
            at[i - 1]! + (at[i]! - at[i - 1]!) * k / steps,
            alpha << 24 | c & 0xFFFFFF,
          ));
        }
      } else {
        out.add((at[i]!, here));
      }
    }
    return out;
  }
}

/// The color [t] of the way from [a] to [b], blended as CSS does: each by
/// how much of it shows.
int blendArgb(int a, int b, double t) {
  final aa = (a >>> 24) * (1 - t), ba = (b >>> 24) * t;
  final alpha = aa + ba;
  if (alpha <= 0) return 0;
  int part(int shift) {
    final v = ((a >>> shift & 0xFF) * aa + (b >>> shift & 0xFF) * ba) / alpha;
    return v.round().clamp(0, 255);
  }

  return alpha.round().clamp(0, 255) << 24 |
      part(16) << 16 |
      part(8) << 8 |
      part(0);
}

/// A gradient of one layer with its colors evenly spaced, as the settings
/// draw it with controls: a [shape] of `linear` with its [angle] or
/// `radial` with its [center], and the [colors] as hex.
class SimpleGradient {
  const SimpleGradient({
    required this.shape,
    required this.colors,
    this.angle = 160,
    this.center = 'top right',
  });

  factory SimpleGradient.fromJson(Map<Object?, Object?> json) => SimpleGradient(
    shape: json['shape'] == 'radial' ? 'radial' : 'linear',
    angle: (json['angle'] as num?)?.round() ?? 160,
    center: gradientCenters.contains(json['center'])
        ? '${json['center']}'
        : 'top right',
    colors: [for (final c in json['colors'] as List? ?? const []) '$c'],
  );

  final String shape;
  final int angle;
  final String center;
  final List<String> colors;

  static const least = 2;
  static const most = 6;

  SimpleGradient copyWith({
    String? shape,
    int? angle,
    String? center,
    List<String>? colors,
  }) => SimpleGradient(
    shape: shape ?? this.shape,
    angle: angle ?? this.angle,
    center: center ?? this.center,
    colors: colors ?? this.colors,
  );

  String get css => shape == 'radial'
      ? 'radial-gradient(circle at $center, ${colors.join(', ')})'
      : 'linear-gradient(${angle}deg, ${colors.join(', ')})';

  Map<String, Object?> toJson() => {
    'shape': shape,
    'angle': angle,
    'center': center,
    'colors': colors,
  };
}

/// Where the settings can put the center of a radial gradient, as CSS
/// writes it.
const gradientCenters = [
  'top left',
  'top',
  'top right',
  'left',
  'center',
  'right',
  'bottom left',
  'bottom',
  'bottom right',
];

/// A CSS gradient as the app draws it: its [layers], the one on top first.
class DashboardGradient {
  const DashboardGradient(this.layers);

  final List<GradientLayer> layers;

  /// Whether nothing shows through: some layer has no see-through color.
  bool get covers =>
      layers.any((l) => l.stops.every((s) => s.argb >>> 24 == 255));

  /// No theme needs more, and a page of text is not a gradient.
  static const mostText = 8192;
  static const mostLayers = 24;
  static const mostStops = 64;

  /// Reads [css], one or more `linear-gradient()` and `radial-gradient()`
  /// with commas between them, the last of which can be a color. Null when
  /// there is anything in it the app does not draw.
  static DashboardGradient? parse(String css) {
    final text = cleanGradient(css).toLowerCase();
    if (text.isEmpty || text.length > mostText) return null;
    final parts = _split(text, ',');
    if (parts == null || parts.length > mostLayers) return null;
    final layers = <GradientLayer>[];
    for (var i = 0; i < parts.length; i++) {
      // What a `background` can say after the gradient changes nothing on
      // a gradient that fills the screen.
      final part = parts[i].replaceFirst(_after, ')');
      final call = _call.firstMatch(part);
      final layer = call != null
          ? _layer(call[1] == 'radial', call[2]!)
          : i > 0 && i == parts.length - 1
          ? switch (cssColor(part)) {
              final int c => GradientLayer(stops: [GradientStop(c)]),
              _ => null,
            }
          : null;
      if (layer == null) return null;
      layers.add(layer);
    }
    return DashboardGradient(layers);
  }

  /// This gradient as the settings can draw it with controls, or null when
  /// it has more to it than they do.
  SimpleGradient? get simple {
    if (layers.length != 1) return null;
    final l = layers.single;
    final n = l.stops.length;
    if (n < SimpleGradient.least || n > SimpleGradient.most) return null;
    for (var i = 0; i < n; i++) {
      final at = l.stops[i].at;
      if (at == null) continue;
      if (!at.isShare || (at.share - i / (n - 1)).abs() > .006) return null;
    }
    final colors = [for (final s in l.stops) argbHex(s.argb)];
    if (!l.radial) {
      if (l.corner != null || l.angle != l.angle.roundToDouble()) return null;
      return SimpleGradient(
        shape: 'linear',
        angle: l.angle.round() % 360,
        colors: colors,
      );
    }
    if (!l.circle || l.width != null || l.extent != 'farthest-corner') {
      return null;
    }
    int? third(GradientLength at) => switch (at) {
      GradientLength(px: 0, share: 0) => 0,
      GradientLength(px: 0, share: .5) => 1,
      GradientLength(px: 0, share: 1) => 2,
      _ => null,
    };
    final across = third(l.x), down = third(l.y);
    if (across == null || down == null) return null;
    return SimpleGradient(
      shape: 'radial',
      center: gradientCenters[down * 3 + across],
      colors: colors,
    );
  }

  static final _call = RegExp(
    r'^(linear|radial)-gradient\((.*)\)$',
    dotAll: true,
  );
  static final _after = RegExp(
    r'\)(\s+(fixed|scroll|local|no-repeat|center|cover|/))+$',
  );

  /// [text] at each [mark] outside parentheses, trimmed, or null when the
  /// parentheses do not match or a part is empty.
  static List<String>? _split(String text, String mark) {
    final out = <String>[];
    var depth = 0, from = 0;
    final space = mark == ' ';
    void cut(int to) {
      final part = text.substring(from, to).trim();
      if (!space || part.isNotEmpty) out.add(part);
      from = to + 1;
    }

    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (c == '(') depth++;
      if (c == ')' && --depth < 0) return null;
      if (depth == 0 && (space ? c.trim().isEmpty : c == mark)) cut(i);
    }
    if (depth != 0) return null;
    cut(text.length);
    return out.any((p) => p.isEmpty) ? null : out;
  }

  static GradientLayer? _layer(bool radial, String inside) {
    final parts = _split(inside, ',');
    if (parts == null) return null;
    // The first part is the shape or the direction, or a stop already.
    final first = _split(parts.first, ' ');
    if (first == null || first.isEmpty) return null;
    final stopsFrom = cssColor(first.first) == null ? 1 : 0;
    final stops = <GradientStop>[];
    for (final part in parts.skip(stopsFrom)) {
      final words = _split(part, ' ');
      if (words == null || words.isEmpty || words.length > 3) return null;
      final color = cssColor(words.first);
      if (color == null) return null;
      if (words.length == 1) stops.add(GradientStop(color));
      for (final w in words.skip(1)) {
        final at = _length(w);
        if (at == null) return null;
        stops.add(GradientStop(color, at));
      }
    }
    if (stops.length < 2 || stops.length > mostStops) return null;
    if (stopsFrom == 0) return GradientLayer(radial: radial, stops: stops);
    return radial ? _radial(first, stops) : _linear(first, stops);
  }

  static GradientLayer? _linear(List<String> words, List<GradientStop> stops) {
    if (words.first != 'to') {
      final angle = words.length == 1 ? _angle(words.first) : null;
      return angle == null ? null : GradientLayer(angle: angle, stops: stops);
    }
    if (words.length < 2 || words.length > 3) return null;
    int? across, down;
    for (final w in words.skip(1)) {
      switch (w) {
        case 'left' || 'right' when across == null:
          across = w == 'left' ? -1 : 1;
        case 'top' || 'bottom' when down == null:
          down = w == 'top' ? -1 : 1;
        default:
          return null;
      }
    }
    return across != null && down != null
        ? GradientLayer(corner: (across, down), stops: stops)
        : GradientLayer(
            angle: across != null
                ? (across > 0 ? 90 : 270)
                : (down! > 0 ? 180 : 0),
            stops: stops,
          );
  }

  static GradientLayer? _radial(List<String> words, List<GradientStop> stops) {
    final at = words.indexOf('at');
    String? shape, extent;
    final sizes = <GradientLength>[];
    for (final w in at < 0 ? words : words.sublist(0, at)) {
      switch (w) {
        case 'circle' || 'ellipse' when shape == null:
          shape = w;
        case 'closest-side' ||
                'closest-corner' ||
                'farthest-side' ||
                'farthest-corner'
            when extent == null:
          extent = w;
        default:
          final size = _length(w);
          if (size == null || size.share < 0 || size.px < 0) return null;
          sizes.add(size);
      }
    }
    if (sizes.length > 2 || (extent != null && sizes.isNotEmpty)) return null;
    // One size is a circle's and is no percent. Two are an ellipse's.
    if (sizes.length == 1 && (shape == 'ellipse' || sizes.first.share != 0)) {
      return null;
    }
    if (sizes.length == 2 && shape == 'circle') return null;
    final center = at < 0
        ? (const GradientLength(.5), const GradientLength(.5))
        : _position(words.sublist(at + 1));
    if (center == null) return null;
    return GradientLayer(
      radial: true,
      circle: shape == 'circle' || sizes.length == 1,
      extent: extent ?? 'farthest-corner',
      width: sizes.firstOrNull,
      height: sizes.length == 2 ? sizes[1] : null,
      x: center.$1,
      y: center.$2,
      stops: stops,
    );
  }

  /// What follows `at`: one or two places, or two sides with how far in
  /// from each, such as `right 20px bottom 10%`.
  static (GradientLength, GradientLength)? _position(List<String> words) {
    const middle = GradientLength(.5);
    GradientLength? side(String w) => switch (w) {
      'left' || 'top' => const GradientLength(0),
      'right' || 'bottom' => const GradientLength(1),
      'center' => middle,
      _ => null,
    };
    bool across(String w) => w == 'left' || w == 'right';
    bool down(String w) => w == 'top' || w == 'bottom';
    if (words.length == 4) {
      final (a, b) = (words[0], words[2]);
      final inA = _length(words[1]), inB = _length(words[3]);
      if (inA == null || inB == null) return null;
      GradientLength from(String s, GradientLength by) =>
          s == 'right' || s == 'bottom'
          ? GradientLength(1 - by.share, -by.px)
          : by;
      if (across(a) && down(b)) return (from(a, inA), from(b, inB));
      if (down(a) && across(b)) return (from(b, inB), from(a, inA));
      return null;
    }
    if (words.isEmpty || words.length > 2) return null;
    if (words.length == 1) {
      final w = words.single;
      final v = side(w) ?? _length(w);
      if (v == null) return null;
      return down(w) ? (middle, v) : (v, middle);
    }
    var [a, b] = words;
    if (down(a) || across(b)) {
      // The two can come in either order when both are words.
      if (side(a) == null || side(b) == null) return null;
      (a, b) = (b, a);
    }
    if (down(a) || across(b)) return null;
    final x = side(a) ?? _length(a), y = side(b) ?? _length(b);
    return x == null || y == null ? null : (x, y);
  }

  static final _number = RegExp(r'^([+-]?(?:\d+\.?\d*|\.\d+))([a-z%]*)$');

  static GradientLength? _length(String w) {
    final m = _number.firstMatch(w);
    if (m == null) return null;
    final n = double.parse(m[1]!);
    if (n.abs() > 100000) return null;
    return switch (m[2]) {
      '%' => GradientLength(n / 100),
      'px' => GradientLength(0, n),
      'em' || 'rem' => GradientLength(0, n * 16),
      '' when n == 0 => const GradientLength(0),
      _ => null,
    };
  }

  static double? _angle(String w) {
    final m = _number.firstMatch(w);
    if (m == null) return null;
    final n = double.parse(m[1]!);
    if (n.abs() > 100000) return null;
    final degrees = switch (m[2]) {
      'deg' => n,
      'turn' => n * 360,
      'grad' => n * .9,
      'rad' => n * 180 / math.pi,
      '' when n == 0 => 0.0,
      _ => null,
    };
    return degrees == null ? null : degrees % 360;
  }
}

/// [argb] as CSS writes it: `#rrggbb`, with two digits more when it is
/// see-through.
String argbHex(int argb) {
  final alpha = argb >>> 24;
  final rgb = (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
  return alpha == 255
      ? '#$rgb'
      : '#$rgb${alpha.toRadixString(16).padLeft(2, '0')}';
}

/// A color as CSS writes it, as ARGB: hex, `rgb()`, `hsl()`, a name or
/// `transparent`. Null when it is none of them.
int? cssColor(String value) {
  final text = value.trim().toLowerCase();
  if (text == 'transparent') return 0;
  if (_cssNames[text] case final rgb?) return 0xFF000000 | rgb;
  if (text.startsWith('#')) {
    var hex = text.substring(1);
    if (!RegExp(r'^[0-9a-f]+$').hasMatch(hex)) return null;
    if (hex.length == 3 || hex.length == 4) {
      hex = [for (final c in hex.split('')) '$c$c'].join();
    }
    if (hex.length == 6) hex = '${hex}ff';
    if (hex.length != 8) return null;
    final n = int.parse(hex, radix: 16);
    return (n & 0xFF) << 24 | n >>> 8;
  }
  final call = RegExp(
    r'^(rgb|hsl)a?\(([^()]*)\)$',
    dotAll: true,
  ).firstMatch(text);
  if (call == null) return null;
  final words = [
    for (final w in call[2]!.split(RegExp(r'[\s,/]+')))
      if (w.isNotEmpty) w,
  ];
  if (words.length != 3 && words.length != 4) return null;
  // A number, or a percent of [whole].
  double? number(String w, double whole) {
    final percent = w.endsWith('%');
    final n = double.tryParse(percent ? w.substring(0, w.length - 1) : w);
    if (n == null || !n.isFinite) return null;
    return percent ? n * whole / 100 : n;
  }

  final alpha = words.length == 4 ? number(words[3], 1) : 1.0;
  if (alpha == null) return null;
  int argb(double r, double g, double b) {
    int part(double v) => v.round().clamp(0, 255);
    return part(alpha * 255) << 24 | part(r) << 16 | part(g) << 8 | part(b);
  }

  if (call[1] == 'rgb') {
    final r = number(words[0], 255);
    final g = number(words[1], 255);
    final b = number(words[2], 255);
    return r == null || g == null || b == null ? null : argb(r, g, b);
  }
  final h = double.tryParse(words[0]) ?? DashboardGradient._angle(words[0]);
  final s = number(words[1], 100), l = number(words[2], 100);
  if (h == null || !h.isFinite || s == null || l == null) return null;
  final sat = (s / 100).clamp(0.0, 1.0), light = (l / 100).clamp(0.0, 1.0);
  double part(double n) {
    final k = (n + h / 30) % 12;
    final a = sat * math.min(light, 1 - light);
    return 255 *
        (light - a * math.max(-1, math.min(math.min(k - 3, 9 - k), 1)));
  }

  return argb(part(0), part(8), part(4));
}

/// The color names of CSS.
const _cssNames = <String, int>{
  'aliceblue': 0xF0F8FF,
  'antiquewhite': 0xFAEBD7,
  'aqua': 0x00FFFF,
  'aquamarine': 0x7FFFD4,
  'azure': 0xF0FFFF,
  'beige': 0xF5F5DC,
  'bisque': 0xFFE4C4,
  'black': 0x000000,
  'blanchedalmond': 0xFFEBCD,
  'blue': 0x0000FF,
  'blueviolet': 0x8A2BE2,
  'brown': 0xA52A2A,
  'burlywood': 0xDEB887,
  'cadetblue': 0x5F9EA0,
  'chartreuse': 0x7FFF00,
  'chocolate': 0xD2691E,
  'coral': 0xFF7F50,
  'cornflowerblue': 0x6495ED,
  'cornsilk': 0xFFF8DC,
  'crimson': 0xDC143C,
  'cyan': 0x00FFFF,
  'darkblue': 0x00008B,
  'darkcyan': 0x008B8B,
  'darkgoldenrod': 0xB8860B,
  'darkgray': 0xA9A9A9,
  'darkgreen': 0x006400,
  'darkgrey': 0xA9A9A9,
  'darkkhaki': 0xBDB76B,
  'darkmagenta': 0x8B008B,
  'darkolivegreen': 0x556B2F,
  'darkorange': 0xFF8C00,
  'darkorchid': 0x9932CC,
  'darkred': 0x8B0000,
  'darksalmon': 0xE9967A,
  'darkseagreen': 0x8FBC8F,
  'darkslateblue': 0x483D8B,
  'darkslategray': 0x2F4F4F,
  'darkslategrey': 0x2F4F4F,
  'darkturquoise': 0x00CED1,
  'darkviolet': 0x9400D3,
  'deeppink': 0xFF1493,
  'deepskyblue': 0x00BFFF,
  'dimgray': 0x696969,
  'dimgrey': 0x696969,
  'dodgerblue': 0x1E90FF,
  'firebrick': 0xB22222,
  'floralwhite': 0xFFFAF0,
  'forestgreen': 0x228B22,
  'fuchsia': 0xFF00FF,
  'gainsboro': 0xDCDCDC,
  'ghostwhite': 0xF8F8FF,
  'gold': 0xFFD700,
  'goldenrod': 0xDAA520,
  'gray': 0x808080,
  'green': 0x008000,
  'greenyellow': 0xADFF2F,
  'grey': 0x808080,
  'honeydew': 0xF0FFF0,
  'hotpink': 0xFF69B4,
  'indianred': 0xCD5C5C,
  'indigo': 0x4B0082,
  'ivory': 0xFFFFF0,
  'khaki': 0xF0E68C,
  'lavender': 0xE6E6FA,
  'lavenderblush': 0xFFF0F5,
  'lawngreen': 0x7CFC00,
  'lemonchiffon': 0xFFFACD,
  'lightblue': 0xADD8E6,
  'lightcoral': 0xF08080,
  'lightcyan': 0xE0FFFF,
  'lightgoldenrodyellow': 0xFAFAD2,
  'lightgray': 0xD3D3D3,
  'lightgreen': 0x90EE90,
  'lightgrey': 0xD3D3D3,
  'lightpink': 0xFFB6C1,
  'lightsalmon': 0xFFA07A,
  'lightseagreen': 0x20B2AA,
  'lightskyblue': 0x87CEFA,
  'lightslategray': 0x778899,
  'lightslategrey': 0x778899,
  'lightsteelblue': 0xB0C4DE,
  'lightyellow': 0xFFFFE0,
  'lime': 0x00FF00,
  'limegreen': 0x32CD32,
  'linen': 0xFAF0E6,
  'magenta': 0xFF00FF,
  'maroon': 0x800000,
  'mediumaquamarine': 0x66CDAA,
  'mediumblue': 0x0000CD,
  'mediumorchid': 0xBA55D3,
  'mediumpurple': 0x9370DB,
  'mediumseagreen': 0x3CB371,
  'mediumslateblue': 0x7B68EE,
  'mediumspringgreen': 0x00FA9A,
  'mediumturquoise': 0x48D1CC,
  'mediumvioletred': 0xC71585,
  'midnightblue': 0x191970,
  'mintcream': 0xF5FFFA,
  'mistyrose': 0xFFE4E1,
  'moccasin': 0xFFE4B5,
  'navajowhite': 0xFFDEAD,
  'navy': 0x000080,
  'oldlace': 0xFDF5E6,
  'olive': 0x808000,
  'olivedrab': 0x6B8E23,
  'orange': 0xFFA500,
  'orangered': 0xFF4500,
  'orchid': 0xDA70D6,
  'palegoldenrod': 0xEEE8AA,
  'palegreen': 0x98FB98,
  'paleturquoise': 0xAFEEEE,
  'palevioletred': 0xDB7093,
  'papayawhip': 0xFFEFD5,
  'peachpuff': 0xFFDAB9,
  'peru': 0xCD853F,
  'pink': 0xFFC0CB,
  'plum': 0xDDA0DD,
  'powderblue': 0xB0E0E6,
  'purple': 0x800080,
  'rebeccapurple': 0x663399,
  'red': 0xFF0000,
  'rosybrown': 0xBC8F8F,
  'royalblue': 0x4169E1,
  'saddlebrown': 0x8B4513,
  'salmon': 0xFA8072,
  'sandybrown': 0xF4A460,
  'seagreen': 0x2E8B57,
  'seashell': 0xFFF5EE,
  'sienna': 0xA0522D,
  'silver': 0xC0C0C0,
  'skyblue': 0x87CEEB,
  'slateblue': 0x6A5ACD,
  'slategray': 0x708090,
  'slategrey': 0x708090,
  'snow': 0xFFFAFA,
  'springgreen': 0x00FF7F,
  'steelblue': 0x4682B4,
  'tan': 0xD2B48C,
  'teal': 0x008080,
  'thistle': 0xD8BFD8,
  'tomato': 0xFF6347,
  'turquoise': 0x40E0D0,
  'violet': 0xEE82EE,
  'wheat': 0xF5DEB3,
  'white': 0xFFFFFF,
  'whitesmoke': 0xF5F5F5,
  'yellow': 0xFFFF00,
  'yellowgreen': 0x9ACD32,
};
