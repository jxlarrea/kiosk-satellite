import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'scrolling_cards.dart';

/// The glass shader, the one that blurs the picture it frosts with, and
/// whether offscreen pictures reach them upside down, which Impeller does
/// on OpenGL ES.
typedef _Glass = ({
  ui.FragmentProgram program,
  ui.FragmentProgram frost,
  bool flipped,
});

/// The shaders once they are loaded: the plates need them without waiting.
_Glass? _glassLoaded;
bool _glassLoading = true;
int _glassAsyncPending = 0;

/// Whether a picture becomes an image at once with `toImageSync`. Not on the
/// legacy renderer (Skia), where two `toImageSync` images bound as shader
/// samplers and compared on the UI thread crash in `GrResourceCache` while
/// the raster thread uses it (flutter/flutter#195888). Async `toImage`
/// rasterizes safely on the raster thread instead.
final bool _imagesAtOnce = ui.ImageFilter.isShaderFilterSupported;

/// Whether shaders or async legacy-renderer glass captures are still in flight.
bool get glassMaterialBusy => _glassLoading || _glassAsyncPending > 0;

/// Null where the shaders cannot load.
final Future<_Glass?> _glass = () async {
  try {
    final program = await ui.FragmentProgram.fromAsset(
      'shaders/dashboard_glass.frag',
    );
    final frost = await ui.FragmentProgram.fromAsset(
      'shaders/dashboard_frost.frag',
    );
    return _glassLoaded = (
      program: program,
      frost: frost,
      flipped: await _samplesFlipped(program),
    );
  } catch (_) {
    return null;
  } finally {
    _glassLoading = false;
  }
}();

/// Draws a picture that is red above and blue below through the shader and
/// looks at which color comes out on top.
Future<bool> _samplesFlipped(ui.FragmentProgram program) async {
  Future<ui.Image> picture(void Function(Canvas) draw) async {
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder));
    final p = recorder.endRecording();
    try {
      return _imagesAtOnce ? p.toImageSync(4, 4) : await p.toImage(4, 4);
    } finally {
      p.dispose();
    }
  }

  final source = await picture((canvas) {
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 4, 2),
      Paint()..color = const Color(0xFFFF0000),
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 2, 4, 2),
      Paint()..color = const Color(0xFF0000FF),
    );
  });
  final shader = program.fragmentShader()
    ..setFloat(0, 4)
    ..setFloat(1, 4)
    ..setFloat(19, 1)
    ..setImageSampler(0, source)
    ..setImageSampler(1, source);
  final recorder = ui.PictureRecorder();
  Canvas(
    recorder,
  ).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint()..shader = shader);
  final drawn = recorder.endRecording();
  final result = await drawn.toImage(4, 4);
  drawn.dispose();
  try {
    final bytes = await result.toByteData(format: ui.ImageByteFormat.rawRgba);
    return bytes != null && bytes.getUint8(2) > bytes.getUint8(0);
  } finally {
    result.dispose();
    source.dispose();
    shader.dispose();
  }
}

/// What a dashboard's glass cards look through: a sharp picture and a
/// blurred one of what lies behind the cards, taken each time that changes,
/// and where it is on screen. The cards draw again when new pictures are in.
class GlassPlate extends ChangeNotifier {
  ui.Image? _sharp, _small, _soft;
  ui.FragmentShader? _frost;
  RenderBox? _source;
  bool _scheduled = false;
  bool _disposed = false;
  int _ticket = 0;

  /// How blurred the frosted picture is, as a deviation in logical pixels:
  /// smooth enough for effortless text legibility while preserving soft
  /// liquid color pools from what lies behind the card.
  static const blur = 28.0;

  /// The blurred picture is this many times smaller each way: nothing of
  /// a blur that wide is lost, and it takes next to no memory.
  static const _shrink = 8;

  ui.Image? get sharp => _sharp;
  ui.Image? get soft => _soft;

  /// What the pictures show, for the cards to find their place in it.
  RenderBox? get source => _source;

