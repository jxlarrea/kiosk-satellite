import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:path_parsing/path_parsing.dart';

import '../compass/compass_touch_claims.dart';
import '../mdi_icon.dart';
import 'dashboard_skins.dart';
import 'template_expr.dart';

/// A drawing in a template: a list of drawing operations, such as rings,
/// paths, text and icons, whose values bind to the card's state with the
/// expressions of [TemplateValue] and to animation channels the app runs
/// itself. Flutter paints it at the display's frame rate. Nothing reaches
/// a plugin per frame: a plugin changes a drawing by publishing new data,
/// and the app animates between what it has.
///
/// The block's keys:
///
/// * `ops`: the operations, or an expression that gives them, such as
///   `=data.scene` for a drawing a plugin publishes.
/// * `view_box`: `[width, height]` the operations are drawn in, fitted to
///   the block by `fit` (`contain`, `cover` or `fill`). Without it they
///   are drawn in the block's own logical pixels, `box.w` by `box.h`.
/// * `channels`: animations by name, read as `anim.<name>`: `loop` (a
///   value from `from` to `to` every `period` milliseconds while `while`
///   holds), `wave` (between `min` and `max` and back every `period`) and
///   `follow` (eases to the value of `follow` over `duration`).
///
/// Each operation has a `type` and may have `visible` and `opacity`:
///
/// * `rect` x, y, w, h, r. `circle` cx, cy, r. `line` x1, y1, x2, y2.
/// * `arc` cx, cy, r, start, sweep: degrees clockwise from 3 o'clock.
/// * `poly` points (`[x, y, x, y...]` or `[[x, y]...]`), closed, smooth.
/// * `path` d, SVG path data.
/// * `text` x, y, text, size, weight, align (`start`, `center`, `end`),
///   baseline (`top`, `middle`, `bottom`).
/// * `icon` cx, cy, size, icon. `image` x, y, w, h, src (`asset:<file>`),
///   fit, r.
/// * `group` ops, translate `[x, y]`, rotate (degrees), scale, origin
///   `[x, y]`, clip (`{x, y, w, h, r}` or `{cx, cy, r}`).
/// * `repeat` items, as, ops: once per item, with `<as>` and `index`.
/// * `hit` a place to touch, x, y, w, h or cx, cy, r: `tap` and `hold`
///   actions, and `drag` {axis (`x`, `y` or `angle`), min, max, step,
///   value, start, sweep, on_change} whose value reads as
///   `input.<name>` while the finger moves.
///
/// Shapes take `fill` (a color or `{gradient}`), `stroke`, `width`, `cap`
/// and `blur`, a soft glow left out on small devices.
class VectorView extends StatefulWidget {
  const VectorView({
    super.key,
    required this.block,
    required this.scope,
    required this.run,
    this.ask,
    this.asset,
    this.small = false,
    this.fontFamily,
  });

  final Map block;

  /// What the drawing's expressions read, besides `anim`, `input` and
  /// `box`.
  final TemplateScope scope;

  /// Runs a tap's, hold's or drag's action, its expressions worked out.
  final void Function(Map<String, Object?> action) run;

  /// Asks for what a tap's or hold's `input` describes, then runs the
  /// action the second argument makes of the answer. Null for a drawing
  /// whose actions ask nothing: an `input` is then left aside.
  final void Function(
    Map<String, Object?> input,
    Map<String, Object?>? Function(String? value) then,
  )?
  ask;
  final String Function(String name)? asset;

  /// A device with about 1 GB of memory: glows are left out.
  final bool small;
  final String? fontFamily;

  @override
  State<VectorView> createState() => _VectorViewState();
}

/// A channel's state between frames.
class _Channel {
  _Channel(this.spec);
  Map spec;

  // A loop or wave: where in its period it stands, from 0 to 1.
  bool running = false;
  Duration startedAt = Duration.zero;
  double phase = 0;

  // A follow: easing from [from] to [to] since [startedAt].
  double? from;
  double? to;
}

