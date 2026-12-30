import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../managers/calendar/calendar_model.dart' show parseRgb;
import '../../managers/settings/definitions.dart' show isClockBackgroundUrl;

import '../../managers/native_dashboards/dashboard_gradient.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import 'card_picture.dart' show allowAnimatedImage;
import 'dashboard_skins.dart';
import 'glass_material.dart' show GlassScene;
import 'gradient_background.dart';
import 'skin_material.dart';
import 'wood_material.dart';
import '../resized_image.dart';
import '../theme.dart' show Ks;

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
    required this.pad,
    required this.title,
    required this.name,
    required this.state,
    required this.ring,
    required this.big,
    double? cardGap,
    this.spread = 0,
    this.textScale = 1,
    this.iconScale = 1,
  }) : cardGap = cardGap ?? gap;

  factory DashboardMetrics.of(ScreenClass c) => switch (c) {
    ScreenClass.compact => const DashboardMetrics._(
      rowHeight: 48,
      gap: 6,
      padding: 16,
      sectionGap: 10,
      columnGap: 12,
      headingHeight: 32,
      radius: 20,
      disc: 30,
      featureHeight: 34,
      inset: 9,
      pad: 12,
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
      sectionGap: 12,
      columnGap: 16,
      headingHeight: 40,
      radius: 24,
      disc: 36,
      featureHeight: 40,
      inset: 10,
      pad: 16,
      title: 20,
      name: 14.5,
      state: 12.5,
      ring: 14,
      big: 40,
    ),
  };

  final double rowHeight;

  /// The room a card keeps between the parts of what it shows, and what
  /// the docks and the edit outlines are sized by. The room between two
  /// cards is [cardGap].
  final double gap;

  /// The room between the cards of a section, of a stack and of a popup,
  /// which a dashboard or a view sets with its `spacing`: [gap] until
  /// then. A card some rows tall is that many [rowHeight]s and the
  /// [cardGap]s between them.
  final double cardGap;

  /// The room a view keeps from the screen's sides. A card's own room
  /// around what it shows is [inset] or [pad].
  final double padding;
  final double sectionGap;
  final double columnGap;
  final double headingHeight;
  final double radius;
  final double disc;
  final double featureHeight;

  /// The room every card keeps around what it shows, the same on its four
  /// sides. [inset] is for a disc, a control, a dial or a picture: what is
  /// left of a row beside its disc, halved, so the disc of a card one row
  /// tall stands as far from the card's side as from its top and bottom.
  /// [pad] is for words, plain icons, charts and lists, which need more
  /// room from the card's rounded corners. Inside a card that keeps
  /// [inset], words standing alone are set in by the difference, so the
  /// words of every card start on the same line.
  final double inset;
  final double pad;
  final double title;
  final double name;
  final double state;

  /// The stroke of a dial card's ring, and the size of the number in it.
  final double ring;
  final double big;

  /// How much edit mode widens the room at the view's edges, so a view's
  /// own margins keep their place inside the outlines.
  final double spread;

  /// The Text scale [title], [name], [state] and [big] are drawn at, 1 for
  /// the sizes of the screen class as they are.
  final double textScale;

  /// The Icon scale of the card these metrics are for, 1 for icons at
  /// their usual size. Only the cards that take an `icon_scale` read it
  /// ([DashboardCard.iconScaleTypes]): [disc] and the other sizes stay as
  /// they are, so a control sized by them keeps its size.
  final double iconScale;

  /// The room [view] keeps from the screen's edge on [side], its own margin
  /// or the usual room, with edit mode's spread.
  double edge(DashboardView view, String side) => switch (view.margin(side)) {
    final double v => v + spread,
    null => side == 'top' ? gap : padding,
  };

  /// A section is never narrower than this, so a view on a narrow screen
  /// takes fewer columns rather than squeezed ones.
  double get minSectionWidth => 300;

  /// In edit mode, the room between a section's cards and the dashed
  /// outline around them, and the height of the tab on the outline's top
  /// right corner.
  double get editInset => gap + 4;
  double get editTab => rowHeight < 56 ? 34 : 38;

  /// These metrics with their text at [scale], Settings > Native
  /// Dashboards' Text scale, a view's own or a card's own: the names,
  /// states, titles and large readings. Cards that size themselves by
  /// their text grow with it. The scale takes the place of the one the
  /// text was at and never adds to it.
  DashboardMetrics withTextScale(double scale) {
    if (scale == textScale) return this;
    final by = scale / textScale;
    return DashboardMetrics._(
      rowHeight: rowHeight,
      gap: gap,
      cardGap: cardGap,
      padding: padding,
      sectionGap: sectionGap,
      columnGap: columnGap,
      headingHeight: headingHeight,
      radius: radius,
      disc: disc,
      featureHeight: featureHeight,
      inset: inset,
      pad: pad,
      title: title * by,
      name: name * by,
      state: state * by,
      ring: ring,
      big: big * by,
      spread: spread,
      textScale: scale,
      iconScale: iconScale,
    );
  }

  /// These metrics with icons at [scale], a card's own Icon scale. The
  /// scale takes the place of the one before it and never adds to it.
  DashboardMetrics withIconScale(double scale) => scale == iconScale
      ? this
      : DashboardMetrics._(
          rowHeight: rowHeight,
          gap: gap,
          cardGap: cardGap,
          padding: padding,
          sectionGap: sectionGap,
          columnGap: columnGap,
          headingHeight: headingHeight,
          radius: radius,
          disc: disc,
          featureHeight: featureHeight,
          inset: inset,
          pad: pad,
          title: title,
          name: name,
          state: state,
          ring: ring,
          big: big,
          spread: spread,
          textScale: textScale,
          iconScale: scale,
        );

  /// These metrics for [card]: with its own Text scale and its own Icon
  /// scale when it has them ([DashboardCard.textScale] and
  /// [DashboardCard.iconScale]), else as they are.
  DashboardMetrics forCard(DashboardCard card) {
    final text = switch (card.textScale) {
      final double scale => withTextScale(scale),
      null => this,
    };
    return switch (card.iconScale) {
      final double scale => text.withIconScale(scale),
      null => text,
    };
  }

  /// These metrics with [cards] logical pixels between cards and
  /// [sections] between sections, side by side and one under the other.
  /// Null keeps the room as it is.
  DashboardMetrics withSpacing({double? cards, double? sections}) =>
      (cards == null || cards == cardGap) &&
          (sections == null ||
              (sections == sectionGap && sections == columnGap))
      ? this
      : DashboardMetrics._(
          rowHeight: rowHeight,
          gap: gap,
          cardGap: cards ?? cardGap,
          padding: padding,
          sectionGap: sections ?? sectionGap,
          columnGap: sections ?? columnGap,
          headingHeight: headingHeight,
          radius: radius,
          disc: disc,
          featureHeight: featureHeight,
          inset: inset,
          pad: pad,
          title: title,
          name: name,
          state: state,
          ring: ring,
          big: big,
          spread: spread,
          textScale: textScale,
          iconScale: iconScale,
        );

  /// These metrics for [view] of [dashboard]: with the room between cards
  /// and between sections the view sets, else its dashboard
  /// ([DashboardView.spacing] and [NativeDashboard.spacing]), else as they
  /// are. The docks belong to no view and keep the usual room.
  DashboardMetrics forView(NativeDashboard? dashboard, DashboardView? view) =>
      withSpacing(
        cards: view?.spacing('cards') ?? dashboard?.spacing('cards'),
        sections: view?.spacing('sections') ?? dashboard?.spacing('sections'),
      );

  /// These metrics for the cards of [section]: with the room between
  /// cards the section sets ([DashboardSection.cardSpacing]), else as they
  /// are, which is its view's.
  DashboardMetrics forSection(DashboardSection? section) =>
      withSpacing(cards: section?.cardSpacing);

  /// These metrics with cards of corner [radius], as a theme sets it.
  DashboardMetrics withRadius(double radius) => DashboardMetrics._(
    rowHeight: rowHeight,
    gap: gap,
    cardGap: cardGap,
    padding: padding,
    sectionGap: sectionGap,
    columnGap: columnGap,
    headingHeight: headingHeight,
    radius: radius,
    disc: disc,
    featureHeight: featureHeight,
    inset: inset,
    pad: pad,
    title: title,
    name: name,
    state: state,
    ring: ring,
    big: big,
    spread: spread,
    textScale: textScale,
    iconScale: iconScale,
  );

  /// These metrics for cards drawn in [theme]: with its own corners and,
  /// on Linen, a larger icon chip that stands closer to the card's edge.
  DashboardMetrics forTheme(DashboardTheme theme) {
    final m = switch (theme.cardRadius) {
      final double radius => withRadius(radius),
      null => this,
    };
    if (!theme.linen) return m;
    final chip = rowHeight < 56 ? 34.0 : 40.0;
    return DashboardMetrics._(
      rowHeight: rowHeight,
      gap: gap,
      cardGap: cardGap,
      padding: padding,
      sectionGap: sectionGap,
      columnGap: columnGap,
      headingHeight: headingHeight,
      radius: m.radius,
      disc: chip,
      featureHeight: featureHeight,
      inset: (rowHeight - chip) / 2,
      pad: pad,
      title: title,
      name: name,
      state: state,
      ring: ring,
      big: big,
      spread: spread,
      textScale: textScale,
      iconScale: iconScale,
    );
  }

  /// The grid in edit mode, as Home Assistant spreads it: the outlines
  /// keep the usual gaps between them, and each section has room above it
  /// for its tab.
  DashboardMetrics get editing => DashboardMetrics._(
    rowHeight: rowHeight,
    gap: gap,
    cardGap: cardGap,
    padding: padding + editInset / 2,
    spread: spread + editInset / 2,
    sectionGap: sectionGap + 2 * editInset + editTab,
    columnGap: columnGap + 2 * editInset,
    headingHeight: headingHeight,
    radius: radius,
    disc: disc,
    featureHeight: featureHeight,
    inset: inset,
    pad: pad,
    title: title,
    name: name,
    state: state,
    ring: ring,
    big: big,
    textScale: textScale,
    iconScale: iconScale,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DashboardMetrics &&
          rowHeight == other.rowHeight &&
          gap == other.gap &&
          cardGap == other.cardGap &&
          padding == other.padding &&
          sectionGap == other.sectionGap &&
          columnGap == other.columnGap &&
          headingHeight == other.headingHeight &&
          radius == other.radius &&
          disc == other.disc &&
          featureHeight == other.featureHeight &&
          inset == other.inset &&
          pad == other.pad &&
          title == other.title &&
          name == other.name &&
          state == other.state &&
          ring == other.ring &&
          big == other.big &&
          spread == other.spread &&
          textScale == other.textScale &&
          iconScale == other.iconScale;

  @override
  int get hashCode => Object.hash(
    rowHeight,
    gap,
    cardGap,
    padding,
    sectionGap,
    columnGap,
    headingHeight,
    radius,
    disc,
    featureHeight,
    inset,
    pad,
    title,
    name,
    state,
    ring,
    big,
    Object.hash(spread, textScale, iconScale),
  );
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
    this.id = 'default',
    this.glass = false,
    this.daylight = false,
    this.dialog,
    this.sketch = false,
    this.wood = false,
    this.linen = false,
    this.lifted = false,
    this.fontFamily,
    this.ownControls,
    this.inactive,
    this.haColors = false,
    this.cardRadius,
    this.skin,
    this.ownFill,
  });

  /// A plugin skin [skin] in one of the app's modes: its colors over the
  /// Default skin's of that mode, its font, corners, controls, material and
  /// background.
  factory DashboardTheme._fromSkin(
    String id,
    SkinMode skin,
    DashboardTheme base,
  ) {
    Color c(String key, Color fallback) => skin.colors[key] ?? fallback;
    final primary = c('primary', base.primary);
    final theme = DashboardTheme._(
      id: id,
      dark: skin.dark,
      background: c('background', base.background),
      card: c('card', base.card),
      cardBorder: c('border', base.cardBorder),
      box: c('box', base.box),
      text: c('text', base.text),
      muted: c('muted', base.muted),
      primary: primary,
      fill: c('fill', primary),
      inactive:
          skin.colors['inactive'] ?? (skin.stateColors ? base.inactive : null),
      dialog: skin.colors['dialog'],
      haColors: skin.stateColors,
      cardRadius: skin.radius ?? base.cardRadius,
      fontFamily: skin.fontFamily,
      tapSound: skin.tapSound ?? base.tapSound,
      skin: skin,
    );
    final own = skin.controls;
    if (own == null) return theme;
    return theme._copyControls(
      theme.controls.copyWith(
        roundness: own.roundness,
        maxRadius: own.maxRadius,
        rim: own.rim,
        rimWidth: own.rimWidth,
      ),
    );
  }

  DashboardTheme _copyControls(DashboardControls controls) => DashboardTheme._(
    id: id,
    dark: dark,
    background: background,
    card: card,
    cardBorder: cardBorder,
    box: box,
    text: text,
    muted: muted,
    primary: primary,
    fill: fill,
    tapSound: tapSound,
    glass: glass,
    daylight: daylight,
    dialog: dialog,
    sketch: sketch,
    wood: wood,
    linen: linen,
    lifted: lifted,
    fontFamily: fontFamily,
    ownControls: controls,
    inactive: inactive,
    haColors: haColors,
    cardRadius: cardRadius,
    skin: skin,
    ownFill: ownFill,
  );

  /// The theme [id] names, in the app's light or dark: `default`, `glass`,
  /// `notebook`, `wood` or `linen`. An unknown id is the Default theme.
  factory DashboardTheme.of(BuildContext context, {String id = 'default'}) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    // A plugin's skin, while the plugin is on. Without it, the Default.
    if (isPluginDashboardSkin(id)) {
      final skin = dashboardSkins[id];
      final base = DashboardTheme.of(context);
      return skin == null
          ? base
          : DashboardTheme._fromSkin(id, skin.of(dark: dark), base);
    }
    if (id == 'notebook') {
      // Ink on a notebook page: cream paper and deep blue ink by day, a
      // graphite page and pale ink at night.
      final ink = dark ? const Color(0xFFD9E2F2) : const Color(0xFF23345F);
      final paper = dark ? const Color(0xFF1F232A) : const Color(0xFFFBF7EC);
      return DashboardTheme._(
        id: 'notebook',
        dark: dark,
        sketch: true,
        fontFamily: 'PatrickHand',
        background: paper,
        card: const Color(0x00000000),
        cardBorder: ink.withValues(alpha: .85),
        box: ink.withValues(alpha: .08),
        text: ink,
        muted: dark ? const Color(0xFF9AA6BC) : const Color(0xFF5D6B8A),
        primary: ink,
        fill: ink,
        dialog: paper,
        tapSound: 'tock',
        // Ink-outlined buttons with small corners. What is on gets a
        // highlighter stroke in its color, and sliders fill the same way.
        ownControls: DashboardControls(
          roundness: .14,
          maxRadius: 10,
          fill: const Color(0x00000000),
          icon: ink,
          mutedIcon: ink.withValues(alpha: .6),
          rim: ink.withValues(alpha: .85),
          rimWidth: 1.4,
          onFill: (accent) => accent.withValues(alpha: dark ? .42 : .34),
          onIcon: (_) => ink,
          onRim: (_) => ink,
          track: ink.withValues(alpha: .05),
          sliderFill: (accent) => accent.withValues(alpha: dark ? .46 : .38),
          knob: (_) => ink,
        ),
      );
    }
    if (id == 'wood') {
      // Panels of wood on a wooden page: walnut on darker walnut with
      // cream lettering and brass at night, maple on oak with dark
      // lettering by day. The colors here stand in for
      // the boards wherever something is drawn in one color.
      final board = Woods.card(dark: dark).tone;
      final ink = dark ? _woodInkLight : _woodInkDark;
      final brass = dark ? const Color(0xFFE2B66C) : const Color(0xFF8C5A1F);
      return DashboardTheme._(
        id: 'wood',
        dark: dark,
        wood: true,
        // The app's light or dark picks the woods, whatever color a card
        // of its own background color turns its lettering.
        daylight: !dark,
        background: Woods.page(dark: dark).tone,
        card: board,
        cardBorder: dark ? _woodGrooveDark : _woodGrooveLight,
        box: dark ? _woodWellDark : _woodWellLight,
        text: ink,
        muted: Color.lerp(ink, board, dark ? .2 : .28)!,
        primary: brass,
        fill: brass,
        dialog: board,
        cardRadius: 14,
        tapSound: 'tock',
      );
    }
    if (id == 'linen') {
      // Warm paper: flat beige cards ([forCards]) on a lighter page with
      // off-white controls, bold lettering in a soft brown grey and quiet
      // colors, and charcoal with a trace of that warmth at night.
      final p = dark ? _linenDark : _linenLight;
      return DashboardTheme._(
        id: 'linen',
        dark: dark,
        linen: true,
        fontFamily: 'Montserrat',
        background: p.page,
        card: p.card,
        cardBorder: p.border,
        box: dark ? const Color(0xFF383737) : const Color(0xFFF4F2EF),
        text: p.text,
        muted: p.secondary,
        primary: p.primary,
        fill: p.primary,
        dialog: p.card,
        inactive: p.inactive,
        haColors: true,
        cardRadius: 22,
        tapSound: 'tock',
      );
    }
    if (id == 'glass') {
      const white = Color(0xFFFFFFFF);
      return DashboardTheme._(
        id: 'glass',
        // Glass is always light text on a deep gradient, so it reads as
        // dark whatever the app's theme.
        dark: true,
        glass: true,
        // The app's light or dark picks the gradient behind the glass.
        daylight: !dark,
        background: const Color(0xFF1A202B),
        // Clear cool crystal glass veil, slightly deeper when the app is dark.
        card: Color.fromRGBO(22, 28, 40, dark ? .18 : .13),
        cardBorder: white.withValues(alpha: .30),
        box: white.withValues(alpha: .13),
        text: white,
        muted: white.withValues(alpha: .80),
        primary: white,
        fill: white.withValues(alpha: .92),
        dialog: const Color.fromRGBO(18, 22, 32, .52),
        tapSound: 'tock',
      );
    }
    // The colors of the Google Home theme for Home Assistant, light and
    // dark: a warm grey page, plain cards with a faint border and 18 px
    // corners, Google's text greys and blue, and controls on Home
    // Assistant's disabled color at 20%, as its tiles draw them.
    final p = dark ? _googleHomeDark : _googleHomeLight;
    return DashboardTheme._(
      dark: dark,
      background: p.page,
      card: p.card,
      cardBorder: p.border,
      box: Color.lerp(p.card, p.disabled, .2)!,
      text: p.text,
      muted: p.secondary,
      primary: p.primary,
      fill: p.primary,
      inactive: p.inactive,
      haColors: true,
      cardRadius: 18,
      tapSound: 'tock',
    );
  }

  /// Kiosk Satellite's native view palette for standalone declarative plugin views,
  /// matching Calendar and To-do in both light and dark themes.
  factory DashboardTheme.kiosk(ThemeData appTheme, {required Color ground}) {
    final scheme = appTheme.colorScheme;
    final dark = appTheme.brightness == Brightness.dark;
    return DashboardTheme._(
      id: 'kiosk',
      dark: dark,
      background: ground,
      card: dark ? scheme.surfaceContainer : scheme.surfaceContainerLowest,
      cardBorder: scheme.outlineVariant,
      box: scheme.surfaceContainerHigh,
      text: scheme.onSurface,
      muted: scheme.onSurfaceVariant,
      primary: scheme.primary,
      fill: scheme.primary,
      dialog: dark
          ? scheme.surfaceContainerHigh
          : scheme.surfaceContainerLowest,
      inactive: scheme.outline,
      fontFamily: Ks.displayFont,
      haColors: true,
      cardRadius: Ks.radiusCard,
      tapSound: 'tock',
    );
  }

  /// The theme's id: `default`, `glass`, `notebook`, `wood` or `linen`.
  final String id;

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
  /// gradient rather than the night one. Wood under the app's light theme:
  /// its woods are the pale ones.
  final bool daylight;

  /// The more info dialog's surface, or null for the app's own.
  final Color? dialog;

  /// Cards drawn as a hand-drawn ink outline instead of a box (Notebook).
  final bool sketch;

  /// Cards cut from a sheet of wood over a wooden page ([WoodBody], the
  /// Wood skin).
  final bool wood;

  /// Warm paper tones with quiet colors and soft shadows (the Linen skin).
  /// A card with controls stands out from the page in white, a plain tile
  /// is a flat fill, and what lies on either contrasts with it.
  final bool linen;

  /// On Linen, a surface with no shadow of its own, as a plain tile and the
  /// page itself: the icon chips and the controls on it have one.
  final bool lifted;

  /// The font every card and dialog writes in, or null for the app's.
  final String? fontFamily;

  /// Room a theme keeps clear at the page's left edge, on a page [width]
  /// wide: Notebook writes after its margin rule, as on paper.
  double pageInset(double width) => sketch ? notebookMargin(width) - 8 : 0;

  /// The theme's own controls, or null for the ones its colors make.
  final DashboardControls? ownControls;

  /// The color of an entity that is off, on its icon and disc, or null for
  /// [muted] on [box]. Home Assistant's is its grey.
  final Color? inactive;

  /// Whether the theme draws as Home Assistant does (Default): states in
  /// its state colors, controls filled solid in the color of what they
  /// drive, discs at 20%.
  final bool haColors;

  /// The corner radius of the theme's cards, or null for the metrics' own.
  final double? cardRadius;

  /// The plugin skin this theme comes from, in the app's mode, or null for
  /// a built-in skin.
  final SkinMode? skin;

  /// A card's own background color over a plugin skin's material fill.
  final Color? ownFill;

  /// How the buttons and sliders inside cards and the more info dialog
  /// look: their corners, fill, rim and icon at rest and when on, and a
  /// slider's track, fill and knob. A theme sets its own, so a plugin theme
  /// can restyle every control without touching the cards.
  DashboardControls get controls =>
      ownControls ??
      (wood ? _woodControls : null) ??
      (linen ? _linenControls : null) ??
      (haColors
          ? DashboardControls(
              roundness: .32,
              maxRadius: 32,
              fill: box,
              icon: text,
              mutedIcon: muted,
              onFill: (accent) => accent,
              onIcon: (_) => const Color(0xFFFFFFFF),
              track: box,
              sliderFill: (accent) => accent,
              knob: (_) => const Color(0xFFFFFFFF),
            )
          : null) ??
      DashboardControls(
        roundness: .32,
        maxRadius: 32,
        fill: box,
        icon: text,
        mutedIcon: muted,
        onFill: (accent) => soft(accent, dark ? .45 : .3),
        onIcon: (accent) => dark ? text : accent,
        track: box,
        sliderFill: (accent) => soft(accent, dark ? .55 : .42),
        knob: (accent) => dark ? const Color(0xFFFFFFFF) : accent,
      );

  /// Linen's controls, from the surface they are on, so they read on a card
  /// of its own color too. They stay neutral: a button that is on turns the
  /// color of the lettering and a slider fills in a darker shade of its
  /// track. The color of what they drive is left to the icons.
  DashboardControls get _linenControls {
    final solid = card.withValues(alpha: 1);
    final on = Color.lerp(text, solid, dark ? .35 : .15)!;
    return DashboardControls(
      roundness: .35,
      maxRadius: 16,
      fill: box,
      icon: text,
      mutedIcon: muted,
      onFill: (_) => on,
      onIcon: (_) => solid,
      track: box,
      sliderFill: (_) => Color.lerp(
        box,
        dark || !daylightShadow ? text : const Color(0xFF8A7A62),
        dark ? .15 : .24,
      )!,
      knob: (_) => on,
      lifted: lifted,
    );
  }

  /// The soft shadow under an icon chip or a control on Linen. None on
  /// another skin.
  List<BoxShadow> get linenShadow => !linen
      ? const []
      : daylightShadow
      ? const [
          BoxShadow(
            color: Color(0x0F3C3228),
            offset: Offset(0, 1),
            blurRadius: 2,
          ),
          BoxShadow(
            color: Color(0x1A3C3228),
            offset: Offset(0, 2),
            blurRadius: 6,
            spreadRadius: -2,
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0x4D000000),
            offset: Offset(0, 1),
            blurRadius: 2,
          ),
          BoxShadow(
            color: Color(0x73000000),
            offset: Offset(0, 3),
            blurRadius: 7,
            spreadRadius: -3,
          ),
        ];

  /// Whether what lies behind the cards is light, whatever color a card of
  /// its own background has.
  bool get daylightShadow => background.computeLuminance() > .4;

  /// The theme the cards of a dashboard draw on: the skin's own, but on
  /// Linen a flat fill with the controls raised on it, the same for every
  /// card and the navigation bar. The skin's own card color is left to the
  /// dialogs.
  DashboardTheme get forCards {
    // A card on a sheet or in a stack with a color of its own keeps it.
    if (!linen || card != _palette.card) return this;
    return _copy(
      card: dark ? const Color(0xFF222121) : const Color(0xFFEDEAE6),
      box: dark ? const Color(0xFF313030) : const Color(0xFFF8F6F3),
      lifted: true,
    );
  }

  /// This theme for a card with Show card background off, whose parts lie
  /// on the page: the buttons, the sliders and the icon discs made for a
  /// card's surface are made for the page's here, so they do not fade into
  /// it. Glass, Notebook and Wood tint what is behind a control and need
  /// only their text to read on the page.
  DashboardTheme get bare {
    if (linen) {
      return _copy(
        card: background,
        box: dark ? const Color(0xFF313030) : const Color(0xFFEDEAE6),
        lifted: true,
      );
    }
    if (wood) return _copy(muted: Color.lerp(text, muted, .5));
    if (glass || sketch || skin?.material != null) return this;
    return _copy(card: background, box: Color.lerp(background, text, .09));
  }

  /// The two inks of the Wood skin, cream and dark brown, and the wells
  /// and grooves cut into its dark and its pale woods: a well is a button
  /// at rest or a slider's track, a groove the routed line around it.
  static const _woodInkLight = Color(0xFFFDF6EA);
  static const _woodInkDark = Color(0xFF2F2016);
  static const _woodWellDark = Color(0x47000000);
  static const _woodWellLight = Color(0x1F3B2412);
  static const _woodGrooveDark = Color(0x52000000);
  static const _woodGrooveLight = Color(0x383B2412);

  /// Wood's controls, from the card they are on, so they read on a stained
  /// card too. What is on is an inlay in its color, and what is written on
  /// an inlay is whichever of the two inks reads.
  DashboardControls get _woodControls {
    Color inlay(Color accent) => Color.lerp(card, accent, dark ? .72 : .86)!;
    return DashboardControls(
      roundness: .3,
      maxRadius: 14,
      fill: box,
      icon: text,
      mutedIcon: Color.lerp(text, card, dark ? .3 : .4)!,
      rim: cardBorder,
      onFill: inlay,
      onIcon: (accent) =>
          inlay(accent).computeLuminance() > .32 ? _woodInkDark : _woodInkLight,
      onRim: (accent) =>
          Color.lerp(inlay(accent), const Color(0xFF000000), .3)!,
      track: box,
      sliderFill: inlay,
      knob: (_) => const Color(0xFFF7EEDD),
    );
  }

  /// The sound a touch plays, when Play tap sounds is on. The Default
  /// theme's is the At a Glance row's tock. A theme from a plugin can name
  /// its own.
  final String tapSound;

  /// The shadow under text on glass, so it reads on every part of the
  /// gradient: the words again a pixel lower, with no blur. Impeller keeps
  /// no picture of what it drew, so a blurred shadow goes through blur
  /// passes of its own each time a frame is drawn, for every line of text
  /// on screen. That made opening a dialog or switching views on Glass take
  /// frames of 70 to 140 ms, on a Galaxy Tab S8 as on an Echo Show. At this
  /// size the two look alike. None on the Default theme.
  ///
  /// On wood the words look pressed into it: a dark line under light
  /// lettering, and under dark lettering the light the cut's lower edge
  /// catches.
  List<Shadow>? get textShadows => glass
      ? const [Shadow(color: Color(0x59000000), offset: Offset(0, 1))]
      : wood
      ? [
          Shadow(
            color: dark ? const Color(0x66000000) : const Color(0x52FFFFFF),
            offset: const Offset(0, 1),
          ),
        ]
      : skin?.textShadow == null
      ? null
      : [skin!.textShadow!];

  /// A card's box: the surface and its hairline, or on glass the tint with
  /// a soft sheen from the top and a white rim.
  BoxDecoration cardDecoration(double radius) => sketch || wood
      // Notebook cards are an ink outline drawn by [SketchBoxPainter], and
      // a card's own color is marker inside it ([SketchFillPainter]). Wood
      // cards are drawn by [WoodBody].
      ? const BoxDecoration()
      : BoxDecoration(
          color: glass ? null : card,
          gradient: glass
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color.alphaBlend(const Color(0x22EEF5FF), card),
                    card,
                  ],
                  stops: const [0, .44],
                )
              : null,
          borderRadius: BorderRadius.circular(radius),
          // A Linen card is a flat fill with no edge.
          border: linen ? null : Border.all(color: cardBorder),
        );

  /// This theme on a card of its own [color], a card's `background_color`:
  /// the card in that color, with dark or light text and controls as the
  /// color is light or dark, so the card stays readable. On Glass the color
  /// tints the glass, which keeps its light text.
  ///
  /// A color with an opacity, `#rrggbbaa`, lets the page show through: the
  /// text reads on the color as it looks over the page. On Glass the
  /// opacity is how strongly the color tints the glass, full being the
  /// tint a color has always had. On Notebook it is how strongly the
  /// marker covers the paper. On Wood the color stains the wood, whose
  /// grain shows through it, and the opacity is how deep the stain is.
  DashboardTheme onCard(Color color) {
    if (wood) {
      // The stain as it looks on the board.
      final seen = Color.alphaBlend(
        color.withValues(alpha: color.a * WoodBody.stainStrength),
        card,
      );
      final light = seen.computeLuminance() > .32;
      final ink = light ? _woodInkDark : _woodInkLight;
      return _copy(
        dark: !light,
        card: seen,
        text: ink,
        muted: Color.lerp(ink, seen, light ? .3 : .2),
        box: light ? _woodWellLight : _woodWellDark,
        cardBorder: light ? _woodGrooveLight : _woodGrooveDark,
        ownFill: color,
      );
    }
    if (glass) {
      return _copy(
        card: color.withValues(alpha: math.max(card.a, .55) * color.a),
      );
    }
    if (sketch) {
      // Marker on the page: the ink is the notebook's or the paper's
      // color, whichever reads better on the color as it shows over the
      // page.
      final seen = Color.alphaBlend(
        color.withValues(alpha: SketchFillPainter.strength * color.a),
        background,
      );
      double contrast(Color ink) {
        final a = seen.computeLuminance(), b = ink.computeLuminance();
        return (math.max(a, b) + .05) / (math.min(a, b) + .05);
      }

      // The lighter of the two reads better on a color of middle
      // lightness than its contrast says, so it gets a head start.
      const headStart = 1.3;
      final inkIsLighter =
          text.computeLuminance() > background.computeLuminance();
      final readable =
          contrast(text) * (inkIsLighter ? headStart : 1) >=
          contrast(background) * (inkIsLighter ? 1 : headStart);
      final ink = readable ? text : background;
      return _copy(
        card: color,
        text: ink,
        muted: ink.withValues(alpha: .75),
        // The outline stays the page's ink: it runs on the paper too.
        box: Color.lerp(seen, ink, .12)!,
      );
    }
    // The color as it shows over the page, which a see-through one lets
    // through.
    final seen = Color.alphaBlend(color, background);
    final light = seen.computeLuminance() > .4;
    final ink = light ? const Color(0xFF1F1F1F) : const Color(0xFFFFFFFF);
    return _copy(
      dark: !light,
      card: color,
      text: ink,
      muted: ink.withValues(alpha: .72),
      box: Color.lerp(color, ink, .14)!,
      inactive: inactive == null ? null : ink.withValues(alpha: .5),
      cardBorder: sketch ? ink.withValues(alpha: .85) : cardBorder,
      // A plugin skin's material takes the color as its fill.
      ownFill: skin?.material == null ? null : color,
      lifted: false,
    );
  }

  /// This theme on a popup's sheet of its own [color], for its header and
  /// its cards: dark or light ink as the color is light or dark, so a
  /// heading or text with no box of its own stays readable on the sheet,
  /// and the cards a shade away from the sheet, so they still stand out
  /// from it. A skin that draws a card's own color in its own way, as
  /// Glass tints, Wood stains and Notebook marks, draws the cards so.
  DashboardTheme onSheet(Color color) {
    final on = onCard(color);
    if (glass || wood || sketch || skin?.material != null) return on;
    return on._copy(
      background: Color.alphaBlend(color, background),
      card: Color.lerp(color, on.text, .06),
      box: Color.lerp(color, on.text, .16),
    );
  }

  /// This theme with [color] as its accent, a card's own accent color, for
  /// what the card would draw in the skin's.
  DashboardTheme withAccent(Color color) => _copy(primary: color, fill: color);

  /// This theme over a card whose background flashes underneath: makes an
  /// opaque control box translucent so discs and feature chips let the
  /// animated card fill show through without rebuilding children.
  DashboardTheme overFlashingCard() => box.a < 1
      ? this
      : _copy(
          box: text.withValues(alpha: dark ? .14 : .08),
          lifted: false,
        );

  DashboardTheme _copy({
    bool? dark,
    Color? background,
    Color? primary,
    Color? fill,
    Color? card,
    Color? cardBorder,
    Color? box,
    Color? text,
    Color? muted,
    Color? inactive,
    Color? ownFill,
    bool? lifted,
  }) => DashboardTheme._(
    id: id,
    dark: dark ?? this.dark,
    background: background ?? this.background,
    card: card ?? this.card,
    cardBorder: cardBorder ?? this.cardBorder,
    box: box ?? this.box,
    text: text ?? this.text,
    muted: muted ?? this.muted,
    primary: primary ?? this.primary,
    fill: fill ?? this.fill,
    tapSound: tapSound,
    glass: glass,
    daylight: daylight,
    dialog: dialog,
    sketch: sketch,
    wood: wood,
    linen: linen,
    lifted: lifted ?? this.lifted,
    fontFamily: fontFamily,
    ownControls: ownControls,
    inactive: inactive ?? this.inactive,
    haColors: haColors,
    cardRadius: cardRadius,
    skin: skin,
    ownFill: ownFill ?? this.ownFill,
  );

  /// A Heading card's text: the title in the text color, a subtitle in the
  /// muted one, as Home Assistant's heading styles.
  ///
  /// On Linen both are in the text color and the size tells them apart. On
  /// Wood both are in it too: a heading is written on the page,
  /// which is darker and busier than a card, and the muted color made for
  /// a card is faint there.
  Color headingColor({required bool subtitle}) =>
      subtitle && !wood && !linen ? muted : text;

  /// The state colors of a skin that draws in Home Assistant's
  /// ([haColors]): the Default skin's, or Linen's quieter ones.
  _Palette get _palette => linen
      ? (dark ? _linenDark : _linenLight)
      : (dark ? _googleHomeDark : _googleHomeLight);

  /// The color of [celsius] on this skin, from cold blue to hot red: the
  /// scale of the forecast's bars and of a color dot. Linen has it in its
  /// quiet colors.
  Color temperature(double celsius) {
    if (!linen) return temperatureColor(celsius);
    final p = _palette;
    return blendStops(celsius, [
      (-10, p.blue),
      (5, p.cyan),
      (15, p.teal),
      (24, p.amber),
      (30, p.orange),
      (36, p.red),
    ]);
  }

  /// The color of the skin [name] stands for, which follows the skin and
  /// its light or dark mode where a named color such as `black` is the
  /// same everywhere: `primary` or `accent` for the accent, `text` for the
  /// text on a card and `disabled` for an icon whose entity is off. Null
  /// for any other name.
  Color? skinColor(Object? name) => switch (name) {
    'primary' || 'accent' => primary,
    'text' => text,
    'disabled' => inactive ?? muted,
    _ => null,
  };

  /// The color a card's `color` names, as Home Assistant's tile `color`
  /// does: one of its named colors, a color of the skin ([skinColor]), or
  /// a `#rrggbb` hex, or `#rrggbbaa` with its opacity. Null for none,
  /// `state` or anything else, which leave the state's own color.
  Color? namedColor(Object? name) {
    if (name is! String || name.isEmpty || name == 'state') return null;
    if (name.startsWith('#')) return hexCardColor(name);
    final skin = skinColor(name);
    if (skin != null) return skin;
    final p = _palette;
    if (linen) {
      final own = _linenNamed[name];
      if (own != null) return dark ? own.$2 : own.$1;
    }
    return switch (name) {
      'amber' when haColors => p.amber,
      'blue' || 'indigo' when haColors => p.blue,
      'red' || 'deep-orange' when haColors => p.red,
      'green' when haColors => p.green,
      'orange' when haColors => p.orange,
      'cyan' when haColors => p.cyan,
      'light-blue' when haColors => p.lightBlue,
      'teal' when haColors => p.teal,
      _ => namedCardColors[name],
    };
  }

  /// The colors that tell the states of one entity apart in its history, as
  /// many as there are to tell apart at a glance, in the order they are
  /// given out.
  List<Color> get historyColors => [
    if (sketch) ...[
      dark ? const Color(0xFF7FB0E6) : const Color(0xFF2F6FB0),
      dark ? const Color(0xFFB9A0E6) : const Color(0xFF6B4FA3),
      dark ? const Color(0xFFF0A95D) : const Color(0xFFC4541F),
      dark ? const Color(0xFF7CC795) : const Color(0xFF2F7D4A),
    ] else if (wood) ...[
      dark ? const Color(0xFF8FC5D2) : const Color(0xFF2F6673),
      dark ? const Color(0xFFEE9770) : const Color(0xFFB4532A),
      dark ? const Color(0xFFAFC781) : const Color(0xFF56702F),
      dark ? const Color(0xFFD9A7C7) : const Color(0xFF7D4468),
    ] else if (glass) ...const [
      Color(0xFF8AB4F8),
      Color(0xFFD0A2FA),
      Color(0xFFFCC934),
      Color(0xFF81C995),
    ] else
      for (final name in const ['blue', 'purple', 'amber', 'green'])
        ?namedColor(name),
    for (final name in const ['teal', 'pink', 'deep-orange', 'cyan', 'lime'])
      ?namedColor(name),
  ];

  /// The color a domain lights up in, by the entity's state where it matters.
  Color domainColor(EntityState? s) {
    final domain = s?.domain ?? '';
    if (haColors) {
      return _googleHomeStateColor(s, _palette);
    }
    return switch (domain) {
      'light' => dark ? const Color(0xFFF2C14E) : const Color(0xFFB87D00),
      'climate' when s?.state == 'heat' =>
        dark ? const Color(0xFFF08A5D) : const Color(0xFFC4541F),
      'climate' ||
      'fan' => dark ? const Color(0xFF7FB0E6) : const Color(0xFF2F6FB0),
      // Green locked, red unlocked or jammed and orange on the way, as
      // Home Assistant colors a lock.
      'lock' => switch (s?.state) {
        'locked' => _stateGreen,
        'locking' || 'unlocking' || 'opening' => _stateOrange,
        _ => _stateRed,
      },
      'sensor' when batteryLevel(s) != null => switch (batteryLevel(s)!) {
        >= 70 => _stateGreen,
        >= 30 => _stateOrange,
        _ => _stateRed,
      },
      'cover' => dark ? const Color(0xFFB9A0E6) : const Color(0xFF6B4FA3),
      // A vacuum in trouble is red.
      'vacuum' when s?.state == 'error' => _stateRed,
      _ => primary,
    };
  }

  /// The colors a state that is fine, on its way or wrong takes in a theme
  /// without Home Assistant's colors: a lock locked, locking or unlocked,
  /// and a battery full, half empty or low.
  Color get _stateGreen =>
      dark ? const Color(0xFF7CC795) : const Color(0xFF2F7D4A);
  Color get _stateOrange =>
      dark ? const Color(0xFFF0A95D) : const Color(0xFFB56A12);
  Color get _stateRed =>
      dark ? const Color(0xFFEF8A80) : const Color(0xFFC0392B);

  /// [color] at a soft strength over the card, for icon discs and fills.
  /// On glass it is the color itself, see-through, as the chips' discs are.
  Color soft(Color color, [double? strength]) {
    final k = strength ?? (haColors ? .2 : (dark ? .26 : .16));
    if (linen && strength == null) {
      // A light tint over what a chip or a control is made of.
      return Color.lerp(lifted || dark ? box : card, color, dark ? .09 : .14)!;
    }
    if (glass) return color.withValues(alpha: (k * 1.7 + .08).clamp(0, .72));
    return Color.lerp(card, color, k)!;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DashboardTheme &&
          id == other.id &&
          dark == other.dark &&
          daylight == other.daylight &&
          glass == other.glass &&
          sketch == other.sketch &&
          wood == other.wood &&
          linen == other.linen &&
          lifted == other.lifted &&
          haColors == other.haColors &&
          tapSound == other.tapSound &&
          fontFamily == other.fontFamily &&
          cardRadius == other.cardRadius &&
          background == other.background &&
          card == other.card &&
          cardBorder == other.cardBorder &&
          box == other.box &&
          text == other.text &&
          muted == other.muted &&
          primary == other.primary &&
          fill == other.fill &&
          dialog == other.dialog &&
          inactive == other.inactive &&
          ownFill == other.ownFill &&
          identical(skin, other.skin);

  @override
  int get hashCode => Object.hash(
    id,
    dark,
    daylight,
    glass,
    sketch,
    wood,
    haColors,
    tapSound,
    fontFamily,
    cardRadius,
    background,
    card,
    cardBorder,
    box,
    text,
    muted,
    primary,
    Object.hash(
      fill,
      dialog,
      inactive,
      ownFill,
      identityHashCode(skin),
      linen,
      lifted,
    ),
  );
}