  /// Takes the pictures once what painted [source] is done painting. Not
  /// after the frame: the remote admin's editor preview paints outside the
  /// app's frames.
  void _painted(RenderRepaintBoundary source) {
    _source = source;
    if (_scheduled || _disposed) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (_disposed || !source.attached) return;
      _take(source);
    });
  }

  /// Takes the pictures of [source] as it was last painted, to keep: for
  /// glass over something that holds still under it.
  void takeStill(RenderRepaintBoundary source) {
    if (_disposed || !source.attached) return;
    _source = source;
    _take(source);
  }

  void _take(RenderRepaintBoundary source) {
    final size = source.size;
    if (size.isEmpty) return;
    final glass = _glassLoaded;
    if (glass == null) {
      // The cards wait for the shaders too. Taken once they are in.
      unawaited(
        _glass.then((loaded) {
          if (loaded != null && !_disposed && source.attached) _take(source);
        }),
      );
      return;
    }
    if (!_imagesAtOnce) {
      unawaited(_takeAsync(source, glass));
      return;
    }
    final ui.Image sharp;
    try {
      // One pixel per logical pixel: the meniscus is the only place the sharp
      // picture shows, and it is bent there. A source that has not been
      // drawn yet has no picture to take, and paints again when it has.
      sharp = source.toImageSync();
    } catch (_) {
      return;
    }
    final w = math.max(1, (sharp.width / _shrink).round());
    final h = math.max(1, (sharp.height / _shrink).round());
    final area = Offset.zero & Size(w.toDouble(), h.toDouble());
    ui.Image draw(void Function(Canvas) paint) {
      final recorder = ui.PictureRecorder();
      paint(Canvas(recorder));
      final picture = recorder.endRecording();
      final image = picture.toImageSync(w, h);
      picture.dispose();
      return image;
    }

    // A small copy first, then the blur over it in one pass of its own
    // shader. The engine's blur takes several passes, which cost a slow GPU
    // on OpenGL ES a frame each, and came out far weaker there.
    final small = draw(
      (canvas) => canvas.drawImageRect(
        sharp,
        Offset.zero & Size(sharp.width.toDouble(), sharp.height.toDouble()),
        area,
        Paint()..filterQuality = FilterQuality.medium,
      ),
    );
    final frost = _frost ??= glass.frost.fragmentShader();
    frost
      ..setFloat(0, w.toDouble())
      ..setFloat(1, h.toDouble())
      ..setFloat(2, blur / _shrink)
      ..setFloat(3, glass.flipped ? 1 : 0)
      ..setImageSampler(0, small, filterQuality: FilterQuality.low);
    final soft = draw(
      (canvas) => canvas.drawRect(area, Paint()..shader = frost),
    );
    _store(sharp, small, soft);
  }

  Future<void> _takeAsync(RenderRepaintBoundary source, _Glass glass) async {
    final ticket = ++_ticket;
    _glassAsyncPending++;
    ui.Image? sharp, small, soft;
    try {
      try {
        sharp = await source.toImage(pixelRatio: 1.0);
      } catch (_) {
        return;
      }
      if (_disposed || ticket != _ticket) {
        sharp.dispose();
        return;
      }
      final w = math.max(1, (sharp.width / _shrink).round());
      final h = math.max(1, (sharp.height / _shrink).round());
      final area = Offset.zero & Size(w.toDouble(), h.toDouble());
      Future<ui.Image?> draw(void Function(Canvas) paint) async {
        final recorder = ui.PictureRecorder();
        paint(Canvas(recorder));
        final picture = recorder.endRecording();
        try {
          return await picture.toImage(w, h);
        } catch (_) {
          return null;
        } finally {
          picture.dispose();
        }
      }

      small = await draw(
        (canvas) => canvas.drawImageRect(
          sharp!,
          Offset.zero & Size(sharp.width.toDouble(), sharp.height.toDouble()),
          area,
          Paint()..filterQuality = FilterQuality.medium,
        ),
      );
      if (small == null || _disposed || ticket != _ticket) {
        sharp.dispose();
        small?.dispose();
        return;
      }
      final frost = _frost ??= glass.frost.fragmentShader();
      frost
        ..setFloat(0, w.toDouble())
        ..setFloat(1, h.toDouble())
        ..setFloat(2, blur / _shrink)
        ..setFloat(3, glass.flipped ? 1 : 0)
        ..setImageSampler(0, small, filterQuality: FilterQuality.low);
      soft = await draw(
        (canvas) => canvas.drawRect(area, Paint()..shader = frost),
      );
      if (soft == null || _disposed || ticket != _ticket) {
        sharp.dispose();
        small.dispose();
        soft?.dispose();
        return;
      }
      _store(sharp, small, soft);
    } finally {
      _glassAsyncPending--;
    }
  }

  void _store(ui.Image sharp, ui.Image small, ui.Image soft) {
    _sharp?.dispose();
    _small?.dispose();
    _soft?.dispose();
    _sharp = sharp;
    _small = small;
    _soft = soft;
    notifyListeners();
  }

  void _left(RenderBox source) {
    if (_source == source) _source = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _ticket++;
    _sharp?.dispose();
    _small?.dispose();
    _soft?.dispose();
    _frost?.dispose();
    _sharp = _small = _soft = null;
    super.dispose();
  }
}

/// Holds the [GlassPlate] of a dashboard whose cards are glass, for the
/// [GlassSource] and the [GlassBody]s under it. With [enabled] false there
/// is none, and both draw as if this were not here.
class GlassScene extends StatefulWidget {
  const GlassScene({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  static GlassPlate? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GlassScope>()?.plate;

  @override
  State<GlassScene> createState() => _GlassSceneState();
}

class _GlassSceneState extends State<GlassScene> {
  GlassPlate? _plate;

  @override
  void dispose() {
    _plate?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      _plate?.dispose();
      _plate = null;
      return widget.child;
    }
    return _GlassScope(plate: _plate ??= GlassPlate(), child: widget.child);
  }
}

class _GlassScope extends InheritedWidget {
  const _GlassScope({required this.plate, required super.child});
  final GlassPlate plate;