class _VectorViewState extends State<VectorView>
    with SingleTickerProviderStateMixin {
  final _frame = ValueNotifier<int>(0);
  late final Ticker _ticker = createTicker((_) => _frame.value++);
  final _channels = <String, _Channel>{};
  final _hits = _Hits();

  /// What a finger is setting, by the hit's name, shown until the state
  /// catches up.
  final _input = <String, double>{};
  Timer? _inputDone;
  _Hit? _dragging;

  @override
  void dispose() {
    _recording.dispose();
    _ticker.dispose();
    _frame.dispose();
    _inputDone?.cancel();
    super.dispose();
  }

  /// The time of the frame being drawn, so every value of a frame agrees
  /// and the animations keep to the display's clock.
  Duration get _now => SchedulerBinding.instance.currentSystemFrameTimeStamp;

  /// Brings the channels up to date with what the block and the state say
  /// now, and runs the ticker only while something moves.
  void _update(TemplateScope scope) {
    final specs = widget.block['channels'];
    final now = _now;
    final seen = <String>{};
    var moving = false;
    if (specs is Map) {
      for (final MapEntry(:key, :value) in specs.entries) {
        if (key is! String || value is! Map) continue;
        seen.add(key);
        final c = _channels[key] ??= _Channel(value);
        c.spec = value;
        if (value.containsKey('follow')) {
          final target = toNum(TemplateValue.cached(value['follow']).of(scope));
          final t = target?.toDouble();
          if (t == null) continue;
          if (c.to == null) {
            c
              ..from = t
              ..to = t;
          } else if (c.to != t) {
            c
              ..from = _follow(c, now)
              ..to = t
              ..startedAt = now;
          }
          if (now - c.startedAt < _duration(value, 400)) moving = true;
        } else {
          final on =
              !value.containsKey('while') ||
              truthy(TemplateValue.cached(value['while']).of(scope));
          if (on && !c.running) {
            c
              ..running = true
              ..startedAt = now;
          } else if (!on && c.running) {
            c
              ..phase = _phase(c, now)
              ..running = false;
          }
          if (c.running) moving = true;
        }
      }
    }
    _channels.removeWhere((k, _) => !seen.contains(k));
    if (_dragging != null) moving = true;
    if (moving && !_ticker.isActive) {
      _ticker.start();
    } else if (!moving && _ticker.isActive) {
      _ticker.stop();
    }
  }

  Duration _duration(Map spec, int fallback) => Duration(
    milliseconds: (toNum(spec['duration']) ?? fallback).toInt().clamp(0, 10000),
  );

  double _phase(_Channel c, Duration now) {
    if (!c.running) return c.phase;
    final period = (toNum(c.spec['period']) ?? 1000).toDouble().clamp(
      16,
      600000,
    );
    final t = (now - c.startedAt).inMicroseconds / 1000 / period;
    return (c.phase + t) % 1;
  }

  double _follow(_Channel c, Duration now) {
    final from = c.from ?? 0, to = c.to ?? 0;
    final d = _duration(c.spec, 400).inMicroseconds;
    if (d <= 0) return to;
    final t = ((now - c.startedAt).inMicroseconds / d).clamp(0.0, 1.0);
    return from + (to - from) * Curves.easeOutCubic.transform(t);
  }

  /// The channels' values at this frame, for `anim`, and whether any still
  /// moves: a follow that arrived lets the ticker stop.
  Map<String, double> _values() {
    final now = _now;
    final out = <String, double>{};
    var moving = _dragging != null;
    for (final MapEntry(:key, value: c) in _channels.entries) {
      final spec = c.spec;
      if (spec.containsKey('follow')) {
        out[key] = _follow(c, now);
        if (now - c.startedAt < _duration(spec, 400)) moving = true;
        continue;
      }
      final p = _phase(c, now);
      if (c.running) moving = true;
      if (spec.containsKey('wave')) {
        final lo = (toNum(spec['min']) ?? 0).toDouble();
        final hi = (toNum(spec['max']) ?? 1).toDouble();
        out[key] = lo + (hi - lo) * (.5 - .5 * math.cos(2 * math.pi * p));
      } else {
        final from = (toNum(spec['from']) ?? 0).toDouble();
        final to = (toNum(spec['to']) ?? 1).toDouble();
        out[key] = from + (to - from) * p;
      }
    }
    if (!moving && _ticker.isActive) {
      // Stopped after this frame is drawn, not inside it.
      scheduleMicrotask(() {
        if (mounted && _ticker.isActive && !_stillMoving()) _ticker.stop();
      });
    }
    return out;
  }

  bool _stillMoving() {
    if (_dragging != null) return true;
    final now = _now;
    for (final c in _channels.values) {
      if (c.spec.containsKey('follow')) {
        if (now - c.startedAt < _duration(c.spec, 400)) return true;
      } else if (c.running) {
        return true;
      }
    }
    return false;
  }

  // ── Touch ──

  void _tap(Offset at, String kind) {
    final hit = _hits.at(at, (h) => h.op[kind] is Map);
    if (hit == null) return;
    final action = hit.op[kind] as Map;
    // An action that asks for a text, a date or a time first is worked
    // out once it has the answer, which it reads as `value`.
    final input = action['input'];
    final ask = widget.ask;
    if (input is Map && ask != null) {
      final rest = {...action}..remove('input');
      final scope = hit.scope;
      ask(
        _resolve(input, scope),
        (value) =>
            mounted ? _resolve(rest, _Locals(scope, {'value': value})) : null,
      );
      return;
    }
    widget.run(_resolve(action, hit.scope));
  }

  void _dragStart(Offset at) {
    final hit = _hits.at(at, (h) => h.op['drag'] is Map);
    if (hit == null) return;
    _dragging = hit;
    _inputDone?.cancel();
    _dragMove(at);
    if (!_ticker.isActive) _ticker.start();
  }

  void _dragMove(Offset at) {
    final hit = _dragging;
    if (hit == null) return;
    final drag = hit.op['drag'] as Map;
    num? v(String key) => toNum(TemplateValue.cached(drag[key]).of(hit.scope));
    final min = (v('min') ?? 0).toDouble(), max = (v('max') ?? 100).toDouble();
    final local = hit.toLocal(at);
    double f;
    switch (drag['axis']) {
      case 'angle':
        final c = hit.center;
        final start = (v('start') ?? 135).toDouble();
        final sweep = (v('sweep') ?? 270).toDouble();
        var a = math.atan2(local.dy - c.dy, local.dx - c.dx) * 180 / math.pi;
        a = (a - start) % 360;
        if (a < 0) a += 360;
        // Past the end of the sweep: the nearer end.
        if (a > sweep) a = a - sweep < 360 - a ? sweep : 0;
        f = sweep == 0 ? 0 : a / sweep;
      case 'y':
        final r = hit.rect;
        f = r.height == 0 ? 0 : 1 - (local.dy - r.top) / r.height;
      default:
        final r = hit.rect;
        f = r.width == 0 ? 0 : (local.dx - r.left) / r.width;
    }
    var x = min + (max - min) * f.clamp(0.0, 1.0);
    final step = v('step');
    if (step != null && step > 0) x = (x / step).round() * step.toDouble();
    final name = '${hit.op['name'] ?? ''}';
    _input[name] = x.clamp(math.min(min, max), math.max(min, max));
    _frame.value++;
  }

  void _dragEnd() {
    final hit = _dragging;
    _dragging = null;
    if (hit == null) return;
    final name = '${hit.op['name'] ?? ''}';
    final value = _input[name];
    final change = (hit.op['drag'] as Map)['on_change'];
    if (value != null && change is Map) {
      widget.run(_resolve(change, _Locals(hit.scope, {'value': value})));
    }
    // The finger's value until the state arrives, as the sliders keep it.
    _inputDone?.cancel();
    _inputDone = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      _input.remove(name);
      _frame.value++;
    });
  }

  Map<String, Object?> _resolve(Map a, TemplateScope scope) => {
    for (final e in a.entries)
      '${e.key}': switch (e.value) {
        final Map m => _resolve(m, scope),
        final List l => [
          for (final x in l)
            x is Map ? _resolve(x, scope) : TemplateValue.cached(x).of(scope),
        ],
        final v => TemplateValue.cached(v).of(scope),
      },
  };

  /// The parts of the drawing that do not move, recorded once a build.
  _Recording _recording = _Recording();

  @override
  Widget build(BuildContext context) {
    // A build brings new state or data: what was recorded is drawn again.
    _recording.dispose();
    _recording = _Recording();
    final scope = _Memo(widget.scope);
    _update(scope);
    final viewBox = widget.block['view_box'];
    final box = viewBox is List && viewBox.length == 2
        ? Size(
            toNum(viewBox[0])?.toDouble() ?? 100,
            toNum(viewBox[1])?.toDouble() ?? 100,
          )
        : null;
    final touch = _touches(widget.block);
    Widget paint = LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest.isFinite
            ? constraints.biggest
            : box ?? const Size(100, 100);
        return CustomPaint(
          size: size,
          painter: _VectorPainter(
            block: widget.block,
            scope: scope,
            viewBox: box,
            fit: '${widget.block['fit'] ?? 'contain'}',
            values: _values,
            input: _input,
            hits: _hits,
            asset: widget.asset,
            small: widget.small,
            fontFamily: widget.fontFamily,
            repaint: _frame,
            onIcon: () {
              if (mounted) setState(() {});
            },
            recording: _recording,
          ),
        );
      },
    );
    if (touch.tap || touch.hold || touch.drag) {
      paint = _HitFilter(
        test: (p) => _hits.at(p, (_) => true) != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: touch.tap ? (d) => _tap(d.localPosition, 'tap') : null,
          onLongPressStart: touch.hold
              ? (d) => _tap(d.localPosition, 'hold')
              : null,
          onPanStart: touch.drag ? (d) => _dragStart(d.localPosition) : null,
          onPanUpdate: touch.drag ? (d) => _dragMove(d.localPosition) : null,
          onPanEnd: touch.drag ? (_) => _dragEnd() : null,
          onPanCancel: touch.drag ? _dragEnd : null,
          child: paint,
        ),
      );
      if (touch.drag) paint = CompassClaimTouches(child: paint);
    }
    return paint;
  }

  /// Which kinds of touch the drawing's hits take, from its operations as
  /// written: a drawing whose ops come from data takes all of them.
  ({bool tap, bool hold, bool drag}) _touches(Map block) {
    var tap = false, hold = false, drag = false;
    void walk(Object? ops) {
      if (ops is String) {
        tap = hold = drag = true;
        return;
      }
      if (ops is! List) return;
      for (final op in ops) {
        if (op is! Map) continue;
        if (op['type'] == 'hit') {
          tap |= op['tap'] is Map;
          hold |= op['hold'] is Map;
          drag |= op['drag'] is Map;
        }
        walk(op['ops']);
      }
    }

    walk(block['ops']);
    return (tap: tap, hold: hold, drag: drag);
  }
}

