import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../managers/native_dashboards/dashboard_model.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'template_cards.dart' show cardColor;

/// The Separator card's settings, read once: what it draws and how.
///
/// - `separator_style`: `line` (the default), or `space` for an empty gap.
/// - `orientation`: `horizontal` across the section, or `vertical` down
///   the middle of the card, between cards side by side in a horizontal
///   stack.
/// - `name` and `icon`: a title on the line, as Bubble Card's separator.
/// - `alignment`: where the title sits, `start`, `center` or `end`.
/// - `line_style`: `solid`, `dashed` or `dotted`.
/// - `thickness`: the line, 1 to 8 pixels.
/// - `color`: the line's, the theme's divider color when not set.
/// - `spacing`: the room above and under the line, in pixels.
/// - `height`: a space's height, in pixels.
class SeparatorLook {
  SeparatorLook(Map<String, Object?> c)
    : space = c['separator_style'] == 'space',
      vertical = c['orientation'] == 'vertical',
      title = (c['name'] is String ? c['name'] as String : '').trim(),
      icon = c['icon'] is String && (c['icon'] as String).isNotEmpty
          ? c['icon'] as String
          : null,
      alignment = switch (c['alignment']) {
        'center' => 'center',
        'end' => 'end',
        _ => 'start',
      },
      lineStyle = switch (c['line_style']) {
        'dashed' => 'dashed',
        'dotted' => 'dotted',
        _ => 'solid',
      },
      thickness = c['thickness'] is num
          ? (c['thickness'] as num).toDouble().clamp(1, 8)
          : 1,
      color = c['color'] is String ? c['color'] as String : null,
      spacing = c['spacing'] is num
          ? (c['spacing'] as num).toDouble().clamp(0, 64)
          : 8,
      height = c['height'] is num
          ? (c['height'] as num).toDouble().clamp(4, 400)
          : 24;

  final bool space;
  final bool vertical;
  final String title;
  final String? icon;
  final String alignment;
  final String lineStyle;
  final double thickness;
  final String? color;
  final double spacing;
  final double height;

  bool get titled => !space && !vertical && (title.isNotEmpty || icon != null);
}

/// A Separator card's height sized to its content: a space's own height,
/// or the line, or its title, with the spacing above and under it. A
/// vertical one is a row tall, and takes the rows it is given.
double separatorHeight(DashboardCard card, DashboardMetrics m) {
  final look = SeparatorLook(card.config);
  if (look.space) return look.height;
  if (look.vertical) return m.rowHeight;
  final line = look.titled ? math.max(m.name * 1.5, 22.0) : look.thickness;
  return look.spacing * 2 + line;
}

/// A line, a titled line or an empty space that sets the cards apart: no
/// card behind it, no touch of its own.
class SeparatorCard extends StatelessWidget {
  const SeparatorCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final look = SeparatorLook(card.config);
    if (look.space) return const SizedBox.expand();
    final t = scope.theme, m = scope.metrics;
    final color =
        cardColor(t, look.color) ??
        t.muted.withValues(alpha: t.dark ? .35 : .3);
    Widget line({required bool across}) => CustomPaint(
      painter: SeparatorLinePainter(
        color: color,
        thickness: look.thickness,
        style: look.lineStyle,
        vertical: !across,
      ),
      size: across
          ? Size(double.infinity, look.thickness)
          : Size(look.thickness, double.infinity),
    );
    if (look.vertical) {
      return Center(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: look.spacing),
          child: SizedBox(
            width: look.thickness,
            height: double.infinity,
            child: line(across: false),
          ),
        ),
      );
    }
    if (!look.titled) {
      return Center(
        child: SizedBox(
          width: double.infinity,
          height: look.thickness,
          child: line(across: true),
        ),
      );
    }
    final text = t.headingColor(subtitle: true);
    final title = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (look.icon != null) ...[
          MdiIcon(
            name: look.icon!,
            size: m.name * 1.3,
            color: text,
            fallback: Icons.label_outline,
          ),
          if (look.title.isNotEmpty) const SizedBox(width: 8),
        ],
        if (look.title.isNotEmpty)
          Flexible(
            child: Text(
              look.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: m.name,
                fontWeight: FontWeight.w500,
                color: text,
              ),
            ),
          ),
      ],
    );
    Widget rule() => Expanded(
      child: SizedBox(height: look.thickness, child: line(across: true)),
    );
    const gap = SizedBox(width: 12);
    // The title takes what it needs, up to most of the width, and the
    // line the rest: as Flexible, the two would share the width evenly.
    return LayoutBuilder(
      builder: (context, box) {
        final held = ConstrainedBox(
          constraints: BoxConstraints(maxWidth: box.maxWidth * .7),
          child: title,
        );
        return Center(
          child: Row(
            children: switch (look.alignment) {
              'center' => [rule(), gap, held, gap, rule()],
              'end' => [rule(), gap, held],
              _ => [held, gap, rule()],
            },
          ),
        );
      },
    );
  }
}

/// A straight line along the length of its box, solid, dashed or dotted.
class SeparatorLinePainter extends CustomPainter {
  SeparatorLinePainter({
    required this.color,
    required this.thickness,
    required this.style,
    required this.vertical,
  });

  final Color color;
  final double thickness;
  final String style;
  final bool vertical;

  @override
  void paint(Canvas canvas, Size size) {
    final length = vertical ? size.height : size.width;
    if (length <= 0) return;
    final paint = Paint()..color = color;
    if (style == 'solid') {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(thickness / 2),
        ),
        paint,
      );
      return;
    }
    final dotted = style == 'dotted';
    final dash = dotted ? thickness : thickness * 4 + 4;
    final gap = dotted ? thickness * 2 : thickness * 2 + 4;
    for (var at = 0.0; at < length; at += dash + gap) {
      final end = math.min(at + dash, length);
      final rect = vertical
          ? Rect.fromLTWH(0, at, thickness, end - at)
          : Rect.fromLTWH(at, 0, end - at, thickness);
      if (dotted) {
        canvas.drawCircle(rect.center, thickness / 2, paint);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(thickness / 2)),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(SeparatorLinePainter old) =>
      old.color != color ||
      old.thickness != thickness ||
      old.style != style ||
      old.vertical != vertical;
}
