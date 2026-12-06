import 'dart:math' as math;

/// Where each slot of a camera view's grid sits: the UniFi Protect view
/// layouts, one per grid size, shared by the live camera view and the
/// layout preview in Settings > Cameras. The remote admin preview mirrors
/// the same tables.
///
/// A slot covers [column], [row] and spans [columnSpan] by [rowSpan] layout
/// units. Leading slots cover several units, every other slot is a single
/// unit placed in reading order. Cameras fill the slots largest first
/// ([priority]), so camera one always has the biggest tile and any empty
/// slots are the smallest. Portrait swaps the axes, which is an exact
/// transposition of the landscape layout.
class CameraGridLayout {
  CameraGridLayout._(this.columns, this.rows, this.tiles, this.priority);

  /// The layout of [slots] tiles, for a portrait screen when [portrait].
  factory CameraGridLayout(int slots, {bool portrait = false}) {
    final count = math.max(1, slots);
    final grid = grids[count];
    // A hand-edited config can go past the 12 the UI offers: a uniform,
    // roughly square grid keeps every tile.
    final fallback = (math.sqrt(count)).ceil();
    var columns = grid?[0] ?? fallback;
    var rows = grid?[1] ?? (count / fallback).ceil();
    final spanList = spans[count] ?? const <List<int>>[];
    var tiles = place(count, columns, rows, spanList);
    if (portrait) {
      (columns, rows) = (rows, columns);
      tiles = [for (final t in tiles) (t.$2, t.$1, t.$4, t.$3)];
    }
    int area(int slot) =>
        slot < spanList.length ? spanList[slot][0] * spanList[slot][1] : 1;
    final priority = [for (var slot = 0; slot < count; slot++) slot]
      ..sort((a, b) {
        final byArea = area(b) - area(a);
        return byArea != 0 ? byArea : a - b;
      });
    return CameraGridLayout._(columns, rows, tiles, priority);
  }

  final int columns;
  final int rows;

  /// (column, row, columnSpan, rowSpan) of each slot, in reading order.
  final List<(int, int, int, int)> tiles;

  /// The slot of the n-th camera: largest first, reading order on a tie.
  final List<int> priority;

  /// [columns, rows] in layout units per grid size.
  static const grids = <int, List<int>>{
    1: [1, 1],
    2: [2, 1],
    3: [2, 2],
    4: [2, 2],
    5: [4, 2],
    6: [3, 3],
    7: [4, 4],
    8: [3, 4],
    9: [3, 3],
    10: [4, 4],
    11: [5, 4],
    12: [6, 6],
  };

  /// [columnSpan, rowSpan] of the leading tiles that cover several units.
  static const spans = <int, List<List<int>>>{
    3: [
      [1, 2],
    ],
    5: [
      [2, 2],
    ],
    6: [
      [2, 2],
    ],
    7: [
      [2, 2],
      [2, 2],
      [2, 2],
    ],
    8: [
      [1, 2],
      [1, 2],
      [1, 1],
      [1, 1],
      [1, 2],
      [1, 2],
    ],
    10: [
      [2, 2],
      [1, 1],
      [1, 1],
      [1, 1],
      [1, 1],
      [2, 2],
    ],
    11: [
      [2, 2],
      [2, 2],
      [1, 1],
      [1, 1],
      [2, 2],
    ],
    12: [
      [3, 3],
      [3, 3],
      [3, 3],
    ],
  };

  /// Reading order placement, the rule CSS grid auto-flow applies: each
  /// tile takes the first free spot from the top left that fits its span.
  static List<(int, int, int, int)> place(
    int count,
    int columns,
    int rows,
    List<List<int>> spans,
  ) {
    final occupied = [
      for (var row = 0; row < rows; row++) List.filled(columns, false),
    ];
    final tiles = <(int, int, int, int)>[];
    for (var index = 0; index < count; index++) {
      final span = index < spans.length ? spans[index] : const [1, 1];
      search:
      for (var row = 0; row + span[1] <= rows; row++) {
        for (var col = 0; col + span[0] <= columns; col++) {
          var free = true;
          for (var r = row; r < row + span[1] && free; r++) {
            for (var c = col; c < col + span[0]; c++) {
              if (occupied[r][c]) {
                free = false;
                break;
              }
            }
          }
          if (!free) continue;
          for (var r = row; r < row + span[1]; r++) {
            for (var c = col; c < col + span[0]; c++) {
              occupied[r][c] = true;
            }
          }
          tiles.add((col, row, span[0], span[1]));
          break search;
        }
      }
    }
    return tiles;
  }
}