// ── Scopes ─────────────────────────────────────────────────────────

/// The card's scope with each name read once per build, since a drawing
/// reads the same names every frame.
class _Memo implements TemplateScope, TemplateFailures {
  _Memo(this.parent);
  final TemplateScope parent;
  final _names = <String, Object?>{};

  @override
  void failed(String expression, String error) {
    if (parent case final TemplateFailures to) to.failed(expression, error);
  }

  @override
  Object? name(String name) => _names.containsKey(name)
      ? _names[name]
      : (_names[name] = parent.name(name));

  @override
  Object? call(String fn, List<Object?> args) => parent.call(fn, args);
}

/// [parent] with [locals] over it: a repeat's item, a frame's channels or
/// a drag's value.
class _Locals implements TemplateScope, TemplateFailures {
  _Locals(this.parent, this.locals);
  final TemplateScope parent;
  final Map<String, Object?> locals;

  @override
  void failed(String expression, String error) {
    if (parent case final TemplateFailures to) to.failed(expression, error);
  }

  @override
  Object? name(String name) =>
      locals.containsKey(name) ? locals[name] : parent.name(name);

  @override
  Object? call(String fn, List<Object?> args) => parent.call(fn, args);
}

// ── Parsed operations ──────────────────────────────────────────────

/// Each op's values parsed once, by the op's map.
final _parsedOps = Expando<Map<String, TemplateValue>>();