/// [base] with the dashboard theme's font and text shadow in every text
/// style, for the subtree a native dashboard draws in. Each Material in it
/// (a tile, a button, a dial card) resets its text to the theme's body
/// style, so the theme's own look has to live there to reach every card.
ThemeData dashboardMaterialTheme(ThemeData base, DashboardTheme t) {
  if (t.fontFamily == null && t.textShadows == null) return base;
  TextStyle? own(TextStyle? s) =>
      s?.copyWith(fontFamily: t.fontFamily, shadows: t.textShadows);
  final tt = base.textTheme;
  return base.copyWith(
    textTheme: tt.copyWith(
      displayLarge: own(tt.displayLarge),
      displayMedium: own(tt.displayMedium),
      displaySmall: own(tt.displaySmall),
      headlineLarge: own(tt.headlineLarge),
      headlineMedium: own(tt.headlineMedium),
      headlineSmall: own(tt.headlineSmall),
      titleLarge: own(tt.titleLarge),
      titleMedium: own(tt.titleMedium),
      titleSmall: own(tt.titleSmall),
      bodyLarge: own(tt.bodyLarge),
      bodyMedium: own(tt.bodyMedium),
      bodySmall: own(tt.bodySmall),
      labelLarge: own(tt.labelLarge),
      labelMedium: own(tt.labelMedium),
      labelSmall: own(tt.labelSmall),
    ),
  );
}

