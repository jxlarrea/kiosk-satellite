import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart' show measuredCardHeights;
import 'dashboard_theme.dart';
import 'settings_schema.dart';
import 'template_cards.dart' show reportCardHeight;

/// One button of a Navigation card: its icon, its name, where it goes (a
/// view path of the dashboard or a `ks://` link, as a `navigate` action's
/// `navigation_path`), its icon's color, null for the theme's, and the
/// entities its badge counts.
typedef NavigationButton = ({
  String icon,
  String name,
  String path,
  String? color,
  List<String> badge,
});

/// The buttons of a Navigation card [card] on [dashboard]: its own
/// `buttons`, or a button for each view of the dashboard. A button for a
/// view its conditions hide is left out.
List<NavigationButton> navigationButtons(
  DashboardCard card,
  NativeDashboard? dashboard,
  bool Function(Object? visibility) shows,
) {
  final views = dashboard?.views ?? const <DashboardView>[];
  bool hidden(String path) =>
      views.any((v) => v.path == path && !shows(v.raw['visibility']));
  final own = card.config['buttons'];
  if (own is List && own.isNotEmpty) {
    return [
      for (final b in own)
        if (b is Map && !hidden('${b['navigation_path'] ?? ''}'))
          (
            icon: '${b['icon'] ?? 'mdi:circle-outline'}',
            name: '${b['name'] ?? ''}',
            path: '${b['navigation_path'] ?? ''}',
            color: textOf(b['icon_color']),
            badge: badgeEntities(b['badge_entities']),
          ),
    ];
  }
  return [
    for (final v in views)
      if (shows(v.raw['visibility']))
        (
          icon: v.icon ?? 'mdi:view-dashboard-outline',
          name: v.title,
          path: v.path,
          color: null,
          badge: const [],
        ),
  ];
}

/// The height of a Navigation card sized to its buttons at [width]:
/// stacked down a rail when [vertical] (a left or right dock), or a bar
/// across a section otherwise.
double navigationCardHeight(
  DashboardCard card,
  double width,
  DashboardMetrics m, {
  NativeDashboard? dashboard,
  bool Function(Object? visibility)? shows,
  bool vertical = false,
}) {
  final measured = measuredCardHeights.of(card, width);
  if (measured != null) return measured;
  final pad = m.gap * .75;
  final names = card.config['show_name'] != false;
  final iconSize = switch (card.config['icon_size']) {
    final num n when n > 0 => n.toDouble().clamp(12.0, 64.0),
    _ => m.rowHeight < 56 ? 22.0 : 24.0,
  };
  final line = (m.state - 1) * 1.2;
  if (!vertical) {
    final content = 8 + iconSize + (names ? 3 + line : 0);
    return math.max(m.rowHeight, 2 * pad + content);
  }
  final buttons = navigationButtons(
    card,
    dashboard,
    (v) => shows == null || shows(v),
  );
  final each = names ? (m.rowHeight < 56 ? 56.0 : 64.0) : 48.0;
  if (buttons.isEmpty) return 2 * pad + each;
  var total = 2 * pad + (buttons.length - 1) * (pad / 2);
  for (final b in buttons) {
    final named = names && b.name.isNotEmpty;
    final button = 8 + iconSize + (named ? 3 + line : 0);
    total += math.max(each, button);
  }
  return total;
}