TemplateValue _value(Map op, String key) =>
    (_parsedOps[op] ??= {})[key] ??= TemplateValue(op[key]);

/// SVG path data parsed, the last 256 kept: drawings from data may bring
/// new paths, which must not pile up.
final _paths = <String, ui.Path>{};

ui.Path _svgPath(String d) {
  final kept = _paths.remove(d);
  if (kept != null) return _paths[d] = kept;
  final writer = _PathWriter();
  try {
    writeSvgPathDataToPath(d, writer);
  } catch (_) {
    // Path data that does not parse draws what it had so far.
  }
  if (_paths.length >= 256) _paths.remove(_paths.keys.first);
  return _paths[d] = writer.path;
}

class _PathWriter extends PathProxy {
  final path = ui.Path();
  @override
  void moveTo(double x, double y) => path.moveTo(x, y);
  @override
  void lineTo(double x, double y) => path.lineTo(x, y);
  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) => path.cubicTo(x1, y1, x2, y2, x3, y3);
  @override
  void close() => path.close();
}

// ── Recording ──────────────────────────────────────────────────────

/// Whether [node], an operation or a value in one, reads `anim` or `input`
/// and so changes from frame to frame.
bool _moves(Object? node) {
  if (node is String) return node.startsWith('=') && _moving.hasMatch(node);
  if (node is Map) {
    return _movesCache[node] ??= node.values.any(_moves);
  }
  if (node is List) return node.any(_moves);
  return false;
}

final _moving = RegExp(r'\b(anim|input)\b');
final _movesCache = Expando<bool>();