/// How a theme draws the buttons and sliders inside cards and the more info
/// dialog. Accent is the domain color of what the control drives.
@immutable
class DashboardControls {
  const DashboardControls({
    required this.roundness,
    required this.maxRadius,
    required this.fill,
    required this.icon,
    required this.mutedIcon,
    required this.onFill,
    required this.onIcon,
    required this.track,
    required this.sliderFill,
    required this.knob,
    this.rim,
    this.onRim,
    this.rimWidth = 1,
    this.lifted = false,
  });

  /// A control's corners as a share of its shorter side, up to [maxRadius]:
  /// .5 is a pill.
  final double roundness;
  final double maxRadius;

  /// A button at rest: its fill, its icon (and a quieter one for what is
  /// off) and its rim, null for none.
  final Color fill;
  final Color icon;
  final Color mutedIcon;
  final Color? rim;
  final double rimWidth;

  /// A button that is on or picked, in the color of what it drives.
  final Color Function(Color accent) onFill;
  final Color Function(Color accent) onIcon;
  final Color Function(Color accent)? onRim;

  /// A slider: its track, the part filled to the value and the knob.
  final Color track;
  final Color Function(Color accent) sliderFill;
  final Color Function(Color accent) knob;

  /// Whether a control stands over what it is on with a shadow of its own,
  /// drawn by [LiftedControl]. Linen lifts the controls on its flat tiles and
  /// on the page.
  final bool lifted;