  @override
  bool updateShouldNotify(_GlassScope old) => old.plate != plate;
}

/// Something glass can come up over, such as a whole dashboard: a
/// [GlassStill] above it looks through a picture of the one drawn last.
/// It takes no pictures itself. When [enabled] is false it leaves out the
/// full-screen repaint boundary so non-glass themes pay nothing for it.
class GlassStillSource extends StatelessWidget {
  const GlassStillSource({super.key, this.enabled = true, this.child});

  final bool enabled;
  final Widget? child;

  @override
  Widget build(BuildContext context) => enabled
      ? _GlassStillBoundary(child: child)
      : (child ?? const SizedBox.shrink());
}

class _GlassStillBoundary extends SingleChildRenderObjectWidget {
  const _GlassStillBoundary({super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlassStill();
}

class _RenderGlassStill extends RenderRepaintBoundary {
  /// The sources on screen, the one mounted last at the end.
  static final _mounted = <_RenderGlassStill>[];

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _mounted.add(this);
  }

  @override
  void detach() {
    _mounted.remove(this);
    super.detach();
  }
}

/// Glass over what is on screen already, such as a dialog over a
/// dashboard: the [GlassBody]s under it look through one picture of the
/// [GlassStillSource] mounted last, taken when this comes up. What lies
/// under a dialog holds still, so the picture is never taken again.
/// Without a source there is no glass, and the bodies draw their fallback.
class GlassStill extends StatefulWidget {
  const GlassStill({super.key, required this.child});
  final Widget child;

  @override
  State<GlassStill> createState() => _GlassStillState();
}

class _GlassStillState extends State<GlassStill> {
  final _plate = GlassPlate();

  @override
  void initState() {
    super.initState();
    // After this frame's painting: the source is in its layer by then.
    scheduleMicrotask(() {
      if (!mounted || _RenderGlassStill._mounted.isEmpty) return;
      _plate.takeStill(_RenderGlassStill._mounted.last);
    });
  }

  @override
  void dispose() {
    _plate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _GlassScope(plate: _plate, child: widget.child);
}

/// What lies behind the cards of a [GlassScene]: its pictures are taken
/// from [child] each time it paints.
class GlassSource extends StatelessWidget {
  const GlassSource({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final plate = GlassScene.maybeOf(context);
    return plate == null ? child : _GlassSource(plate: plate, child: child);
  }
}

class _GlassSource extends SingleChildRenderObjectWidget {
  const _GlassSource({required this.plate, super.child});
  final GlassPlate plate;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlassSource(plate);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderGlassSource renderObject,
  ) => renderObject.plate = plate;
}

class _RenderGlassSource extends RenderRepaintBoundary {
  _RenderGlassSource(this.plate);
  GlassPlate plate;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    plate._painted(this);
  }

  @override
  void detach() {
    plate._left(this);
    super.detach();
  }
}

/// A card's body in glass, under [child]: it bends and frosts the pictures
/// of the [GlassScene] or [GlassStill] above it, [tint]ed, with corners of
/// [radius]. Until
/// the pictures are in, and where there is no scene or the shader cannot
/// load, it is [fallback].
class GlassBody extends StatefulWidget {
  const GlassBody({
    super.key,
    required this.radius,
    required this.tint,
    required this.fallback,
    required this.child,
    this.frost = 1,
  });

  final BorderRadius radius;
  final Color tint;
  final Decoration fallback;
  final Widget child;

  /// How much of the pane's middle is the blurred picture, 0 to 1.
  final double frost;

  @override
  State<GlassBody> createState() => _GlassBodyState();
}

class _GlassBodyState extends State<GlassBody> {
  _Glass? _loaded;
  ui.FragmentShader? _shader;
  final _link = _GlassPaneLink();

  @override
  void initState() {
    super.initState();
    // Loaded already for every card but the first few: glass from the
    // first frame on.
    final loaded = _glassLoaded;
    if (loaded != null) {
      _loaded = loaded;
      _shader = loaded.program.fragmentShader();
      return;
    }
    unawaited(
      _glass.then((loaded) {
        if (!mounted || loaded == null) return;
        setState(() {
          _loaded = loaded;
          _shader = loaded.program.fragmentShader();
        });
      }),
    );
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final plate = GlassScene.maybeOf(context);
    final shader = _shader;
    final content = ClipRRect(borderRadius: widget.radius, child: widget.child);
    if (plate == null || shader == null) {
      return DecoratedBox(decoration: widget.fallback, child: content);
    }
    final scrollers = scrollersAround(context);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: _GlassAnchor(
            child: _GlassPane(
              plate: plate,
              shader: shader,
              flipped: _loaded!.flipped,
              // What the card scrolls in, its view or a card that scrolls
              // its own, and what that scrolls in: the glass follows them.
              scroll: scrollers.firstOrNull?.position,
              outer: [for (final s in scrollers.skip(1)) s.position],
              radius: widget.radius,
              tint: widget.tint,
              frost: widget.frost,
              fallback: widget.fallback,
              ratio: MediaQuery.devicePixelRatioOf(context),
              link: _link,
            ),
          ),
        ),
        _GlassBodyScope(link: _link, child: content),
      ],
    );
  }
}

