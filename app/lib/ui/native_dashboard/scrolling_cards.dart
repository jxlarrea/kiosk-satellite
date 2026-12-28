import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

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

/// Whether [context]'s render box overlaps every ancestor scroll viewport in
/// [scrollers]. True until layout has placed both boxes.
bool inScrollersSight(BuildContext context, List<ScrollableState> scrollers) {
  if (scrollers.isEmpty) return true;
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return true;
  for (final s in scrollers) {
    if (!s.mounted) continue;
    final view = s.context.findRenderObject();
    if (view is! RenderBox || !view.attached || !view.hasSize) continue;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(view),
      Offset.zero & box.size,
    );
    if (!(Offset.zero & view.size).overlaps(rect)) return false;
  }
  return true;
}

/// Tracks whether a stateful card or animated element is both enabled by
/// [TickerMode] and overlapping every ancestor scroll viewport, calling
/// [onSightChanged] whenever [cardInSight] changes.
mixin ViewportSightMixin<T extends StatefulWidget> on State<T> {
  List<ScrollableState> _sightScrollers = const [];
  List<ScrollPosition> _sightPositions = const [];
  bool _tickerShown = true;
  bool _inViewport = true;
  bool _sightCheckPending = false;
  bool _sightInitialized = false;

  /// True while tickers are enabled and the widget overlaps its scroll views.
  bool get cardInSight => _tickerShown && _inViewport;

  /// True while tickers are enabled for this subtree (onstage and uncovered).
  bool get cardStageShown => _tickerShown;

  /// True once the initial [didChangeDependencies] pass has completed.
  bool get sightInitialized => _sightInitialized;

  /// Called whenever [cardInSight] or [cardStageShown] may have changed.
  void onSightChanged();

  void _unfollowSightScrolls() {
    for (final p in _sightPositions) {
      p.removeListener(_scheduleSightCheck);
    }
    _sightPositions = const [];
  }

  void _scheduleSightCheck() {
    if (_sightCheckPending || !mounted) return;
    _sightCheckPending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _sightCheckPending = false;
      if (!mounted) return;
      final next = inScrollersSight(context, _sightScrollers);
      if (next != _inViewport) {
        _inViewport = next;
        onSightChanged();
      }
    });
  }

  /// Re-checks viewport sight after a layout or widget update.
  void refreshViewportSight() => _scheduleSightCheck();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _unfollowSightScrolls();
    _sightScrollers = scrollersAround(context);
    _sightPositions = [
      for (final s in _sightScrollers)
        s.position..addListener(_scheduleSightCheck),
    ];
    final nextTicker = TickerMode.valuesOf(context).enabled;
    final was = cardInSight;
    final wasStage = _tickerShown;
    _tickerShown = nextTicker;
    if (_sightScrollers.isEmpty) {
      _inViewport = true;
    } else if (_tickerShown) {
      _scheduleSightCheck();
    }
    final first = !_sightInitialized;
    if (first || cardInSight != was || _tickerShown != wasStage) {
      onSightChanged();
    }
    _sightInitialized = true;
  }

  @override
  void dispose() {
    _unfollowSightScrolls();
    super.dispose();
  }
}

/// The cards of a card with a height of its own, scrolled up and down
/// inside it when they are taller than that (#2180). [builder] gives how
/// tall they are and the cards, and gives them again when a card measures
/// a new height: nothing around this one changes size then, so nothing
/// else would lay them out again.
class ScrollingCards extends StatefulWidget {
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
  State<ScrollingCards> createState() => _ScrollingCardsState();
}

class _ScrollingCardsState extends State<ScrollingCards> {
  double? _height;
  Widget? _child;

  @override
  void initState() {
    super.initState();
    measuredCardHeights.addListener(_onMeasured);
  }

  @override
  void didUpdateWidget(ScrollingCards old) {
    super.didUpdateWidget(old);
    _height = null;
    _child = null;
  }

  @override
  void dispose() {
    measuredCardHeights.removeListener(_onMeasured);
    super.dispose();
  }

  void _onMeasured() {
    if (!mounted || !TickerMode.valuesOf(context).enabled) {
      _height = null;
      _child = null;
      return;
    }
    final next = widget.builder();
    if (_height != null && (next.height - _height!).abs() < .01) return;
    setState(() {
      _height = next.height;
      _child = next.child;
    });
  }

  @override
  Widget build(BuildContext context) {
    final built = (_height != null && _child != null)
        ? (height: _height!, child: _child!)
        : () {
            final res = widget.builder();
            _height = res.height;
            _child = res.child;
            return res;
          }();
    final height = built.height;
    final child = built.child;
    return LayoutBuilder(
      builder: (context, box) {
        // Less than a pixel over is rounding and nothing to scroll.
        final over = height > box.maxHeight + 1;
        return ClipRect(
          clipBehavior: over ? Clip.hardEdge : Clip.none,
          clipper: _SidesClipper(widget.sides),
          child: CompassKeepsScroll(
            child: SingleChildScrollView(
              key: PageStorageKey('cards-${widget.place}'),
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
    );
  }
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
