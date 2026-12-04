import 'package:flutter/material.dart';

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

/// The Default theme: the Kiosk Satellite look. Cards never pick their own
/// colors, they ask the theme for each part.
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
  });

  factory DashboardTheme.of(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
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

  /// The sound a touch plays, when Play tap sounds is on. The Default
  /// theme's is the At a Glance row's tock. A theme from a plugin can name
  /// its own.
  final String tapSound;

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
  Color soft(Color color, [double? strength]) =>
      Color.lerp(card, color, strength ?? (dark ? .26 : .16))!;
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