/// Connects a [GlassBody]'s [_RenderGlassPane] with the [_RenderGlassFrame]
/// inside it so the pane skips shading what an opaque [UnderGlass] covers.
class _GlassPaneLink {
  _RenderGlassPane? pane;
  _RenderGlassFrame? frame;
}

class _GlassBodyScope extends InheritedWidget {
  const _GlassBodyScope({required this.link, required super.child});

  final _GlassPaneLink link;

  static _GlassPaneLink? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_GlassBodyScope>()?.link;

  @override
  bool updateShouldNotify(_GlassBodyScope old) => old.link != link;
}

/// Paints with its parent, so it notices when the card was moved without
/// the pane itself painting again, and has the pane draw at its new place.
class _GlassAnchor extends SingleChildRenderObjectWidget {
  const _GlassAnchor({super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlassAnchor();
}

class _RenderGlassAnchor extends RenderProxyBox {
  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    final pane = child;
    if (pane is _RenderGlassPane) pane.movedMaybe();
  }
}

class _GlassPane extends LeafRenderObjectWidget {
  const _GlassPane({
    required this.plate,
    required this.shader,
    required this.flipped,
    required this.scroll,
    required this.outer,
    required this.radius,
    required this.tint,
    required this.frost,
    required this.fallback,
    required this.ratio,
    required this.link,
  });

  final GlassPlate plate;
  final ui.FragmentShader shader;
  final bool flipped;
  final ScrollPosition? scroll;
  final List<ScrollPosition> outer;
  final BorderRadius radius;
  final double frost, ratio;
  final Color tint;
  final Decoration fallback;
  final _GlassPaneLink link;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlassPane(
    plate,
    shader,
    flipped,
    scroll,
    outer,
    radius,
    tint,
    frost,
    fallback,
    ratio,
    link,
  );

  @override
  void updateRenderObject(BuildContext context, _RenderGlassPane o) => o
    ..plate = plate
    ..shader = shader
    ..flipped = flipped
    ..scroll = scroll
    ..outer = outer
    ..radius = radius
    ..tint = tint
    ..frost = frost
    ..fallback = fallback
    ..ratio = ratio
    ..link = link;
}

/// The pane itself, in a layer of its own: when the view scrolls, only the
/// panes draw again, each one rectangle, and what is written on the cards
/// moves as the painted layer it was.
class _RenderGlassPane extends RenderBox {
  _RenderGlassPane(
    this._plate,
    this._shader,
    this._flipped,
    this._scroll,
    this._outer,
    this._radius,
    this._tint,
    this._frost,
    this._fallback,
    this._ratio,
    this._link,
  );

  GlassPlate _plate;
  ui.FragmentShader _shader;
  bool _flipped;
  ScrollPosition? _scroll;
  List<ScrollPosition> _outer;
  BorderRadius _radius;
  double _frost, _ratio;
  Color _tint;
  Decoration _fallback;
  _GlassPaneLink _link;
  BoxPainter? _fallbackPainter;
  final _shaderPaint = Paint();

  /// Where the pane was in the pictures when it last painted.
  Rect? _placed;
  bool _checking = false;

