import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/plugin_cards.dart';
import 'alarm_card.dart';
import 'calendar_card.dart';
import 'todo_card.dart';
import 'profile_switcher_card.dart';
import 'camera_card.dart';
import 'clock_card.dart';
import 'cover_card.dart';
import 'vacuum_card.dart';
import 'fan_card.dart';
import 'energy_flow_card.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'extra_cards.dart';
import 'light_card.dart';
import 'media_card.dart';
import 'graph_cards.dart';
import 'holder_cards.dart';
import 'navigation_card.dart';
import 'separator_card.dart';
import 'template_cards.dart';
import 'timers_card.dart';

/// Where one card sits, in its view's coordinates, and the section it is
/// in: the view's header or footer or one of its sections. Null for a
/// card that is in none, as a popup's.
class CardPlacement {
  const CardPlacement(
    this.card,
    this.rect, {
    this.section,
    DashboardCard? drawn,
  }) : drawn = drawn ?? card;
  final DashboardCard card;

  /// [card] as it is drawn: a heading and a Swipe card linked by the page
  /// dots that stand in the heading ([linkPageDots]), else [card] itself.
  final DashboardCard drawn;
  final Rect rect;
  final DashboardSection? section;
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

/// The narrowest a column may be when the view sets its columns, their
/// number or their widths. Narrower, the view falls back to equal columns,
/// as many as fit. A view left at Home Assistant's default of four keeps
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
      if (c.showsWith(shows)) c,
  ];
  // The view's own margins, or the usual room at its edges.
  final left = m.edge(view, 'left');
  final inner = width - left - m.edge(view, 'right');
  final shares = view.columnWidths;
  final byHand =
      view.raw['column_widths'] is List ||
      view.sections.any((s) => s.column != null);
  final usable = inner - (shares.length - 1) * m.columnGap;
  // Equal widths and the same widths typed in lay out alike: what counts
  // is that the columns were asked for.
  final narrowest =
      view.raw['column_widths'] is List || view.raw['max_columns'] != null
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
    final packed = _packSection(
      shown(header),
      inner,
      m.forSection(header),
      shows: shows,
    );
    for (final p in packed.cards) {
      cards.add(
        CardPlacement(
          p.card,
          p.rect.shift(Offset(left, 0)),
          section: header,
          drawn: p.drawn,
        ),
      );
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
    // The section's own room between its cards, else the view's.
    final packed = _packSection(
      sectionCards,
      sectionWidth,
      m.forSection(section),
      shows: shows,
    );
    for (final p in packed.cards) {
      cards.add(
        CardPlacement(
          p.card,
          p.rect.shift(origin),
          section: section,
          drawn: p.drawn,
        ),
      );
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
    final packed = _packSection(
      shown(footer),
      inner,
      m.forSection(footer),
      shows: shows,
    );
    for (final p in packed.cards) {
      cards.add(
        CardPlacement(
          p.card,
          p.rect.shift(Offset(left, y)),
          section: footer,
          drawn: p.drawn,
        ),
      );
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
/// A card with a Text scale of its own is measured at it, and so are the
/// cards it holds. [shows] leaves out what the card holds while its
/// visibility conditions are not met, none when null.
double cardAutoHeight(
  DashboardCard card,
  double width,
  DashboardMetrics metrics, {
  NativeDashboard? dashboard,
  bool Function(Object? visibility)? shows,
  bool verticalDock = false,
}) {
  final m = metrics.forCard(card);
  return switch (card.type) {
    'vertical-stack' ||
    'horizontal-stack' ||
    'grid' => stackLayout(card, width, m, shows: shows).height,
    'separator' => separatorHeight(card, m),
    'swipe' => swipeHeight(card, width, m, shows: shows),
    'tabs' => tabsHeight(card, width, m, shows: shows),
    'button' => buttonHeight(card, m, width),
    'tile' => tileCardHeight(card, width, m),
    'template' => templateCardHeight(card, width, m),
    'navigation' => navigationCardHeight(
      card,
      width,
      m,
      dashboard: dashboard,
      shows: shows,
      vertical: verticalDock,
    ),
    'mini-graph' => miniGraphHeight(card, width, m),
    'clock-weather' => clockWeatherHeight(card, m),
    'picture-entity' || 'picture' => width / pictureAspectRatio(card),
    'cover' => coverHeight(card, m),
    'vacuum' => vacuumHeight(card, m),
    'fan' => fanCardHeight(card, width, m),
    'glance' => glanceHeight(card, width, m),
    'light' => lightCardHeight(card, m),
    'entities' => entitiesHeight(card, m),
    'clock' => clockHeight(card, m),
    'mini-media-player' => miniPlayerHeight(card, width, m),
    'timers' => timersCardHeight(card, width, m),
    'time-alarm' => alarmCardHeight(card, width, m),
    'calendar' => calendarCardHeight(card, width, m),
    'todo' => todoCardHeight(card, width, m),
    'profile-switcher' => profileSwitcherCardHeight(card, width, m),
    'energy-flow' => energyFlowCardHeight(card, width, m),
    'badges' => badgesHeight(card, width, m, shows: shows),
    'markdown' => markdownCardHeight(card, width, m),
    // A plugin's card sized to its content: what its template measured
    // once drawn, and two rows until then.
    final type when isPluginCardType(type) =>
      measuredCardHeights.of(card, width) ?? 2 * m.rowHeight + m.cardGap,
    _ => m.rowHeight,
  };
}

/// A card's height at [width] as it stands in a stack: its content's, a
/// heading's row, or the rows it sets.
double stackedHeight(
  DashboardCard card,
  double width,
  DashboardMetrics m, {
  bool Function(Object? visibility)? shows,
}) {
  if (card.type == 'heading') {
    return card.config['heading_style'] == 'subtitle'
        ? m.headingHeight * .8
        : m.headingHeight;
  }
  if (card.autoHeight) return cardAutoHeight(card, width, m, shows: shows);
  final rows = card.grid.rows;
  return rows * m.rowHeight + (rows - 1) * m.cardGap;
}

/// Where the cards of [stack] stand at [width], from its top left corner,
/// and its height. A vertical stack puts them one under the other, a
/// horizontal one side by side in equal widths, as tall as the tallest.
/// A grid puts them in rows of its columns, each of the same width and
/// each row as tall as its tallest card, or as tall as a column is wide
/// when its cells are square, as Home Assistant's grid card. Drawn as one card, a stack's cards meet with
/// no gap. [shows] leaves out the cards whose visibility conditions are
/// not met, none when null, and the cards after one close up.
({List<(DashboardCard, Rect)> cards, double height}) stackLayout(
  DashboardCard stack,
  double width,
  DashboardMetrics m, {
  bool Function(Object? visibility)? shows,
}) {
  final cards = [
    for (final c in stack.stackCards)
      if (c.showsWith(shows)) c,
  ];
  if (cards.isEmpty) return (cards: const [], height: m.rowHeight);
  final gap = stack.framed ? 0.0 : m.cardGap;
  final out = <(DashboardCard, Rect)>[];
  if (stack.type == 'grid') {
    final columns = stack.gridColumns;
    final w = (width - gap * (columns - 1)) / columns;
    var y = 0.0;
    for (var from = 0; from < cards.length; from += columns) {
      final row = cards.skip(from).take(columns).toList();
      final tall = stack.gridSquare
          ? w
          : row
                .map((c) => stackedHeight(c, w, m, shows: shows))
                .reduce(math.max);
      for (final (i, c) in row.indexed) {
        out.add((c, Rect.fromLTWH(i * (w + gap), y, w, tall)));
      }
      y += tall + gap;
    }
    return (cards: out, height: y - gap);
  }
  if (stack.type == 'horizontal-stack') {
    final w = (width - gap * (cards.length - 1)) / cards.length;
    final tall = cards
        .map((c) => stackedHeight(c, w, m, shows: shows))
        .reduce(math.max);
    for (final (i, c) in cards.indexed) {
      out.add((c, Rect.fromLTWH(i * (w + gap), 0, w, tall)));
    }
    return (cards: out, height: tall);
  }
  var y = 0.0;
  for (final c in cards) {
    final h = stackedHeight(c, width, m, shows: shows);
    out.add((c, Rect.fromLTWH(0, y, width, h)));
    y += h + gap;
  }
  return (cards: out, height: y - gap);
}

/// The heights cards whose content only shows once drawn measured
/// themselves at, by their settings and width: a Markdown card's text
/// comes from Home Assistant, so no rule can tell how tall it is before.
/// A card reports its height after it lays out, and the views listening
/// lay out again only when a height really changed.
class MeasuredHeights extends ChangeNotifier {
  final _heights = <(int, int, int), double>{};
  bool _scheduled = false;

  /// [card]'s measured height at [width], or null before it reported one.
  /// A card that can show less than its settings name, such as a Badges
  /// card with a hidden badge, has a height for each [part] it shows.
  double? of(DashboardCard card, double width, {int part = 0}) =>
      _heights[(measureKey(card), part, width.round())];

  void report(DashboardCard card, double width, double height, {int part = 0}) {
    final key = (measureKey(card), part, width.round());
    final old = _heights[key];
    if (old != null && (old - height).abs() < 1) return;
    _heights.remove(key);
    _heights[key] = height;
    // The oldest go once there are many, as after editing a card's text.
    while (_heights.length > 300) {
      _heights.remove(_heights.keys.first);
    }
    if (_scheduled) return;
    _scheduled = true;
    // Reported while a frame lays out: the views lay out again after it.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_scheduled) return;
      _scheduled = false;
      notifyListeners();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Delivers any height reported during an offscreen layout right away,
  /// without waiting for the screen's next frame.
  bool flushPending() {
    if (!_scheduled) return false;
    _scheduled = false;
    notifyListeners();
    return true;
  }
}

/// The measured heights of every dashboard on the kiosk.
final measuredCardHeights = MeasuredHeights();

final _measureKeys = Expando<int>();

/// A card's settings as a key: the same card measures the same after a
/// move, and anew once its settings change.
int measureKey(DashboardCard card) =>
    _measureKeys[card.config] ??= jsonEncode(card.config).hashCode;

/// The cards of [section] at [sectionWidth], from its top left corner, and
/// the height they take.
/// Where [cards] stand on a 12 column grid [width] wide, as a section
/// lays them out, and their height: a popup's cards in its sheet.
({List<CardPlacement> cards, double height}) packCards(
  List<DashboardCard> cards,
  double width,
  DashboardMetrics m, {
  bool Function(Object? visibility)? shows,
}) => _packSection(
  [
    for (final c in cards)
      if (c.showsWith(shows)) c,
  ],
  width,
  m,
  shows: shows,
);

({List<CardPlacement> cards, double height}) _packSection(
  List<DashboardCard> sectionCards,
  double sectionWidth,
  DashboardMetrics m, {
  bool Function(Object? visibility)? shows,
}) {
  final cell = (sectionWidth - 11 * m.cardGap) / 12;
  // Rows: each track's height, heading rows shorter, and a row of cards
  // sized to their content as tall as the tallest of them.
  final tracks = <double>[];
  final autoTall = <int, double>{};
  final fixed = <int>{};
  final headings = <int>{};
  final titles = <int>{};
  var row = 0, col = 0, lineRows = 0;
  final placed = <(DashboardCard, DashboardCard, int, int, int, int)>[];
  final linked = linkPageDots(sectionCards);
  for (final (i, card) in sectionCards.indexed) {
    // A popup shows over the dashboard when opened, not in its section:
    // only the editor, which shows every card ([shows] null), places it.
    if (card.isPopup && shows != null) continue;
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
    placed.add((card, linked[i], row, col, w, h));
    for (var r = row; r < row + h; r++) {
      while (tracks.length <= r) {
        tracks.add(m.rowHeight);
      }
      if (heading) {
        headings.add(r);
        if (card.config['heading_style'] != 'subtitle') titles.add(r);
      } else if (auto) {
        final width = w * cell + (w - 1) * m.cardGap;
        autoTall[r] = math.max(
          autoTall[r] ?? 0,
          cardAutoHeight(linked[i], width, m, shows: shows),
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
    acc += t + m.cardGap;
  }
  final cards = [
    for (final (card, drawn, r, c, w, h) in placed)
      CardPlacement(
        card,
        Rect.fromLTRB(
          c * (cell + m.cardGap),
          trackTop[r],
          c * (cell + m.cardGap) + w * cell + (w - 1) * m.cardGap,
          trackTop[r + h - 1] + tracks[r + h - 1],
        ),
        drawn: drawn,
      ),
  ];
  return (cards: cards, height: tracks.isEmpty ? 0.0 : acc - m.cardGap);
}

/// Where one dock stands: its place in the dashboard's docks, the edge it
/// is drawn on (a phone moves left and right docks to the bottom), its
/// band, where each of its cards goes by its place in the dock, and in
/// edit mode the room left at its end for its own buttons.
class DockPlacement {
  const DockPlacement({
    required this.index,
    required this.dock,
    required this.edge,
    required this.rect,
    required this.inner,
    required this.cards,
    this.end,
    this.more,
  });

  final int index;
  final DashboardDock dock;
  final String edge;
  final Rect rect;

  /// The room its cards stand in: [rect] less the dock's margins.
  final Rect inner;
  final List<({int card, Rect rect})> cards;
  final Rect? end;

  /// On the last dock when others do not fit: the More button's place.
  final Rect? more;

  bool get vertical => edge == 'left' || edge == 'right';

  /// The room the dock keeps between its cards and its edge on [side]
  /// (`top`, `left`, `bottom` or `right`), its own or the usual one.
  double margin(String side) => switch (side) {
    'top' => inner.top - rect.top,
    'left' => inner.left - rect.left,
    'bottom' => rect.bottom - inner.bottom,
    _ => rect.right - inner.right,
  };

  /// This placement moved by [by].
  DockPlacement shifted(Offset by) => DockPlacement(
    index: index,
    dock: dock,
    edge: edge,
    rect: rect.shift(by),
    inner: inner.shift(by),
    cards: [for (final c in cards) (card: c.card, rect: c.rect.shift(by))],
    end: end?.shift(by),
    more: more?.shift(by),
  );
}

/// The docks laid out on a screen of [size], and the room left for the
/// view.
class DocksLayout {
  const DocksLayout(this.docks, this.free, {this.folded = const []});
  final List<DockPlacement> docks;
  final Rect free;

  /// The docks that pass the 40% cap, by their place in the dashboard's
  /// docks, folded into the More button on the last dock.
  final List<int> folded;

  /// These docks under a view drawn [extra] taller than the screen, as the
  /// remote admin's picture of a whole view is: the bottom docks move to
  /// its foot, the side docks keep a screen's length from the top.
  DocksLayout taller(double extra) => extra <= 0
      ? this
      : DocksLayout(
          [
            for (final d in docks)
              d.edge == 'bottom' ? d.shifted(Offset(0, extra)) : d,
          ],
          Rect.fromLTRB(free.left, free.top, free.right, free.bottom + extra),
          folded: folded,
        );
}

/// The usual size of a dock across its edge: a rail of buttons on the
/// side, a bar along the top or bottom.
double defaultDockSize(String edge, ScreenClass screen) {
  final side = edge == 'left' || edge == 'right';
  final compact = screen != ScreenClass.regular;
  return side ? (compact ? 80 : 100) : (compact ? 66 : 80);
}

/// The usual room between a dock's cards, and between them and the
/// screen's edges. A dock sets its own with its `margins` and `spacing`.
double dockPadding(DashboardMetrics m) => m.gap * 1.5;

/// The room the dock at [index] of [docks] keeps on each side and between
/// its cards on a screen of [size], as its settings show them: its own, or
/// the usual ones where it stands. A dock that does not fit on the screen
/// is taken to stand alone on its edge.
({double Function(String side) margin, double cardGap}) dockRooms(
  List<DashboardDock> docks,
  int index,
  Size size,
  ScreenClass screen,
  DashboardMetrics m,
) {
  final p = dockPadding(m);
  final dock = docks[index];
  final placed = layoutDocks(
    docks,
    size,
    screen,
    m,
  ).docks.where((d) => d.index == index).firstOrNull;
  // The side that faces the view keeps half the room.
  final facing = switch (dock.edge) {
    'left' => 'right',
    'right' => 'left',
    'top' => 'bottom',
    _ => 'top',
  };
  return (
    margin: (side) =>
        dock.margin(side) ??
        placed?.margin(side) ??
        (side == facing ? p / 2 : p),
    cardGap: dock.cardSpacing ?? p,
  );
}

/// How long each of [cards] is along a dock with [room] for them and [gap]
/// between them. A card takes its own length from its size: its content or
/// its rows down a side dock, its share of 12 columns along a top or
/// bottom one. A Navigation card with no size of its own takes the room
/// the others leave, shared with any other such card. When they do not all
/// fit, they all shrink by the same share.
List<double> dockCardLengths(
  List<DashboardCard> cards,
  double room,
  double gap, {
  required bool side,
  required DashboardMetrics m,
  double? width,
  NativeDashboard? dashboard,
  bool Function(Object? visibility)? shows,
}) {
  if (cards.isEmpty) return const [];
  final usable = math.max(0.0, room - gap * (cards.length - 1));
  bool flexible(DashboardCard c) {
    if (c.type != 'navigation') return false;
    final options = c.config['grid_options'];
    if (options is! Map) return true;
    return !side && options['columns'] == null;
  }

  double own(DashboardCard c) {
    if (!side) return usable * c.grid.columns / 12;
    if (c.type == 'heading') {
      return c.config['heading_style'] == 'subtitle'
          ? m.headingHeight * .8
          : m.headingHeight;
    }
    if (c.autoHeight) {
      return cardAutoHeight(
        c,
        width ?? defaultDockSize('left', ScreenClass.regular),
        m,
        dashboard: dashboard,
        shows: shows,
        verticalDock: true,
      );
    }
    final rows = c.grid.rows;
    return rows * m.rowHeight + (rows - 1) * m.gap;
  }

  final fixed = [for (final c in cards) flexible(c) ? 0.0 : own(c)];
  final taken = fixed.fold(0.0, (a, b) => a + b);
  final flex = cards.where(flexible).length;
  // The flexible cards share what is left, never less than a row each.
  final left = flex == 0 ? 0.0 : math.max(m.rowHeight, (usable - taken) / flex);
  final lengths = [
    for (final (i, c) in cards.indexed) flexible(c) ? left : fixed[i],
  ];
  final total = lengths.fold(0.0, (a, b) => a + b);
  if (total <= usable || total == 0) return lengths;
  final shrink = usable / total;
  return [for (final l in lengths) l * shrink];
}

/// The least of a dock's width and height its margins leave its cards.
const _dockCardLeast = 16.0;

/// Lays out [docks] in their order on a screen of [size]: each takes its
/// edge out of the room the docks before it left, so the first runs the
/// full length of its edge and the next ones fit inside it. On a phone a
/// left or right dock goes to the bottom. All docks together take at most
/// 40% of the width or the height: the first dock on an axis shrinks to
/// fit, and a later one that would pass the cap folds into a More button
/// at the end of the last dock. A dock or card [shows] hides is left out. In edit mode ([endSlot]
/// above zero) every dock keeps room at its end for its buttons, and its
/// hidden cards stay. Cards that do not fill their dock stand where its
/// `alignment` says.
DocksLayout layoutDocks(
  List<DashboardDock> docks,
  Size size,
  ScreenClass screen,
  DashboardMetrics m, {
  NativeDashboard? dashboard,
  bool Function(Object? visibility)? shows,
  double endSlot = 0,
}) {
  final editing = endSlot > 0;
  var free = Offset.zero & size;
  var across = 0.0, down = 0.0;
  // First where each dock stands, and which do not fit.
  final bands = <({int index, String edge, Rect rect})>[];
  final folded = <int>[];
  for (final (i, dock) in docks.indexed) {
    if (!editing && shows != null && !shows(dock.raw['visibility'])) continue;
    final edge = screen == ScreenClass.phone && dock.vertical
        ? 'bottom'
        : dock.edge;
    final side = edge == 'left' || edge == 'right';
    final cap = (side ? size.width : size.height) * .4;
    final used = side ? across : down;
    var thick = dock.size ?? defaultDockSize(edge, screen);
    if (used + thick > cap) {
      // The first dock on an axis always shows, at most as thick as the
      // cap. Later ones that would pass it fold into More.
      if (used > 0) {
        folded.add(i);
        continue;
      }
      thick = cap;
    }
    final Rect rect;
    switch (edge) {
      case 'left':
        rect = Rect.fromLTWH(free.left, free.top, thick, free.height);
        free = Rect.fromLTRB(rect.right, free.top, free.right, free.bottom);
      case 'right':
        rect = Rect.fromLTWH(free.right - thick, free.top, thick, free.height);
        free = Rect.fromLTRB(free.left, free.top, rect.left, free.bottom);
      case 'top':
        rect = Rect.fromLTWH(free.left, free.top, free.width, thick);
        free = Rect.fromLTRB(free.left, rect.bottom, free.right, free.bottom);
      default:
        rect = Rect.fromLTWH(free.left, free.bottom - thick, free.width, thick);
        free = Rect.fromLTRB(free.left, free.top, free.right, rect.top);
    }
    if (side) {
      across += thick;
    } else {
      down += thick;
    }
    bands.add((index: i, edge: edge, rect: rect));
  }
  // Then their cards, the last dock keeping room for More when some fold.
  final placed = <DockPlacement>[];
  for (final (k, band) in bands.indexed) {
    final dock = docks[band.index];
    final rect = band.rect;
    final side = band.edge == 'left' || band.edge == 'right';
    // A flat dock's cards fill it, with no room around or between them.
    final p = dock.flat ? 0.0 : dockPadding(m);
    // Between its cards: its own room, else the usual one.
    final gap = dock.flat ? 0.0 : dock.cardSpacing ?? p;
    // Its own margin on each side. Without one, a full room from the
    // screen's edges and half of it from the view and from the docks
    // around it.
    double pad(String side, bool atScreen) =>
        dock.flat ? 0.0 : dock.margin(side) ?? (atScreen ? p : p / 2);
    var left = pad('left', rect.left <= 0);
    var top = pad('top', rect.top <= 0);
    var right = pad('right', rect.right >= size.width);
    var bottom = pad('bottom', rect.bottom >= size.height);
    // Margins never take the whole dock: its cards keep a strip of it.
    final widest = math.max(0.0, rect.width - _dockCardLeast);
    if (left + right > widest) {
      final fit = widest / (left + right);
      left *= fit;
      right *= fit;
    }
    final tallest = math.max(0.0, rect.height - _dockCardLeast);
    if (top + bottom > tallest) {
      final fit = tallest / (top + bottom);
      top *= fit;
      bottom *= fit;
    }
    final inner = Rect.fromLTRB(
      rect.left + left,
      rect.top + top,
      rect.right - right,
      rect.bottom - bottom,
    );
    final shown = [
      for (final (c, card) in dock.cards.indexed)
        if (editing || card.showsWith(shows)) c,
    ];
    final length = side ? inner.height : inner.width;
    final end = editing ? math.min(endSlot, length) : 0.0;
    final hasMore = folded.isNotEmpty && k == bands.length - 1;
    final more = hasMore ? math.min(side ? 56.0 : 72.0, length / 3) : 0.0;
    final room =
        length -
        (editing ? end + p : 0) -
        (hasMore ? more + math.max(p, 4) : 0);
    final lengths = dockCardLengths(
      [for (final c in shown) dock.cards[c]],
      room,
      gap,
      side: side,
      m: dock.flat ? m : m.withSpacing(cards: dock.cardSpacing),
      width: inner.width,
      dashboard: dashboard,
      shows: shows,
    );
    final cards = <({int card, Rect rect})>[];
    // Cards that leave room stand at the start of the dock, in its middle
    // or at its end. The middle is that of the whole dock, so a bar that
    // runs the width of the screen centers its cards on the screen, as
    // near to it as More and the edit buttons allow.
    final taken =
        lengths.fold(0.0, (a, b) => a + b) +
        gap * math.max(0, shown.length - 1);
    final spare = math.max(0.0, room - taken);
    var from = switch (dock.alignment) {
      'center' => ((length - taken) / 2).clamp(0.0, spare),
      'end' => spare,
      _ => 0.0,
    };
    for (final (j, c) in shown.indexed) {
      final each = lengths[j];
      cards.add((
        card: c,
        rect: side
            ? Rect.fromLTWH(inner.left, inner.top + from, inner.width, each)
            : Rect.fromLTWH(inner.left + from, inner.top, each, inner.height),
      ));
      from += each + gap;
    }
    // Along the dock: its cards, then More, then in edit mode its buttons.
    final moreFrom = length - (editing ? end + p : 0) - more;
    placed.add(
      DockPlacement(
        index: band.index,
        dock: dock,
        edge: band.edge,
        rect: rect,
        inner: inner,
        cards: cards,
        more: hasMore
            ? (side
                  ? Rect.fromLTWH(
                      inner.left,
                      inner.top + moreFrom,
                      inner.width,
                      more,
                    )
                  : Rect.fromLTWH(
                      inner.left + moreFrom,
                      inner.top,
                      more,
                      inner.height,
                    ))
            : null,
        end: editing
            ? (side
                  ? Rect.fromLTWH(
                      inner.left,
                      inner.bottom - end,
                      inner.width,
                      end,
                    )
                  : Rect.fromLTWH(
                      inner.right - end,
                      inner.top,
                      end,
                      inner.height,
                    ))
            : null,
      ),
    );
  }
  return DocksLayout(placed, free, folded: folded);
}
