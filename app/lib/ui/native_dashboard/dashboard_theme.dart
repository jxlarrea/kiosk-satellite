import 'dart:io';

import 'package:flutter/material.dart';

import '../../managers/calendar/calendar_model.dart' show parseRgb;
import '../../managers/settings/definitions.dart' show isClockBackgroundUrl;

import '../../managers/native_dashboards/entity_store.dart';

/// The three screen classes layouts and conditions use, measured in logical
/// pixels after Scale UI: a phone in portrait, a short panel like the Echo
/// Show 5, and everything roomier.
enum ScreenClass { phone, compact, regular }

ScreenClass screenClassOf(Size size) {
  if (size.shortestSide < 480 && size.height > size.width) {
    return ScreenClass.phone;
  }
  if (size.shortestSide < 560) return ScreenClass.compact;
  return ScreenClass.regular;
}

/// Sizes of a native dashboard at one screen class. Home Assistant's grid
/// on tablets and phones: 56 rows with 8 gaps. Short panels get a denser
/// grid so a view still shows more than a row of cards.
@immutable
class DashboardMetrics {
  const DashboardMetrics._({
    required this.rowHeight,
    required this.gap,
    required this.padding,
    required this.sectionGap,
    required this.columnGap,
    required this.headingHeight,
    required this.radius,
    required this.disc,
    required this.featureHeight,
    required this.inset,
    required this.title,
    required this.name,
    required this.state,
    required this.ring,
    required this.big,
  });

  factory DashboardMetrics.of(ScreenClass c) => switch (c) {
    ScreenClass.compact => const DashboardMetrics._(
      rowHeight: 48,
      gap: 6,
      padding: 16,
      sectionGap: 14,
      columnGap: 12,
      headingHeight: 32,
      radius: 20,
      disc: 30,
      featureHeight: 34,
      inset: 10,
      title: 16.5,
      name: 13.5,
      state: 12,
      ring: 11,
      big: 32,
    ),
    _ => const DashboardMetrics._(
      rowHeight: 56,
      gap: 8,
      padding: 24,
      sectionGap: 20,
      columnGap: 16,
      headingHeight: 40,
      radius: 24,
      disc: 36,
      featureHeight: 40,
      inset: 14,
      title: 20,
      name: 14.5,
      state: 12.5,
      ring: 14,
      big: 40,
    ),
  };

  final double rowHeight;
  final double gap;
  final double padding;
  final double sectionGap;
  final double columnGap;
  final double headingHeight;
  final double radius;
  final double disc;
  final double featureHeight;
  final double inset;
  final double title;
  final double name;
  final double state;

  /// The stroke of a dial card's ring, and the size of the number in it.
  final double ring;
  final double big;

  /// A section is never narrower than this, so a view on a narrow screen
  /// takes fewer columns rather than squeezed ones.
  double get minSectionWidth => 300;
}

/// A native dashboard's look. Cards never pick their own colors, they ask
/// the theme for each part. Default is the Kiosk Satellite look. Glass
/// gives the cards the tinted, rimmed look of the Weather Mood
/// screensaver's glass chips over a gradient of its own.
@immutable
class DashboardTheme {
  const DashboardTheme._({
    required this.dark,
    required this.background,
    required this.card,
    required this.cardBorder,
    required this.box,
    required this.text,
    required this.muted,
    required this.primary,
    required this.fill,
    required this.tapSound,
    this.glass = false,
    this.daylight = false,
    this.dialog,
  });