  set plate(GlassPlate value) {
    if (value == _plate) return;
    if (attached) _plate.removeListener(markNeedsPaint);
    _plate = value;
    if (attached) _plate.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  set scroll(ScrollPosition? value) {
    if (value == _scroll) return;
    if (attached) _unfollow();
    _scroll = value;
    if (attached) _follow();
    markNeedsPaint();
  }

  set outer(List<ScrollPosition> value) {
    if (listEquals(value, _outer)) return;
    if (attached) _unfollow();
    _outer = value;
    if (attached) _follow();
    markNeedsPaint();
  }

  void _follow() {
    for (final o in _outer) {
      o.addListener(_outerScrolled);
    }
    _scroll?.addListener(_scrolled);
    _scroll?.isScrollingNotifier.addListener(_scrollEnded);
  }

  void _unfollow() {
    for (final o in _outer) {
      o.removeListener(_outerScrolled);
    }
    _scroll?.removeListener(_scrolled);
    _scroll?.isScrollingNotifier.removeListener(_scrollEnded);
  }

  /// Where the pane was found in the pictures by its place on screen and
  /// how far its view was scrolled then. While only the view scrolls, the
  /// pane's place follows from these with no walk up the tree.
  Rect? _found;
  double _foundAt = 0;

  /// Whether the pane has only been scrolled since it last painted and
  /// whether it has painted since anything asked it to.
  bool _onlyScrolled = false;
  bool _clean = false;

  @override
  void markNeedsPaint() {
    _clean = false;
    _onlyScrolled = false;
    super.markNeedsPaint();
  }

  /// The view came to rest: the pane's place is found again by where it
  /// is on screen, in case anything but the scroll moved it meanwhile.
  void _scrollEnded() {
    final scroll = _scroll, source = _plate.source, placed = _placed;
    if (scroll == null || scroll.isScrollingNotifier.value) return;
    if (source == null || placed == null) return;
    if ((Offset.zero & source.size).overlaps(placed)) markNeedsPaint();
  }

  /// The pane's place now, when all that happened since [_found] is that
  /// its view scrolled. Null when it has to be found again.
  Rect? _scrolledPlace() {
    final found = _found, scroll = _scroll;
    if (found == null || scroll == null || size.isEmpty) return null;
    if (!scroll.hasPixels) return null;
    // How many of the pictures' units one of the pane's pixels covers.
    final moved =
        (scroll.pixels - _foundAt) *
        (scroll.axis == Axis.vertical
            ? found.height / size.height
            : found.width / size.width);
    return scroll.axis == Axis.vertical
        ? found.translate(0, -moved)
        : found.translate(-moved, 0);
  }

  /// The view scrolled: the pane draws again at its new place, unless it
  /// was out of the pictures before and still is. A view has more cards
  /// below the screen than on it. Each one out of sight would paint with
  /// every frame of the scroll for nothing.
  void _scrolled() {
    final source = _plate.source;
    final was = _placed, now = _scrolledPlace();
    if (source == null || was == null || now == null) {
      markNeedsPaint();
      return;
    }
    final seen = Offset.zero & source.size;
    if (!seen.overlaps(was) && !seen.overlaps(now)) return;
    final onlyScrolled = _clean || _onlyScrolled;
    markNeedsPaint();
    _onlyScrolled = onlyScrolled;
  }

  /// What the card's own scroller is in scrolled, such as the view of a
  /// card that scrolls its cards: the pane's place is found again, unless
  /// it was out of the pictures and still is.
  void _outerScrolled() {
    final source = _plate.source, was = _placed;
    if (source != null && was != null) {
      final seen = Offset.zero & source.size, now = _place();
      if (now != null && !seen.overlaps(was) && !seen.overlaps(now)) return;
    }
    markNeedsPaint();
  }

  set shader(ui.FragmentShader value) {
    if (value == _shader) return;
    _shader = value;
    markNeedsPaint();
  }

  set flipped(bool value) {
    if (value == _flipped) return;
    _flipped = value;
    markNeedsPaint();
  }

  set radius(BorderRadius value) {
    if (value == _radius) return;
    _radius = value;
    markNeedsPaint();
  }

  set frost(double value) {
    if (value == _frost) return;
    _frost = value;
    markNeedsPaint();
  }

  set ratio(double value) {
    if (value == _ratio) return;
    _ratio = value;
    markNeedsPaint();
  }

  set tint(Color value) {
    if (value == _tint) return;
    _tint = value;
    markNeedsPaint();
  }

  set fallback(Decoration value) {
    if (value == _fallback) return;
    _fallback = value;
    _fallbackPainter?.dispose();
    _fallbackPainter = null;
    markNeedsPaint();
  }

  set link(_GlassPaneLink value) {
    if (value == _link) return;
    if (attached && identical(_link.pane, this)) _link.pane = null;
    _link = value;
    if (attached) _link.pane = this;
    markNeedsPaint();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTestSelf(Offset position) => false;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _link.pane = this;
    _plate.addListener(markNeedsPaint);
    _follow();
  }

  @override
  void detach() {
    if (identical(_link.pane, this)) _link.pane = null;
    _plate.removeListener(markNeedsPaint);
    _unfollow();
    super.detach();
  }

  @override
  void dispose() {
    _fallbackPainter?.dispose();
    super.dispose();
  }

  /// The pane's place in what the pictures show, or null while that is
  /// not on screen.
  Rect? _place() {
    final source = _plate.source;
    if (source == null || !source.attached || !attached) return null;
    final theirs = source.getTransformTo(null);
    if (theirs.invert() == 0) return null;
    return MatrixUtils.transformRect(
      theirs..multiply(getTransformTo(null)),
      Offset.zero & size,
    );
  }

  /// Called when the pane's parent painted: a move the pane did not paint
  /// for is drawn on the next frame.
  void movedMaybe() {
    if (_checking || _placed == null) return;
    final now = _place();
    if (now == null || now == _placed) return;
    _checking = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _checking = false;
      if (attached) markNeedsPaint();
    });
    SchedulerBinding.instance.scheduleFrame();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final rect = offset & size;
    final sharp = _plate.sharp, soft = _plate.soft;
    final onlyScrolled = _onlyScrolled;
    _clean = true;
    _onlyScrolled = false;
    Rect? place;
    if (sharp != null && soft != null) {
      place = onlyScrolled ? _scrolledPlace() : null;
      if (place == null) {
        place = _place();
        _found = place;
        _foundAt = (_scroll?.hasPixels ?? false) ? _scroll!.pixels : 0;
      }
    }
    final source = _plate.source;
    if (place == null || source == null || size.isEmpty) {
      _placed = null;
      _found = null;
      (_fallbackPainter ??= _fallback.createBoxPainter(
        markNeedsPaint,
      )).paint(context.canvas, offset, ImageConfiguration(size: size));
      return;
    }
    _placed = place;
    final covered = _link.frame?.coveredTop() ?? 0;
    if (covered >= size.height - .5) return;
    final drawArea = covered > 0
        ? Rect.fromLTRB(rect.left, rect.top + covered, rect.right, rect.bottom)
        : rect;
    final scale = place.width / size.width;
    // Where the pane is flat whatever its corners, as the shader works
    // its bevel out: half its size less the widest the bevel gets.
    final limit = size.shortestSide / 2;
    final bevel = math.min(22.0, limit * .65);
    final widest = math.min(
      math.max(
        math.max(
          math.max(_radius.topLeft.x, _radius.topRight.x),
          math.max(_radius.bottomRight.x, _radius.bottomLeft.x),
        ),
        bevel,
      ),
      limit,
    );
    _shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, place.left)
      ..setFloat(3, place.top)
      ..setFloat(4, scale)
      ..setFloat(5, place.height / size.height)
      ..setFloat(6, source.size.width)
      ..setFloat(7, source.size.height)
      ..setFloat(8, _radius.topLeft.x)
      ..setFloat(9, _radius.topRight.x)
      ..setFloat(10, _radius.bottomRight.x)
      ..setFloat(11, _radius.bottomLeft.x)
      ..setFloat(12, _ratio * scale)
      ..setFloat(13, _tint.r)
      ..setFloat(14, _tint.g)
      ..setFloat(15, _tint.b)
      ..setFloat(16, _tint.a)
      ..setFloat(17, _frost)
      ..setFloat(18, _flipped ? 1 : 0)
      ..setFloat(19, 0)
      ..setFloat(20, size.width / 2 - widest)
      ..setFloat(21, size.height / 2 - widest)
      ..setFloat(22, 0)
      // Smoothed between their pixels: both pictures are smaller than
      // the screen.
      ..setImageSampler(0, sharp!, filterQuality: FilterQuality.low)
      ..setImageSampler(1, soft!, filterQuality: FilterQuality.low);
    context.canvas.drawRect(drawArea, _shaderPaint..shader = _shader);
  }
}

