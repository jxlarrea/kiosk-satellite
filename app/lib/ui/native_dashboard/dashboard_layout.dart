import 'dart:math' as math;
import 'dart:ui';

import '../../managers/native_dashboards/dashboard_model.dart';
import 'camera_card.dart';
import 'cover_card.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'graph_cards.dart';

/// Where one card sits, in its view's coordinates.
class CardPlacement {
  const CardPlacement(this.card, this.rect);
  final DashboardCard card;
  final Rect rect;
}

/// A laid out view: every card's rectangle and the height they need, and
/// for each section shown its rectangle and the column it stands in, and
/// each column's left edge, width and bottom.
class ViewLayout {
  const ViewLayout(
    this.cards,
    this.sections,
    this.height,
    this.columns, {
    this.sectionColumns = const [],
    this.columnLefts = const [],
    this.columnWidths = const [],
    this.columnBottoms = const [],
    this.ownColumns = false,
    this.header,
    this.footer,
  });
  final List<CardPlacement> cards;
  final List<Rect> sections;
  final double height;
  final int columns;
  final List<int> sectionColumns;
  final List<double> columnLefts;
  final List<double> columnWidths;
  final List<double> columnBottoms;

  /// Whether the view's own columns and widths fit, as opposed to equal
  /// columns as many as fit on a narrow screen.
  final bool ownColumns;

  /// The header across the top and the footer across the bottom, when the
  /// view has them with cards.
  final Rect? header;
  final Rect? footer;

  /// The column at [x], the nearest one when [x] falls in a gap or beyond.
  int columnAt(double x) {
    var best = 0;
    var bestDistance = double.infinity;
    for (var c = 0; c < columnLefts.length; c++) {
      final left = columnLefts[c], right = left + columnWidths[c];
      final d = x < left ? left - x : (x > right ? x - right : 0.0);
      if (d < bestDistance) {
        bestDistance = d;
        best = c;
      }
    }
    return best;
  }
}

/// The narrowest a column of widths the view sets may be. Narrower, the
/// view falls back to equal columns, as many as fit. Equal columns keep
/// [DashboardMetrics.minSectionWidth].
const minOwnColumnWidth = 240.0;

/// Lays out [view] at [width] in its columns: [DashboardView.maxColumns]
/// of them in the shares [DashboardView.columnWidths] gives, when each is
/// wide enough. A section with a `column` stands in
/// it, and one without goes to the shortest column (the leftmost of
/// equals). In each column the sections stand in the view's order, each at
/// the bottom of what is above it, a section spanning columns under the
/// tallest of them. On a screen too narrow for the view's columns, equal
/// columns, as many as fit, take the sections in order, each into the
/// shortest. Each section's cards pack left to right on a 12 column grid,
/// a new line when one does not fit. Heading rows are shorter than card
/// rows.
///
/// With [keepColumns], as the editor asks, a view whose columns are set by
/// hand (widths, or sections placed in columns) keeps them however narrow,
/// so a settings panel beside it does not shuffle its sections.
ViewLayout layoutView(
  DashboardView view,
  double width,
  DashboardMetrics m, {
  bool keepColumns = false,
  double belowColumns = 0,
  bool Function(Object? visibility)? shows,
}) {
  // Sections and cards whose visibility conditions are not met take no
  // room, as in Home Assistant. Edit mode passes no [shows] and keeps them.
  bool hidden(Object? visibility) => shows != null && !shows(visibility);
  List<DashboardCard> shown(DashboardSection s) => [
    for (final c in s.cards)
      if (!hidden(c.config['visibility'])) c,
  ];
  // The view's own margins, or the usual room at its edges.
  final left = m.edge(view, 'left');
  final inner = width - left - m.edge(view, 'right');
  final shares = view.columnWidths;
  final byHand =
      view.raw['column_widths'] is List ||
      view.sections.any((s) => s.column != null);
  final usable = inner - (shares.length - 1) * m.columnGap;
  final narrowest = view.raw['column_widths'] is List
      ? minOwnColumnWidth
      : m.minSectionWidth;
  final own =
      shares.length > 1 &&
      ((keepColumns && byHand) ||
          shares.every((share) => share * usable >= narrowest - .5));
  final List<double> widths;
  if (own) {
    widths = [for (final share in shares) share * usable];
  } else {
    final fit = ((inner + m.columnGap) / (m.minSectionWidth + m.columnGap))
        .floor();
    final n = math.max(1, math.min(fit, view.maxColumns));
    widths = List.filled(n, (inner - (n - 1) * m.columnGap) / n);
  }
  final columns = widths.length;
  final lefts = <double>[];
  var x = left;
  for (final w in widths) {
    lefts.add(x);
    x += w + m.columnGap;
  }
  final cards = <CardPlacement>[];
  final sections = <Rect>[];
  final sectionColumns = <int>[];
  // The header across the full width, the columns start under it.
  Rect? headerRect;
  final header = view.header;
  if (header != null &&
      !hidden(header.raw['visibility']) &&
      shown(header).isNotEmpty) {
    final packed = _packSection(shown(header), inner, m);
    for (final p in packed.cards) {
      cards.add(CardPlacement(p.card, p.rect.shift(Offset(left, 0))));
    }
    headerRect = Rect.fromLTWH(left, 0, inner, packed.height);
  }
  final top = headerRect == null ? 0.0 : headerRect.bottom;
  final heights = List<double>.filled(columns, top);

  for (final section in view.sections) {
    if (hidden(section.raw['visibility'])) continue;
    final sectionCards = shown(section);
    if (sectionCards.isEmpty) continue;
    final span = math.min(section.columnSpan, columns);
    int target;
    double best;
    final pinned = own ? section.column : null;
    if (pinned != null) {
      target = math.min(pinned, columns - span);
      best = heights.sublist(target, target + span).reduce(math.max);
    } else {
      // The shortest column, or for a wide section the shortest run.
      target = 0;
      best = double.infinity;
      for (var c = 0; c + span <= columns; c++) {
        final top = heights.sublist(c, c + span).reduce(math.max);
        if (top < best - 0.5) {
          best = top;
          target = c;
        }
      }
    }
    final sectionWidth =
        lefts[target + span - 1] + widths[target + span - 1] - lefts[target];
    final origin = Offset(lefts[target], best + (best > 0 ? m.sectionGap : 0));
    final packed = _packSection(sectionCards, sectionWidth, m);
    for (final p in packed.cards) {
      cards.add(CardPlacement(p.card, p.rect.shift(origin)));
    }
    sections.add(
      Rect.fromLTWH(origin.dx, origin.dy, sectionWidth, packed.height),
    );
    sectionColumns.add(target);
    for (var c = target; c < target + span; c++) {
      heights[c] = origin.dy + packed.height;
    }
  }
  // The footer across the full width, under the tallest column and the
  // room the caller keeps under the columns.
  Rect? footerRect;
  final footer = view.footer;
  var bottom = heights.fold(0.0, math.max);
  if (footer != null &&
      !hidden(footer.raw['visibility']) &&
      shown(footer).isNotEmpty) {
    final y = bottom + belowColumns + (bottom > 0 ? m.sectionGap : 0);
    final packed = _packSection(shown(footer), inner, m);
    for (final p in packed.cards) {
      cards.add(CardPlacement(p.card, p.rect.shift(Offset(left, y))));
    }
    footerRect = Rect.fromLTWH(left, y, inner, packed.height);
    bottom = footerRect.bottom;
  }
  return ViewLayout(
    cards,
    sections,
    bottom + m.edge(view, 'bottom'),
    columns,
    sectionColumns: sectionColumns,
    columnLefts: lefts,
    columnWidths: widths,
    columnBottoms: heights,
    ownColumns: own,
    header: headerRect,
    footer: footerRect,
  );
}

