import 'package:flutter/material.dart';

import '../compass/compass_touch_claims.dart';
import 'dashboard_layout.dart';

/// The scrollers [context] is in, the closest first: the view it is on, and
/// before it a card that scrolls its own cards ([ScrollingCards]). What
/// follows where it is on screen has to follow them all.
List<ScrollableState> scrollersAround(BuildContext context) {
  final out = <ScrollableState>[];
  var at = Scrollable.maybeOf(context);
  while (at != null) {
    out.add(at);
    at = at.context.findAncestorStateOfType<ScrollableState>();
  }
  return out;
}

/// The cards of a card with a height of its own, scrolled up and down
/// inside it when they are taller than that (#2180). [builder] gives how
/// tall they are and the cards, and gives them again when a card measures
/// a new height: nothing around this one changes size then, so nothing
/// else would lay them out again.
class ScrollingCards extends StatelessWidget {
  const ScrollingCards({
    super.key,
    required this.place,
    required this.builder,
    this.sides = 0,
  });

  /// Names this scroller among those of its view, which keeps how far it
  /// was scrolled by it.
  final String place;
  final ({double height, Widget child}) Function() builder;

  /// How far past its sides the cards still show, for their shadows.
  final double sides;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: measuredCardHeights,
    builder: (context, _) => LayoutBuilder(
      builder: (context, box) {
        final (:height, :child) = builder();
        // Less than a pixel over is rounding and nothing to scroll.
        final over = height > box.maxHeight + 1;
        return ClipRect(
          clipBehavior: over ? Clip.hardEdge : Clip.none,
          clipper: _SidesClipper(sides),
          child: CompassKeepsScroll(
            child: SingleChildScrollView(
              key: PageStorageKey('cards-$place'),
              primary: false,
              clipBehavior: Clip.none,
              child: SizedBox(
                height: over ? height : box.maxHeight,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: double.infinity,
                    height: height,
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// The whole of a box and [sides] more at its left and its right.
class _SidesClipper extends CustomClipper<Rect> {
  const _SidesClipper(this.sides);

  final double sides;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-sides, 0, size.width + sides, size.height);

  @override
  bool shouldReclip(_SidesClipper old) => old.sides != sides;
}
