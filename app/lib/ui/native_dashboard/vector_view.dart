import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:path_parsing/path_parsing.dart';

import '../compass/compass_touch_claims.dart';
import '../mdi_icon.dart';
import 'clock_card.dart' show cardFontFamily;
import 'dashboard_skins.dart';
import 'scrolling_cards.dart';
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
/// * `text` x, y, text, size, weight, font (as the Clock card's), align
///   (`start`, `center`, `end`), baseline (`top`, `middle`, `bottom`).
/// * `icon` cx, cy, size, icon. `image` x, y, w, h, src (`asset:<file>`),
///   fit, r.
/// * `group` ops, translate `[x, y]`, rotate (degrees), scale, origin
///   `[x, y]`, clip (`{x, y, w, h, r}` or `{cx, cy, r}`), scroll
///   (`{axis, height}` or `{axis: 'x', width}`), whose offset reads as
///   `input.<name>`.
/// * `repeat` items, as, ops: once per item, with `<as>` and `index`.
/// * `hit` a place to touch, x, y, w, h or cx, cy, r: `tap` and `hold`
///   actions, and `drag` {axis (`x`, `y` or `angle`), mode (`absolute` or
///   `relative`), min, max, step, value, scale, start, sweep, on_change}
///   whose value reads as `input.<name>` while the finger moves.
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
    with SingleTickerProviderStateMixin, ViewportSightMixin {
  final _frame = ValueNotifier<int>(0);
  bool _freshTick = false;
  bool _wantsTicker = false;
  late final Ticker _ticker = createTicker((_) {
    _freshTick = true;
    _frame.value++;
  });
  final _channels = <String, _Channel>{};
  final _hits = _Hits();
  final _scrolls = _ScrollStates();
  final _scrollAreas = _ScrollAreas();
  final _texts = <String, TextPainter>{};

  /// What a finger is setting, by the hit's name, shown until the state
  /// catches up.
  final _input = <String, double>{};
  Timer? _inputDone;
  _Hit? _dragging;
  Offset? _dragOrigin;
  double _dragStartValue = 0;
  double _dragAngle = 0;
  double _dragAngleMoved = 0;

  /// The scrollable group currently under a finger, and the pointer ids
  /// whose touch down halted a fling so lifting does not fire a tap.
  _ScrollArea? _scrolling;
  Offset? _scrollLastWidget;
  final _haltedFlingPointers = <int>{};

  void _syncTicker() {
    final active = cardInSight && _wantsTicker;
    if (active && !_ticker.isActive) {
      _ticker.start();
    } else if (!active && _ticker.isActive) {
      _freshTick = false;
      _ticker.stop();
    }
  }

  @override
  void onSightChanged() {
    _syncTicker();
    if (sightInitialized && cardInSight && _wantsTicker) {
      _frame.value++;
    }
  }

  void _clearTexts() {
    for (final p in _texts.values) {
      p.dispose();
    }
    _texts.clear();
  }

  @override
  void dispose() {
    _clearTexts();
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
    if (_dragging != null || _scrolling != null || _scrolls.simulating) {
      moving = true;
    }
    _wantsTicker = moving;
    _syncTicker();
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
  /// moves: a follow or scroll fling that arrived lets the ticker stop.
  Map<String, double> _values() {
    final now = _now;
    _scrolls.step(now);
    final out = <String, double>{};
    var moving = _dragging != null || _scrolling != null || _scrolls.simulating;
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
    if (!moving) {
      _wantsTicker = false;
      if (_ticker.isActive) {
        // Stopped after this frame is drawn, not inside it.
        scheduleMicrotask(() {
          if (mounted && !_stillMoving()) {
            _wantsTicker = false;
            _syncTicker();
          }
        });
      }
    }
    return out;
  }

  Map<String, double> _inputs() => {..._scrolls.namedOffsets(), ..._input};

  bool _stillMoving() {
    if (_dragging != null || _scrolling != null || _scrolls.simulating) {
      return true;
    }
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
        (value) => mounted
            ? resolveTemplateAction(rest, _Locals(scope, {'value': value}))
            : null,
      );
      return;
    }
    widget.run(resolveTemplateAction(action, hit.scope));
  }

  bool _hitMatchesAxis(_Hit h, Axis? axis) {
    final drag = h.op['drag'];
    if (drag is! Map) return false;
    final raw = TemplateValue.cached(drag['axis']).of(h.scope);
    return switch (axis) {
      null => raw == 'angle',
      Axis.vertical => raw == 'y',
      Axis.horizontal => raw != 'y' && raw != 'angle',
    };
  }

  bool _allowsDrag(Offset at, Axis? axis) {
    if (_hits.at(at, (h) => _hitMatchesAxis(h, axis)) != null) return true;
    if (axis == null) return false;
    return _scrollAreas.at(at, axis: axis, scrollableOnly: true) != null;
  }

  void _pointerDown(PointerDownEvent e) {
    final flinging = _scrollAreas.flingingAt(e.localPosition);
    if (flinging != null) {
      flinging.state.stopFling();
      if (_haltedFlingPointers.length > 16) _haltedFlingPointers.clear();
      _haltedFlingPointers.add(e.pointer);
      _frame.value++;
    }
  }

  void _pointerFinish(int pointer) {
    if (_haltedFlingPointers.isNotEmpty) {
      scheduleMicrotask(() {
        _haltedFlingPointers.remove(pointer);
        if (!mounted) return;
        final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
        const physics = BouncingScrollPhysics();
        var started = false;
        for (final a in _scrollAreas.list) {
          final s = a.state;
          if (!s.dragging && !s.simulating && s.offset != s.clampedOffset) {
            final sim = physics.createBallisticSimulation(
              s.metricsInPixels(dpr),
              0.0,
            );
            if (sim != null) {
              s.startFling(sim, _freshTick ? _now : null);
              started = true;
            } else {
              s.offset = s.clampedOffset;
            }
          }
        }
        if (started) {
          _wantsTicker = true;
          _syncTicker();
          _frame.value++;
        }
      });
    }
  }

  void _pointerSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final dx = e.scrollDelta.dx, dy = e.scrollDelta.dy;
    final primary = dy.abs() >= dx.abs() ? Axis.vertical : Axis.horizontal;
    final area =
        _scrollAreas.at(e.localPosition, axis: primary, scrollableOnly: true) ??
        _scrollAreas.at(
          e.localPosition,
          axis: primary == Axis.vertical ? Axis.horizontal : Axis.vertical,
          scrollableOnly: true,
        );
    if (area == null) return;
    final state = area.state;
    final deltaPx = state.horizontal ? (dx != 0 ? dx : dy) : dy;
    if (deltaPx == 0) return;
    state.stopFling();
    final next = (state.offset + deltaPx / state.scale).clamp(
      0.0,
      state.maxExtent,
    );
    if (next == state.offset) return;
    state.offset = next;
    _frame.value++;
  }

  double _angleAt(_Hit hit, Offset local) =>
      math.atan2(local.dy - hit.center.dy, local.dx - hit.center.dx) *
      180 /
      math.pi;

  void _dragStart(Axis? axis, Offset downAt, Offset startAt) {
    final hit = _hits.at(downAt, (h) => _hitMatchesAxis(h, axis));
    if (hit != null) {
      _dragging = hit;
      _scrolling = null;
      _inputDone?.cancel();
      final drag = hit.op['drag'] as Map;
      if (TemplateValue.cached(drag['mode']).of(hit.scope) == 'relative') {
        num? v(String k) => toNum(TemplateValue.cached(drag[k]).of(hit.scope));
        final min = (v('min') ?? 0).toDouble();
        final max = (v('max') ?? 100).toDouble();
        final name = '${hit.op['name'] ?? ''}';
        final current = _input[name] ?? (v('value') ?? min).toDouble();
        final local = hit.toLocal(startAt);
        _dragOrigin = local;
        _dragStartValue = current;
        _dragAngle = _angleAt(hit, local);
        _dragAngleMoved = 0;
        _input[name] = current.clamp(math.min(min, max), math.max(min, max));
        _frame.value++;
      } else {
        _dragOrigin = null;
        _dragMoveHit(hit, startAt);
      }
      _wantsTicker = true;
      _syncTicker();
      return;
    }
    if (axis == null) return;
    final area = _scrollAreas.at(downAt, axis: axis, scrollableOnly: true);
    if (area == null) return;
    _dragging = null;
    _scrolling = area;
    _scrollLastWidget = startAt;
    area.state
      ..stopFling()
      ..dragging = true;
    _wantsTicker = true;
    _syncTicker();
  }

  void _dragUpdate(DragUpdateDetails details) {
    final hit = _dragging;
    if (hit != null) {
      _dragMoveHit(hit, details.localPosition);
      return;
    }
    final area = _scrolling;
    if (area == null) return;
    final prev = _scrollLastWidget ?? details.localPosition;
    _scrollLastWidget = details.localPosition;
    final prevLocal = area.toLocal(prev);
    final nowLocal = area.toLocal(details.localPosition);
    final state = area.state;
    final localDelta = state.horizontal
        ? nowLocal.dx - prevLocal.dx
        : nowLocal.dy - prevLocal.dy;
    if (localDelta == 0) return;
    final userDeltaPx = localDelta * state.scale;
    const physics = BouncingScrollPhysics();
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final before = state.clampedOffset;
    final appliedPx = physics.applyPhysicsToUserOffset(
      state.metricsInPixels(dpr),
      userDeltaPx,
    );
    state.offset -= appliedPx / state.scale;
    final after = state.clampedOffset;
    if (mounted && after != before) {
      ScrollUpdateNotification(
        metrics: state.metricsInPixels(dpr),
        context: context,
        scrollDelta: (after - before) * state.scale,
        dragDetails: details,
      ).dispatch(context);
    }
    _frame.value++;
  }

  void _dragMoveHit(_Hit hit, Offset at) {
    final drag = hit.op['drag'] as Map;
    num? v(String key) => toNum(TemplateValue.cached(drag[key]).of(hit.scope));
    final min = (v('min') ?? 0).toDouble(), max = (v('max') ?? 100).toDouble();
    final local = hit.toLocal(at);
    final axis = TemplateValue.cached(drag['axis']).of(hit.scope);
    final origin = _dragOrigin;
    double x;
    if (origin != null) {
      final scale = v('scale')?.toDouble();
      switch (axis) {
        case 'angle':
          final now = _angleAt(hit, local);
          var stepAngle = (now - _dragAngle) % 360;
          if (stepAngle > 180) stepAngle -= 360;
          if (stepAngle < -180) stepAngle += 360;
          _dragAngle = now;
          _dragAngleMoved += stepAngle;
          if (scale != null) {
            x = _dragStartValue + _dragAngleMoved * scale;
          } else {
            final sweep = (v('sweep') ?? 270).toDouble();
            x =
                _dragStartValue +
                (sweep == 0 ? 0 : (_dragAngleMoved / sweep) * (max - min));
          }
        case 'y':
          final dy = local.dy - origin.dy;
          if (scale != null) {
            x = _dragStartValue + dy * scale;
          } else {
            final h = hit.rect.height;
            x = _dragStartValue + (h == 0 ? 0 : (-dy / h) * (max - min));
          }
        default:
          final dx = local.dx - origin.dx;
          if (scale != null) {
            x = _dragStartValue + dx * scale;
          } else {
            final w = hit.rect.width;
            x = _dragStartValue + (w == 0 ? 0 : (dx / w) * (max - min));
          }
      }
    } else {
      double f;
      switch (axis) {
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
      x = min + (max - min) * f.clamp(0.0, 1.0);
    }
    final step = v('step');
    if (step != null && step > 0) x = (x / step).round() * step.toDouble();
    final name = '${hit.op['name'] ?? ''}';
    _input[name] = x.clamp(math.min(min, max), math.max(min, max));
    _frame.value++;
  }

  void _dragEnd([DragEndDetails? details]) {
    final hit = _dragging;
    _dragging = null;
    _dragOrigin = null;
    if (hit != null) {
      final name = '${hit.op['name'] ?? ''}';
      final value = _input[name];
      final change = (hit.op['drag'] as Map)['on_change'];
      if (value != null && change is Map) {
        widget.run(
          resolveTemplateAction(change, _Locals(hit.scope, {'value': value})),
        );
      }
      // The finger's value until the state arrives, as the sliders keep it.
      _inputDone?.cancel();
      _inputDone = Timer(const Duration(seconds: 2), () {
        if (!mounted) return;
        _input.remove(name);
        _frame.value++;
      });
      return;
    }
    final area = _scrolling;
    _scrolling = null;
    _scrollLastWidget = null;
    if (area == null) return;
    final state = area.state..dragging = false;
    final pxPerSec = details?.velocity.pixelsPerSecond ?? Offset.zero;
    final localVel = area.deltaToLocal(pxPerSec);
    final fingerVelPx =
        (state.horizontal ? localVel.dx : localVel.dy) * state.scale;
    const physics = BouncingScrollPhysics();
    final rawVel = -fingerVelPx;
    final scrollVel = rawVel.abs() < physics.minFlingVelocity
        ? 0.0
        : rawVel.clamp(-physics.maxFlingVelocity, physics.maxFlingVelocity);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final sim = physics.createBallisticSimulation(
      state.metricsInPixels(dpr),
      scrollVel,
    );
    if (sim != null) {
      state.startFling(sim, _freshTick ? _now : null);
      _wantsTicker = true;
      _syncTicker();
    } else {
      state.offset = state.clampedOffset;
    }
    _frame.value++;
  }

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
        return RepaintBoundary(
          child: CustomPaint(
            size: size,
            painter: _VectorPainter(
              block: widget.block,
              scope: scope,
              viewBox: box,
              fit: '${widget.block['fit'] ?? 'contain'}',
              values: _values,
              inputs: _inputs,
              hits: _hits,
              scrolls: _scrolls,
              scrollAreas: _scrollAreas,
              hasScroll: touch.scroll,
              texts: _texts,
              asset: widget.asset,
              small: widget.small,
              fontFamily: widget.fontFamily,
              repaint: _frame,
              onIcon: () {
                if (mounted) setState(() {});
              },
              onScrollClamped: () {
                scheduleMicrotask(() {
                  if (mounted) _frame.value++;
                });
              },
              recording: _recording,
            ),
          ),
        );
      },
    );
    final anyDrag = touch.dragX || touch.dragY || touch.dragAngle;
    if (touch.tap || touch.hold || anyDrag || touch.scroll) {
      final settings = MediaQuery.maybeGestureSettingsOf(context);
      paint = _HitFilter(
        test: (p) =>
            _hits.at(p, (_) => true) != null || _scrollAreas.at(p) != null,
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            if (touch.tap || anyDrag || touch.scroll)
              _VectorTap: GestureRecognizerFactoryWithHandlers<_VectorTap>(
                _VectorTap.new,
                (r) {
                  r
                    ..gestureSettings = settings
                    ..allows = (e) {
                      return _hits.at(e.localPosition, (_) => true) != null ||
                          _haltedFlingPointers.contains(e.pointer);
                    }
                    ..onTapUp = (d) {
                      if (_haltedFlingPointers.remove(r.lastPointer)) return;
                      if (touch.tap) _tap(d.localPosition, 'tap');
                    };
                },
              ),
            if (touch.hold)
              _VectorLongPress:
                  GestureRecognizerFactoryWithHandlers<_VectorLongPress>(
                    _VectorLongPress.new,
                    (r) {
                      r
                        ..gestureSettings = settings
                        ..allows = (e) {
                          return !_haltedFlingPointers.contains(e.pointer) &&
                              _hits.at(
                                    e.localPosition,
                                    (h) => h.op['hold'] is Map,
                                  ) !=
                                  null;
                        }
                        ..onLongPressStart = (d) =>
                            _tap(d.localPosition, 'hold');
                    },
                  ),
            if (touch.dragX)
              _VectorHorizontalDrag:
                  GestureRecognizerFactoryWithHandlers<_VectorHorizontalDrag>(
                    _VectorHorizontalDrag.new,
                    (r) => _configureDrag(r, r, Axis.horizontal, settings),
                  ),
            if (touch.dragY)
              _VectorVerticalDrag:
                  GestureRecognizerFactoryWithHandlers<_VectorVerticalDrag>(
                    _VectorVerticalDrag.new,
                    (r) => _configureDrag(r, r, Axis.vertical, settings),
                  ),
            if (touch.dragAngle)
              _VectorPanDrag:
                  GestureRecognizerFactoryWithHandlers<_VectorPanDrag>(
                    _VectorPanDrag.new,
                    (r) => _configureDrag(r, r, null, settings),
                  ),
          },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _pointerDown,
            onPointerUp: (e) => _pointerFinish(e.pointer),
            onPointerCancel: (e) => _pointerFinish(e.pointer),
            onPointerSignal: touch.scroll ? _pointerSignal : null,
            child: paint,
          ),
        ),
      );
      if (touch.hitDrag) {
        paint = CompassClaimTouches(
          where: (p) => _hits.at(p, (h) => h.op['drag'] is Map) != null,
          child: paint,
        );
      }
    }
    return paint;
  }

  void _configureDrag<T extends DragGestureRecognizer>(
    T r,
    _DragAllow host,
    Axis? axis,
    DeviceGestureSettings? settings,
  ) {
    host.allows = (p) => _allowsDrag(p, axis);
    r
      ..gestureSettings = settings
      ..onStart = ((d) => _dragStart(
        axis,
        host.downPosition ?? d.localPosition,
        d.localPosition,
      ))
      ..onUpdate = _dragUpdate
      ..onEnd = _dragEnd
      ..onCancel = _dragEnd;
  }

  /// Which kinds of touch the drawing's hits and scrollable groups take,
  /// from its operations as written: a drawing whose ops come from data
  /// takes all of them.
  ({
    bool tap,
    bool hold,
    bool dragX,
    bool dragY,
    bool dragAngle,
    bool hitDrag,
    bool scroll,
  })
  _touches(Map block) {
    var tap = false, hold = false;
    var dragX = false, dragY = false, dragAngle = false;
    var hitDrag = false, scroll = false;
    void walk(Object? ops) {
      if (ops is String) {
        tap = hold = dragX = dragY = dragAngle = hitDrag = scroll = true;
        return;
      }
      if (ops is! List) return;
      for (final op in ops) {
        if (op is! Map) continue;
        if (op['type'] == 'hit') {
          tap |= op['tap'] is Map;
          hold |= op['hold'] is Map;
          if (op['drag'] case final Map drag) {
            hitDrag = true;
            switch (drag['axis']) {
              case final String s when s.startsWith('='):
                dragX = dragY = dragAngle = true;
              case 'angle':
                dragAngle = true;
              case 'y':
                dragY = true;
              default:
                dragX = true;
            }
          }
        } else if (op['type'] == 'group' && op['scroll'] != null) {
          scroll = true;
          switch (op['scroll']) {
            case final Map s:
              switch (s['axis']) {
                case final String a when a.startsWith('='):
                  dragX = dragY = true;
                case 'x':
                  dragX = true;
                default:
                  dragY = true;
              }
            default:
              dragX = dragY = true;
          }
        }
        walk(op['ops']);
      }
    }

    walk(block['ops']);
    return (
      tap: tap,
      hold: hold,
      dragX: dragX,
      dragY: dragY,
      dragAngle: dragAngle,
      hitDrag: hitDrag,
      scroll: scroll,
    );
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

/// [action] with its expressions worked out in [scope], such as a target
/// temperature of `=entity.attributes.temperature + 0.5`.
///
/// The `let` of a `popup` action names values for the popup. As in a
/// block's `let`, each can read those before it, and so can the rest of
/// the action, such as its `confirmation`.
Map<String, Object?> resolveTemplateAction(Map action, TemplateScope scope) {
  final let = action['let'];
  if (let is! Map || !opensPopup(action, scope)) return _resolve(action, scope);
  final values = <String, Object?>{};
  final named = _Locals(scope, values);
  for (final e in let.entries) {
    values['${e.key}'] = _resolveValue(e.value, named);
  }
  return {
    ..._resolve({...action}..remove('let'), named),
    'let': values,
  };
}

/// Whether [action] opens its card's popup.
bool opensPopup(Map action, TemplateScope scope) =>
    TemplateValue.cached(action['action']).of(scope) == 'popup';

Map<String, Object?> _resolve(Map a, TemplateScope scope) => {
  for (final e in a.entries) '${e.key}': _resolveValue(e.value, scope),
};

Object? _resolveValue(Object? v, TemplateScope scope) => switch (v) {
  final Map m => _resolve(m, scope),
  final List l => [
    for (final x in l)
      x is Map ? _resolve(x, scope) : TemplateValue.cached(x).of(scope),
  ],
  _ => TemplateValue.cached(v).of(scope),
};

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
    (_parsedOps[op] ??= {})[key] ??= TemplateValue.cached(op[key]);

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
/// or scrolls and so changes from frame to frame.
bool _moves(Object? node) {
  if (node is String) return node.startsWith('=') && _moving.hasMatch(node);
  if (node is Map) {
    return _movesCache[node] ??=
        (node['type'] == 'group' && node['scroll'] != null) ||
        node.values.any(_moves);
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

// ── Hits & Scrollable Groups ───────────────────────────────────────

/// An enclosing group's clip, in the group's coordinates when applied.
class _Clip {
  const _Clip.rrect(this.transform, this.rrect)
    : circleCenter = null,
      circleRadius = null;

  const _Clip.circle(this.transform, Offset center, double radius)
    : rrect = null,
      circleCenter = center,
      circleRadius = radius;

  final Matrix4 transform;
  final RRect? rrect;
  final Offset? circleCenter;
  final double? circleRadius;

  bool contains(Offset widgetPoint) {
    final inverse = Matrix4.tryInvert(transform);
    final p = inverse == null
        ? widgetPoint
        : MatrixUtils.transformPoint(inverse, widgetPoint);
    final r = circleRadius;
    if (r != null) return (p - circleCenter!).distance <= r;
    return rrect!.contains(p);
  }
}

/// A place to touch as the last frame drew it.
class _Hit {
  _Hit(this.op, this.scope, this.transform, this.rect, this.circle, this.clips);
  final Map op;
  final TemplateScope scope;

  /// From the drawing's coordinates to the widget's.
  final Matrix4 transform;
  final Rect rect;

  /// A round hit's radius, or null for a rectangle.
  final double? circle;

  /// Enclosing group clips that must also contain the touch.
  final List<_Clip> clips;

  Offset get center => rect.center;

  Offset toLocal(Offset widgetPoint) {
    final inverse = Matrix4.tryInvert(transform);
    return inverse == null
        ? widgetPoint
        : MatrixUtils.transformPoint(inverse, widgetPoint);
  }

  bool contains(Offset widgetPoint) {
    for (final clip in clips) {
      if (!clip.contains(widgetPoint)) return false;
    }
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

/// Persistent scroll state of one scrollable `group` in the drawing.
class _ScrollState {
  _ScrollState(this.name);

  String name;
  double offset = 0;
  double maxExtent = 0;
  double viewportExtent = 0;
  double scale = 1;
  bool horizontal = false;
  bool dragging = false;

  Simulation? _sim;
  Duration? _simStart;

  bool get simulating => _sim != null;
  double get clampedOffset => offset.clamp(0.0, maxExtent);

  FixedScrollMetrics metricsInPixels(double devicePixelRatio) =>
      FixedScrollMetrics(
        minScrollExtent: 0.0,
        maxScrollExtent: maxExtent * scale,
        pixels: offset * scale,
        viewportDimension: viewportExtent * scale,
        axisDirection: horizontal ? AxisDirection.right : AxisDirection.down,
        devicePixelRatio: devicePixelRatio,
      );

  void startFling(Simulation sim, Duration? now) {
    _sim = sim;
    _simStart = now;
  }

  void stopFling() {
    _sim = null;
    _simStart = null;
  }

  void step(Duration now) {
    final sim = _sim;
    if (sim == null) return;
    final start = _simStart ??= now;
    final dt = math.max(0.0, (now - start).inMicroseconds / 1e6);
    offset = sim.x(dt) / scale;
    if (sim.isDone(dt)) {
      _sim = null;
      _simStart = null;
      offset = clampedOffset;
    }
  }

  /// Updates the group's extents as drawn and returns whether its clamped
  /// offset shifted while idle.
  bool updateMetrics({
    required double maxExtent,
    required double viewportExtent,
    required double scale,
    required bool horizontal,
  }) {
    final before = clampedOffset;
    this.maxExtent = maxExtent;
    this.viewportExtent = viewportExtent;
    this.scale = scale > 1e-6 ? scale : 1.0;
    this.horizontal = horizontal;
    if (!dragging && _sim == null) {
      offset = offset.clamp(0.0, maxExtent);
    }
    return clampedOffset != before;
  }
}

class _ScrollStates {
  final _states = <String, _ScrollState>{};

  bool get simulating => _states.values.any((s) => s.simulating);

  _ScrollState obtain(String key, {required String name}) {
    final existing = _states.remove(key);
    if (existing != null) {
      existing.name = name;
      return _states[key] = existing;
    }
    if (_states.length >= 64) _states.remove(_states.keys.first);
    return _states[key] = _ScrollState(name);
  }

  /// Seeds named scrollable groups with `0` before the first op draws so
  /// expressions earlier in the drawing read `input.<name>` as `0`.
  void seedNames(Object? ops, TemplateScope scope) {
    void walk(Object? list) {
      if (list is! List) return;
      for (final op in list) {
        if (op is! Map) continue;
        if (op['type'] == 'group' &&
            op['scroll'] != null &&
            op.containsKey('name')) {
          final name = toText(_value(op, 'name').of(scope));
          if (name.isNotEmpty && !_states.containsKey('n:$name')) {
            obtain('n:$name', name: name);
          }
        }
        walk(op['ops']);
      }
    }

    walk(ops);
  }

  void step(Duration now) {
    for (final s in _states.values) {
      s.step(now);
    }
  }

  Map<String, double> namedOffsets() => {
    for (final s in _states.values)
      if (s.name.isNotEmpty) s.name: s.clampedOffset,
  };
}

/// Where a scrollable `group`'s viewport stood on the last frame.
class _ScrollArea {
  _ScrollArea(this.state, this.transform, this.viewport, this.clips);

  final _ScrollState state;
  final Matrix4 transform;
  final Rect viewport;
  final List<_Clip> clips;

  Axis get axis => state.horizontal ? Axis.horizontal : Axis.vertical;

  Offset toLocal(Offset widgetPoint) {
    final inverse = Matrix4.tryInvert(transform);
    return inverse == null
        ? widgetPoint
        : MatrixUtils.transformPoint(inverse, widgetPoint);
  }

  Offset deltaToLocal(Offset widgetDelta) =>
      toLocal(widgetDelta) - toLocal(Offset.zero);

  bool contains(Offset widgetPoint) {
    for (final clip in clips) {
      if (!clip.contains(widgetPoint)) return false;
    }
    return viewport.contains(toLocal(widgetPoint));
  }
}

class _ScrollAreas {
  List<_ScrollArea> list = const [];

  _ScrollArea? at(Offset p, {Axis? axis, bool scrollableOnly = false}) {
    for (final a in list.reversed) {
      if (axis != null && a.axis != axis) continue;
      if (scrollableOnly && a.state.maxExtent <= 0) continue;
      if (a.contains(p)) return a;
    }
    return null;
  }

  _ScrollArea? flingingAt(Offset p) {
    for (final a in list.reversed) {
      if (a.state.simulating && a.contains(p)) return a;
    }
    return null;
  }
}

class _VectorTap extends TapGestureRecognizer {
  bool Function(PointerDownEvent event)? allows;
  int? lastPointer;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      (allows?.call(event) ?? true) && super.isPointerAllowed(event);

  @override
  void handleTapUp({
    required PointerDownEvent down,
    required PointerUpEvent up,
  }) {
    lastPointer = down.pointer;
    super.handleTapUp(down: down, up: up);
  }
}

class _VectorLongPress extends LongPressGestureRecognizer {
  bool Function(PointerDownEvent event)? allows;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      (allows?.call(event) ?? true) && super.isPointerAllowed(event);
}

abstract interface class _DragAllow {
  set allows(bool Function(Offset local)? value);
  Offset? get downPosition;
}

class _VectorHorizontalDrag extends HorizontalDragGestureRecognizer
    implements _DragAllow {
  @override
  bool Function(Offset local)? allows;
  @override
  Offset? downPosition;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      (allows?.call(event.localPosition) ?? true) &&
      super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    downPosition = event.localPosition;
    super.addAllowedPointer(event);
  }
}

class _VectorVerticalDrag extends VerticalDragGestureRecognizer
    implements _DragAllow {
  @override
  bool Function(Offset local)? allows;
  @override
  Offset? downPosition;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      (allows?.call(event.localPosition) ?? true) &&
      super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    downPosition = event.localPosition;
    super.addAllowedPointer(event);
  }
}

class _VectorPanDrag extends PanGestureRecognizer implements _DragAllow {
  @override
  bool Function(Offset local)? allows;
  @override
  Offset? downPosition;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      (allows?.call(event.localPosition) ?? true) &&
      super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    downPosition = event.localPosition;
    super.addAllowedPointer(event);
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
    required this.inputs,
    required this.hits,
    required this.scrolls,
    required this.scrollAreas,
    required this.hasScroll,
    required this.texts,
    required this.asset,
    required this.small,
    required this.fontFamily,
    required this.onIcon,
    required this.onScrollClamped,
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
  final Map<String, double> Function() inputs;
  final _Hits hits;
  final _ScrollStates scrolls;
  final _ScrollAreas scrollAreas;
  final bool hasScroll;

  /// Laid out text owned by [_VectorViewState], kept across builds and
  /// disposed when evicted or unmounted.
  final Map<String, TextPainter> texts;
  final String Function(String name)? asset;
  final bool small;
  final String? fontFamily;
  final VoidCallback onIcon;
  final VoidCallback onScrollClamped;

  int _ops = 0;
  int _unnamedScrolls = 0;

  @override
  void paint(Canvas canvas, Size size) {
    final anim = values();
    final boxSize = Size(
      viewBox?.width ?? size.width,
      viewBox?.height ?? size.height,
    );
    final boxMap = {'w': boxSize.width, 'h': boxSize.height};
    final initialFrame = _Locals(scope, {
      'anim': anim,
      'input': inputs(),
      'box': boxMap,
    });
    final ops = _value(block, 'ops').of(initialFrame);
    final TemplateScope frame;
    if (hasScroll) {
      scrolls.seedNames(ops, initialFrame);
      frame = _Locals(scope, {'anim': anim, 'input': inputs(), 'box': boxMap});
    } else {
      frame = initialFrame;
    }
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
    final foundScrolls = <_ScrollArea>[];
    final runs = recording.runsFor(ops, size, (run) {
      // What does not move is recorded once and played back each frame.
      final recorder = ui.PictureRecorder();
      _ops = 0;
      _draw(
        Canvas(recorder),
        run.ops,
        frame,
        base,
        run.hits,
        <_ScrollArea>[],
        const [],
        boxSize,
      );
      run.picture = recorder.endRecording();
    });
    _ops = 0;
    _unnamedScrolls = 0;
    for (final run in runs) {
      final picture = run.picture;
      if (picture != null) {
        canvas.drawPicture(picture);
        found.addAll(run.hits);
      } else {
        _draw(
          canvas,
          run.ops,
          frame,
          base,
          found,
          foundScrolls,
          const [],
          boxSize,
        );
      }
    }
    canvas.restore();
    hits.list = found;
    scrollAreas.list = foundScrolls;
  }

  void _draw(
    Canvas canvas,
    Object? ops,
    TemplateScope s,
    Matrix4 at,
    List<_Hit> found,
    List<_ScrollArea> foundScrolls,
    List<_Clip> clips,
    Size boxSize,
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
      switch (op['type']) {
        case 'group':
          if (faded) {
            canvas.saveLayer(
              null,
              Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
            );
          }
          _group(canvas, op, s, at, found, foundScrolls, clips, boxSize);
          if (faded) canvas.restore();
        case 'repeat':
          final items = v('items');
          final name = op['as'] is String ? op['as'] as String : 'item';
          if (items is List && items.isNotEmpty) {
            if (faded) {
              canvas.saveLayer(
                null,
                Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
              );
            }
            for (final (i, item) in items.take(200).indexed) {
              _draw(
                canvas,
                op['ops'],
                _Locals(s, {name: item, 'index': i}),
                at,
                found,
                foundScrolls,
                clips,
                boxSize,
              );
            }
            if (faded) canvas.restore();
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
          found.add(_Hit(op, s, at.clone(), rect, r, clips));
        case 'text':
          _text(canvas, op, s, opacity);
        case 'icon':
          _icon(canvas, op, s, opacity);
        case 'image':
          _image(canvas, op, s, opacity);
        default:
          final shape = _shape(op, s);
          if (shape != null) _paintShape(canvas, op, s, shape, opacity);
      }
    }
  }

  void _group(
    Canvas canvas,
    Map op,
    TemplateScope s,
    Matrix4 at,
    List<_Hit> found,
    List<_ScrollArea> foundScrolls,
    List<_Clip> clips,
    Size boxSize,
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
    final here = at.clone()..multiply(m);
    canvas.save();
    canvas.transform(m.storage);
    var nextClips = clips;
    Rect? clipRect;
    final clip = v('clip');
    if (clip is Map) {
      double c(String k) =>
          toNum(TemplateValue.cached(clip[k]).of(s))?.toDouble() ?? 0;
      if (clip.containsKey('cx')) {
        final center = Offset(c('cx'), c('cy'));
        final radius = c('r');
        clipRect = Rect.fromCircle(center: center, radius: radius);
        canvas.clipPath(Path()..addOval(clipRect));
        nextClips = [...clips, _Clip.circle(here, center, radius)];
      } else {
        clipRect = Rect.fromLTWH(c('x'), c('y'), c('w'), c('h'));
        final rrect = RRect.fromRectAndRadius(
          clipRect,
          Radius.circular(c('r')),
        );
        canvas.clipRRect(rrect);
        nextClips = [...clips, _Clip.rrect(here, rrect)];
      }
    }
    var childAt = here;
    var childScope = s;
    final scroll = v('scroll');
    if (scroll is Map) {
      Object? sv(String k) => TemplateValue.cached(scroll[k]).of(s);
      final horizontal = sv('axis') == 'x';
      final viewport = clipRect ?? (Offset.zero & boxSize);
      if (clipRect == null) {
        canvas.clipRect(viewport);
        nextClips = [
          ...nextClips,
          _Clip.rrect(here, RRect.fromRectXY(viewport, 0, 0)),
        ];
      }
      final viewportExtent = math.max(
        0.0,
        horizontal ? viewport.width : viewport.height,
      );
      final rawExtent = horizontal
          ? (sv('width') ?? sv('w'))
          : (sv('height') ?? sv('h'));
      final contentExtent = math.max(0.0, toNum(rawExtent)?.toDouble() ?? 0.0);
      final maxExtent = math.max(0.0, contentExtent - viewportExtent);
      final name = op.containsKey('name') ? toText(v('name')) : '';
      final key = name.isNotEmpty ? 'n:$name' : '#${_unnamedScrolls++}';
      final state = scrolls.obtain(key, name: name);
      final p0 = MatrixUtils.transformPoint(here, Offset.zero);
      final p1 = MatrixUtils.transformPoint(
        here,
        horizontal ? const Offset(1, 0) : const Offset(0, 1),
      );
      final clampedShifted = state.updateMetrics(
        maxExtent: maxExtent,
        viewportExtent: viewportExtent,
        scale: (p1 - p0).distance,
        horizontal: horizontal,
      );
      if (clampedShifted && name.isNotEmpty) {
        final currentInput = s.name('input');
        childScope = _Locals(s, {
          'input': {
            if (currentInput is Map) ...currentInput,
            name: state.clampedOffset,
          },
        });
        onScrollClamped();
      }
      foundScrolls.add(_ScrollArea(state, here, viewport, nextClips));
      final dx = horizontal ? -state.offset : 0.0;
      final dy = horizontal ? 0.0 : -state.offset;
      if (dx != 0 || dy != 0) {
        canvas.translate(dx, dy);
        childAt = here.clone()..translateByDouble(dx, dy, 0, 1);
      }
    }
    _draw(
      canvas,
      op['ops'],
      childScope,
      childAt,
      found,
      foundScrolls,
      nextClips,
      boxSize,
    );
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
  /// coordinates, modulated by [opacity].
  Paint? _paint(Object? v, TemplateScope s, Rect bounds, [double opacity = 1]) {
    Color fade(Color c) =>
        opacity >= 1 ? c : c.withValues(alpha: c.a * opacity);
    if (v is Map && v['gradient'] is Map) {
      final g = v['gradient'] as Map;
      Object? at(String k) => TemplateValue.cached(g[k]).of(s);
      final rawColors = at('colors');
      if (rawColors is! List) return null;
      final rawStops = at('stops');
      var stopsValid = rawStops is List && rawStops.length == rawColors.length;
      final colors = <Color>[];
      final stops = <double>[];
      for (var i = 0; i < rawColors.length; i++) {
        final item = rawColors[i];
        final parsed = _color(
          item is String ? TemplateValue.cached(item).of(s) : item,
        );
        if (parsed == null) continue;
        colors.add(fade(parsed));
        if (stopsValid) {
          final rawStop = (rawStops as List)[i];
          final sv = toNum(
            rawStop is String ? TemplateValue.cached(rawStop).of(s) : rawStop,
          )?.toDouble();
          if (sv != null && sv.isFinite) {
            stops.add(sv.clamp(0.0, 1.0));
          } else {
            stopsValid = false;
          }
        }
      }
      if (colors.length < 2) return null;
      // dart:ui's Gradient.linear and Gradient.radial require explicit
      // colorStops whenever colors has more than 2 entries.
      final effectiveStops = stopsValid && stops.length == colors.length
          ? stops
          : colors.length > 2
          ? [for (var i = 0; i < colors.length; i++) i / (colors.length - 1)]
          : null;
      double n(String k, double fallback) {
        final x = toNum(at(k))?.toDouble();
        return x != null && x.isFinite ? x : fallback;
      }

      Alignment? alignOf(Object? x) {
        if (x is List && x.length == 2) {
          final dx = toNum(
            x[0] is String ? TemplateValue.cached(x[0]).of(s) : x[0],
          )?.toDouble();
          final dy = toNum(
            x[1] is String ? TemplateValue.cached(x[1]).of(s) : x[1],
          )?.toDouble();
          if (dx != null && dy != null && dx.isFinite && dy.isFinite) {
            return Alignment(dx, dy);
          }
        }
        return switch (x) {
          'top-left' => Alignment.topLeft,
          'top' => Alignment.topCenter,
          'top-right' => Alignment.topRight,
          'left' => Alignment.centerLeft,
          'center' => Alignment.center,
          'right' => Alignment.centerRight,
          'bottom-left' => Alignment.bottomLeft,
          'bottom' => Alignment.bottomCenter,
          'bottom-right' => Alignment.bottomRight,
          _ => null,
        };
      }

      final hasCoords =
          g.containsKey('x1') ||
          g.containsKey('y1') ||
          g.containsKey('x2') ||
          g.containsKey('y2');
      final useAlign =
          !hasCoords && (g.containsKey('begin') || g.containsKey('end'));
      final from = useAlign
          ? (alignOf(at('begin')) ?? Alignment.topCenter).withinRect(bounds)
          : Offset(n('x1', bounds.left), n('y1', bounds.top));
      final to = useAlign
          ? (alignOf(at('end')) ?? Alignment.bottomCenter).withinRect(bounds)
          : Offset(n('x2', bounds.left), n('y2', bounds.bottom));
      final shader = at('type') == 'radial'
          ? ui.Gradient.radial(
              Offset(n('cx', bounds.center.dx), n('cy', bounds.center.dy)),
              math.max(0.0, n('r', bounds.shortestSide / 2)),
              colors,
              effectiveStops,
            )
          : ui.Gradient.linear(from, to, colors, effectiveStops);
      return Paint()..shader = shader;
    }
    final c = _color(v);
    return c == null ? null : (Paint()..color = fade(c));
  }

  void _paintShape(
    Canvas canvas,
    Map op,
    TemplateScope s,
    Path shape,
    double opacity,
  ) {
    final bounds = shape.getBounds();
    final blur = small ? null : toNum(_value(op, 'blur').of(s))?.toDouble();
    final glow = blur != null && blur > 0
        ? MaskFilter.blur(BlurStyle.normal, blur)
        : null;
    final canFill = op['type'] != 'line' && op['type'] != 'arc';
    final rawFill = canFill ? _value(op, 'fill').of(s) : null;
    final rawStroke = _value(op, 'stroke').of(s);
    final maybeBoth = opacity < 1 && rawFill != null && rawStroke != null;
    final paintOpacity = maybeBoth ? 1.0 : opacity;
    var fill = canFill ? _paint(rawFill, s, bounds, paintOpacity) : null;
    var stroke = _paint(rawStroke, s, bounds, paintOpacity);
    final both = maybeBoth && fill != null && stroke != null;
    if (maybeBoth && !both) {
      if (fill != null) fill = _paint(rawFill, s, bounds, opacity);
      if (stroke != null) stroke = _paint(rawStroke, s, bounds, opacity);
    }
    final strokeWidth = stroke != null
        ? (toNum(_value(op, 'width').of(s))?.toDouble() ?? 1)
        : 0.0;
    if (both) {
      final pad = strokeWidth / 2 + (blur != null && blur > 0 ? blur * 3 : 2);
      canvas.saveLayer(
        bounds.inflate(pad),
        Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
      );
    }
    if (fill != null) {
      canvas.drawPath(shape, fill..maskFilter = glow);
    }
    if (stroke != null) {
      canvas.drawPath(
        shape,
        stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = switch (_value(op, 'cap').of(s)) {
            'butt' => StrokeCap.butt,
            'square' => StrokeCap.square,
            _ => StrokeCap.round,
          }
          ..strokeJoin = StrokeJoin.round
          ..maskFilter = glow,
      );
    }
    if (both) canvas.restore();
  }

  void _text(Canvas canvas, Map op, TemplateScope s, double opacity) {
    Object? v(String key) => _value(op, key).of(s);
    final text = toText(v('text'));
    if (text.isEmpty) return;
    final size = (toNum(v('size'))?.toDouble() ?? 14).clamp(1.0, 400.0);
    var color = _color(v('fill') ?? v('color')) ?? const Color(0xFFFFFFFF);
    if (opacity < 1) color = color.withValues(alpha: color.a * opacity);
    final weight = switch (v('weight')) {
      'light' => FontWeight.w300,
      'medium' => FontWeight.w500,
      'semibold' => FontWeight.w600,
      'bold' => FontWeight.w700,
      _ => FontWeight.w400,
    };
    final family = cardFontFamily(v('font')) ?? fontFamily;
    final key = '$text|$size|${color.toARGB32()}|$weight|$family';
    final painter = texts[key] ??= () {
      if (texts.length > 64) {
        for (final p in texts.values) {
          p.dispose();
        }
        texts.clear();
      }
      return TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: size,
            color: color,
            fontWeight: weight,
            fontFamily: family,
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

  void _icon(Canvas canvas, Map op, TemplateScope s, double opacity) {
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
    var color = _color(v('fill') ?? v('color')) ?? const Color(0xFFFFFFFF);
    if (opacity < 1) color = color.withValues(alpha: color.a * opacity);
    final cx = toNum(v('cx'))?.toDouble() ?? size / 2;
    final cy = toNum(v('cy'))?.toDouble() ?? size / 2;
    canvas
      ..save()
      ..translate(cx - size / 2, cy - size / 2)
      ..scale(size / 24)
      ..drawPath(MdiIcons.parsed(path), Paint()..color = color)
      ..restore();
  }

  void _image(Canvas canvas, Map op, TemplateScope s, double opacity) {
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
      opacity: opacity,
      fit: v('fit') == 'contain' ? BoxFit.contain : BoxFit.cover,
      filterQuality: FilterQuality.medium,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_VectorPainter old) => true;
}