/// The height of a card sized to its content at [width]: a Button's icon
/// and name, a Mini graph's states over a graph as tall as its `height`
/// asks at that width, and a Clock and weather card's time over its rows.
double cardAutoHeight(DashboardCard card, double width, DashboardMetrics m) =>
    switch (card.type) {
      'button' => buttonHeight(card, m),
      'mini-graph' => miniGraphHeight(card, width, m),
      'clock-weather' => clockWeatherHeight(card, m),
      'picture-entity' => width / pictureAspectRatio(card),
      'cover' => coverHeight(card, m),
      _ => m.rowHeight,
    };

/// The cards of [section] at [sectionWidth], from its top left corner, and
/// the height they take.
({List<CardPlacement> cards, double height}) _packSection(
  List<DashboardCard> sectionCards,
  double sectionWidth,
  DashboardMetrics m,
) {
  final cell = (sectionWidth - 11 * m.gap) / 12;
  // Rows: each track's height, heading rows shorter, and a row of cards
  // sized to their content as tall as the tallest of them.
  final tracks = <double>[];
  final autoTall = <int, double>{};
  final fixed = <int>{};
  final headings = <int>{};
  final titles = <int>{};
  var row = 0, col = 0, lineRows = 0;
  final placed = <(DashboardCard, int, int, int, int)>[];
  for (final card in sectionCards) {
    final heading = card.type == 'heading';
    final g = card.grid;
    final w = heading ? 12 : math.min(g.columns, 12);
    final auto = !heading && card.autoHeight;
    final h = heading || auto ? 1 : g.rows;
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
      if (heading) {
        headings.add(r);
        if (card.config['heading_style'] != 'subtitle') titles.add(r);
      } else if (auto) {
        final width = w * cell + (w - 1) * m.gap;
        autoTall[r] = math.max(
          autoTall[r] ?? 0,
          cardAutoHeight(card, width, m),
        );
      } else {
        fixed.add(r);
      }
    }
    col += w;
    lineRows = math.max(lineRows, h);
    if (col >= 12) {
      row += lineRows;
      col = 0;
      lineRows = 0;
    }
  }
  for (var r = 0; r < tracks.length; r++) {
    final auto = autoTall[r];
    if (auto != null) {
      tracks[r] = fixed.contains(r) ? math.max(auto, m.rowHeight) : auto;
    } else if (headings.contains(r) && !fixed.contains(r)) {
      // A subtitle's smaller text takes a shorter row.
      tracks[r] = titles.contains(r) ? m.headingHeight : m.headingHeight * .8;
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