  /// The corners of a control of [size].
  BorderRadius corners(Size size) => BorderRadius.circular(
    (size.shortestSide * roundness).clamp(0, maxRadius).toDouble(),
  );

  /// A control's outline: its corners and its rim, on or at rest.
  OutlinedBorder shape(Size size, {bool on = false, Color? accent}) {
    final color = on && accent != null && onRim != null ? onRim!(accent) : rim;
    return RoundedRectangleBorder(
      borderRadius: corners(size),
      side: color == null
          ? BorderSide.none
          : BorderSide(color: color, width: rimWidth),
    );
  }

  Color fillFor(bool on, Color accent) => on ? onFill(accent) : fill;

  /// These controls with a skin's corners and rim.
  DashboardControls copyWith({
    double? roundness,
    double? maxRadius,
    Color? rim,
    double? rimWidth,
  }) => DashboardControls(
    roundness: roundness ?? this.roundness,
    maxRadius: maxRadius ?? this.maxRadius,
    fill: fill,
    icon: icon,
    mutedIcon: mutedIcon,
    onFill: onFill,
    onIcon: onIcon,
    track: track,
    sliderFill: sliderFill,
    knob: knob,
    rim: rim ?? this.rim,
    onRim: onRim,
    rimWidth: rimWidth ?? this.rimWidth,
    lifted: lifted,
  );
}