  /// The theme [id] names, in the app's light or dark: `default` or
  /// `glass`. An unknown id is the Default theme.
  factory DashboardTheme.of(BuildContext context, {String id = 'default'}) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    if (id == 'glass') {
      const white = Color(0xFFFFFFFF);
      return DashboardTheme._(
        // Glass is always light text on a deep gradient, so it reads as
        // dark whatever the app's theme.
        dark: true,
        glass: true,
        // The app's light or dark picks the gradient behind the glass.
        daylight: !dark,
        background: const Color(0xFF14204A),
        // The chips' tint, a little stronger when the app is dark.
        card: Color.fromRGBO(28, 28, 30, dark ? .42 : .32),
        cardBorder: white.withValues(alpha: .26),
        box: white.withValues(alpha: .14),
        text: white,
        muted: white.withValues(alpha: .80),
        primary: white,
        fill: white.withValues(alpha: .92),
        dialog: const Color.fromRGBO(24, 26, 32, .62),
        tapSound: 'tock',
      );
    }
    return DashboardTheme._(
      dark: dark,
      background: dark ? const Color(0xFF121214) : const Color(0xFFFDFDFC),
      card: dark ? const Color(0xFF1E1F22) : const Color(0xFFF5F4F2),
      cardBorder: dark ? const Color(0xFF26272B) : const Color(0xFFE6E3DD),
      box: scheme.surfaceContainerHighest,
      text: scheme.onSurface,
      muted: scheme.onSurfaceVariant,
      primary: dark ? const Color(0xFF8FBCBF) : const Color(0xFF3D6E70),
      fill: const Color(0xFF488284),
      tapSound: 'tock',
    );
  }

  final bool dark;
  final Color background;
  final Color card;
  final Color cardBorder;
  final Color box;
  final Color text;
  final Color muted;
  final Color primary;
  final Color fill;

  /// The Glass theme: translucent cards over [GlassBackground].
  final bool glass;

  /// Glass under the app's light theme: its background is the daytime
  /// gradient rather than the night one.
  final bool daylight;

  /// The more info dialog's surface, or null for the app's own.
  final Color? dialog;

  /// The sound a touch plays, when Play tap sounds is on. The Default
  /// theme's is the At a Glance row's tock. A theme from a plugin can name
  /// its own.
  final String tapSound;

  /// The shadow under text on glass, so it reads on every part of the
  /// gradient. None on the Default theme.
  List<Shadow>? get textShadows => glass
      ? const [
          Shadow(color: Color(0x59000000), offset: Offset(0, 1), blurRadius: 3),
        ]
      : null;

  /// A card's box: the surface and its hairline, or on glass the tint with
  /// a soft sheen from the top and a white rim.
  BoxDecoration cardDecoration(double radius) => BoxDecoration(
    color: glass ? null : card,
    gradient: glass
        ? LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.alphaBlend(const Color(0x29FFFFFF), card), card],
            stops: const [0, .55],
          )
        : null,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: cardBorder),
  );

  /// The color a domain lights up in, by the entity's state where it matters.
  Color domainColor(EntityState? s) {
    final domain = s?.domain ?? '';
    return switch (domain) {
      'light' => dark ? const Color(0xFFF2C14E) : const Color(0xFFB87D00),
      'climate' when s?.state == 'heat' =>
        dark ? const Color(0xFFF08A5D) : const Color(0xFFC4541F),
      'climate' ||
      'fan' => dark ? const Color(0xFF7FB0E6) : const Color(0xFF2F6FB0),
      'lock' => dark ? const Color(0xFF7CC795) : const Color(0xFF2F7D4A),
      'cover' => dark ? const Color(0xFFB9A0E6) : const Color(0xFF6B4FA3),
      _ => primary,
    };
  }

  /// [color] at a soft strength over the card, for icon discs and fills.
  /// On glass it is the color itself, see-through, as the chips' discs are.
  Color soft(Color color, [double? strength]) {
    final k = strength ?? (dark ? .26 : .16);
    if (glass) return color.withValues(alpha: (k * 1.7 + .08).clamp(0, .72));
    return Color.lerp(card, color, k)!;
  }
}

/// What lies behind the cards: the person's own color or image when one
/// is set (Settings > Native Dashboards > Theme > Background), else the
/// theme's background. An image is decoded at the screen's size, and the
/// theme's background shows until it loads or when it cannot be read.
class DashboardBackdrop extends StatelessWidget {
  const DashboardBackdrop({super.key, required this.theme, this.own});

  final DashboardTheme theme;

  /// The person's background, or null for the theme's.
  final ({String kind, String value})? own;

  @override
  Widget build(BuildContext context) {
    final fallback = theme.glass
        ? GlassBackground(daylight: theme.daylight)
        : ColoredBox(color: theme.background);
    final o = own;
    if (o == null) return fallback;
    if (o.kind == 'color') {
      final rgb = parseRgb(o.value);
      return rgb == null
          ? fallback
          : ColoredBox(color: Color.fromARGB(255, rgb.$1, rgb.$2, rgb.$3));
    }
    final size = MediaQuery.sizeOf(context);
    final px = (size.longestSide * MediaQuery.devicePixelRatioOf(context))
        .round();
    final ImageProvider source = isClockBackgroundUrl(o.value)
        ? NetworkImage(o.value)
        : FileImage(File(o.value));
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          fallback,
          Image(
            image: ResizeImage(source, width: px),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// The Glass theme's own background, so the glass has color to sit on.
/// At night, under the app's dark theme, a deep blue to teal gradient with
/// soft violet, cyan and pink glows. By day a brighter sky blue to aqua
/// with lilac, coral and pale sky glows, still deep enough for white text. It
/// is drawn once and kept, so it costs nothing while the cards change.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, this.daylight = false});

  final bool daylight;

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(painter: _GlassPainter(daylight)));
}

class _GlassPainter extends CustomPainter {
  const _GlassPainter(this.daylight);

