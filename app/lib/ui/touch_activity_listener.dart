import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Reports each finger that comes down anywhere in [child], and once more
/// when it turns out to be a drag. It takes no part in the gestures, so the
/// child keeps every touch, a platform view's included.
class TouchActivityListener extends StatefulWidget {
  const TouchActivityListener({
    super.key,
    required this.onTouch,
    required this.onDrag,
    required this.child,
  });

  final VoidCallback onTouch;
  final VoidCallback onDrag;
  final Widget child;

  @override
  State<TouchActivityListener> createState() => _TouchActivityListenerState();
}

class _TouchActivityListenerState extends State<TouchActivityListener> {
  /// Where each finger that is still a tap came down.
  final _taps = <int, Offset>{};

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) {
      _taps[e.pointer] = e.position;
      widget.onTouch();
    },
    onPointerMove: (e) {
      final from = _taps[e.pointer];
      if (from == null || (e.position - from).distance <= kTouchSlop) return;
      _taps.remove(e.pointer);
      widget.onDrag();
    },
    onPointerUp: (e) => _taps.remove(e.pointer),
    onPointerCancel: (e) => _taps.remove(e.pointer),
    child: widget.child,
  );
}