/// A control over the soft shadow of the icon chips where the skin lifts its
/// controls, and as it is everywhere else. Material's own elevation draws a
/// hard edge under it instead.
class LiftedControl extends StatelessWidget {
  const LiftedControl({
    super.key,
    required this.theme,
    required this.corners,
    required this.child,
    this.on,
  });

  final DashboardTheme theme;

  /// The corners of [child], which the shadow follows.
  final BorderRadius corners;
  final Widget child;

  /// Whether to lift it, in place of what the theme's controls do.
  final bool? on;

  @override
  Widget build(BuildContext context) => on ?? theme.controls.lifted
      ? DecoratedBox(
          decoration: BoxDecoration(
            // Under a fill that is see-through, so the shadow is not.
            color: theme.card.withValues(alpha: 1),
            borderRadius: corners,
            boxShadow: theme.linenShadow,
          ),
          child: child,
        )
      : child;
}

/// What lies behind the cards: the person's own color, gradient or image
/// when one is set (Settings > Native Dashboards > Theme > Background), else
/// the theme's background. An image is decoded at the screen's size, and the
/// theme's background shows until it loads or when it cannot be read.
class DashboardBackdrop extends StatelessWidget {
  const DashboardBackdrop({
    super.key,
    required this.theme,
    this.own,
    this.fetch = 0,
    this.headers = const {},
  });

  /// What lies behind [view] of [dashboard]: the view's own background,
  /// else the dashboard's, else [settings], the one of Settings > Native
  /// Dashboards, fetched again with [fetch]. [image] finds where an image
  /// of the dashboard's or the view's is, a full address or a path on Home
  /// Assistant. One that cannot be found leaves the skin's own background.
  factory DashboardBackdrop.of({
    Key? key,
    required DashboardTheme theme,
    required NativeDashboard dashboard,
    required DashboardView view,
    required ({String kind, String value})? settings,
    required ({Uri uri, Map<String, String> headers})? Function(String? src)
    image,
    int fetch = 0,
  }) {
    final own = view.background ?? dashboard.background;
    if (own == null) {
      return DashboardBackdrop(
        key: key,
        theme: theme,
        own: settings,
        fetch: fetch,
      );
    }
    if (own.kind != 'image') {
      return DashboardBackdrop(key: key, theme: theme, own: own);
    }
    final at = image(own.value);
    return DashboardBackdrop(
      key: key,
      theme: theme,
      own: at == null
          ? const (kind: 'skin', value: '')
          : (kind: 'image', value: at.uri.toString()),
      headers: at?.headers ?? const {},
    );
  }

  final DashboardTheme theme;

  /// The person's background, or null for the theme's: `color` with
  /// "r,g,b", a named color or a hex one, `gradient` with a preset's name
  /// or CSS, `image` with a file's path or an address, or `skin` for the
  /// theme's own.
  final ({String kind, String value})? own;

  /// What goes with the request for an image from the web, such as Home
  /// Assistant's token.
  final Map<String, String> headers;

  /// A new number fetches an image from the web again. The picture before
  /// stays on screen until the new one has loaded.
  final int fetch;

  @override
  Widget build(BuildContext context) {
    final skinned = theme.skin?.background;
    final fallback = skinned != null
        ? SkinBackdrop(background: skinned)
        : theme.glass
        ? GlassBackground(daylight: theme.daylight)
        : theme.sketch
        ? NotebookBackground(paper: theme.background, dark: theme.dark)
        : theme.wood
        ? WoodBackground(dark: !theme.daylight)
        : ColoredBox(color: theme.background);
    final o = own;
    if (o == null || o.kind == 'skin') return fallback;
    if (o.kind == 'color') {
      final rgb = parseRgb(o.value);
      final color = rgb != null
          ? Color.fromARGB(255, rgb.$1, rgb.$2, rgb.$3)
          : o.value.startsWith('#')
          ? hexCardColor(o.value)
          : namedCardColors[o.value];
      if (color == null) return fallback;
      // A color one can see through lies over the skin's own background.
      return color.a < 1
          ? Stack(
              fit: StackFit.expand,
              children: [
                fallback,
                ColoredBox(color: color),
              ],
            )
          : ColoredBox(color: color);
    }
    if (o.kind == 'gradient') {
      // The words on Glass are light in both themes, so it takes a preset
      // in its dark look.
      final gradient = readGradient(
        gradientCss(o.value, dark: theme.glass || theme.dark),
      );
      if (gradient == null) return fallback;
      final drawn = GradientBackground(gradient: gradient);
      return gradient.covers
          ? drawn
          : Stack(fit: StackFit.expand, children: [fallback, drawn]);
    }
    // Decoded to cover the screen and no larger.
    final size =
        MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context);
    final width = size.width.ceil(), height = size.height.ceil();
    final ImageProvider source = isClockBackgroundUrl(o.value)
        ? SizedImage.network(
            o.value,
            headers: headers,
            width: width,
            height: height,
            fetchCount: fetch,
          )
        : SizedImage.file(o.value, width: width, height: height);
    final picture = Stack(
      fit: StackFit.expand,
      children: [
        fallback,
        _BackdropImage(source: source),
      ],
    );
    // Under GlassSource its boundary is already right above this and an
    // inner one would keep async image loads from repainting GlassSource.
    return GlassScene.maybeOf(context) != null
        ? picture
        : RepaintBoundary(child: picture);
  }
}

/// Draws a background [source] and crossfades from the previous image once a
/// refreshed one decodes. Offstage behind a screensaver it swaps immediately
/// without animating so the new picture is already settled when woken.
class _BackdropImage extends StatefulWidget {
  const _BackdropImage({required this.source});

  final ImageProvider source;

  static const fadeDuration = Duration(milliseconds: 450);

  @override
  State<_BackdropImage> createState() => _BackdropImageState();
}