/// A glass card's content, with corners of [radius]: what [UnderGlass] draws
/// in it lies under the card's bevel and rim. Where the card is not glass,
/// this does nothing.
class GlassFrame extends SingleChildRenderObjectWidget {
  const GlassFrame({super.key, required this.radius, super.child});

  final BorderRadius radius;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlassFrame(radius, _GlassBodyScope.maybeOf(context));

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) => (renderObject as _RenderGlassFrame)
    ..radius = radius
    ..link = _GlassBodyScope.maybeOf(context);
}

class _RenderGlassFrame extends RenderProxyBox {
  _RenderGlassFrame(this._radius, this._link);

  final _under = <_RenderUnderGlass>{};
  _GlassPaneLink? _link;

  set link(_GlassPaneLink? value) {
    if (value == _link) return;
    if (attached && identical(_link?.frame, this)) _link?.frame = null;
    _link = value;
    if (attached) {
      _link?.frame = this;
      _link?.pane?.markNeedsPaint();
    }
  }

  BorderRadius _radius;
  BorderRadius get radius => _radius;
  set radius(BorderRadius value) {
    if (value == _radius) return;
    _radius = value;
    for (final o in _under) {
      o.markNeedsPaint();
    }
    _underChanged();
  }

  void _underChanged() => _link?.pane?.markNeedsPaint();

  /// How far from the top of the frame an opaque [UnderGlass] covers its
  /// full width, so the glass pane behind it can skip shading what never
  /// shows through.
  double coveredTop() {
    if (_glassLoaded == null || !hasSize || size.isEmpty || _under.isEmpty) {
      return 0;
    }
    final minHeight = math.max(_radius.topLeft.y, _radius.topRight.y) + 1;
    var covered = 0.0;
    for (final u in _under) {
      if (!u.attached || !u.hasSize || u.size.isEmpty) continue;
      if ((u.size.width - size.width).abs() > .5) continue;
      final at = MatrixUtils.transformPoint(
        u.getTransformTo(this),
        Offset.zero,
      );
      if (at.dx.abs() > .5 || at.dy.abs() > .5) continue;
      if ((u.size.height - size.height).abs() <= .5) return size.height;
      if (u.size.height > minHeight) {
        covered = math.max(covered, u.size.height - 1);
      }
    }
    return covered;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _link?.frame = this;
  }

  @override
  void detach() {
    if (identical(_link?.frame, this)) _link?.frame = null;
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    for (final o in _under) {
      o.movedMaybe();
    }
  }
}

/// A picture that covers part of a glass card, such as a sky, drawn by
/// [painter] under the card's glass instead of over it: the bevel and the
/// rim catch the light on it as on the rest of the card. Away from a
/// [GlassFrame], or without the shaders, it is only the picture.
class UnderGlass extends LeafRenderObjectWidget {
  const UnderGlass({super.key, required this.painter, this.moving});

  final CustomPainter painter;

