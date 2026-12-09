import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';

/// What a light's more info shows besides its brightness, as Home
/// Assistant's does: the light's favorite colors, a wheel to pick any
/// color from and, for a group, the lights in it.

/// The sRGB color of light at [kelvin], as Home Assistant computes it.
List<int> kelvinRgb(num kelvin) {
  final t = kelvin / 100;
  double r, g, b;
  if (t <= 66) {
    r = 255;
    g = 99.4708025861 * math.log(t) - 161.1195681661;
    b = t <= 19 ? 0 : 138.5177312231 * math.log(t - 10) - 305.0447927307;
  } else {
    r = 329.698727446 * math.pow(t - 60, -0.1332047592);
    g = 288.1221695283 * math.pow(t - 60, -0.0755148492);
    b = 255;
  }
  int c(double v) => v.isFinite ? v.clamp(0, 255).round() : 0;
  return [c(r), c(g), c(b)];
}

/// An approximate sRGB color of light at [kelvin], for swatches and
/// sliders.
Color kelvinColor(int kelvin) {
  final c = kelvinRgb(kelvin);
  // Paler, as Home Assistant's own swatches are.
  return Color.lerp(Color.fromARGB(255, c[0], c[1], c[2]), Colors.white, .25)!;
}

/// Home Assistant's color modes in which a light shows a color.
const lightColorModeNames = {'hs', 'rgb', 'rgbw', 'rgbww', 'xy'};

/// Whether a light takes a color.
bool lightSupportsColor(EntityState? s) =>
    lightColorModes(s).any(lightColorModeNames.contains);

/// Whether a light takes a color temperature.
bool lightSupportsTemperature(EntityState? s) =>
    lightColorModes(s).contains('color_temp');

/// The color temperatures a light takes, in kelvin, warmest first.
(double, double) lightKelvinRange(EntityState? s) {
  final lo = s?.attributes['min_color_temp_kelvin'];
  final hi = s?.attributes['max_color_temp_kelvin'];
  final a = lo is num ? lo.toDouble() : 2000.0;
  final b = hi is num ? hi.toDouble() : 6500.0;
  return b > a ? (a, b) : (2000, 6500);
}

/// The color a light shows now as a hue from 0 to 360 and a saturation
/// from 0 to 100, or null while it is off or shows a color temperature.
(double, double)? lightHueSaturation(EntityState? s) {
  if (s?.state != 'on') return null;
  if (!lightColorModeNames.contains(s?.attributes['color_mode'])) return null;
  final hs = s?.attributes['hs_color'];
  if (hs is! List || hs.length != 2 || hs.any((v) => v is! num)) return null;
  return (
    ((hs[0] as num).toDouble() % 360),
    (hs[1] as num).toDouble().clamp(0, 100).toDouble(),
  );
}

/// The four colors Home Assistant offers a color light that has no
/// favorites of its own.
const _defaultColors = [
  [127, 172, 255],
  [215, 150, 255],
  [255, 158, 243],
  [255, 110, 84],
];

/// How many numbers each kind of favorite color holds.
const _favoriteSizes = {
  'hs_color': 2,
  'rgb_color': 3,
  'rgbw_color': 4,
  'rgbww_color': 5,
};

/// One favorite color as `light.turn_on` takes it, or null for anything
/// else.
Map<String, Object?>? _favorite(Object? raw) {
  if (raw is! Map) return null;
  final k = raw['color_temp_kelvin'];
  if (k is num) return {'color_temp_kelvin': k.round()};
  for (final e in _favoriteSizes.entries) {
    final v = raw[e.key];
    if (v is List && v.length == e.value && v.every((n) => n is num)) {
      return {
        e.key: [for (final n in v) n as num],
      };
    }
  }
  return null;
}

/// A light's favorite colors, as Home Assistant's more info shows them:
/// the ones saved for the light in Home Assistant, from its entity
/// registry [entry], else Home Assistant's own defaults for what the light
/// supports. Each is the data `light.turn_on` takes. A light whose
/// favorites were all removed has none.
List<Map<String, Object?>> lightFavoriteColors(
  EntityState? s,
  Map<String, Object?>? entry,
) {
  final temps = lightSupportsTemperature(s);
  final colors = lightSupportsColor(s);
  if (!temps && !colors) return const [];
  final saved = switch (entry?['options']) {
    {'light': {'favorite_colors': final List list}} => list,
    _ => null,
  };
  if (saved != null) {
    return [for (final raw in saved) ?_favorite(raw)];
  }
  // Four whites, warm to cool: color temperatures where the light takes
  // them, else the same whites as colors.
  final (lo, hi) = temps ? lightKelvinRange(s) : (2000.0, 6500.0);
  return [
    for (var i = 0; i < 4; i++)
      if (temps)
        {'color_temp_kelvin': (lo + (hi - lo) * i / 3).round()}
      else
        {'rgb_color': kelvinRgb((lo + (hi - lo) * i / 3).round())},
    if (colors)
      for (final c in _defaultColors) {'rgb_color': c},
  ];
}