/// Buttons for the views of the dashboard it is on, or for its own
/// `buttons`, made for docks: down a rail when it is taller than wide,
/// along a bar when it is wider. The view on screen is lit. A Kiosk
/// Satellite card, not one of Home Assistant's.
class NavigationCard extends StatelessWidget {
  const NavigationCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, m = scope.metrics;
    final names = card.config['show_name'] != false;
    final viewPath = scope.viewPath;
    final width = MediaQuery.sizeOf(context).width;
    return CardShell(
      scope: scope,
      clip: false,
      child: ListenableBuilder(
        listenable: viewPath ?? const AlwaysStoppedAnimation(0),
        builder: (context, _) {
          final inputs = scope.manager.visibilityInputs(width);
          final buttons = navigationButtons(
            card,
            scope.dashboard,
            (v) => visibilityMet(v, inputs),
          );
          final current = viewPath?.value ?? scope.dashboard?.views.first.path;
          return LayoutBuilder(
            builder: (context, box) {
              final vertical =
                  scope.verticalDock ?? (box.maxHeight > box.maxWidth);
              final pad = m.gap * .75;
              // The name keeps its size and wraps to a second line, as
              // the icon keeps its size. In a bar too short for the icon
              // and a line, as along a phone's bottom edge, the padding
              // goes and the icon gives up the few pixels the line needs.
              // Shorter still, the icon shows alone.
              final fontSize = m.state - 1;
              // Its own Icon size, else the screen's usual.
              final iconSize = switch (card.config['icon_size']) {
                final num n when n > 0 => n.toDouble().clamp(12.0, 64.0),
                _ => m.rowHeight < 56 ? 22.0 : 24.0,
              };
              const lineHeight = 1.2;
              final line = fontSize * lineHeight;
              Widget button(NavigationButton b, {double? room}) {
                final on = b.path == current;
                final color = on ? t.text : t.muted;
                final own = settingColor(b.color);
                // Notebook marks the view on screen as it marks what is
                // on: a highlighter stroke, not a tinted pill.
                final marked = on && t.sketch;
                final tight = room != null && room - 8 - iconSize - 3 < line;
                final gap = tight ? 1.0 : 3.0;
                final glyph = tight
                    ? (room - line - gap - .5).clamp(16.0, iconSize)
                    : iconSize;
                final lines = room == null
                    ? 2
                    : ((room - (tight ? 0 : 8) - glyph - gap) / line)
                          .floor()
                          .clamp(0, 2);
                final named = names && b.name.isNotEmpty && lines > 0;
                // The stroke goes over the name, as a pen marks a word,
                // or over the icon when names are off.
                Widget mark(Widget child, bool on) => on
                    ? CustomPaint(
                        painter: HighlighterPainter(
                          color: t.dark
                              ? const Color(0x66E8C547)
                              : const Color(0x8CFFE15A),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          child: child,
                        ),
                      )
                    : child;
                // Linen lifts the view on screen as a chip, its icon in the
                // color of the lettering.
                final button = LiftedControl(
                  theme: t,
                  on: on && t.linen,
                  corners: BorderRadius.circular(16),
                  child: Material(
                    // A shadow would show through while the color fades in.
                    animationDuration: t.linen
                        ? Duration.zero
                        : kThemeChangeDuration,
                    color: on && t.linen
                        ? t.box
                        : on && !t.sketch
                        ? t.primary.withValues(alpha: t.dark ? .22 : .14)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: b.path.isEmpty
                          ? null
                          : scope.tapped(
                              () => scope.run({
                                'action': 'navigate',
                                'navigation_path': b.path,
                              }),
                            ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: tight ? 0 : 4,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            mark(
                              NavigationBadge(
                                scope: scope,
                                entities: b.badge,
                                size: glyph,
                                child: MdiIcon(
                                  name: b.icon,
                                  size: glyph,
                                  color:
                                      own ??
                                      (on
                                          ? (t.linen ? t.text : t.primary)
                                          : t.linen
                                          ? t.inactive ?? color
                                          : color),
                                  fallback: Icons.circle_outlined,
                                ),
                              ),
                              marked && !named,
                            ),
                            if (named) ...[
                              SizedBox(height: gap),
                              mark(
                                _Name(
                                  text: b.name,
                                  lines: lines,
                                  style: TextStyle(
                                    fontSize: fontSize,
                                    height: lineHeight,
                                    fontWeight: on
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: color,
                                  ),
                                ),
                                marked,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                );
                return button;
              }

              if (vertical) {
                final each = names ? (m.rowHeight < 56 ? 56.0 : 64.0) : 48.0;
                final items = [
                  // A name on two lines makes its button taller.
                  for (final (i, b) in buttons.indexed)
                    Padding(
                      padding: EdgeInsets.only(
                        bottom: i < buttons.length - 1 ? pad / 2 : 0,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: each),
                        child: button(b),
                      ),
                    ),
                ];
                if (card.autoHeight) {
                  return reportCardHeight(
                    card,
                    Padding(
                      padding: EdgeInsets.all(pad),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: items,
                      ),
                    ),
                  );
                }
                return ListView(padding: EdgeInsets.all(pad), children: items);
              }
              return Padding(
                padding: EdgeInsets.all(pad),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (final b in buttons)
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 120),
                          child: SizedBox(
                            height: double.infinity,
                            width: double.infinity,
                            child: button(
                              b,
                              room: (box.maxHeight - pad * 2).clamp(
                                0,
                                double.infinity,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// A Navigation button's icon with a badge at its corner that says how
/// many of [entities] are on, such as the lights of a home, and nothing
/// while none is. One entity with a number, such as the count of a to-do
/// list, shows the number itself.
class NavigationBadge extends StatelessWidget {
  const NavigationBadge({
    super.key,
    required this.scope,
    required this.entities,
    required this.size,
    required this.child,
  });

  final CardScope scope;
  final List<String> entities;

  /// The icon's size.
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (entities.isEmpty) return child;
    final store = scope.manager.entities, t = scope.theme;
    return ListenableBuilder(
      listenable: Listenable.merge([
        for (final id in entities) store.watch(id),
      ]),
      child: child,
      builder: (context, child) {
        final states = [for (final id in entities) store[id]];
        final number = states.length == 1
            ? double.tryParse(states.first?.state ?? '')
            : null;
        final on = [
          for (final s in states)
            if (entityIsActive(s)) s,
        ];
        final count = number?.round() ?? on.length;
        if (count <= 0) return child!;
        final color = t.domainColor(on.firstOrNull ?? states.first);
        final fill = t.sketch || t.glass ? t.text : color;
        final d = (size * .68).clamp(14.0, 22.0);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            child!,
            Positioned(
              left: size * .62,
              top: -d * .36,
              child: Container(
                height: d,
                constraints: BoxConstraints(minWidth: d),
                padding: EdgeInsets.symmetric(horizontal: d * .22),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(d / 2),
                ),
                child: Text(
                  count > 99 ? '99+' : '$count',
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: d * .62,
                    height: 1,
                    fontWeight: FontWeight.w700,
                    color: fill.computeLuminance() > .4
                        ? const Color(0xFF1F1F1F)
                        : const Color(0xFFFFFFFF),
                    shadows: const [],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A button's name, wrapped between its words onto up to [lines] lines at
/// full size. A word wider than the button would break in the middle, so
/// a name with one smaller instead, the name alone and only that much.
class _Name extends StatelessWidget {
  const _Name({required this.text, required this.lines, required this.style});

  final String text;
  final int lines;
  final TextStyle style;

  static final _whitespace = RegExp(r'\s+');
  static final _wordWidthCache = <Object, double>{};

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: style,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final scaler = MediaQuery.textScalerOf(context);
        final merged = DefaultTextStyle.of(context).style.merge(style);
        final dir = Directionality.of(context);
        final key = (
          text,
          merged.fontFamily,
          merged.fontSize,
          merged.fontWeight,
          scaler,
          dir,
        );
        var widest = _wordWidthCache[key];
        if (widest == null) {
          widest = text.split(_whitespace).fold<double>(0, (w, word) {
            final p = TextPainter(
              text: TextSpan(text: word, style: merged),
              textDirection: dir,
              textScaler: scaler,
              maxLines: 1,
            )..layout();
            final width = p.width;
            p.dispose();
            return width > w ? width : w;
          });
          if (_wordWidthCache.length >= 128) _wordWidthCache.clear();
          _wordWidthCache[key] = widest;
        }
        if (!box.hasBoundedWidth || widest <= box.maxWidth) return label;
        return SizedBox(
          width: box.maxWidth,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(width: widest, child: label),
          ),
        );
      },
    );
  }
}

/// A stroke of highlighter across a word or an icon, as a pen marks
/// a word on a notebook page: a band with slanted, slightly ragged ends.
/// The wobble is seeded by the box's size, so it keeps its shape.
class HighlighterPainter extends CustomPainter {
  const HighlighterPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final seed = (size.width * 13 + size.height * 7).round();
    double wobble(int i, double by) =>
        (((seed * (i + 3) * 2654435761) % 1000) / 1000 * 2 - 1) * by;
    final w = size.width, h = size.height;
    final top = h * .18, bottom = h * .96;
    final left = 0.0, right = w;
    final slant = h * .10;
    final path = Path()
      ..moveTo(left + slant + wobble(0, 2), top + wobble(1, 1.5))
      ..quadraticBezierTo(
        w / 2,
        top - h * .03 + wobble(2, 1.5),
        right + wobble(3, 2),
        top + wobble(4, 1.5),
      )
      ..lineTo(right - slant + wobble(5, 2), bottom + wobble(6, 1.5))
      ..quadraticBezierTo(
        w / 2,
        bottom + h * .03 + wobble(7, 1.5),
        left + wobble(8, 2),
        bottom + wobble(9, 1.5),
      )
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(HighlighterPainter old) => old.color != color;
}