  /// Draws the picture in motion, again each time it says so. [painter] is
  /// the same picture holding still, which the light on the edges is worked
  /// out from once.
  final CustomPainter? moving;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderUnderGlass(
    painter,
    moving,
    MediaQuery.devicePixelRatioOf(context),
  );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) => (renderObject as _RenderUnderGlass)
    ..painter = painter
    ..moving = moving
    ..ratio = MediaQuery.devicePixelRatioOf(context);
}

/// Paints into a layer of its own, so a clock that ticks over it does not
/// draw it again.
class _RenderUnderGlass extends RenderBox {
  _RenderUnderGlass(this._painter, this._moving, this._ratio);

  CustomPainter _painter;
  CustomPainter? _moving;
  double _ratio;
  _RenderGlassFrame? _frame;
  ui.FragmentShader? _shader;

  /// The picture, kept while [painter] draws the same at the same size.
  ui.Image? _picture;

  /// The light on the glass over a picture in motion, to draw over it, and
  /// where in the frame it was worked out for.
  ui.Image? _light;
  Rect? _lightPlaced;

  /// Where it was in its frame and how large that was when it last painted.
  Rect? _placed;
  bool _checking = false;
  bool _disposed = false;
  bool _drawingPicture = false;
  bool _drawingLight = false;
  int _pictureTicket = 0;
  int _lightTicket = 0;

  set painter(CustomPainter value) {
    final old = _painter;
    _painter = value;
    if (value.runtimeType == old.runtimeType && !value.shouldRepaint(old)) {
      return;
    }
    _dropPicture();
    markNeedsPaint();
  }

  set moving(CustomPainter? value) {
    final old = _moving;
    if (value == old) return;
    if (attached) {
      old?.removeListener(markNeedsPaint);
      value?.addListener(markNeedsPaint);
    }
    _moving = value;
    if ((value == null) != (old == null)) _dropPicture();
    markNeedsPaint();
  }

  set ratio(double value) {
    if (value == _ratio) return;
    _ratio = value;
    _dropPicture();
    markNeedsPaint();
  }

  void _dropPicture() {
    _pictureTicket++;
    _lightTicket++;
    _drawingPicture = false;
    _drawingLight = false;
    _picture?.dispose();
    _light?.dispose();
    _picture = _light = null;
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performResize() {
    final old = hasSize ? size : null;
    super.performResize();
    if (size != old) {
      _dropPicture();
      _frame?._underChanged();
    }
  }

  @override
  bool hitTestSelf(Offset position) => false;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    RenderObject? above = parent;
    while (above != null && above is! _RenderGlassFrame) {
      above = above.parent;
    }
    _frame = above as _RenderGlassFrame?;
    _frame?._under.add(this);
    _frame?._underChanged();
    _moving?.addListener(markNeedsPaint);
    if (_frame != null && _glassLoaded == null) {
      unawaited(
        _glass.then((loaded) {
          if (loaded != null && attached) {
            markNeedsPaint();
            _frame?._underChanged();
          }
        }),
      );
    }
  }

  @override
  void detach() {
    _moving?.removeListener(markNeedsPaint);
    final frame = _frame;
    frame?._under.remove(this);
    _frame = null;
    frame?._underChanged();
    super.detach();
  }

  @override
  void dispose() {
    _disposed = true;
    _dropPicture();
    _shader?.dispose();
    super.dispose();
  }

  /// Its place in the frame and the frame's size, as one rectangle.
  Rect _place(_RenderGlassFrame frame) =>
      MatrixUtils.transformPoint(getTransformTo(frame), Offset.zero) &
      frame.size;

