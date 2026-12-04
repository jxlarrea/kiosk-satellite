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

/// Lays out [view] at [width] the way Home Assistant's sections view does:
/// as many section columns as fit, up to the view's maximum, and the
/// sections in order on that grid, left to right and row by row as CSS
/// grid places them (`grid-auto-flow: row`, or `row dense` with dense
/// section placement). Each takes its column span and row span, a row is
/// as tall as its tallest section, and a section starts at its row's top.
/// Each section's cards pack left to right on a 12 column grid, a new line
/// when one does not fit. Heading rows are shorter than card rows.
ViewLayout layoutView(DashboardView view, double width, DashboardMetrics m) {
  final inner = width - 2 * m.padding;
  final fit = ((inner + m.columnGap) / (m.minSectionWidth + m.columnGap))
      .floor();
  final columns = math.max(1, math.min(fit, view.maxColumns));
  final colWidth = (inner - (columns - 1) * m.columnGap) / columns;

  // Where each section goes on the grid: its row, column and spans.
  final shown = [
    for (final section in view.sections)
      if (section.cards.isNotEmpty) section,
  ];
  final taken = <List<bool>>[];
  bool free(int row, int col, int span, int rows) {
    for (var r = row; r < row + rows; r++) {
      if (r >= taken.length) continue;
      for (var c = col; c < col + span; c++) {
        if (taken[r][c]) return false;
      }
    }
    return true;
  }

  var cursorRow = 0, cursorCol = 0;
  final cells = <(int row, int col, int span, int rows)>[];
  for (final section in shown) {
    final span = math.min(section.columnSpan, columns);
    final rows = section.rowSpan;
    var row = view.denseSections ? 0 : cursorRow;
    var col = view.denseSections ? 0 : cursorCol;
    while (true) {
      if (col + span > columns) {
        row++;
        col = 0;
        continue;
      }
      if (free(row, col, span, rows)) break;
      col++;
    }
    while (taken.length < row + rows) {
      taken.add(List<bool>.filled(columns, false));
    }
    for (var r = row; r < row + rows; r++) {
      for (var c = col; c < col + span; c++) {
        taken[r][c] = true;
      }
    }
    cells.add((row, col, span, rows));
    cursorRow = row;
    cursorCol = col + span;
  }

  // Each section's cards, laid out from its own top left corner.
  final packed = [
    for (final (i, section) in shown.indexed)
      _packSection(
        section,
        cells[i].$3 * colWidth + (cells[i].$3 - 1) * m.columnGap,
        m,
      ),
  ];

  // Row heights: the tallest one row section in each, then any taller
  // section spanning rows spreads what it lacks across its rows.
  final rowHeights = List<double>.filled(taken.length, 0);
  for (final (i, (row, _, _, rows)) in cells.indexed) {
    if (rows == 1) {
      rowHeights[row] = math.max(rowHeights[row], packed[i].height);
    }
  }
  for (final (i, (row, _, _, rows)) in cells.indexed) {
    if (rows == 1) continue;
    var spanned = (rows - 1) * m.sectionGap;
    for (var r = row; r < row + rows; r++) {
      spanned += rowHeights[r];
    }
    final lack = packed[i].height - spanned;
    if (lack > 0) {
      for (var r = row; r < row + rows; r++) {
        rowHeights[r] += lack / rows;
      }
    }
  }
  final rowTops = <double>[];
  var y = 0.0;
  for (final h in rowHeights) {
    rowTops.add(y);
    y += h + m.sectionGap;
  }

  final cards = <CardPlacement>[];
  final sections = <Rect>[];
  for (final (i, (row, col, span, _)) in cells.indexed) {
    final origin = Offset(
      m.padding + col * (colWidth + m.columnGap),
      rowTops[row],
    );
    for (final p in packed[i].cards) {
      cards.add(CardPlacement(p.card, p.rect.shift(origin)));
    }
    sections.add(
      Rect.fromLTWH(
        origin.dx,
        origin.dy,
        span * colWidth + (span - 1) * m.columnGap,
        packed[i].height,
      ),
    );
  }
  final height = rowHeights.isEmpty ? 0.0 : y - m.sectionGap;
  return ViewLayout(cards, sections, height + m.padding, columns);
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
