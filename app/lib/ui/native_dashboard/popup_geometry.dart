import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../managers/native_dashboards/dashboard_popup.dart';

/// How a popup comes in: a sheet slides from the edge it opens against,
/// anything else fades in as it grows.
enum PopupEntry { up, down, fromLeft, fromRight, grow }

/// Where a popup's sheet stands on a screen and how large it is: the room
/// kept free around it ([margin]), where it stands in what is left
/// ([alignment]), its [width], its [height] when it is not as tall as its
/// cards, the most it grows to ([maxHeight]) and its [corners].
@immutable
class PopupGeometry {
  const PopupGeometry({
    required this.margin,
    required this.alignment,
    required this.width,
    required this.height,
    required this.maxHeight,
    required this.corners,
    required this.entry,
    required this.dragged,
    required this.reachesBottom,
    required this.reachesTop,
  });

  final EdgeInsets margin;
  final Alignment alignment;
  final double width;
  final double? height;
  final double maxHeight;
  final BorderRadius corners;
  final PopupEntry entry;

  /// A sheet with a handle, dragged down to close.
  final bool dragged;

  /// It stands against the bottom or the top edge of the screen, under
  /// what the system draws there.
  final bool reachesBottom;
  final bool reachesTop;

  /// Where the sheet is on a screen of [screen] when it is [tall]: its own
  /// height, or how tall its cards make it.
  Rect rect(Size screen, double tall) {
    final h = math.min(height ?? tall, maxHeight);
    final area = margin.deflateRect(Offset.zero & screen);
    return alignment.inscribe(Size(width, h), area);
  }
}

/// The room a popup that stands free keeps from each edge of the screen.
const popupFloatMargin = 16.0;

/// The room between a popup opened next to a card and that card.
const popupAnchorGap = 8.0;

/// The least a popup is wide and tall, so margins or a size typed too
/// large or too small still leave a sheet to read and to close.
const _leastWidth = 200.0, _leastHeight = 120.0;