class _BackdropImageState extends State<_BackdropImage>
    with SingleTickerProviderStateMixin {
  ImageProvider? _previous;
  late ImageProvider _current = widget.source;
  bool _currentLoaded = false;
  bool _tickersEnabled = true;
  late final AnimationController _fade;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(
      vsync: this,
      duration: _BackdropImage.fadeDuration,
      value: 1,
    )..addStatusListener(_onFadeStatus);
    _opacity = CurvedAnimation(parent: _fade, curve: Curves.easeInOut);
  }

  static void _evictLater(ImageProvider? provider) {
    if (provider is! SizedImage || provider.file) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      PaintingBinding.instance.imageCache.evict(provider, includeLive: false);
    });
  }

  void _onFadeStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _dropPrevious();
  }

  void _dropPrevious() {
    final old = _previous;
    if (old == null) return;
    _previous = null;
    if (mounted) setState(() {});
    _evictLater(old);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickersEnabled = TickerMode.valuesOf(context).enabled;
    if (_previous != null && _currentLoaded && !_tickersEnabled) {
      _fade.stop();
      _fade.value = 1;
      final old = _previous;
      _previous = null;
      _evictLater(old);
    }
  }

  @override
  void didUpdateWidget(_BackdropImage old) {
    super.didUpdateWidget(old);
    if (widget.source == old.source) return;
    if (_currentLoaded) {
      _evictLater(_previous);
      _previous = _current;
    } else {
      _evictLater(_current);
    }
    _current = widget.source;
    _currentLoaded = false;
    _fade.stop();
    _fade.value = _previous == null ? 1 : 0;
  }

  @override
  void dispose() {
    _fade.dispose();
    _evictLater(_previous);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prev = _previous;
    final top = allowAnimatedImage(
      context,
      Image(
        key: ValueKey(_current),
        image: _current,
        fit: BoxFit.cover,
        frameBuilder: (context, child, frame, sync) {
          if (frame == null) return const SizedBox.shrink();
          if (!_currentLoaded) {
            _currentLoaded = true;
            if (_previous != null) {
              final animate = !sync && _tickersEnabled;
              SchedulerBinding.instance.addPostFrameCallback((_) {
                if (!mounted || _previous == null || !_currentLoaded) return;
                if (animate && _tickersEnabled) {
                  _fade.forward(from: 0);
                } else {
                  _fade.value = 1;
                  _dropPrevious();
                }
              });
              if (!animate) return child;
            }
          }
          return _previous == null
              ? child
              : FadeTransition(opacity: _opacity, child: child);
        },
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
    if (prev == null) return top;
    return Stack(
      fit: StackFit.expand,
      children: [
        allowAnimatedImage(
          context,
          Image(
            key: ValueKey(prev),
            image: prev,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
        top,
      ],
    );
  }
}

/// The Glass theme's own background, so the glass has color to sit on and
/// edges to bend. It is graphite: a cool gray with barely any color of its
/// own, so the color on screen comes from the cards. At night, under the
/// app's dark theme, a near black gradient with two faint slate glows and
/// three ribbons of silk in lighter grays across it. By day a mid gray with
/// paler ribbons, still deep enough for white text. It is drawn once into a
/// picture at the screen's own
/// pixels and that picture is shown, so it costs one image to draw however
/// many layers the ribbons take.
class GlassBackground extends StatefulWidget {
  const GlassBackground({super.key, this.daylight = false});

  final bool daylight;

  @override
  State<GlassBackground> createState() => _GlassBackgroundState();
}

class _GlassBackgroundState extends State<GlassBackground> {
  ui.Image? _image;
  (Size, double, bool)? _of;

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  ui.Image _bake(Size size, double ratio, bool daylight) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(ratio);
    _GlassPainter(daylight).paint(canvas, size);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      math.max(1, (size.width * ratio).ceil()),
      math.max(1, (size.height * ratio).ceil()),
    );
    picture.dispose();
    return image;
  }

  @override
  Widget build(BuildContext context) {
    // Sharper than two pixels a point shows nothing more of soft silk.
    final ratio = math.min(MediaQuery.devicePixelRatioOf(context), 2.0);
    // No taller than the screen: the remote admin's editor preview lays a
    // view out many screens tall to measure it, and silk drawn that tall
    // costs a slow GPU most of a second. The picture stretches to fill.
    final screen = MediaQuery.sizeOf(context).height;
    return LayoutBuilder(
      builder: (context, box) {
        final room = box.biggest;
        if (room.isEmpty || !room.isFinite) return const SizedBox.expand();
        final size = Size(room.width, math.min(room.height, screen));
        final of = (size, ratio, widget.daylight);
        if (_of != of) {
          _image?.dispose();
          _image = _bake(size, ratio, widget.daylight);
          _of = of;
        }
        return RepaintBoundary(
          child: RawImage(
            image: _image,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.low,
          ),
        );
      },
    );
  }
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
                  Color(0xFF5B6676),
                  Color(0xFF6A7687),
                  Color(0xFF77849A),
                  Color(0xFF606C7D),
                ]
              : const [
                  Color(0xFF15181E),
                  Color(0xFF1D222B),
                  Color(0xFF232A35),
                  Color(0xFF1A1F27),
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
      glow(const Alignment(.85, -.8), .58, const Color(0x4AD4DFEC));
      glow(const Alignment(-.9, .9), .62, const Color(0x3DB4C2D4));
    } else {
      glow(const Alignment(.85, -.8), .58, const Color(0x446E85A8));
      glow(const Alignment(-.9, .9), .62, const Color(0x3A4F6380));
    }
    if (daylight) {
      _ribbon(canvas, size, const [.05, .30, .22, .52], .34, 0x73BCC8DA, .30);
      _ribbon(canvas, size, const [.38, .62, .50, .78], .30, 0x66A8B6C8, .25);
      _ribbon(canvas, size, const [.74, .92, .80, .98], .26, 0x5C96A8BC, .20);
    } else {
      _ribbon(canvas, size, const [.05, .30, .22, .52], .34, 0x578395B0, .22);
      _ribbon(canvas, size, const [.38, .62, .50, .78], .30, 0x4F667892, .18);
      _ribbon(canvas, size, const [.74, .92, .80, .98], .26, 0x47516178, .14);
    }
  }

  /// A ribbon of silk across the screen: its upper edge runs through the
  /// heights [ys], as shares of the screen's, and it is [thick] at most
  /// below that. It is its own shape drawn in layers, each thinner than the
  /// last, so the [color] is strongest along the edge and fades away under
  /// it, and a line of [light] runs along the edge itself.
  void _ribbon(
    Canvas canvas,
    Size size,
    List<double> ys,
    double thick,
    int color,
    double light,
  ) {
    final w = size.width, h = size.height;
    // From past the left edge to past the right one.
    const from = -.1, to = 1.1, layers = 14;
    final span = (to - from) / (ys.length - 1);
    // The curve through [at], left to right, on a path that is already at
    // its first point.
    void along(Path path, List<double> at) {
      for (var k = 1; k < at.length; k++) {
        final x0 = from + span * (k - 1), x1 = from + span * k;
        path.cubicTo(
          (x0 + span * .5) * w,
          at[k - 1] * h,
          (x1 - span * .5) * w,
          at[k] * h,
          x1 * w,
          at[k] * h,
        );
      }
    }

    final tint = Color(color);
    final paint = Paint()
      ..color = tint.withValues(alpha: tint.a / layers * 1.6);
    for (var i = 0; i < layers; i++) {
      final t = thick * (1 - i / layers);
      // The lower edge wanders a little from the upper one.
      final low = [
        for (var k = 0; k < ys.length; k++)
          ys[k] + t * (1 + .35 * math.sin(k * 1.7 + ys[0] * 9)),
      ];
      final path = Path()..moveTo(from * w, ys[0] * h);
      along(path, ys);
      path.lineTo(to * w, low.last * h);
      for (var k = ys.length - 2; k >= 0; k--) {
        final x0 = from + span * (k + 1), x1 = from + span * k;
        path.cubicTo(
          (x0 - span * .5) * w,
          low[k + 1] * h,
          (x1 + span * .5) * w,
          low[k] * h,
          x1 * w,
          low[k] * h,
        );
      }
      canvas.drawPath(path..close(), paint);
    }
    final edge = Path()..moveTo(from * w, ys[0] * h);
    along(edge, ys);
    canvas.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Color.fromRGBO(255, 255, 255, light),
    );
  }

  @override
  bool shouldRepaint(_GlassPainter old) => old.daylight != daylight;
}

/// The Google Home theme's colors in one mode.
typedef _Palette = ({
  Color page,
  Color card,
  Color border,
  Color disabled,
  Color text,
  Color secondary,
  Color primary,
  Color icon,
  Color inactive,
  Color amber,
  Color blue,
  Color red,
  Color green,
  Color orange,
  Color cyan,
  Color lightBlue,
  Color teal,
});

const _Palette _googleHomeLight = (
  page: Color(0xFFF5F4F2),
  card: Color(0xFFFFFFFF),
  border: Color(0x0F000000),
  disabled: Color(0xFFBDBDBD),
  text: Color(0xFF202124),
  secondary: Color(0xFF5F6368),
  primary: Color(0xFF4285F4),
  icon: Color(0xFF44739E),
  inactive: Color(0xFF9AA0A6),
  amber: Color(0xFFF9AB00),
  blue: Color(0xFF4285F4),
  red: Color(0xFFEA4335),
  green: Color(0xFF34A853),
  orange: Color(0xFFF4960B),
  cyan: Color(0xFF00BCD4),
  lightBlue: Color(0xFF4FC3F7),
  teal: Color(0xFF009688),
);

const _Palette _googleHomeDark = (
  page: Color(0xFF151517),
  card: Color(0xFF202124),
  border: Color(0x0FFFFFFF),
  disabled: Color(0xFF464646),
  text: Color(0xFFE8EAED),
  secondary: Color(0xFF9AA0A6),
  primary: Color(0xFF8AB4F8),
  icon: Color(0xFF6FA3D4),
  inactive: Color(0xFF9AA0A6),
  amber: Color(0xFFFCC934),
  blue: Color(0xFF8AB4F8),
  red: Color(0xFFF28B82),
  green: Color(0xFF81C995),
  orange: Color(0xFFF7A940),
  cyan: Color(0xFF80DEEA),
  lightBlue: Color(0xFF81D4FA),
  teal: Color(0xFF80CBC4),
);

/// Linen's colors in one mode: the Default skin's parts in warm paper
/// tones, and the state colors with much of their strength taken out.
const _Palette _linenLight = (
  page: Color(0xFFF6F5F3),
  card: Color(0xFFFFFFFF),
  border: Color(0x1A3C3228),
  disabled: Color(0xFFCFC8BC),
  text: Color(0xFF4F4C49),
  secondary: Color(0xFF66635F),
  primary: Color(0xFF4F73A3),
  icon: Color(0xFF697783),
  inactive: Color(0xFF8B8985),
  amber: Color(0xFFBE821D),
  blue: Color(0xFF4F73A3),
  red: Color(0xFFB64444),
  green: Color(0xFF668160),
  orange: Color(0xFFBA7833),
  cyan: Color(0xFF4B8183),
  lightBlue: Color(0xFF5B8BA7),
  teal: Color(0xFF497D70),
);

const _Palette _linenDark = (
  page: Color(0xFF181717),
  card: Color(0xFF2E2D2D),
  border: Color(0x59000000),
  disabled: Color(0xFF6C6B69),
  text: Color(0xFFE4E3E1),
  secondary: Color(0xFFA6A5A3),
  primary: Color(0xFF8BADDA),
  icon: Color(0xFFA0AFB9),
  inactive: Color(0xFF9F9E9C),
  amber: Color(0xFFEEC473),
  blue: Color(0xFF8BADDA),
  red: Color(0xFFE97779),
  green: Color(0xFFACC2A8),
  orange: Color(0xFFF5B674),
  cyan: Color(0xFF97C8CA),
  lightBlue: Color(0xFF9CC7E2),
  teal: Color(0xFF84B7AB),
);