/// A run of top level operations side by side that all move or all keep
/// still, the second kind recorded as a picture.
class _Run {
  _Run(this.ops);
  final List<Object?> ops;
  ui.Picture? picture;
  final hits = <_Hit>[];
}

/// The runs of one build's drawing, recorded at the size they were drawn.
class _Recording {
  Object? _ops;
  Size? _size;
  List<_Run> _runs = const [];

  List<_Run> runsFor(Object? ops, Size size, void Function(_Run) record) {
    if (identical(ops, _ops) && size == _size) return _runs;
    _dropPictures();
    _ops = ops;
    _size = size;
    final runs = <_Run>[];
    if (ops is List) {
      bool? moving;
      for (final op in ops) {
        final m = _moves(op);
        if (moving != m) runs.add(_Run([]));
        moving = m;
        runs.last.ops.add(op);
      }
      for (final run in runs) {
        if (!_moves(run.ops)) record(run);
      }
    }
    return _runs = runs;
  }

  void _dropPictures() {
    for (final run in _runs) {
      run.picture?.dispose();
    }
  }

  void dispose() {
    _dropPictures();
    _runs = const [];
  }
}

// ── Hits ───────────────────────────────────────────────────────────

/// A place to touch as the last frame drew it.
class _Hit {
  _Hit(this.op, this.scope, this.transform, this.rect, this.circle);
  final Map op;
  final TemplateScope scope;

  /// From the drawing's coordinates to the widget's.
  final Matrix4 transform;
  final Rect rect;

  /// A round hit's radius, or null for a rectangle.
  final double? circle;

  Offset get center => rect.center;

  Offset toLocal(Offset widgetPoint) {
    final inverse = Matrix4.tryInvert(transform);
    return inverse == null
        ? widgetPoint
        : MatrixUtils.transformPoint(inverse, widgetPoint);
  }

  bool contains(Offset widgetPoint) {
    final p = toLocal(widgetPoint);
    final r = circle;
    if (r != null) return (p - rect.center).distance <= r;
    return rect.contains(p);
  }
}

class _Hits {
  List<_Hit> list = const [];

  /// The topmost hit at [p] that [want] takes.
  _Hit? at(Offset p, bool Function(_Hit) want) {
    for (final h in list.reversed) {
      if (want(h) && h.contains(p)) return h;
    }
    return null;
  }
}

/// Lets touches through to the card only where the drawing has no hit.
class _HitFilter extends SingleChildRenderObjectWidget {
  const _HitFilter({required this.test, super.child});
  final bool Function(Offset) test;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHitFilter(test);

  @override
  void updateRenderObject(BuildContext context, _RenderHitFilter render) =>
      render.test = test;
}

class _RenderHitFilter extends RenderProxyBox {
  _RenderHitFilter(this.test);
  bool Function(Offset) test;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      test(position) && super.hitTest(result, position: position);
}

// ── Painting ───────────────────────────────────────────────────────

class _VectorPainter extends CustomPainter {
  _VectorPainter({
    required this.block,
    required this.scope,
    required this.viewBox,
    required this.fit,
    required this.values,
    required this.input,
    required this.hits,
    required this.asset,
    required this.small,
    required this.fontFamily,
    required this.onIcon,
    required this.recording,
    required Listenable repaint,
  }) : super(repaint: repaint);

  /// The parts that do not move, recorded for this build.
  final _Recording recording;

  final Map block;
  final TemplateScope scope;
  final Size? viewBox;
  final String fit;
  final Map<String, double> Function() values;
  final Map<String, double> input;
  final _Hits hits;
  final String Function(String name)? asset;
  final bool small;
  final String? fontFamily;
  final VoidCallback onIcon;

