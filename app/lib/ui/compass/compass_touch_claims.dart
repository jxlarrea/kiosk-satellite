import 'package:flutter/widgets.dart';

/// Touches something drawn over the Compass views took for itself, such as
/// a plugin overlay's slider: a drag that starts there is never a swipe.
///
/// A widget marks the touch with [CompassClaimTouches]. Pointer events
/// reach the deepest widget first, so the mark is in place before the
/// Compass gesture layer, an ancestor of everything on screen, sees the
/// same touch go down.
abstract final class CompassTouchClaims {
  static final _pointers = <int>{};

  static bool claimed(int pointer) => _pointers.contains(pointer);

  static void claim(int pointer) {
    // A lifted touch normally takes its mark with it. A widget that left
    // mid touch never sees the lift, so the set is kept from growing.
    if (_pointers.length > 16) _pointers.clear();
    _pointers.add(pointer);
  }

  static void release(int pointer) => _pointers.remove(pointer);
}

/// Marks every touch that lands on [child] for [CompassTouchClaims]. Only a
/// touch that hits the child counts, and with [where] only one that lands
/// where it says, in the child's own coordinates.
class CompassClaimTouches extends StatelessWidget {
  const CompassClaimTouches({
    super.key,
    required this.child,
    this.behavior = HitTestBehavior.deferToChild,
    this.where,
  });

  final Widget child;
  final HitTestBehavior behavior;
  final bool Function(Offset local)? where;

  @override
  Widget build(BuildContext context) => Listener(
    behavior: behavior,
    onPointerDown: (e) {
      if (where?.call(e.localPosition) ?? true) {
        CompassTouchClaims.claim(e.pointer);
      }
    },
    onPointerUp: (e) => CompassTouchClaims.release(e.pointer),
    onPointerCancel: (e) => CompassTouchClaims.release(e.pointer),
    child: child,
  );
}

/// Keeps every up and down drag that scrolls inside [child] from Compass, at
/// its top and its bottom too. Past the end of a page such a drag moves
/// Compass, but a card that scrolls is only a part of the page, so reaching
/// its end is not asking for the next one.
class CompassKeepsScroll extends StatelessWidget {
  const CompassKeepsScroll({super.key, required this.child});

  final Widget child;

  static bool around(BuildContext? context) =>
      context?.findAncestorWidgetOfExactType<CompassKeepsScroll>() != null;

  @override
  Widget build(BuildContext context) => child;
}

/// Whether a Compass swipe is under a finger or settling. The dashboard
/// carousel is a gesture recognizer on a native dashboard and Compass reads
/// the raw touches, so the carousel is told here that a drag is Compass's:
/// one finger never slides the dashboard's views and moves Compass too.
abstract final class CompassSwipe {
  static bool active = false;
}