  /// Called when the frame painted: where a card above it in a stack came
  /// or went, or the card got taller, its edges are drawn on the next frame.
  void movedMaybe() {
    final frame = _frame;
    if (_checking || frame == null || _placed == null) return;
    if (_place(frame) == _placed) return;
    _checking = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _checking = false;
      if (attached) {
        markNeedsPaint();
        _frame?._underChanged();
      }
    });
    SchedulerBinding.instance.scheduleFrame();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    final canvas = context.canvas;
    final frame = _frame, glass = _glassLoaded;
    if (frame == null || glass == null) {
      canvas
        ..save()
        ..translate(offset.dx, offset.dy);
      (_moving ?? _painter).paint(canvas, size);
      canvas.restore();
      return;
    }
    final placed = _placed = _place(frame);
    final at = placed.topLeft;
    final moving = _moving;
    if (!_imagesAtOnce && _picture == null) {
      _requestPictureAsync();
      canvas
        ..save()
        ..translate(offset.dx, offset.dy)
        ..clipRRect(frame.radius.toRRect(-at & placed.size));
      (moving ?? _painter).paint(canvas, size);
      canvas.restore();
      return;
    }
    if (moving == null) {
      canvas
        ..save()
        ..translate(offset.dx - at.dx, offset.dy - at.dy)
        ..drawRect(at & size, Paint()..shader = _glazed(glass, placed, 1))
        ..restore();
      return;
    }
    // The light on the edges hardly changes as the picture moves, so it is
    // worked out once and drawn over it. A new offscreen picture and the
    // shader for each step would cost a slow GPU most of a frame.
    if (_lightPlaced != placed) {
      _lightTicket++;
      _drawingLight = false;
      _light?.dispose();
      _light = null;
      _lightPlaced = placed;
    }
    if (!_imagesAtOnce && _light == null) {
      _requestLightAsync(glass, placed);
      canvas
        ..save()
        ..translate(offset.dx, offset.dy)
        ..clipRRect(frame.radius.toRRect(-at & placed.size));
      moving.paint(canvas, size);
      canvas.restore();
      return;
    }
    final light = _light ??= _draw(
      (canvas) => canvas
        ..translate(-at.dx, -at.dy)
        ..drawRect(at & size, Paint()..shader = _glazed(glass, placed, 2)),
    );
    canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..save()
      ..clipRRect(frame.radius.toRRect(-at & placed.size));
    moving.paint(canvas, size);
    canvas
      ..restore()
      ..drawImageRect(
        light,
        Offset.zero & Size(light.width.toDouble(), light.height.toDouble()),
        Offset.zero & size,
        _lightPaint,
      )
      ..restore();
  }

  void _requestPictureAsync() {
    if (_drawingPicture || size.isEmpty) return;
    _drawingPicture = true;
    final ticket = ++_pictureTicket;
    final picture = _record((canvas) => _painter.paint(canvas, size));
    final w = math.max(1, (size.width * _ratio).round());
    final h = math.max(1, (size.height * _ratio).round());
    _glassAsyncPending++;
    unawaited(() async {
      try {
        final image = await picture.toImage(w, h);
        if (_disposed || ticket != _pictureTicket) {
          image.dispose();
          return;
        }
        _drawingPicture = false;
        _picture?.dispose();
        _picture = image;
        if (attached) {
          markNeedsPaint();
          _frame?._underChanged();
        }
      } catch (_) {
        if (ticket == _pictureTicket) _drawingPicture = false;
      } finally {
        picture.dispose();
        _glassAsyncPending--;
      }
    }());
  }

  void _requestLightAsync(_Glass glass, Rect placed) {
    if (_drawingLight || size.isEmpty || _picture == null) return;
    _drawingLight = true;
    final ticket = ++_lightTicket;
    final at = placed.topLeft;
    final picture = _record(
      (canvas) => canvas
        ..translate(-at.dx, -at.dy)
        ..drawRect(at & size, Paint()..shader = _glazed(glass, placed, 2)),
    );
    final w = math.max(1, (size.width * _ratio).round());
    final h = math.max(1, (size.height * _ratio).round());
    _glassAsyncPending++;
    unawaited(() async {
      try {
        final image = await picture.toImage(w, h);
        if (_disposed || ticket != _lightTicket) {
          image.dispose();
          return;
        }
        _drawingLight = false;
        _light?.dispose();
        _light = image;
        if (attached) markNeedsPaint();
      } catch (_) {
        if (ticket == _lightTicket) _drawingLight = false;
      } finally {
        picture.dispose();
        _glassAsyncPending--;
      }
    }());
  }

  static final _lightPaint = Paint()..filterQuality = FilterQuality.low;

  /// The card's own pane with the picture as it is under it, so only the
  /// light on the glass's edges is added: [art] 1 for both and 2 for that
  /// light alone.
  ui.FragmentShader _glazed(_Glass glass, Rect placed, double art) {
    final at = placed.topLeft, radius = _frame!.radius;
    final picture = _picture ??= _draw(
      (canvas) => _painter.paint(canvas, size),
    );
    final shader = _shader ??= glass.program.fragmentShader();
    return shader
      ..setFloat(0, placed.width)
      ..setFloat(1, placed.height)
      ..setFloat(2, -at.dx)
      ..setFloat(3, -at.dy)
      ..setFloat(4, 1)
      ..setFloat(5, 1)
      ..setFloat(6, size.width)
      ..setFloat(7, size.height)
      ..setFloat(8, radius.topLeft.x)
      ..setFloat(9, radius.topRight.x)
      ..setFloat(10, radius.bottomRight.x)
      ..setFloat(11, radius.bottomLeft.x)
      ..setFloat(12, _ratio)
      ..setFloat(13, 0)
      ..setFloat(14, 0)
      ..setFloat(15, 0)
      ..setFloat(16, 0)
      ..setFloat(17, 0)
      ..setFloat(18, glass.flipped ? 1 : 0)
      ..setFloat(19, 0)
      ..setFloat(20, 0)
      ..setFloat(21, 0)
      ..setFloat(22, art)
      ..setImageSampler(0, picture, filterQuality: FilterQuality.low)
      ..setImageSampler(1, picture, filterQuality: FilterQuality.low);
  }

  ui.Picture _record(void Function(Canvas) paint) {
    final recorder = ui.PictureRecorder();
    paint(Canvas(recorder)..scale(_ratio));
    return recorder.endRecording();
  }

  ui.Image _draw(void Function(Canvas) paint) {
    final drawn = _record(paint);
    try {
      return drawn.toImageSync(
        math.max(1, (size.width * _ratio).round()),
        math.max(1, (size.height * _ratio).round()),
      );
    } finally {
      drawn.dispose();
    }
  }
}
