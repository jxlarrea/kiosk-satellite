import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// What a [VisualizerMark] stands for.
enum VisualizerPlace { focus, cover }

/// Where the Now Playing layout left room for the visualizer. The layouts
/// put [VisualizerMark]s in their columns and the visualizer behind them
/// reads where those came out, so it follows any size, scale and text.
class VisualizerMarks extends ChangeNotifier {
  final _boxes = {for (final p in VisualizerPlace.values) p: <RenderBox>[]};

  /// How much larger than its place the album art is drawn. The beat moves
  /// it.
  final pulse = ValueNotifier<double>(1);

  void _changed() => notifyListeners();

  /// The newest place of its kind in [box]'s own coordinates. While one
  /// song's words fade into the next there are two.
  Rect? rectOf(VisualizerPlace place, RenderBox box) {
    for (final mark in _boxes[place]!.reversed) {
      if (!mark.attached || !mark.hasSize) continue;
      final rect = Rect.fromPoints(
        box.globalToLocal(mark.localToGlobal(Offset.zero)),
        box.globalToLocal(
          mark.localToGlobal(mark.size.bottomRight(Offset.zero)),
        ),
      );
      return rect.isFinite && !rect.isEmpty ? rect : null;
    }
    return null;
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }
}

/// Marks its own box as one of the visualizer's places.
class VisualizerMark extends SingleChildRenderObjectWidget {
  const VisualizerMark({
    super.key,
    required this.marks,
    required this.place,
    super.child,
  });

  final VisualizerMarks marks;
  final VisualizerPlace place;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMark(marks, place);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderMark).move(marks, place);
}

class _RenderMark extends RenderProxyBox {
  _RenderMark(this._marks, this._place);

  VisualizerMarks _marks;
  VisualizerPlace _place;

  void move(VisualizerMarks marks, VisualizerPlace place) {
    if (identical(marks, _marks) && place == _place) return;
    if (attached) {
      _marks._boxes[_place]!.remove(this);
      _marks._changed();
    }
    _marks = marks;
    _place = place;
    if (attached) {
      _marks._boxes[_place]!.add(this);
      _marks._changed();
    }
  }

  // Without a child it takes the space it is given.
  @override
  Size computeSizeForNoChild(BoxConstraints constraints) =>
      constraints.constrain(constraints.biggest);

  @override
  void performLayout() {
    super.performLayout();
    _marks._changed();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _marks._boxes[_place]!.add(this);
    _marks._changed();
  }

  @override
  void detach() {
    _marks._boxes[_place]!.remove(this);
    _marks._changed();
    super.detach();
  }
}