/// The red, green and blue [favorite] gives a light, or null for a color
/// temperature.
List<int>? _favoriteRgb(Map<String, Object?> favorite, EntityState? s) {
  List<num> list(String key) => (favorite[key] as List).cast<num>();
  List<int> scaled(List<num> from, List<double> to) {
    // The brightest channel stays as bright as the brightest one given.
    final top = to.reduce(math.max);
    final f = top == 0 ? 0.0 : from.reduce(math.max) / top;
    return [for (final v in to) (v * f).round().clamp(0, 255)];
  }

  if (favorite.containsKey('hs_color')) {
    final hs = list('hs_color');
    final c = HSVColor.fromAHSV(
      1,
      hs[0].toDouble() % 360,
      (hs[1] / 100).clamp(0, 1).toDouble(),
      1,
    ).toColor();
    return [(c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round()];
  }
  if (favorite.containsKey('rgb_color')) {
    return [for (final v in list('rgb_color')) v.round().clamp(0, 255)];
  }
  if (favorite.containsKey('rgbw_color')) {
    final c = list('rgbw_color');
    return scaled(c, [for (var i = 0; i < 3; i++) (c[i] + c[3]).toDouble()]);
  }
  if (favorite.containsKey('rgbww_color')) {
    // The two whites mix into one color temperature between the light's
    // warmest and coolest, added to the color as far as they are lit.
    final c = list('rgbww_color');
    final (lo, hi) = lightKelvinRange(s);
    final warm = 1e6 / lo, cool = 1e6 / hi;
    final both = c[3] + c[4];
    final mired = cool + (both == 0 ? .5 : c[4] / both) * (warm - cool);
    final white = kelvinRgb(1e6 / mired);
    final level = math.max(c[3], c[4]) / 255;
    return scaled(c, [for (var i = 0; i < 3; i++) c[i] + white[i] * level]);
  }
  return null;
}

/// The color of the swatch of [favorite].
Color lightFavoriteSwatch(Map<String, Object?> favorite, EntityState? s) {
  final k = favorite['color_temp_kelvin'];
  if (k is num) return kelvinColor(k.round());
  final c = _favoriteRgb(favorite, s);
  return c == null ? Colors.white : Color.fromARGB(255, c[0], c[1], c[2]);
}

/// What a screen reader calls [favorite]: its kelvin or its color as a
/// hex code after [colorWord].
String lightFavoriteLabel(
  Map<String, Object?> favorite,
  EntityState? s,
  String colorWord,
) {
  final k = favorite['color_temp_kelvin'];
  if (k is num) return '${k.round()} K';
  final c = _favoriteRgb(favorite, s) ?? const [255, 255, 255];
  String hex(int v) => v.toRadixString(16).padLeft(2, '0').toUpperCase();
  return '$colorWord #${hex(c[0])}${hex(c[1])}${hex(c[2])}';
}

/// Whether the light shows [favorite] now.
bool lightFavoriteIsCurrent(Map<String, Object?> favorite, EntityState? s) {
  if (s?.state != 'on') return false;
  final mode = s?.attributes['color_mode'];
  final k = favorite['color_temp_kelvin'];
  if (k is num) {
    final now = s?.attributes['color_temp_kelvin'];
    // A light rounds a temperature to what it can show.
    return mode == 'color_temp' && now is num && (now - k).abs() <= k * .015;
  }
  if (!lightColorModeNames.contains(mode)) return false;
  final want = _favoriteRgb(favorite, s);
  final rgb = s?.attributes['rgb_color'];
  if (want == null || rgb is! List || rgb.length != 3) return false;
  for (var i = 0; i < 3; i++) {
    final v = rgb[i];
    if (v is! num || (v - want[i]).abs() > 10) return false;
  }
  return true;
}

/// The lights in a group, as Home Assistant's more info lists them: from
/// the group's entity registry [entry] when it names them, else from its
/// `entity_id` attribute. None for a light that is not a group.
List<String> lightGroupMembers(EntityState? s, Map<String, Object?>? entry) {
  final ids = switch (entry?['capabilities']) {
    {'group_entities': final List list} => list,
    _ => s?.attributes['group_entities'] ?? s?.attributes['entity_id'],
  };
  if (ids is! List) return const [];
  final seen = <String>{?s?.entityId};
  return [
    for (final id in ids)
      if (id is String && seen.add(id)) id,
  ];
}

/// Home Assistant's color wheel: the hue around it and the saturation from
/// its white middle to its rim. The marker follows the finger and
/// [onDone] runs once when the finger lifts.
class LightColorWheel extends StatefulWidget {
  const LightColorWheel({
    super.key,
    required this.feel,
    required this.theme,
    required this.diameter,
    required this.value,
    required this.label,
    required this.enabled,
    required this.onDone,
  });

  /// Plays the haptics and the theme's sound for a touch.
  final ValueChanged<TouchFeedback> feel;

  final DashboardTheme theme;
  final double diameter;

  /// The light's hue from 0 to 360 and saturation from 0 to 100, or null
  /// while it shows no color: the wheel then has no marker.
  final (double, double)? value;
  final String label;
  final bool enabled;
  final ValueChanged<(double, double)> onDone;

  @override
  State<LightColorWheel> createState() => _LightColorWheelState();
}

class _LightColorWheelState extends State<LightColorWheel> {
  (double, double)? _drag;

  /// The last pick, shown until the light's own color arrives.
  (double, double)? _sent;

  @override
  void didUpdateWidget(LightColorWheel old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && _drag == null) _sent = null;
  }

  double get _radius => widget.diameter / 2;

  (double, double) _at(Offset p) {
    final v = p - Offset(_radius, _radius);
    final hue = (math.atan2(v.dy, v.dx) * 180 / math.pi + 360) % 360;
    return (hue, (v.distance / _radius).clamp(0, 1).toDouble() * 100);
  }

  Offset _where((double, double) hs) {
    final a = hs.$1 * math.pi / 180;
    final r = hs.$2 / 100 * _radius;
    return Offset(_radius + math.cos(a) * r, _radius + math.sin(a) * r);
  }

  void _move(Offset p) => setState(() => _drag = _at(p));

  /// A drag taken away, as by the dialog closing: the marker goes back.
  void _cancel() {
    if (mounted && _drag != null) setState(() => _drag = null);
  }

  void _done((double, double)? hs) {
    if (hs == null) return;
    widget.feel(TouchFeedback.tap);
    // Whole degrees and percent, as the light is sent them.
    final sent = (hs.$1.roundToDouble() % 360, hs.$2.roundToDouble());
    setState(() {
      _drag = null;
      _sent = sent;
    });
    widget.onDone(sent);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final d = widget.diameter;
    final hs = _drag ?? _sent ?? widget.value;
    final on = widget.enabled;
    final dragging = _drag != null;
    // Under a finger the marker grows and rides above it, to stay in view.
    final size = dragging ? 44.0 : 28.0;
    final at = hs == null ? null : _where(hs) - Offset(0, dragging ? 44 : 0);
    return Semantics(
      label: widget.label,
      value: hs == null ? null : '${hs.$1.round()}°, ${hs.$2.round()}%',
      enabled: on,
      child: Opacity(
        opacity: on ? 1 : .4,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // One of the two takes the drag, whichever way it starts, before
          // a dialog that scrolls can.
          onVerticalDragStart: on ? (e) => _move(e.localPosition) : null,
          onVerticalDragUpdate: on ? (e) => _move(e.localPosition) : null,
          onVerticalDragEnd: on ? (_) => _done(_drag) : null,
          onVerticalDragCancel: _cancel,
          onHorizontalDragStart: on ? (e) => _move(e.localPosition) : null,
          onHorizontalDragUpdate: on ? (e) => _move(e.localPosition) : null,
          onHorizontalDragEnd: on ? (_) => _done(_drag) : null,
          onHorizontalDragCancel: _cancel,
          onTapUp: on ? (e) => _done(_at(e.localPosition)) : null,
          child: SizedBox(
            width: d,
            height: d,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _WheelPainter(
                        rim: t.controls.rim ?? t.cardBorder,
                      ),
                    ),
                  ),
                ),
                if (hs != null && at != null)
                  Positioned(
                    left: at.dx - size / 2,
                    top: at.dy - size / 2,
                    width: size,
                    height: size,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: HSVColor.fromAHSV(
                            1,
                            hs.$1,
                            hs.$2 / 100,
                            1,
                          ).toColor(),
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: const [
                            BoxShadow(color: Color(0x66000000), blurRadius: 4),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Every hue around the wheel, fading to white at its middle.
class _WheelPainter extends CustomPainter {
  const _WheelPainter({required this.rim});

  final Color rim;

  static const _hues = [
    Color(0xFFFF0000),
    Color(0xFFFFFF00),
    Color(0xFF00FF00),
    Color(0xFF00FFFF),
    Color(0xFF0000FF),
    Color(0xFFFF00FF),
    Color(0xFFFF0000),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final box = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c,
      r,
      Paint()..shader = const SweepGradient(colors: _hues).createShader(box),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFFFFFFFF), Color(0x00FFFFFF)],
        ).createShader(box),
    );
    canvas.drawCircle(
      c,
      r - .5,
      Paint()
        ..color = rim
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.rim != rim;
}

/// The lights of a group, one under the other, as Home Assistant's more
/// info lists them under the group's own controls: each with its icon, its
/// name and state and its brightness, or a switch when it does not dim. A
/// tap on the icon turns the light on or off and a tap on the row opens
/// its own more info.
class LightGroupMembers extends StatelessWidget {
  const LightGroupMembers({
    super.key,
    required this.scope,
    required this.members,
  });

  final CardScope scope;
  final List<String> members;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, id) in members.indexed)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
          child: _MemberRow(key: ValueKey(id), scope: scope, id: id),
        ),
    ],
  );
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({super.key, required this.scope, required this.id});

  final CardScope scope;
  final String id;

  @override
  Widget build(BuildContext context) {
    final m = scope.manager, t = scope.theme;
    return ValueListenableBuilder<EntityState?>(
      valueListenable: m.entities.watch(id),
      builder: (context, s, _) {
        final color = t.domainColor(s);
        final off = s == null || s.unavailable;
        final on = entityIsActive(s);
        final b = s?.attributes['brightness'];
        void turn(bool on, [Map<String, Object?>? data]) => unawaited(
          m.runAction({
            'action': 'perform-action',
            'perform_action': on ? 'light.turn_on' : 'light.turn_off',
            'target': {'entity_id': id},
            'data': ?data,
          }),
        );
        // An outline, not a fill: the slider's own track shows on the
        // dialog's color.
        return Material(
          type: MaterialType.transparency,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: t.text.withValues(alpha: .12)),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: scope.tapped(() => m.showMoreInfoMember(id)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: LayoutBuilder(
                builder: (context, box) => Row(
                  children: [
                    Semantics(
                      button: true,
                      label: m.serviceName(
                        'light',
                        on ? 'turn_off' : 'turn_on',
                        on ? 'Turn off' : 'Turn on',
                      ),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: off ? null : scope.tapped(() => turn(!on)),
                        child: CardDisc(
                          scope: scope,
                          icon:
                              s?.icon ?? domainIcon(s, fallbackDomain: 'light'),
                          color: color,
                          active: on,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            s?.friendlyName ?? id,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: t.text,
                            ),
                          ),
                          if (s != null)
                            Text(
                              stateText(scope, s),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, color: t.muted),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (lightHasBrightness(s))
                      IgnorePointer(
                        ignoring: off,
                        child: Opacity(
                          opacity: off ? .4 : 1,
                          child: SizedBox(
                            width: (box.maxWidth * .4)
                                .clamp(96, 160)
                                .toDouble(),
                            height: 40,
                            child: FeatureSlider(
                              scope: scope,
                              value: !on
                                  ? 0
                                  : b is num
                                  ? (b / 255).clamp(0, 1).toDouble()
                                  : 1,
                              color: color,
                              onSet: (v) {
                                final pct = (v * 100).round().clamp(0, 100);
                                turn(pct > 0, {
                                  if (pct > 0) 'brightness_pct': pct,
                                });
                              },
                            ),
                          ),
                        ),
                      )
                    else
                      DashboardSwitch(
                        scope: scope,
                        value: on,
                        accent: color,
                        onChanged: off
                            ? null
                            : (v) {
                                scope.feedback(TouchFeedback.tap);
                                turn(v);
                              },
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