/// The geometry of a popup with [look] on a screen of [screen]. [phone]
/// is a phone's screen, where a sheet is as wide as the screen. [round] is
/// the skin's corner for a popup with no radius of its own, and for every
/// popup when [ownRadius] is false, as on a skin that draws its own
/// outline. [anchor] is the card touched to open a popup that opens next
/// to it, and [touch] where it was touched.
PopupGeometry popupGeometry(
  PopupLook look,
  Size screen, {
  required bool phone,
  required double round,
  bool ownRadius = true,
  Rect? anchor,
  Offset? touch,
}) {
  final anchored = look.atTap && anchor != null && touch != null;
  final position = look.position;
  final bottomSheet = !anchored && position == 'bottom';
  final topSheet = !anchored && position == 'top';
  final sheet = bottomSheet || topSheet;
  final leastW = math.min(_leastWidth, screen.width);
  final leastH = math.min(_leastHeight, screen.height);

  // The room on each side: its own, else what its position gives it. A
  // sheet stands against its edge and, on a phone, against both sides.
  double side(String name, double usual) => look.margins[name] ?? usual;
  var left = side('left', sheet && phone ? 0 : popupFloatMargin);
  var right = side('right', sheet && phone ? 0 : popupFloatMargin);
  var top = side('top', sheet ? 0 : popupFloatMargin);
  var bottom = side('bottom', sheet ? 0 : popupFloatMargin);
  // Margins that leave no room give way, both sides alike.
  if (left + right > screen.width - leastW) {
    final k = (screen.width - leastW) / (left + right);
    left *= k;
    right *= k;
  }
  if (top + bottom > screen.height - leastH) {
    final k = (screen.height - leastH) / (top + bottom);
    top *= k;
    bottom *= k;
  }

  final roomW = screen.width - left - right;
  final width =
      (look.width?.of(screen.width) ??
              (sheet && phone ? screen.width : popupWidth))
          .clamp(math.min(leastW, roomW), roomW)
          .toDouble();
  var roomH = screen.height - top - bottom;
  double tallest() =>
      (look.maxHeight?.of(screen.height) ?? screen.height * popupMaxHeight)
          .clamp(math.min(leastH, roomH), roomH)
          .toDouble();
  double? height(double most) => look.full
      ? most
      : look.height
            ?.of(screen.height)
            .clamp(math.min(leastH, most), most)
            .toDouble();

  final radius = Radius.circular((ownRadius ? look.radius : null) ?? round);

  if (anchored) {
    // Centered on the touch, as far as the margins let it.
    final x = (touch.dx - width / 2)
        .clamp(left, screen.width - right - width)
        .toDouble();
    final above = anchor.top - popupAnchorGap - top;
    final below = screen.height - bottom - anchor.bottom - popupAnchorGap;
    final before = anchor.left - popupAnchorGap - left;
    final after = screen.width - right - anchor.right - popupAnchorGap;
    // Over or under the card where there is room for it, as a dropdown
    // opens. Beside a card that leaves none, such as a rail down the
    // side of the screen. Over the card itself when neither has room.
    final enough = math.min(160.0, screen.height * .3);
    if (math.max(above, below) >= enough) {
      final under = below >= above;
      final margin = under
          ? EdgeInsets.fromLTRB(
              x,
              anchor.bottom + popupAnchorGap,
              screen.width - x - width,
              bottom,
            )
          : EdgeInsets.fromLTRB(
              x,
              top,
              screen.width - x - width,
              screen.height - anchor.top + popupAnchorGap,
            );
      roomH = screen.height - margin.vertical;
      final most = tallest();
      return PopupGeometry(
        margin: margin,
        alignment: under ? Alignment.topCenter : Alignment.bottomCenter,
        width: width,
        height: height(most),
        maxHeight: most,
        corners: BorderRadius.all(radius),
        entry: PopupEntry.grow,
        dragged: false,
        reachesBottom: false,
        reachesTop: false,
      );
    }
    final most = tallest();
    // Level with the touch, as far up or down the screen as it is.
    final level = roomH <= 0
        ? 0.0
        : (((touch.dy - top) / roomH) * 2 - 1).clamp(-1.0, 1.0).toDouble();
    if (math.max(before, after) >= width) {
      final beside = after >= before
          ? anchor.right + popupAnchorGap
          : anchor.left - popupAnchorGap - width;
      return PopupGeometry(
        margin: EdgeInsets.fromLTRB(
          beside,
          top,
          screen.width - beside - width,
          bottom,
        ),
        alignment: Alignment(0, level),
        width: width,
        height: height(most),
        maxHeight: most,
        corners: BorderRadius.all(radius),
        entry: PopupEntry.grow,
        dragged: false,
        reachesBottom: false,
        reachesTop: false,
      );
    }
    return PopupGeometry(
      margin: EdgeInsets.fromLTRB(x, top, screen.width - x - width, bottom),
      alignment: Alignment(0, level),
      width: width,
      height: height(most),
      maxHeight: most,
      corners: BorderRadius.all(radius),
      entry: PopupEntry.grow,
      dragged: false,
      reachesBottom: false,
      reachesTop: false,
    );
  }

  final alignment = Alignment(
    position.endsWith('left')
        ? -1
        : position.endsWith('right')
        ? 1
        : 0,
    position.startsWith('top')
        ? -1
        : position.startsWith('bottom')
        ? 1
        : 0,
  );
  final most = tallest();
  // A corner against an edge the popup opens at is square, as a sheet's
  // are against the bottom of the screen.
  final atLeft = alignment.x < 0 && left == 0;
  final atRight = alignment.x > 0 && right == 0;
  final atTop = alignment.y < 0 && top == 0;
  final atBottom = alignment.y > 0 && bottom == 0;
  Radius corner(bool a, bool b) => a || b ? Radius.zero : radius;
  return PopupGeometry(
    margin: EdgeInsets.fromLTRB(left, top, right, bottom),
    alignment: alignment,
    width: width,
    height: height(most),
    maxHeight: most,
    corners: BorderRadius.only(
      topLeft: corner(atTop, atLeft),
      topRight: corner(atTop, atRight),
      bottomLeft: corner(atBottom, atLeft),
      bottomRight: corner(atBottom, atRight),
    ),
    entry: switch (position) {
      'bottom' => PopupEntry.up,
      'top' => PopupEntry.down,
      'left' => PopupEntry.fromLeft,
      'right' => PopupEntry.fromRight,
      _ => PopupEntry.grow,
    },
    dragged: bottomSheet,
    reachesBottom: atBottom,
    reachesTop: atTop,
  );
}

/// The card touched last and where, for a popup that opens next to it.
({Rect card, Offset at, DateTime when, int pointer, Duration stamp})? _touched;

/// Notes that the card at [card] on the screen was touched by [touch]. A
/// card inside another hears the touch first, so the touch stays with the
/// innermost card.
void notePopupAnchor(Rect card, PointerDownEvent touch) {
  final last = _touched;
  if (last != null &&
      last.pointer == touch.pointer &&
      last.stamp == touch.timeStamp) {
    return;
  }
  _touched = (
    card: card,
    at: touch.position,
    when: DateTime.now(),
    pointer: touch.pointer,
    stamp: touch.timeStamp,
  );
}

/// The card touched just now and where, or null when the last touch on a
/// card is too long ago to be what opens a popup, such as one opened by a
/// link from Home Assistant.
({Rect card, Offset at})? recentPopupAnchor() {
  final last = _touched;
  if (last == null ||
      DateTime.now().difference(last.when) > const Duration(seconds: 3)) {
    return null;
  }
  return (card: last.card, at: last.at);
}

/// Forgets the card touched last, for tests.
@visibleForTesting
void forgetPopupAnchor() => _touched = null;