  /// Laid out text, kept while its words and style stay.
  final _texts = <String, TextPainter>{};
  int _ops = 0;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = _Locals(scope, {
      'anim': values(),
      'input': Map<String, double>.of(input),
      'box': {
        'w': viewBox?.width ?? size.width,
        'h': viewBox?.height ?? size.height,
      },
    });
    final base = Matrix4.identity();
    final box = viewBox;
    if (box != null && box.width > 0 && box.height > 0) {
      var sx = size.width / box.width, sy = size.height / box.height;
      if (fit == 'contain') sx = sy = math.min(sx, sy);
      if (fit == 'cover') sx = sy = math.max(sx, sy);
      base
        ..translateByDouble(
          (size.width - box.width * sx) / 2,
          (size.height - box.height * sy) / 2,
          0,
          1,
        )
        ..scaleByDouble(sx, sy, 1, 1);
    }
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.transform(base.storage);
    final found = <_Hit>[];
    final ops = _value(block, 'ops').of(frame);
    final runs = recording.runsFor(ops, size, (run) {
      // What does not move is recorded once and played back each frame.
      final recorder = ui.PictureRecorder();
      _ops = 0;
      _draw(Canvas(recorder), run.ops, frame, base, run.hits);
      run.picture = recorder.endRecording();
    });
    _ops = 0;
    for (final run in runs) {
      final picture = run.picture;
      if (picture != null) {
        canvas.drawPicture(picture);
        found.addAll(run.hits);
      } else {
        _draw(canvas, run.ops, frame, base, found);
      }
    }
    canvas.restore();
    hits.list = found;
  }

  void _draw(
    Canvas canvas,
    Object? ops,
    TemplateScope s,
    Matrix4 at,
    List<_Hit> found,
  ) {
    if (ops is! List) return;
    for (final op in ops) {
      // A drawing has at most 2000 operations a frame.
      if (op is! Map || ++_ops > 2000) continue;
      Object? v(String key) => _value(op, key).of(s);
      double? d(String key) => toNum(v(key))?.toDouble();
      if (op.containsKey('visible') && !truthy(v('visible'))) continue;
      final opacity = (d('opacity') ?? 1).clamp(0.0, 1.0);
      if (opacity <= 0) continue;
      final faded = opacity < 1;
      if (faded) {
        canvas.saveLayer(
          null,
          Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
        );
      }
      switch (op['type']) {
        case 'group':
          _group(canvas, op, s, at, found);
        case 'repeat':
          final items = v('items');
          final name = op['as'] is String ? op['as'] as String : 'item';
          if (items is List) {
            for (final (i, item) in items.take(200).indexed) {
              _draw(
                canvas,
                op['ops'],
                _Locals(s, {name: item, 'index': i}),
                at,
                found,
              );
            }
          }
        case 'hit':
          final r = d('r');
          final rect = r != null
              ? Rect.fromCircle(
                  center: Offset(d('cx') ?? 0, d('cy') ?? 0),
                  radius: r,
                )
              : Rect.fromLTWH(
                  d('x') ?? 0,
                  d('y') ?? 0,
                  d('w') ?? 0,
                  d('h') ?? 0,
                );
          found.add(_Hit(op, s, at.clone(), rect, r));
        case 'text':
          _text(canvas, op, s);
        case 'icon':
          _icon(canvas, op, s);
        case 'image':
          _image(canvas, op, s);
        default:
          final shape = _shape(op, s);
          if (shape != null) _paintShape(canvas, op, s, shape);
      }
      if (faded) canvas.restore();
    }
  }

  void _group(
    Canvas canvas,
    Map op,
    TemplateScope s,
    Matrix4 at,
    List<_Hit> found,
  ) {
    Object? v(String key) => _value(op, key).of(s);
    Offset? point(Object? x) => x is List && x.length == 2
        ? Offset(toNum(x[0])?.toDouble() ?? 0, toNum(x[1])?.toDouble() ?? 0)
        : null;
    final m = Matrix4.identity();
    final t = point(v('translate'));
    if (t != null) m.translateByDouble(t.dx, t.dy, 0, 1);
    final origin = point(v('origin')) ?? Offset.zero;
    final rotate = toNum(v('rotate'))?.toDouble();
    final scale = toNum(v('scale'))?.toDouble();
    if (rotate != null || scale != null) {
      m.translateByDouble(origin.dx, origin.dy, 0, 1);
      if (rotate != null) m.rotateZ(rotate * math.pi / 180);
      if (scale != null) m.scaleByDouble(scale, scale, 1, 1);
      m.translateByDouble(-origin.dx, -origin.dy, 0, 1);
    }
    canvas.save();
    canvas.transform(m.storage);
    final clip = v('clip');
    if (clip is Map) {
      double c(String k) => toNum(clip[k])?.toDouble() ?? 0;
      if (clip.containsKey('cx')) {
        canvas.clipPath(
          Path()..addOval(
            Rect.fromCircle(center: Offset(c('cx'), c('cy')), radius: c('r')),
          ),
        );
      } else {
        canvas.clipRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(c('x'), c('y'), c('w'), c('h')),
            Radius.circular(c('r')),
          ),
        );
      }
    }
    _draw(canvas, op['ops'], s, at.clone()..multiply(m), found);
    canvas.restore();
  }

  /// The op's outline as a path, or null for a type that has none.
  Path? _shape(Map op, TemplateScope s) {
    double d(String key, [double fallback = 0]) =>
        toNum(_value(op, key).of(s))?.toDouble() ?? fallback;
    switch (op['type']) {
      case 'rect':
        final rect = Rect.fromLTWH(d('x'), d('y'), d('w'), d('h'));
        final r = d('r');
        return Path()
          ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(r)));
      case 'circle':
        return Path()..addOval(
          Rect.fromCircle(center: Offset(d('cx'), d('cy')), radius: d('r')),
        );
      case 'arc':
        final rect = Rect.fromCircle(
          center: Offset(d('cx'), d('cy')),
          radius: d('r'),
        );
        return Path()..addArc(
          rect,
          d('start') * math.pi / 180,
          d('sweep', 360) * math.pi / 180,
        );
      case 'line':
        return Path()
          ..moveTo(d('x1'), d('y1'))
          ..lineTo(d('x2'), d('y2'));
      case 'poly':
        final points = _points(_value(op, 'points').of(s));
        if (points.length < 2) return null;
        final path = Path()..moveTo(points.first.dx, points.first.dy);
        if (truthy(_value(op, 'smooth').of(s)) && points.length > 2) {
          // Catmull-Rom through the points, as cubic curves.
          for (var i = 0; i < points.length - 1; i++) {
            final p0 = points[i == 0 ? 0 : i - 1], p1 = points[i];
            final p2 = points[i + 1];
            final p3 = points[i + 2 < points.length ? i + 2 : i + 1];
            final c1 = p1 + (p2 - p0) / 6, c2 = p2 - (p3 - p1) / 6;
            path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
          }
        } else {
          for (final p in points.skip(1)) {
            path.lineTo(p.dx, p.dy);
          }
        }
        if (truthy(_value(op, 'closed').of(s))) path.close();
        return path;
      case 'path':
        final data = _value(op, 'd').of(s);
        return data is String && data.length <= 20000 ? _svgPath(data) : null;
    }
    return null;
  }

  List<Offset> _points(Object? raw) {
    if (raw is! List) return const [];
    final out = <Offset>[];
    if (raw.isNotEmpty && raw.first is List) {
      for (final p in raw.take(2000)) {
        if (p is List && p.length >= 2) {
          final x = toNum(p[0]), y = toNum(p[1]);
          if (x != null && y != null) {
            out.add(Offset(x.toDouble(), y.toDouble()));
          }
        }
      }
    } else {
      for (var i = 0; i + 1 < raw.length && i < 4000; i += 2) {
        final x = toNum(raw[i]), y = toNum(raw[i + 1]);
        if (x != null && y != null) out.add(Offset(x.toDouble(), y.toDouble()));
      }
    }
    return out;
  }

  Color? _color(Object? v) {
    if (v is Color) return v;
    if (v is String && v.startsWith('skin.')) {
      return scope.name('skin') is Map
          ? (scope.name('skin') as Map)[v.substring(5)] as Color?
          : null;
    }
    return parseSkinColor(v) ?? _named(v);
  }

  Color? _named(Object? v) {
    final c = scope.call('color', [v]);
    return c is Color ? c : null;
  }

  /// A fill or stroke: a color, or `{gradient: {...}}` in the drawing's
  /// coordinates.
  Paint? _paint(Object? v, TemplateScope s, Rect bounds) {
    if (v is Map && v['gradient'] is Map) {
      final g = v['gradient'] as Map;
      Object? at(String k) => TemplateValue.cached(g[k]).of(s);
      final colors = [
        for (final c in (at('colors') as List? ?? const []))
          ?_color(c is String ? TemplateValue.cached(c).of(s) : c),
      ];
      if (colors.length < 2) return null;
      final stops = (at('stops') as List?)
          ?.map((e) => toNum(e)?.toDouble() ?? 0)
          .toList();
      double n(String k, double fallback) =>
          toNum(at(k))?.toDouble() ?? fallback;
      final shader = g['type'] == 'radial'
          ? ui.Gradient.radial(
              Offset(n('cx', bounds.center.dx), n('cy', bounds.center.dy)),
              n('r', bounds.shortestSide / 2),
              colors,
              stops?.length == colors.length ? stops : null,
            )
          : ui.Gradient.linear(
              Offset(n('x1', bounds.left), n('y1', bounds.top)),
              Offset(n('x2', bounds.left), n('y2', bounds.bottom)),
              colors,
              stops?.length == colors.length ? stops : null,
            );
      return Paint()..shader = shader;
    }
    final c = _color(v);
    return c == null ? null : (Paint()..color = c);
  }

  void _paintShape(Canvas canvas, Map op, TemplateScope s, Path shape) {
    final bounds = shape.getBounds();
    final blur = small ? null : toNum(_value(op, 'blur').of(s))?.toDouble();
    final glow = blur != null && blur > 0
        ? MaskFilter.blur(BlurStyle.normal, blur)
        : null;
    final fill = _paint(_value(op, 'fill').of(s), s, bounds);
    if (fill != null && op['type'] != 'line' && op['type'] != 'arc') {
      canvas.drawPath(shape, fill..maskFilter = glow);
    }
    final stroke = _paint(_value(op, 'stroke').of(s), s, bounds);
    if (stroke != null) {
      canvas.drawPath(
        shape,
        stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = toNum(_value(op, 'width').of(s))?.toDouble() ?? 1
          ..strokeCap = switch (_value(op, 'cap').of(s)) {
            'butt' => StrokeCap.butt,
            'square' => StrokeCap.square,
            _ => StrokeCap.round,
          }
          ..strokeJoin = StrokeJoin.round
          ..maskFilter = glow,
      );
    }
  }

  void _text(Canvas canvas, Map op, TemplateScope s) {
    Object? v(String key) => _value(op, key).of(s);
    final text = toText(v('text'));
    if (text.isEmpty) return;
    final size = (toNum(v('size'))?.toDouble() ?? 14).clamp(1.0, 400.0);
    final color = _color(v('fill') ?? v('color')) ?? const Color(0xFFFFFFFF);
    final weight = switch (v('weight')) {
      'light' => FontWeight.w300,
      'medium' => FontWeight.w500,
      'semibold' => FontWeight.w600,
      'bold' => FontWeight.w700,
      _ => FontWeight.w400,
    };
    final key = '$text|$size|${color.toARGB32()}|$weight';
    final painter = _texts[key] ??= () {
      if (_texts.length > 64) _texts.clear();
      return TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: size,
            color: color,
            fontWeight: weight,
            fontFamily: fontFamily,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
    }();
    var x = toNum(v('x'))?.toDouble() ?? 0, y = toNum(v('y'))?.toDouble() ?? 0;
    x -= switch (v('align')) {
      'center' => painter.width / 2,
      'end' => painter.width,
      _ => 0,
    };
    y -= switch (v('baseline')) {
      'middle' => painter.height / 2,
      'bottom' => painter.height,
      _ => 0,
    };
    painter.paint(canvas, Offset(x, y));
  }

  void _icon(Canvas canvas, Map op, TemplateScope s) {
    Object? v(String key) => _value(op, key).of(s);
    final name = toText(v('icon'));
    if (name.isEmpty) return;
    final known = MdiIcons.known(name);
    if (known == null) {
      // Drawn once its path arrives.
      unawaited(MdiIcons.path(name).then((_) => onIcon()));
      return;
    }
    final path = known.path;
    if (path == null) return;
    final size = toNum(v('size'))?.toDouble() ?? 24;
    final color = _color(v('fill') ?? v('color')) ?? const Color(0xFFFFFFFF);
    final cx = toNum(v('cx'))?.toDouble() ?? size / 2;
    final cy = toNum(v('cy'))?.toDouble() ?? size / 2;
    canvas
      ..save()
      ..translate(cx - size / 2, cy - size / 2)
      ..scale(size / 24)
      ..drawPath(MdiIcons.parsed(path), Paint()..color = color)
      ..restore();
  }

  void _image(Canvas canvas, Map op, TemplateScope s) {
    Object? v(String key) => _value(op, key).of(s);
    final src = toText(v('src'));
    final key = asset;
    if (!src.startsWith('asset:') || key == null) return;
    final image = skinImage(key(src.substring(6)));
    if (image == null) return;
    double n(String k) => toNum(v(k))?.toDouble() ?? 0;
    final dst = Rect.fromLTWH(n('x'), n('y'), n('w'), n('h'));
    final r = n('r');
    canvas.save();
    if (r > 0) {
      canvas.clipRRect(RRect.fromRectAndRadius(dst, Radius.circular(r)));
    }
    paintImage(
      canvas: canvas,
      rect: dst,
      image: image,
      fit: v('fit') == 'contain' ? BoxFit.contain : BoxFit.cover,
      filterQuality: FilterQuality.medium,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_VectorPainter old) => true;
}