/// The named colors Linen has a quiet one of besides its state colors, by
/// day and at night.
const _linenNamed = <String, (Color, Color)>{
  'pink': (Color(0xFFA95D76), Color(0xFFE59DB2)),
  'purple': (Color(0xFF926E89), Color(0xFFCBA8C2)),
  'deep-purple': (Color(0xFF77659A), Color(0xFFB6A6D4)),
  'indigo': (Color(0xFF5D688C), Color(0xFF9BA7CB)),
  'light-green': (Color(0xFF7B8C53), Color(0xFFBBCB92)),
  'lime': (Color(0xFF908B3E), Color(0xFFD3CC7F)),
  'yellow': (Color(0xFFB99933), Color(0xFFEED47A)),
  'deep-orange': (Color(0xFFBA6848), Color(0xFFEE9F81)),
  'brown': (Color(0xFF856855), Color(0xFFC7A892)),
  'light-grey': (Color(0xFFB5B1AA), Color(0xFFC7C6C4)),
  'grey': (Color(0xFF8B8985), Color(0xFF9F9E9C)),
  'dark-grey': (Color(0xFF63605C), Color(0xFF838280)),
  'blue-grey': (Color(0xFF697783), Color(0xFFA0AFB9)),
};

/// The color of [value] on a scale of [stops], lowest first, blending
/// between them.
Color blendStops(double value, List<(double, Color)> stops) {
  if (value <= stops.first.$1) return stops.first.$2;
  for (var i = 1; i < stops.length; i++) {
    if (value <= stops[i].$1) {
      final (a, from) = stops[i - 1];
      final (b, to) = stops[i];
      return Color.lerp(from, to, (value - a) / (b - a))!;
    }
  }
  return stops.last.$2;
}

/// A temperature's color on clock-weather-card's scale, cold blue through
/// green and yellow to hot red, for the bars of the forecast rows.
Color temperatureColor(double celsius) => blendStops(celsius, const [
  (-10, Color(0xFF2196F3)),
  (5, Color(0xFF26C6DA)),
  (15, Color(0xFF66BB6A)),
  (22, Color(0xFFFFCA28)),
  (28, Color(0xFFFFA726)),
  (35, Color(0xFFEF5350)),
]);

/// The color [s]'s state takes in the Google Home theme, by Home
/// Assistant's state color for its domain and state, or the state icon
/// color for a domain without one.
Color _googleHomeStateColor(EntityState? s, _Palette p) {
  final state = s?.state ?? '';
  return switch (s?.domain) {
    'light' || 'switch' || 'input_boolean' || 'binary_sensor' => p.amber,
    'climate' => switch (state) {
      'cool' => p.blue,
      'auto' => p.green,
      'dry' => p.orange,
      'fan_only' => p.cyan,
      'heat_cool' => p.amber,
      _ => p.red,
    },
    // A fan in the blue of a thermostat that cools, as in the other skins.
    'cover' || 'valve' || 'humidifier' || 'fan' => p.blue,
    'lock' => switch (state) {
      'locked' => p.green,
      'locking' || 'unlocking' || 'opening' => p.orange,
      _ => p.red,
    },
    'media_player' => p.lightBlue,
    // A battery by its level, as Home Assistant's high, medium and low.
    'sensor' when batteryLevel(s) != null => switch (batteryLevel(s)!) {
      >= 70 => p.green,
      >= 30 => p.orange,
      _ => p.red,
    },
    'vacuum' when state == 'error' => p.red,
    'vacuum' || 'lawn_mower' => p.teal,
    'person' || 'device_tracker' => state == 'home' ? p.green : p.blue,
    'siren' => p.red,
    'update' => p.orange,
    _ => p.icon,
  };
}

/// Home Assistant's named colors, as a tile's `color` takes them, in the
/// order its color picker lists them.
/// A card color written as hex: `#rrggbb`, or `#rrggbbaa` with its
/// opacity last, as CSS writes it. Null for anything else.
Color? hexCardColor(String value) {
  if (!value.startsWith('#') || (value.length != 7 && value.length != 9)) {
    return null;
  }
  final n = int.tryParse(value.substring(1), radix: 16);
  if (n == null) return null;
  return value.length == 7
      ? Color(0xFF000000 | n)
      : Color(((n & 0xFF) << 24) | (n >> 8));
}

/// [c] as a card color is written: `#rrggbb`, or `#rrggbbaa` when it is
/// not fully opaque.
String hexOfCardColor(Color c) {
  String two(double v) => (v * 255).round().toRadixString(16).padLeft(2, '0');
  final alpha = (c.a * 255).round();
  return '#${two(c.r)}${two(c.g)}${two(c.b)}${alpha == 255 ? '' : two(c.a)}';
}

const namedCardColors = <String, Color>{
  'red': Color(0xFFF44336),
  'pink': Color(0xFFE91E63),
  'purple': Color(0xFF926BC7),
  'deep-purple': Color(0xFF6E41AB),
  'indigo': Color(0xFF3F51B5),
  'blue': Color(0xFF2196F3),
  'light-blue': Color(0xFF03A9F4),
  'cyan': Color(0xFF00BCD4),
  'teal': Color(0xFF009688),
  'green': Color(0xFF4CAF50),
  'light-green': Color(0xFF8BC34A),
  'lime': Color(0xFFCDDC39),
  'yellow': Color(0xFFFFEB3B),
  'amber': Color(0xFFFFC107),
  'orange': Color(0xFFFF9800),
  'deep-orange': Color(0xFFFF6F22),
  'brown': Color(0xFF795548),
  'light-grey': Color(0xFFBDBDBD),
  'grey': Color(0xFF9E9E9E),
  'dark-grey': Color(0xFF606060),
  'blue-grey': Color(0xFF607D8B),
  'black': Color(0xFF000000),
  'white': Color(0xFFFFFFFF),
};

/// The charge a battery sensor reads, or null when [s] is not one or its
/// state is no number, as while it is unavailable.
double? batteryLevel(EntityState? s) =>
    s != null &&
        s.domain == 'sensor' &&
        s.attributes['device_class'] == 'battery'
    ? double.tryParse(s.state)
    : null;

/// Whether [s] wears its state's color whatever the state, where another
/// entity wears one only while it is on: a lock, green locked and red
/// unlocked, and a battery by its level, as Home Assistant colors them.
bool wearsStateColor(EntityState? s) =>
    s != null &&
    !s.unavailable &&
    (s.domain == 'lock' || batteryLevel(s) != null);

/// The icon of a battery at [level], as Home Assistant picks it: a tenth
/// of the charge a step, and an alert at 5% and under.
String batteryIcon(double level) {
  if (level <= 5) return 'mdi:battery-alert-variant-outline';
  final step = ((level / 10).round() * 10).clamp(10, 100);
  return step == 100 ? 'mdi:battery' : 'mdi:battery-$step';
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
    // A vacuum at work, on its way back or in trouble, as Home Assistant
    // counts it: all but docked, idle and paused.
    'vacuum' => !const {'docked', 'idle', 'paused', 'off'}.contains(s.state),
    _ => s.state == 'on' || s.state == 'home',
  };
}

/// Whether [s] is of a kind that is on or off, so its icon has an off look
/// to fall back to: a light, a door, a person home or away. A sensor's
/// reading, the weather or the sun is neither, as in Home Assistant, where
/// such an entity always counts as active.
bool entityTurnsOnAndOff(EntityState? s) => const {
  'alarm_control_panel',
  'automation',
  'binary_sensor',
  'calendar',
  'camera',
  'climate',
  'cover',
  'device_tracker',
  'fan',
  'group',
  'humidifier',
  'input_boolean',
  'lawn_mower',
  'light',
  'lock',
  'media_player',
  'person',
  'remote',
  'schedule',
  'script',
  'siren',
  'switch',
  'timer',
  'update',
  'vacuum',
  'valve',
  'water_heater',
}.contains(s?.domain);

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
    'vacuum' => 'mdi:robot-vacuum',
    // A binary sensor by what it senses, as Home Assistant draws it.
    'binary_sensor' => switch (s?.attributes['device_class']) {
      'door' => active ? 'mdi:door-open' : 'mdi:door-closed',
      'garage_door' => active ? 'mdi:garage-open' : 'mdi:garage',
      'window' => active ? 'mdi:window-open' : 'mdi:window-closed',
      'opening' => active ? 'mdi:square-outline' : 'mdi:square',
      'motion' => active ? 'mdi:motion-sensor' : 'mdi:motion-sensor-off',
      'occupancy' || 'presence' => active ? 'mdi:home' : 'mdi:home-outline',
      'moisture' => active ? 'mdi:water' : 'mdi:water-off',
      'smoke' =>
        active
            ? 'mdi:smoke-detector-variant-alert'
            : 'mdi:smoke-detector-variant',
      'connectivity' =>
        active ? 'mdi:check-network-outline' : 'mdi:close-network-outline',
      _ => active ? 'mdi:checkbox-marked-circle' : 'mdi:radiobox-blank',
    },
    'button' || 'input_button' => 'mdi:gesture-tap-button',
    'text' || 'input_text' => 'mdi:form-textbox',
    'weather' => 'mdi:weather-partly-cloudy',
    // A sensor by what it measures, as Home Assistant's device classes.
    'sensor' => switch (s?.attributes['device_class']) {
      'temperature' => 'mdi:thermometer',
      'humidity' => 'mdi:water-percent',
      'power' => 'mdi:flash',
      'energy' => 'mdi:lightning-bolt',
      'battery' => switch (batteryLevel(s)) {
        final level? => batteryIcon(level),
        _ => 'mdi:battery',
      },
      'illuminance' => 'mdi:brightness-5',
      'pressure' || 'atmospheric_pressure' => 'mdi:gauge',
      'voltage' => 'mdi:sine-wave',
      'current' => 'mdi:current-ac',
      'carbon_dioxide' => 'mdi:molecule-co2',
      'pm25' || 'pm10' => 'mdi:blur',
      'wind_speed' => 'mdi:weather-windy',
      'precipitation' => 'mdi:weather-rainy',
      'signal_strength' => 'mdi:wifi',
      'duration' => 'mdi:progress-clock',
      'timestamp' => 'mdi:clock-outline',
      _ => 'mdi:eye',
    },
    _ => 'mdi:eye',
  };
}

/// Whether a fan takes a speed: Home Assistant's SET_SPEED bit.
bool fanHasSpeed(EntityState? s) {
  final f = s?.attributes['supported_features'];
  return f is num && (f.toInt() & 1) != 0;
}

/// How many speeds a fan has, from its `percentage_step`: three for a
/// step of 33.33. One for a fan that takes no speed, which is on or off.
int fanSpeedCount(EntityState? s) {
  final step = s?.attributes['percentage_step'];
  if (!fanHasSpeed(s) || step is! num || step <= 0) return 1;
  return (100 / step).round().clamp(1, 100);
}