  final bool daylight;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: daylight
              ? const [
                  Color(0xFF2F5FA8),
                  Color(0xFF3A82C9),
                  Color(0xFF2E9FB4),
                  Color(0xFF2D8A8C),
                ]
              : const [
                  Color(0xFF141E4A),
                  Color(0xFF1E3A8A),
                  Color(0xFF0F6A82),
                  Color(0xFF0B4A57),
                ],
          stops: const [0, .4, .75, 1],
        ).createShader(rect),
    );
    // The glows, each a radial fade to nothing.
    void glow(Alignment at, double radius, Color color) {
      final r = size.longestSide * radius;
      final c = at.alongSize(size);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    if (daylight) {
      glow(const Alignment(.85, -.8), .55, const Color(0x80A78BFA));
      glow(const Alignment(-.9, .9), .6, const Color(0x6622D3EE));
      glow(const Alignment(.3, .4), .35, const Color(0x4DFB7185));
      glow(const Alignment(-.55, -.85), .45, const Color(0x59BAE6FD));
    } else {
      glow(const Alignment(.85, -.8), .55, const Color(0x8C8B5CF6));
      glow(const Alignment(-.9, .9), .6, const Color(0x7314B8A6));
      glow(const Alignment(.25, .35), .35, const Color(0x38EC4899));
      glow(const Alignment(-.6, -.9), .4, const Color(0x403B82F6));
    }
  }

  @override
  bool shouldRepaint(_GlassPainter old) => old.daylight != daylight;
}

/// Whether an entity counts as on: lit, open, running, unlocked.
bool entityIsActive(EntityState? s) {
  if (s == null || s.unavailable) return false;
  return switch (s.domain) {
    'cover' =>
      s.state == 'open' || s.state == 'opening' || s.state == 'closing',
    'lock' => s.state == 'unlocked',
    'climate' => s.state != 'off',
    'media_player' => s.state == 'playing',
    _ => s.state == 'on' || s.state == 'home',
  };
}

/// The MDI icon Home Assistant shows for an entity that sets none.
String domainIcon(EntityState? s, {String? fallbackDomain}) {
  final active = entityIsActive(s);
  return switch (s?.domain ?? fallbackDomain) {
    'light' => active ? 'mdi:lightbulb' : 'mdi:lightbulb-outline',
    'switch' || 'input_boolean' =>
      active ? 'mdi:toggle-switch' : 'mdi:toggle-switch-off-outline',
    'cover' => active ? 'mdi:window-shutter-open' : 'mdi:window-shutter',
    'lock' => active ? 'mdi:lock-open-variant' : 'mdi:lock',
    'climate' => 'mdi:thermostat',
    'fan' => active ? 'mdi:fan' : 'mdi:fan-off',
    'script' => 'mdi:script-text',
    'scene' => 'mdi:palette',
    'media_player' => 'mdi:speaker',
    'camera' => 'mdi:cctv',
    'person' => 'mdi:account',
    'binary_sensor' =>
      active ? 'mdi:checkbox-marked-circle' : 'mdi:radiobox-blank',
    'button' || 'input_button' => 'mdi:gesture-tap-button',
    _ => 'mdi:eye',
  };
}

/// The color modes a light supports, from Home Assistant's
/// `supported_color_modes`.
List<String> lightColorModes(EntityState? s) {
  final modes = s?.attributes['supported_color_modes'];
  return modes is List ? modes.whereType<String>().toList() : const [];
}

/// Whether a light dims: any color mode but on and off, or a brightness.
bool lightHasBrightness(EntityState? s) {
  final modes = lightColorModes(s);
  if (modes.isEmpty) return s?.attributes['brightness'] is num;
  return modes.any((m) => m != 'onoff');
}
