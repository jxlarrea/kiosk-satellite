import 'dart:math' as math;
import 'dart:ui';

import '../../managers/native_dashboards/dashboard_model.dart';
import 'dashboard_theme.dart';

/// Where one card sits, in its view's coordinates.
class CardPlacement {
  const CardPlacement(this.card, this.rect);
  final DashboardCard card;
  final Rect rect;
}

/// A laid out view: every card's rectangle and the height they need.
class ViewLayout {
  const ViewLayout(this.cards, this.sections, this.height, this.columns);
  final List<CardPlacement> cards;
  final List<Rect> sections;
  final double height;
  final int columns;
}

/// Lays out [view] at [width]: as many section columns as fit, up to the
/// view's maximum, and each section in order going to the top of the
/// shortest column (the leftmost of equals), so a short section flows
/// right under another rather than under the tallest of a row. A section
/// spanning columns goes where the shortest run of them is. Each section's
/// cards pack left to right on a 12 column grid, a new line when one does
/// not fit. Heading rows are shorter than card rows.
ViewLayout layoutView(DashboardView view, double width, DashboardMetrics m) {
  final inner = width - 2 * m.padding;
  final fit = ((inner + m.columnGap) / (m.minSectionWidth + m.columnGap))
      .floor();
  final columns = math.max(1, math.min(fit, view.maxColumns));
  final colWidth = (inner - (columns - 1) * m.columnGap) / columns;
  final heights = List<double>.filled(columns, 0);
  final cards = <CardPlacement>[];
  final sections = <Rect>[];

  for (final section in view.sections) {
    if (section.cards.isEmpty) continue;
    final span = math.min(section.columnSpan, columns);
    // The shortest column, or for a wide section the shortest run.
    var target = 0;
    var best = double.infinity;
    for (var c = 0; c + span <= columns; c++) {
      final top = heights.sublist(c, c + span).reduce(math.max);
      if (top < best - 0.5) {
        best = top;
        target = c;
      }
    }
    final sectionWidth = span * colWidth + (span - 1) * m.columnGap;
    final origin = Offset(
      m.padding + target * (colWidth + m.columnGap),
      best + (best > 0 ? m.sectionGap : 0),
    );
    final packed = _packSection(section, sectionWidth, m);
    for (final p in packed.cards) {
      cards.add(CardPlacement(p.card, p.rect.shift(origin)));
    }
    sections.add(
      Rect.fromLTWH(origin.dx, origin.dy, sectionWidth, packed.height),
    );
    for (var c = target; c < target + span; c++) {
      heights[c] = origin.dy + packed.height;
    }
  }
  return ViewLayout(
    cards,
    sections,
    heights.fold(0.0, math.max) + m.padding,
    columns,
  );
}

/// The cards of [section] at [sectionWidth], from its top left corner, and
/// the height they take.
({List<CardPlacement> cards, double height}) _packSection(
  DashboardSection section,
  double sectionWidth,
  DashboardMetrics m,
) {
  final cell = (sectionWidth - 11 * m.gap) / 12;
  // Rows: each track's height, heading rows shorter.
  final tracks = <double>[];
  var row = 0, col = 0, lineRows = 0;
  final placed = <(DashboardCard, int, int, int, int)>[];
  for (final card in section.cards) {
    final heading = card.type == 'heading';
    final g = card.grid;
    final w = heading ? 12 : math.min(g.columns, 12);
    final h = heading ? 1 : g.rows;
    if (col + w > 12) {
      row += lineRows;
      col = 0;
      lineRows = 0;
    }
    placed.add((card, row, col, w, h));
    for (var r = row; r < row + h; r++) {
      while (tracks.length <= r) {
        tracks.add(m.rowHeight);
      }
      if (heading) tracks[r] = m.headingHeight;
    }
    col += w;
    lineRows = math.max(lineRows, h);
    if (col >= 12) {
      row += lineRows;
      col = 0;
      lineRows = 0;
    }
  }
  final trackTop = <double>[];
  var acc = 0.0;
  for (final t in tracks) {
    trackTop.add(acc);
    acc += t + m.gap;
  }
  final cards = [
    for (final (card, r, c, w, h) in placed)
      CardPlacement(
        card,
        Rect.fromLTRB(
          c * (cell + m.gap),
          trackTop[r],
          c * (cell + m.gap) + w * cell + (w - 1) * m.gap,
          trackTop[r + h - 1] + tracks[r + h - 1],
        ),
      ),
  ];
  return (cards: cards, height: tracks.isEmpty ? 0.0 : acc - m.gap);
}