/// The speeds a fan with [count] of them takes, as percentages with off
/// first: 0, 33, 66 and 100 for three. Each is rounded down, as Home
/// Assistant's own speed buttons send it and as a fan reports it. A fan
/// takes the next speed up for a percentage past one of its own, so 17
/// would set the second of six speeds and 67 the third of three.
List<int> fanSpeeds(int count) => [
  for (var i = 0; i <= count; i++) i * 100 ~/ count,
];

/// A fan's speed now, from 0 to 100: 0 while it is off and 100 while one
/// that takes no speed is on. Null while a fan that takes a speed is on
/// and reports none, as one that runs in a preset mode such as auto.
double? fanPercentage(EntityState? s) {
  if (s == null || s.state != 'on') return 0;
  final p = s.attributes['percentage'];
  if (p is num) return p.toDouble().clamp(0, 100);
  return fanHasSpeed(s) ? null : 100;
}

/// Which of [fanSpeeds] of [count] a fan at [percentage] runs at.
int fanSpeedIndex(double percentage, int count) =>
    (percentage * count / 100).round().clamp(0, count);

/// The one of the speeds of [s] nearest to [fraction] of its range, as the
/// percentage to send.
int fanSpeedAt(EntityState? s, double fraction) {
  final count = fanSpeedCount(s);
  return fanSpeeds(count)[fanSpeedIndex(fraction * 100, count)];
}

/// The action that sets the fan [s] to [percentage]: off at 0, as Home
/// Assistant's own speed buttons turn it off. A fan that takes no speed is
/// turned on, since Home Assistant refuses a percentage for one.
Map<String, Object?> fanSpeedAction(EntityState s, int percentage) {
  final speed = percentage > 0 && fanHasSpeed(s);
  return {
    'action': 'perform-action',
    'perform_action': percentage <= 0
        ? 'fan.turn_off'
        : speed
        ? 'fan.set_percentage'
        : 'fan.turn_on',
    'target': {'entity_id': s.entityId},
    if (speed) 'data': {'percentage': percentage},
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

/// Where the Notebook page's margin rule runs on a page [width] wide:
/// nearer the edge on a narrow screen.
double notebookMargin(double width) => width < 600 ? 36 : 64;

/// The Notebook theme's page: paper with faint ruled lines, the red margin
/// rule and three punch holes along it. Drawn once and kept.
class NotebookBackground extends StatelessWidget {
  const NotebookBackground({
    super.key,
    required this.paper,
    required this.dark,
  });

  final Color paper;
  final bool dark;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(painter: _NotebookPainter(paper, dark)),
  );
}

class _NotebookPainter extends CustomPainter {
  const _NotebookPainter(this.paper, this.dark);

  final Color paper;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = paper);
    final rule = Paint()
      ..color = dark ? const Color(0xFF2E3645) : const Color(0xFFC7D7EC)
      ..strokeWidth = 1;
    // Ruled lines from under the top band, as a notebook page has.
    const gap = 32.0;
    for (var y = 88.0; y < size.height; y += gap) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), rule);
    }
    final margin = notebookMargin(size.width);
    canvas.drawLine(
      Offset(margin, 0),
      Offset(margin, size.height),
      Paint()
        ..color = dark ? const Color(0xFF6B3F44) : const Color(0xFFE5A0A0)
        ..strokeWidth = 1.5,
    );
    // Three punch holes in the margin.
    final hole = Paint()
      ..color = dark ? const Color(0xFF15181D) : const Color(0xFFE9E3D3);
    for (final f in const [.18, .5, .82]) {
      canvas.drawCircle(Offset(margin / 2, size.height * f), 7, hole);
    }
  }

  @override
  bool shouldRepaint(_NotebookPainter old) =>
      old.paper != paper || old.dark != dark;
}

/// A Notebook card's own color, as if colored in with a marker: a wash in
/// the shape of the hand-drawn outline, a little off it, multiplied onto
/// the page so the ruled lines show through, with the streaks a marker
/// leaves. Seeded by the box's size, so it keeps its shape.
class SketchFillPainter extends CustomPainter {
  const SketchFillPainter({required this.color, required this.paperIsLight});

  /// How strongly the marker covers the page.
  static const strength = .62;

  final Color color;
  final bool paperIsLight;

  static final _cache = <Size, ({Path shape, Path streaks})>{};

  static ({Path shape, Path streaks}) _geometry(Size size) {
    final hit = _cache.remove(size);
    if (hit != null) return _cache[size] = hit;
    final random = math.Random((size.width * 23 + size.height * 41).round());
    double jitter(double by) => (random.nextDouble() * 2 - 1) * by;
    const inset = 4.0;
    final corners = [
      Offset(inset + jitter(2), inset + jitter(2)),
      Offset(size.width - inset + jitter(2), inset + jitter(2)),
      Offset(size.width - inset + jitter(2), size.height - inset + jitter(2)),
      Offset(inset + jitter(2), size.height - inset + jitter(2)),
    ];
    final shape = Path()..moveTo(corners[0].dx, corners[0].dy);
    for (var i = 0; i < 4; i++) {
      final a = corners[i], b = corners[(i + 1) % 4];
      final dist = (b - a).distance;
      final along = dist > 0 ? (b - a) / dist : const Offset(1, 0);
      final normal = Offset(-along.dy, along.dx);
      final bow = (a + b) / 2 + normal * jitter(dist * .008 + 1.5);
      shape.quadraticBezierTo(bow.dx, bow.dy, b.dx, b.dy);
    }
    shape.close();
    final streaks = Path();
    final reach = size.width + size.height;
    for (var x = -size.height; x < reach; x += 11 + jitter(3)) {
      streaks
        ..moveTo(x, size.height + 4)
        ..lineTo(x + size.height * .9 + jitter(6), -4);
    }
    if (_cache.length >= 128) _cache.remove(_cache.keys.first);
    return _cache[size] = (shape: shape, streaks: streaks);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final (:shape, :streaks) = _geometry(size);
    // On a light page the marker darkens it, as ink on paper does.
    final blend = paperIsLight ? BlendMode.multiply : BlendMode.srcOver;
    canvas.drawPath(
      shape,
      Paint()
        ..color = color.withValues(alpha: strength * color.a)
        ..blendMode = blend,
    );
    // The streaks: overlapping diagonal strokes, a little darker.
    canvas.save();
    canvas.clipPath(shape);
    canvas.drawPath(
      streaks,
      Paint()
        ..color = color.withValues(alpha: .16 * color.a)
        ..blendMode = blend
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(SketchFillPainter old) =>
      old.color != color || old.paperIsLight != paperIsLight;
}

/// One stroke of a hand-drawn box: from [start] to [end], bowed towards
/// [bow].
typedef _InkStroke = ({Offset start, Offset bow, Offset end});

/// A box drawn by hand in ink: each side a slightly bowed stroke, drawn
/// twice and running a little past its corners, as a pen would. The wobble
/// is seeded by the box's size, so a card keeps its outline frame to frame.
class SketchBoxPainter extends CustomPainter {
  const SketchBoxPainter({required this.color, this.width = 1.4});

  /// How far inside the box the ink runs.
  static const inset = 2.0;

  final Color color;
  final double width;

  static final _cache =
      <Size, ({Path inside, Path firstPass, Path secondPass})>{};

  static ({Path inside, Path firstPass, Path secondPass}) _geometry(Size size) {
    final hit = _cache.remove(size);
    if (hit != null) return _cache[size] = hit;
    final strokes = _strokes(size);
    final insidePath = size.width <= inset * 2 || size.height <= inset * 2
        ? Path()
        : () {
            final [top, right, bottom, left, ...] = strokes;
            return Path()
              ..moveTo(left.end.dx, top.start.dy)
              ..quadraticBezierTo(
                top.bow.dx,
                top.bow.dy,
                right.start.dx,
                top.end.dy,
              )
              ..quadraticBezierTo(
                right.bow.dx,
                right.bow.dy,
                right.end.dx,
                bottom.start.dy,
              )
              ..quadraticBezierTo(
                bottom.bow.dx,
                bottom.bow.dy,
                left.start.dx,
                bottom.end.dy,
              )
              ..quadraticBezierTo(
                left.bow.dx,
                left.bow.dy,
                left.end.dx,
                top.start.dy,
              )
              ..close();
          }();
    final firstPass = Path();
    final secondPass = Path();
    for (final (i, s) in strokes.indexed) {
      (i < 4 ? firstPass : secondPass)
        ..moveTo(s.start.dx, s.start.dy)
        ..quadraticBezierTo(s.bow.dx, s.bow.dy, s.end.dx, s.end.dy);
    }
    if (_cache.length >= 128) _cache.remove(_cache.keys.first);
    return _cache[size] = (
      inside: insidePath,
      firstPass: firstPass,
      secondPass: secondPass,
    );
  }

  /// The strokes around a box of [size]: its top, right, bottom and left,
  /// then the same sides again for the thinner second pass.
  static List<_InkStroke> _strokes(Size size) {
    final random = math.Random((size.width * 31 + size.height * 17).round());
    double jitter(double by) => (random.nextDouble() * 2 - 1) * by;
    final corners = [
      Offset(inset, inset),
      Offset(size.width - inset, inset),
      Offset(size.width - inset, size.height - inset),
      Offset(inset, size.height - inset),
    ];
    final strokes = <_InkStroke>[];
    for (var pass = 0; pass < 2; pass++) {
      for (var i = 0; i < 4; i++) {
        final a = corners[i], b = corners[(i + 1) % 4];
        final dist = (b - a).distance;
        final along = dist > 0 ? (b - a) / dist : const Offset(1, 0);
        final normal = Offset(-along.dy, along.dx);
        // Past the corner at both ends, by a little each time.
        final start = a - along * (1.5 + jitter(1.5)) + normal * jitter(.8);
        final end = b + along * (1.5 + jitter(1.5)) + normal * jitter(.8);
        final bow = (a + b) / 2 + normal * jitter(dist * .006 + 1);
        strokes.add((start: start, bow: bow, end: end));
      }
    }
    return strokes;
  }

  /// The area inside the ink of a box of [size], up to the middle of the
  /// first pass, the thicker one.
  static Path inside(Size size) => _geometry(size).inside;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final (:inside, :firstPass, :secondPass) = _geometry(size);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(firstPass, pen..strokeWidth = width);
    canvas.drawPath(secondPass, pen..strokeWidth = width * .55);
  }

  @override
  bool shouldRepaint(SketchBoxPainter old) =>
      old.color != color || old.width != width;
}

/// Clips to the inside of the outline a [SketchBoxPainter] draws around a
/// box of the same size, so what fills a card ends under the ink.
class SketchBoxClipper extends CustomClipper<Path> {
  const SketchBoxClipper();

  @override
  Path getClip(Size size) => SketchBoxPainter.inside(size);

  @override
  bool shouldReclip(SketchBoxClipper oldClipper) => false;
}
