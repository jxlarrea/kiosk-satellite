import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../managers/navigation/compass_layout.dart';
import 'compass_controller.dart';
import 'compass_touch_claims.dart';

/// How far a finger travels before the swipe decides which way it goes.
const _decideDistance = 24.0;

/// How long the swipe waits on the page to say whether a touch is its own
/// (a slider, a map) before leaving the touch to the page.
const _hintWait = Duration(milliseconds: 180);

/// The size the views shrink to while a Zoom swipe is in motion.
const _zoomScale = 0.75;

/// Past this share of the screen a release commits. A flick commits from
/// much less.
const _commitShare = 0.3;
const _flickSpeed = 500.0;

/// The furthest share of the screen an edge bounce pulls and how much of
/// the finger's travel it follows at the start before stiffening.
const _bounceMax = 0.12;
const _bounceSlope = 0.42;

/// How much a view shrinks per unit of bounce progress while Zoom is on.
const _bounceShrink = 0.45;

/// Natural frequency (rad/s) of the critically damped spring that brings
/// an edge bounce back to rest without overshooting past zero.
const _bounceOmega = 24.0;

double _bounceProgress(double raw) {
  if (raw <= 0) return 0;
  final pull = _bounceSlope * raw;
  return (pull * _bounceMax) / (_bounceMax + pull);
}

/// The unit step on the grid each move goes.
Offset _moveVector(CompassMove move) => switch (move) {
  CompassMove.up => const Offset(0, -1),
  CompassMove.down => const Offset(0, 1),
  CompassMove.left => const Offset(-1, 0),
  CompassMove.right => const Offset(1, 0),
};

/// The page's answer about one touch (compass_page_script.dart).
class CompassPageHint {
  const CompassPageHint({
    required this.sideways,
    required this.vertical,
    required this.top,
    required this.bottom,
    this.carousel,
  });

  factory CompassPageHint.fromJson(Object? json) {
    final map = json is Map ? json : const {};
    final carousel = map['carousel'];
    return CompassPageHint(
      sideways: map['h'] == true,
      vertical: map['v'] == true,
      top: map['top'] != false,
      bottom: map['bottom'] != false,
      carousel: carousel is Map
          ? (previous: carousel['p'] == true, next: carousel['n'] == true)
          : null,
    );
  }

  /// The page owns a sideways drag here.
  final bool sideways;

  /// The page owns an up or down drag here.
  final bool vertical;

  /// Every scroller under the finger is at its top, or at its bottom.
  final bool top;
  final bool bottom;

  /// Whether the dashboard carousel has a view before and after the one on
  /// screen, or null while it moves nothing here.
  final ({bool previous, bool next})? carousel;
}

/// Reads Compass swipes off the raw pointer stream and drives the stage.
///
/// A [Listener] never joins the gesture arena, so the WebView and every
/// page drawn over it keep their touches exactly as before: a drag
/// recognizer here would hold each touch back from the platform view until
/// the finger lifts. By default one-finger swipes start from the screen
/// edges and pull inward, while two-finger parallel swipes work anywhere on
/// screen. A swipe past the first or last view of a dashboard carousel
/// starts anywhere too, as the swipes between its views do. When Swipe trigger is set to Anywhere on screen, one-finger
/// swipes anywhere stand down whenever something under the finger owns that
/// drag: a Flutter scrollable that scrolled or a slider, map or scroller in
/// the page.
class CompassGestureLayer extends StatefulWidget {
  const CompassGestureLayer({
    super.key,
    required this.controller,
    required this.child,
    this.canAnimate,
  });

  final CompassController controller;
  final Widget child;

  /// True when a live Activity window is attached so programmatic moves
  /// (close, back, menu) can capture and animate.
  final bool Function()? canAnimate;

  @override
  State<CompassGestureLayer> createState() => _CompassGestureLayerState();
}

class _SwipeMetrics {
  _SwipeMetrics() {
    clock.start();
    SchedulerBinding.instance.addTimingsCallback(onTimings);
  }

  final Stopwatch clock = Stopwatch();
  final List<FrameTiming> timings = [];
  int captureMs = -1;
  int landingMs = -1;
  int motionFrom = 0;
  int motionTo = 0;
  bool _attached = true;

  void onTimings(List<FrameTiming> batch) => timings.addAll(batch);

  void detach() {
    if (!_attached) return;
    _attached = false;
    SchedulerBinding.instance.removeTimingsCallback(onTimings);
  }
}

class _CompassGestureLayerState extends State<CompassGestureLayer>
    with TickerProviderStateMixin {
  CompassController get ctrl => widget.controller;

  // Made while mounted, never lazily: a first use in dispose would look
  // up a deactivated ancestor.
  late final AnimationController _anim;

  /// Runs while the finger drags: the drawn position eases toward the
  /// finger every frame. Touches reach Flutter through the platform view's
  /// dispatch, slower and less even than the display refreshes, and a
  /// position set per touch event leaps a few dozen pixels at a time.
  late final Ticker _follow;
  Duration _lastTick = Duration.zero;

  /// Where the finger has the swipe, 0 to 1. What is drawn follows it.
  double _fingerP = 0;
  double _rawDrag = 0;

  Brightness? _lastBrightness;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this);
    _follow = createTicker(_onFollow);
    _attachHooks(ctrl);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ctrl.layerSize.value = MediaQuery.sizeOf(context);
    final brightness = Theme.of(context).brightness;
    if (_lastBrightness != null && _lastBrightness != brightness) {
      ctrl.clearShots();
    }
    _lastBrightness = brightness;
  }

  @override
  void didUpdateWidget(CompassGestureLayer old) {
    super.didUpdateWidget(old);
    if (old.controller != ctrl) {
      _detachHooks(old.controller);
      _attachHooks(ctrl);
    }
  }

  void _onShotsCleared() {
    _landingShot?.cancel();
  }

  void _attachHooks(CompassController c) {
    c.animateSlot = _animateTo;
    c.onPageHintUpdated = _onPageHintUpdated;
    c.shotsCleared.addListener(_onShotsCleared);
  }

  void _detachHooks(CompassController c) {
    if (c.animateSlot == _animateTo) c.animateSlot = null;
    if (c.onPageHintUpdated == _onPageHintUpdated) c.onPageHintUpdated = null;
    c.shotsCleared.removeListener(_onShotsCleared);
  }

  void _onPageHintUpdated() {
    final model = _model;
    if (_unconditional ||
        _pointer == null ||
        model == null ||
        _settling ||
        _committing ||
        _gaveUp) {
      return;
    }
    if (!ctrl.currentView.isDashboard && !ctrl.expectsPageHintSince(_downAt)) {
      return;
    }
    final hint = ctrl.pageHintSince(_downAt);
    if (hint == null) return;
    final sideways =
        model.move == CompassMove.left || model.move == CompassMove.right;
    final owned = sideways ? hint.sideways : hint.vertical;
    if (!owned) return;
    _gaveUp = true;
    ctrl.c.log.info(
      'compass',
      'swipe toward ${model.move.name} from ${model.from} '
          '(${ctrl.currentView}) yielded: the page claimed the active touch',
    );
    unawaited(model.bounce ? _settleBounce(0) : _cancel(0));
  }

  /// Maximum travel of the first finger before a second finger can join it
  /// as a parallel two-finger Compass swipe.
  static const _twoFingerJoinLimit = 36.0;

  final Map<int, Offset> _starts = {};
  final Map<int, Offset> _localStarts = {};
  final Map<int, Offset> _positions = {};
  final Map<int, Offset> _twoStarts = {};
  final Set<int> _routed = {};
  int? _pointer;
  bool _twoFinger = false;
  bool _unconditional = false;
  bool _oneFingerClaimed = false;
  Offset _start = Offset.zero;
  Offset _localStart = Offset.zero;
  Offset _twoCentroidOffset = Offset.zero;
  DateTime _downAt = DateTime.now();
  VelocityTracker? _velocity;
  bool _gaveUp = false;

  /// Why a swipe could not start when this touch went down, logged only
  /// if the finger then moves like a swipe.
  String? _blocked;
  bool _scrolledH = false;
  bool _scrolledV = false;
  double _scrollTravelV = 0;
  bool _scrollTakesUp = false;
  bool _scrollTakesDown = false;

  /// The swipe being dragged or settling, null while none is.
  CompassStageModel? _model;
  bool _settling = false;
  bool _committing = false;
  bool _showStarted = false;
  Future<void>? _captureDone;
  double _extent = 1;
  Timer? _landingShot;

  // Per-swipe frame timings, isolated so chained swipes never overwrite or
  // clear an earlier swipe's batch while waiting for engine delivery.
  _SwipeMetrics? _metrics;
  final Map<Timer, _SwipeMetrics> _pendingMetrics = {};

  @override
  void dispose() {
    _landingShot?.cancel();
    _detachHooks(ctrl);
    _follow.dispose();
    _anim.dispose();
    _metrics?.detach();
    _metrics = null;
    for (final entry in _pendingMetrics.entries) {
      entry.key.cancel();
      entry.value.detach();
    }
    _pendingMetrics.clear();
    for (final pointer in _routed) {
      GestureBinding.instance.pointerRouter.removeRoute(pointer, _onRouted);
    }
    _routed.clear();
    _starts.clear();
    _localStarts.clear();
    _positions.clear();
    _twoStarts.clear();
    _end();
    super.dispose();
  }

  void _onFollow(Duration elapsed) {
    final model = _model;
    if (model == null || _settling) return;
    final dt = (elapsed - _lastTick).inMicroseconds / 1000;
    _lastTick = elapsed;
    if (!model.ready) return;
    // Frame-time adaptive: a long frame closes more of the gap, so a
    // stall never turns into visible lag.
    final k = math.min(1.0, dt / 16 * 0.5);
    var p = model.progress + (_fingerP - model.progress) * k;
    if ((_fingerP - p).abs() < 0.0005) p = _fingerP;
    model.update(progress: p, scale: _scaleFor(model, p));
  }

  // ── Pointer stream ──────────────────────────────────────────────────

  void _interruptCommit() {
    final prev = _model;
    if (prev == null || !_committing) return;
    _anim.stop();
    final switched = _showStarted;
    final target = prev.target;
    final part = prev.part;
    _end();
    if (!switched) {
      unawaited(ctrl.show(target, part: part));
    }
  }

  void _unroute(int pointer) {
    if (_routed.remove(pointer)) {
      GestureBinding.instance.pointerRouter.removeRoute(pointer, _onRouted);
    }
  }

  /// Routed through [PointerRouter] rather than [Listener.onPointerMove] so
  /// child gesture recognizers (added earlier during hit-test traversal)
  /// process each move, resolve the arena and dispatch scroll notifications
  /// before [_onMove] decides whether Compass owns the drag.
  void _onRouted(PointerEvent e) {
    if (e is PointerMoveEvent) {
      _onMove(e);
    } else if (e is PointerUpEvent) {
      _unroute(e.pointer);
      _onUp(e);
    } else if (e is PointerCancelEvent) {
      _unroute(e.pointer);
      _onCancel(e);
    }
  }

  void _onDown(PointerDownEvent e) {
    _starts[e.pointer] = e.position;
    _localStarts[e.pointer] = e.localPosition;
    _positions[e.pointer] = e.position;
    if (_routed.add(e.pointer)) {
      GestureBinding.instance.pointerRouter.addRoute(
        e.pointer,
        _onRouted,
        e.transform,
      );
    }
    // One view alone in the layout: every touch is its own.
    if (!ctrl.enabled || !ctrl.swipes.value) return;

    if (_positions.length > 2) {
      _pointer = null;
      _twoFinger = false;
      _gaveUp = true;
      if (_model != null && !_settling) {
        unawaited(_model!.bounce ? _settleBounce(0) : _cancel(0));
      }
      return;
    }

    if (_positions.length == 2) {
      _pointer = null;
      if (_model != null) {
        if (!_settling) {
          _gaveUp = true;
          unawaited(_model!.bounce ? _settleBounce(0) : _cancel(0));
        }
        return;
      }
      if (!ctrl.twoFingerEnabled) {
        _twoFinger = false;
        _gaveUp = true;
        return;
      }
      final other = _positions.entries.firstWhere((kv) => kv.key != e.pointer);
      final firstStart = _starts[other.key] ?? other.value;
      if ((other.value - firstStart).distance > _twoFingerJoinLimit) {
        _twoFinger = false;
        _gaveUp = true;
        return;
      }
      _twoFinger = true;
      _unconditional = false;
      _gaveUp = false;
      _blocked = null;
      _twoCentroidOffset = Offset.zero;
      _twoStarts
        ..clear()
        ..[other.key] = other.value
        ..[e.pointer] = e.position;
      _start = (other.value + e.position) * 0.5;
      _velocity = VelocityTracker.withKind(e.kind)
        ..addPosition(e.timeStamp, _start);
      return;
    }

    _twoFinger = false;
    _twoStarts.clear();
    _twoCentroidOffset = Offset.zero;
    _pointer = null;
    // A committed swipe that is settling or fading out finishes right away
    // so a rapid second swipe across the layout is not swallowed. A bounce
    // or canceled swipe that is returning to rest yields immediately too.
    if (_model != null && _committing) {
      _interruptCommit();
    } else if (_model != null && _settling) {
      _anim.stop();
      _end();
    }
    if (_model != null) return;
    if (!ctrl.oneFingerEnabled) {
      ctrl.clearPageHint();
      return;
    }
    _unconditional = false;
    _oneFingerClaimed = CompassTouchClaims.claimed(e.pointer);
    // Evaluated now only when nothing is mid-switch and re-checked in [_decide]
    // once any interrupted switch has completed.
    _blocked = null;
    _pointer = e.pointer;
    _start = e.position;
    _localStart = e.localPosition;
    _downAt = DateTime.now();
    _gaveUp = false;
    _scrolledH = false;
    _scrolledV = false;
    _scrollTravelV = 0;
    _scrollTakesUp = false;
    _scrollTakesDown = false;
    ctrl.clearPageHint();
    _velocity = VelocityTracker.withKind(e.kind)
      ..addPosition(e.timeStamp, e.position);
  }

  void _onMove(PointerMoveEvent e) {
    if (_positions.containsKey(e.pointer)) {
      _positions[e.pointer] = e.position;
    }
    if (_gaveUp) return;
    if (_twoFinger) {
      final model = _model;
      if (_positions.length == 2) {
        final pts = _positions.values.toList(growable: false);
        final centroid = (pts[0] + pts[1]) * 0.5 + _twoCentroidOffset;
        _velocity?.addPosition(e.timeStamp, centroid);
        if (model == null) {
          _decideTwoFinger(centroid);
        } else if (!_settling) {
          _drag(model, centroid);
        }
      } else if (_positions.length == 1 && model != null && !_settling) {
        final virtualCentroid = e.position + _twoCentroidOffset;
        _velocity?.addPosition(e.timeStamp, virtualCentroid);
        _drag(model, virtualCentroid);
      }
      return;
    }
    if (e.pointer != _pointer) return;
    _velocity?.addPosition(e.timeStamp, e.position);
    final model = _model;
    if (model == null) {
      _decide(e.position);
    } else if (!_settling) {
      _drag(model, e.position);
    }
  }

  void _settleRelease(CompassStageModel model) {
    final velocity = _velocity?.getVelocity().pixelsPerSecond ?? Offset.zero;
    final v =
        velocity.dx * -_moveVector(model.move).dx +
        velocity.dy * -_moveVector(model.move).dy;
    if (model.bounce) {
      unawaited(_settleBounce(v));
      return;
    }
    final commit =
        _fingerP > _commitShare || (v > _flickSpeed && _fingerP > 0.04);
    unawaited(commit ? _commit(v) : _cancel(-v));
  }

  void _onUp(PointerUpEvent e) {
    Offset? prevCentroid;
    if (_twoFinger && _positions.length == 2) {
      final pts = _positions.values.toList(growable: false);
      prevCentroid = (pts[0] + pts[1]) * 0.5 + _twoCentroidOffset;
    }
    _positions.remove(e.pointer);
    _starts.remove(e.pointer);
    _localStarts.remove(e.pointer);
    _twoStarts.remove(e.pointer);

    if (_twoFinger) {
      final model = _model;
      if (model == null || _settling || _gaveUp) {
        if (_positions.length < 2) {
          _twoFinger = false;
          _gaveUp = true;
        }
        if (_positions.isEmpty) ctrl.clearPageHint(clearNativeTouch: true);
        return;
      }
      if (_positions.length == 1 && prevCentroid != null) {
        final remaining = _positions.values.first;
        _twoCentroidOffset = prevCentroid - remaining;
        return;
      }
      if (_positions.isEmpty) {
        _twoFinger = false;
        ctrl.clearPageHint(clearNativeTouch: true);
        _settleRelease(model);
      }
      return;
    }

    if (_positions.isEmpty) ctrl.clearPageHint(clearNativeTouch: true);
    if (e.pointer != _pointer) return;
    _pointer = null;
    final model = _model;
    if (model == null || _settling || _gaveUp) return;
    _settleRelease(model);
  }

  void _onCancel(PointerCancelEvent e) {
    _positions.remove(e.pointer);
    _starts.remove(e.pointer);
    _localStarts.remove(e.pointer);
    _twoStarts.remove(e.pointer);

    if (_twoFinger) {
      if (_positions.isEmpty) {
        _twoFinger = false;
        ctrl.clearPageHint(clearNativeTouch: true);
        if (_model != null && !_settling) {
          unawaited(_model!.bounce ? _settleBounce(0) : _cancel(0));
        }
      } else if (_model == null) {
        _twoFinger = false;
        _gaveUp = true;
      }
      return;
    }

    if (_positions.isEmpty) ctrl.clearPageHint(clearNativeTouch: true);
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (_model != null && !_settling) {
      unawaited(_model!.bounce ? _settleBounce(0) : _cancel(0));
    }
  }

  /// A Flutter page under the finger claimed or moved its own scroll: that
  /// drag is the page's in Anywhere on screen mode. DragStartBehavior.start
  /// dispatches ScrollStartNotification on the pointer sample that crosses
  /// touchSlop, so horizontal scrollers and non-edge vertical drags claim the
  /// touch there before [_decide] runs on the same event. Vertical scrollers
  /// at their top or bottom edge stay free so pulling past the edge still
  /// moves Compass, except those of a card ([CompassKeepsScroll]).
  bool _onScroll(ScrollNotification n) {
    if (_pointer == null || _twoFinger || _model != null) return false;
    if (n is ScrollStartNotification && n.dragDetails != null) {
      if (n.metrics.axis == Axis.horizontal) {
        _scrolledH = true;
      } else {
        final reversed = n.metrics.axisDirection == AxisDirection.up;
        final before = reversed
            ? n.metrics.extentAfter
            : n.metrics.extentBefore;
        final after = reversed ? n.metrics.extentBefore : n.metrics.extentAfter;
        final keeps = CompassKeepsScroll.around(n.context);
        if (keeps || before > 0.5) _scrollTakesUp = true;
        if (keeps || after > 0.5) _scrollTakesDown = true;
      }
    } else if (n is ScrollUpdateNotification) {
      final delta = n.scrollDelta ?? 0;
      if (n.dragDetails != null && delta != 0) {
        if (n.metrics.axis == Axis.horizontal) {
          _scrolledH = true;
        } else {
          _scrollTravelV += delta.abs();
          if (_scrollTravelV > 4.0) _scrolledV = true;
        }
      }
    } else if (n is OverscrollNotification) {
      if (n.dragDetails != null && n.metrics.axis == Axis.horizontal) {
        _scrolledH = true;
      }
    }
    return false;
  }

  // ── Deciding ────────────────────────────────────────────────────────

  void _decideTwoFinger(Offset centroid) {
    if (_positions.length != 2 || _twoStarts.length != 2) return;
    final d = centroid - _start;
    final slop =
        MediaQuery.maybeGestureSettingsOf(context)?.touchSlop ?? kTouchSlop;
    final decideDistance = math.max(_decideDistance, slop + 6.0);
    if (d.distance < decideDistance) return;

    final keys = _positions.keys.toList(growable: false);
    final s0 = _twoStarts[keys[0]];
    final s1 = _twoStarts[keys[1]];
    final p0 = _positions[keys[0]];
    final p1 = _positions[keys[1]];
    if (s0 == null || s1 == null || p0 == null || p1 == null) {
      _gaveUp = true;
      return;
    }
    final d0 = p0 - s0;
    final d1 = p1 - s1;
    final len0 = d0.distance;
    final len1 = d1.distance;
    final initialSpan = (s1 - s0).distance;
    final currentSpan = (p1 - p0).distance;
    final spanDelta = (currentSpan - initialSpan).abs();
    final dot = d0.dx * d1.dx + d0.dy * d1.dy;

    // Reject pinch, spread and stationary-anchor gestures where the distance
    // between fingers changes faster than the pair translates together or the
    // fingers move in opposing directions.
    if (spanDelta > d.distance * 0.7 ||
        (len0 >= decideDistance * 0.5 &&
            len1 >= decideDistance * 0.5 &&
            dot <= len0 * len1 * 0.35)) {
      _gaveUp = true;
      return;
    }
    if (len0 < decideDistance * 0.5 || len1 < decideDistance * 0.5) {
      if (d.distance > decideDistance * 2.0) _gaveUp = true;
      return;
    }

    final CompassMove move;
    final bool sideways;
    if (d.dx.abs() > d.dy.abs() * 1.7) {
      if (d.dx.abs() < decideDistance) return;
      sideways = true;
      move = d.dx < 0 ? CompassMove.right : CompassMove.left;
    } else if (d.dy.abs() > d.dx.abs() * 1.7) {
      if (d.dy.abs() < decideDistance) return;
      sideways = false;
      move = d.dy < 0 ? CompassMove.down : CompassMove.up;
    } else {
      _gaveUp = true;
      return;
    }

    final blocked = _blocked ?? ctrl.swipeBlocker;
    if (blocked != null) {
      _refuse(move, blocked);
      return;
    }
    _unconditional = true;
    _claimTargetOrBounce(move, sideways, centroid);
  }

  void _decide(Offset at) {
    final d = at - _start;
    final slop =
        MediaQuery.maybeGestureSettingsOf(context)?.touchSlop ?? kTouchSlop;
    final decideDistance = math.max(_decideDistance, slop + 6.0);

    // Away from the edges only the swipe past the first or last view of a
    // dashboard carousel is Compass's while the edges are the trigger.
    var pastCarousel = false;
    if (ctrl.edgeTrigger) {
      final size = context.size ?? MediaQuery.sizeOf(context);
      final edge = ctrl.edgeWidth;
      final inLeft = _localStart.dx <= edge;
      final inRight = _localStart.dx >= size.width - edge;
      final inTop = _localStart.dy <= edge;
      final inBottom = _localStart.dy >= size.height - edge;
      if (!inLeft && !inRight && !inTop && !inBottom) {
        if (!ctrl.carouselOn) {
          _gaveUp = true;
          return;
        }
        pastCarousel = true;
      } else {
        if (d.distance < decideDistance) return;
        final CompassMove move;
        final bool sideways;
        if (d.dx.abs() > d.dy.abs() * 1.7) {
          if (d.dx.abs() < decideDistance) return;
          sideways = true;
          move = d.dx < 0 ? CompassMove.right : CompassMove.left;
        } else if (d.dy.abs() > d.dx.abs() * 1.7) {
          if (d.dy.abs() < decideDistance) return;
          sideways = false;
          move = d.dy < 0 ? CompassMove.down : CompassMove.up;
        } else {
          _gaveUp = true;
          return;
        }
        final inwardFromEdge = switch (move) {
          CompassMove.left => inLeft,
          CompassMove.right => inRight,
          CompassMove.up => inTop,
          CompassMove.down => inBottom,
        };
        if (inwardFromEdge) {
          final blocked = _blocked ?? ctrl.swipeBlocker;
          if (blocked != null) {
            _refuse(move, blocked);
            return;
          }
          _unconditional = true;
          _claimTargetOrBounce(move, sideways, at);
          return;
        }
        if (!ctrl.carouselOn) {
          _gaveUp = true;
          return;
        }
        pastCarousel = true;
      }
    }

    if (_oneFingerClaimed) {
      _gaveUp = true;
      return;
    }
    if (d.distance < decideDistance) return;
    final CompassMove move;
    final bool sideways;
    if (d.dx.abs() > d.dy.abs() * 2) {
      if (d.dx.abs() < decideDistance) return;
      sideways = true;
      move = d.dx < 0 ? CompassMove.right : CompassMove.left;
    } else if (d.dy.abs() > d.dx.abs() * 2) {
      if (d.dy.abs() < decideDistance) return;
      sideways = false;
      move = d.dy < 0 ? CompassMove.down : CompassMove.up;
    } else {
      _gaveUp = true;
      return;
    }
    // The dashboard carousel slides the native dashboard on screen to its
    // next or previous view. The dashboard reads that drag itself. Past
    // its first or last view the swipe is Compass's, as below.
    if (ctrl.carouselTakes(move) ||
        (pastCarousel && !ctrl.carouselEnds(move))) {
      _gaveUp = true;
      return;
    }
    final blocked = _blocked ?? ctrl.swipeBlocker;
    if (blocked != null) {
      _refuse(move, blocked);
      return;
    }
    final scrollOwned = sideways
        ? _scrolledH
        : (_scrolledV ||
              (move == CompassMove.up ? _scrollTakesUp : _scrollTakesDown));
    if (scrollOwned) {
      _gaveUp = true;
      return;
    }
    if (ctrl.currentView.isDashboard || ctrl.expectsPageHintSince(_downAt)) {
      final hint = ctrl.pageHintSince(_downAt);
      if (hint == null) {
        // The page has not answered yet: wait for it a little, then leave
        // the touch alone. No answer at all means the finger is on a card
        // drawn over the page, not on the page.
        if (DateTime.now().difference(_downAt) > _hintWait) {
          _refuse(
            move,
            'the page did not report the touch within '
            '${_hintWait.inMilliseconds}ms',
          );
        }
        return;
      }
      // The carousel in the page has a view that way, or this page has no
      // carousel to swipe past.
      final carousel = hint.carousel;
      final slides =
          carousel != null &&
          ((move == CompassMove.left && carousel.previous) ||
              (move == CompassMove.right && carousel.next));
      if (slides || (pastCarousel && carousel == null)) {
        _gaveUp = true;
        return;
      }
      final owned = sideways ? hint.sideways : hint.vertical;
      final edge = switch (move) {
        CompassMove.up => hint.top,
        CompassMove.down => hint.bottom,
        _ => true,
      };
      if (owned) {
        _refuse(
          move,
          'the page keeps this swipe (a slider, map, video or '
          '${sideways ? 'sideways scroller' : 'control'} under the finger)',
        );
        return;
      }
      // The page scrolls that way first: an ordinary scroll, not logged.
      if (!edge) {
        _gaveUp = true;
        return;
      }
    }
    _unconditional = false;
    _claimTargetOrBounce(move, sideways, at);
  }

  void _claimTargetOrBounce(CompassMove move, bool sideways, Offset at) {
    final from = ctrl.current.value;
    final target = ctrl.layout.step(
      from,
      move,
      loop: ctrl.loops,
      available: ctrl.available,
    );
    if (target == null) {
      _claimBounce(from, move, sideways, at);
      return;
    }
    _claim(from, move, target, sideways, at);
  }

  /// Leaves this touch to the page and says why in the log: one line per
  /// swipe the kiosk turns down.
  void _refuse(CompassMove move, String why) {
    _gaveUp = true;
    ctrl.c.log.info(
      'compass',
      'swipe toward ${move.name} from ${ctrl.current.value} '
          '(${ctrl.currentView}) skipped: $why',
    );
  }

  (List<CompassSlot>, int, int, int, int) _positionBounds() {
    final slots = <CompassSlot>[];
    var minX = 0, maxX = 0, minY = 0, maxY = 0;
    for (final slot in ctrl.layout.slots) {
      final view = ctrl.layout.viewAt(slot);
      if (view == null || !ctrl.available(view)) continue;
      final g = slot.grid;
      if (slots.isEmpty) {
        minX = maxX = g.x;
        minY = maxY = g.y;
      } else {
        if (g.x < minX) minX = g.x;
        if (g.x > maxX) maxX = g.x;
        if (g.y < minY) minY = g.y;
        if (g.y > maxY) maxY = g.y;
      }
      slots.add(slot);
    }
    return (slots, minX, maxX, minY, maxY);
  }

  CompassStageModel _buildStageModel({
    required CompassSlot from,
    required CompassMove move,
    required CompassSlot target,
    required String? part,
    bool looped = false,
  }) {
    final layout = ctrl.layout;
    final zoom = ctrl.zoom;
    final tiles = <CompassTile>[];
    CompassTile tile(CompassView view, Offset at, {bool shot = true}) =>
        CompassTile(
          view: view,
          dx: at.dx.round(),
          dy: at.dy.round(),
          label: compassViewLabel(context, ctrl.c, view),
          icon: compassViewIcon(view),
          // A clone: the cache may let its copy go while the swipe still
          // draws this one.
          image: shot ? ctrl.shotOf(view)?.clone() : null,
        );
    final here = ctrl.currentView;
    // The view in hand draws from the capture below, never a stale shot.
    tiles.add(tile(here, Offset.zero, shot: false));
    Offset place(CompassSlot slot) => Offset(
      (slot.grid.x - from.grid.x).toDouble(),
      (slot.grid.y - from.grid.y).toDouble(),
    );
    // A swipe that loops leads one step on, though its target sits at the
    // far end of the grid. The views around the target move there with it.
    final travel = looped ? _moveVector(move) : place(target);
    final shift = travel - place(target);
    double minAxisDist(double c, double t) => t >= 0
        ? (c < 0 ? -c : (c > t ? c - t : 0))
        : (c > 0 ? c : (c < t ? t - c : 0));
    for (final slot in layout.slots) {
      if (slot == from) continue;
      final view = layout.viewAt(slot);
      if (view == null) continue;
      final isTarget = slot == target;
      if (!isTarget && (!zoom || !ctrl.available(view))) continue;
      for (final at in [
        if (!looped || !isTarget) place(slot),
        if (looped) place(slot) + shift,
      ]) {
        // Skip views too far along an arm to ever overlap the viewport.
        if (!isTarget &&
            (minAxisDist(at.dx, travel.dx) > 1.05 ||
                minAxisDist(at.dy, travel.dy) > 1.05)) {
          continue;
        }
        tiles.add(tile(view, at));
      }
    }
    final (posSlots, minX, maxX, minY, maxY) = _positionBounds();
    return CompassStageModel(
      from: from,
      move: move,
      target: target,
      travel: travel,
      tiles: tiles,
      zoom: zoom,
      part: part,
      positionSlots: posSlots,
      posMinX: minX,
      posMaxX: maxX,
      posMinY: minY,
      posMaxY: maxY,
    );
  }

  void _markCaptured(
    CompassStageModel model,
    _SwipeMetrics metrics,
    ui.Image image,
  ) {
    model.tiles.first.image = image;
    metrics.captureMs = metrics.clock.elapsedMilliseconds;
    // The first frame matches the live screen. The follow ticker then eases
    // it out to the finger so the hand-off from the live view never jumps.
    model.update(progress: 0, scale: 1);
    model.markReady();
    // The snapshot holds the plugin overlays drawn on top. The live ones
    // step aside while it moves or they would show twice.
    ctrl.overlaysHidden.value = true;
    metrics.motionFrom = Timeline.now;
    metrics.motionTo = 0;
    _coverPlaneAfterPaint(model);
  }

  void _claim(
    CompassSlot from,
    CompassMove move,
    CompassSlot target,
    bool sideways,
    Offset at,
  ) {
    final size = MediaQuery.sizeOf(context);
    _extent = sideways ? size.width : size.height;
    final landing = ctrl.layout.viewAt(target);
    final here = ctrl.currentView;
    final model = _buildStageModel(
      from: from,
      move: move,
      target: target,
      part: landing == null ? null : ctrl.carouselEntry(landing, move),
      // From one side to another without the center between.
      looped: !from.isCenter && !target.isCenter && from.arm != target.arm,
    );
    _metrics?.detach();
    final metrics = _SwipeMetrics();
    _metrics = metrics;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final width = math.min(size.width * ratio, 1280).round();

    _model = model;
    _committing = false;
    _showStarted = false;
    _fingerP = 0;
    _rawDrag = 0;
    CompassSwipe.active = true;
    ctrl.stage.value = model;
    final done = ctrl.capture(here, width: width).then((image) {
      if (_model != model || !mounted) {
        image?.dispose();
        return;
      }
      if (image == null) {
        // No capture on this device: the swipe still switches views on
        // release, it just has nothing to draw.
        model.noSnapshot = true;
        return;
      }
      _markCaptured(model, metrics, image);
    });
    _captureDone = done;
    unawaited(done);
    _drag(model, at);
    _lastTick = Duration.zero;
    if (!_follow.isActive) unawaited(_follow.start());
  }

  /// Claims a swipe in a direction with no reachable view: pulls the current
  /// view against elastic resistance and springs it back to rest on release.
  void _claimBounce(
    CompassSlot from,
    CompassMove move,
    bool sideways,
    Offset at,
  ) {
    final size = MediaQuery.sizeOf(context);
    _extent = sideways ? size.width : size.height;
    final here = ctrl.currentView;
    final (posSlots, minX, maxX, minY, maxY) = _positionBounds();
    final model = CompassStageModel(
      from: from,
      move: move,
      target: from,
      travel: _moveVector(move),
      tiles: [
        CompassTile(
          view: here,
          dx: 0,
          dy: 0,
          label: compassViewLabel(context, ctrl.c, here),
          icon: compassViewIcon(here),
        ),
      ],
      zoom: ctrl.zoom,
      bounce: true,
      positionSlots: posSlots,
      posMinX: minX,
      posMaxX: maxX,
      posMinY: minY,
      posMaxY: maxY,
    );
    _metrics?.detach();
    final metrics = _SwipeMetrics();
    _metrics = metrics;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final width = math.min(size.width * ratio, 1280).round();

    _model = model;
    _committing = false;
    _showStarted = false;
    _fingerP = 0;
    _rawDrag = 0;
    CompassSwipe.active = true;
    ctrl.stage.value = model;
    final done = ctrl.capture(here, width: width).then((image) {
      if (_model != model || !mounted) {
        image?.dispose();
        return;
      }
      if (image == null) {
        model.noSnapshot = true;
        return;
      }
      _markCaptured(model, metrics, image);
    });
    _captureDone = done;
    unawaited(done);
    _drag(model, at);
    _lastTick = Duration.zero;
    if (!_follow.isActive) unawaited(_follow.start());
  }

  /// Animates a user-initiated close, back or menu jump across the stage
  /// when a snapshot is available, falling back to an immediate switch in
  /// headless tests or when capture is unavailable.
  Future<void> _animateTo(CompassSlot target) async {
    if (!mounted ||
        !ctrl.enabled ||
        target == ctrl.current.value ||
        !(widget.canAnimate?.call() ?? true)) {
      await ctrl.show(target);
      return;
    }
    if (_model != null) {
      if (_committing) {
        _interruptCommit();
      } else if (_settling) {
        _anim.stop();
        _end();
      } else {
        await ctrl.show(target);
        return;
      }
    }
    final size = MediaQuery.sizeOf(context);
    final from = ctrl.current.value;
    final dx = target.grid.x - from.grid.x;
    final dy = target.grid.y - from.grid.y;
    final sideways = dx.abs() >= dy.abs();
    _extent = sideways ? size.width : size.height;
    final move = sideways
        ? (dx >= 0 ? CompassMove.right : CompassMove.left)
        : (dy >= 0 ? CompassMove.down : CompassMove.up);
    final here = ctrl.currentView;
    final model = _buildStageModel(
      from: from,
      move: move,
      target: target,
      part: null,
    );
    _metrics?.detach();
    final metrics = _SwipeMetrics();
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final width = math.min(size.width * ratio, 1280).round();

    final image = await ctrl
        .capture(here, width: width)
        .timeout(const Duration(milliseconds: 120), onTimeout: () => null);
    if (!mounted || _model != null || image == null) {
      image?.dispose();
      metrics.detach();
      for (final tile in model.tiles) {
        tile.image?.dispose();
        tile.image = null;
      }
      model.dispose();
      await ctrl.show(target);
      return;
    }
    _metrics = metrics;
    _model = model;
    _settling = true;
    _committing = true;
    _showStarted = false;
    _captureDone = null;
    CompassSwipe.active = true;
    ctrl.stage.value = model;
    _markCaptured(model, metrics, image);
    await _finishCommit(model, _extent * 1.4);
  }

  void _drag(CompassStageModel model, Offset at) {
    if (_extent <= 0) return;
    final d = at - _start;
    final v = _moveVector(model.move);
    final raw = (-d.dx * v.dx - d.dy * v.dy) / _extent;
    _rawDrag = math.max(0.0, raw);
    _fingerP = model.bounce ? _bounceProgress(raw) : raw.clamp(0.0, 1.0);
  }

  /// Once the stage has painted over everything, the dashboard leaves the
  /// frame. A platform view anywhere under a moving Flutter frame makes
  /// every frame wait on Android's own UI thread (hybrid composition), and
  /// the page under it keeps drawing its cameras for nobody.
  void _coverPlaneAfterPaint(CompassStageModel model) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (_model == model && model.ready) unawaited(ctrl.coverPlane(true));
    });
  }

  /// The dashboard back in the frame before the stage lifts, given two
  /// frames to draw again when the WebView plane actually re-enters.
  Future<void> _uncoverPlane() async {
    if (!ctrl.planeCovered.value) return;
    await ctrl.settlePlane();
    if (!ctrl.planeCovered.value) await _frames(2);
  }

  double _scaleFor(CompassStageModel model, double p) {
    if (!model.zoom) return 1;
    if (model.bounce) return 1 - p.clamp(0.0, _bounceMax) * _bounceShrink;
    final t = Curves.easeOut.transform((p / 0.2).clamp(0.0, 1.0));
    return ui.lerpDouble(1, _zoomScale, t)!;
  }

  // ── Settling ────────────────────────────────────────────────────────

  Future<void> _settleCommit(
    CompassStageModel model,
    double velocityPxPerSec,
  ) async {
    final p0 = model.progress.clamp(0.0, 1.0);
    final s0 = model.scale;
    final rem = (1.0 - p0).clamp(0.0, 1.0);
    final vNorm = (_extent > 0 ? velocityPxPerSec / _extent : 0.0).clamp(
      0.0,
      8.0,
    );
    if (!model.zoom) {
      final ms = ((110 + 150 * rem) / (1 + vNorm * 0.18))
          .clamp(90.0, 240.0)
          .round();
      await _tween(
        model,
        progress: 1,
        scale: 1,
        duration: Duration(milliseconds: ms),
        curve: Curves.easeOutCubic,
      );
      return;
    }
    // Single continuous Zoom arc: progress finishes gliding in while scale
    // smoothly expands back to full screen over the second half, avoiding a
    // mid-animation dead stop between sliding and zooming.
    final totalMs = ((220 + 140 * rem) / (1 + vNorm * 0.14))
        .clamp(200.0, 340.0)
        .round();
    final midScale = s0 > 0.88 ? 0.84 : math.min(s0, _zoomScale);
    void tick() {
      final u = _anim.value;
      final slideT = (u / 0.76).clamp(0.0, 1.0);
      final p = ui.lerpDouble(p0, 1.0, Curves.easeOutCubic.transform(slideT))!;
      final double s;
      if (u < 0.28) {
        final dipT = Curves.easeOut.transform(u / 0.28);
        s = ui.lerpDouble(s0, midScale, dipT)!;
      } else {
        final growT = Curves.easeInOutCubic.transform((u - 0.28) / 0.72);
        s = ui.lerpDouble(midScale, 1.0, growT)!;
      }
      model.update(progress: p, scale: s);
    }

    _anim.duration = Duration(milliseconds: totalMs);
    _anim.addListener(tick);
    try {
      await _anim.forward(from: 0).orCancel;
    } on TickerCanceled {
      // Interrupted or disposed.
    } finally {
      _anim.removeListener(tick);
    }
  }

  Future<void> _commit(double velocityPxPerSec) async {
    final model = _model;
    if (model == null) return;
    _settling = true;
    _committing = true;
    _showStarted = false;
    _follow.stop();
    // Wait briefly when a fast flick lifted before the snapshot completed so
    // the swipe still animates instead of hard-cutting.
    if (!model.ready && !model.noSnapshot) {
      await _captureDone?.timeout(
        const Duration(milliseconds: 180),
        onTimeout: () {},
      );
    }
    if (_model != model || !mounted) return;
    if (!model.ready) {
      _showStarted = true;
      await ctrl.show(model.target, part: model.part);
      if (_model == model) _end();
      return;
    }
    await _finishCommit(model, velocityPxPerSec);
  }

  Future<void> _finishCommit(
    CompassStageModel model,
    double velocityPxPerSec,
  ) async {
    await _settleCommit(model, velocityPxPerSec);
    if (_model != model || !mounted) return;
    _metrics?.motionTo = Timeline.now;
    _showStarted = true;
    final targetView = ctrl.layout.viewAt(model.target);
    final hadTargetShot = targetView != null && ctrl.shotOf(targetView) != null;
    // Only now, under a still full-screen frame of the target: the view
    // building or the page moving mid-slide would cost the motion frames.
    await ctrl
        .show(model.target, part: model.part)
        .timeout(const Duration(seconds: 2), onTimeout: () {});
    if (_model != model || !mounted) return;
    final dashboard = targetView?.isDashboard == true;
    // A dashboard view the page had to move to: the snapshot stays up
    // until the page holds that view, built and painted.
    if (dashboard) await ctrl.dashboardLanded();
    if (_model != model || !mounted) return;
    final landingMs = dashboard ? ctrl.landingMs : -1;
    _metrics?.landingMs = landingMs;
    await _uncoverPlane();
    if (_model != model || !mounted) return;
    if (model.ready) {
      await _tween(
        model,
        opacity: 0,
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOut,
      );
    }
    if (_model != model || !mounted) return;
    _end();
    _scheduleLandingShot(model.target, force: !hadTargetShot || landingMs >= 0);
  }

  Future<void> _cancel(double velocityPxPerSec) async {
    final model = _model;
    if (model == null) return;
    _settling = true;
    _committing = false;
    _follow.stop();
    if (!model.ready && !model.noSnapshot && model.progress > 0.02) {
      await _captureDone?.timeout(
        const Duration(milliseconds: 120),
        onTimeout: () {},
      );
    }
    if (_model != model || !mounted) return;
    if (model.ready) {
      final vNorm = (_extent > 0 ? velocityPxPerSec / _extent : 0.0).clamp(
        0.0,
        6.0,
      );
      final ms = ((110 + 110 * model.progress) / (1 + vNorm * 0.18))
          .clamp(90.0, 200.0)
          .round();
      await _tween(
        model,
        progress: 0,
        scale: 1,
        duration: Duration(milliseconds: ms),
        curve: Curves.easeOutCubic,
      );
      if (_model != model || !mounted) return;
      _metrics?.motionTo = Timeline.now;
      await _uncoverPlane();
      if (_model != model || !mounted) return;
    }
    _end();
  }

  Future<void> _settleBounce(double velocityPxPerSec) async {
    final model = _model;
    if (model == null) return;
    _settling = true;
    _committing = false;
    _follow.stop();
    if (!model.ready &&
        !model.noSnapshot &&
        (_fingerP > 0.004 || velocityPxPerSec > 120)) {
      await _captureDone?.timeout(
        const Duration(milliseconds: 140),
        onTimeout: () {},
      );
    }
    if (_model != model || !mounted) return;
    if (!model.ready) {
      _end();
      return;
    }
    final x0 = model.progress.clamp(0.0, _bounceMax);
    final vNorm = _extent > 0 ? velocityPxPerSec / _extent : 0.0;
    final vOut = vNorm.clamp(0.0, 6.0);
    final peak = math.max(_fingerP, _bounceProgress(_rawDrag + vOut * 0.07));
    if (x0 < 0.0005 && peak < 0.002) {
      await _uncoverPlane();
      if (_model != model || !mounted) return;
      _end();
      return;
    }
    // Critically damped spring x(t) = (x0 + c1 * t) * exp(-w * t) with
    // c1 >= 0 so x(t) returns smoothly to rest without crossing below zero.
    const w = _bounceOmega;
    double c1;
    if (peak > x0 + 0.001) {
      var lo = math.max(x0, 1e-6);
      var hi = math.max(lo, math.e * peak);
      for (var i = 0; i < 14; i++) {
        final mid = (lo + hi) * 0.5;
        if (mid * math.exp(x0 / mid - 1) < peak) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      c1 = w * (lo + hi) * 0.5;
    } else {
      final ratio = 1 - x0 / _bounceMax;
      final slope = _bounceSlope * ratio * ratio;
      final vInProgress = (vNorm * slope).clamp(-w * x0, 0.0);
      c1 = math.max(0.0, vInProgress + w * x0);
    }
    final hasCrest = c1 > w * x0 + 0.01;
    final totalSec = hasCrest ? 0.30 : 0.24;
    final endVal = (x0 + c1 * totalSec) * math.exp(-w * totalSec);
    void tick() {
      final u = _anim.value;
      final t = u * totalSec;
      final rawP = (x0 + c1 * t) * math.exp(-w * t) - endVal * u;
      final p = rawP.clamp(0.0, _bounceMax);
      model.update(progress: p, scale: _scaleFor(model, p));
    }

    _anim.duration = Duration(milliseconds: (totalSec * 1000).round());
    _anim.addListener(tick);
    try {
      await _anim.forward(from: 0).orCancel;
    } on TickerCanceled {
      // Interrupted or disposed.
    } finally {
      _anim.removeListener(tick);
    }
    if (_model != model || !mounted) return;
    model.update(progress: 0, scale: 1);
    _metrics?.motionTo = Timeline.now;
    await _uncoverPlane();
    if (_model != model || !mounted) return;
    _end();
  }

  Future<void> _tween(
    CompassStageModel model, {
    double? progress,
    double? scale,
    double? opacity,
    required Duration duration,
    required Curve curve,
  }) async {
    final p0 = model.progress, s0 = model.scale, o0 = model.opacity;
    void tick() {
      final t = curve.transform(_anim.value);
      model.update(
        progress: progress == null ? null : ui.lerpDouble(p0, progress, t),
        scale: scale == null ? null : ui.lerpDouble(s0, scale, t),
        opacity: opacity == null ? null : ui.lerpDouble(o0, opacity, t),
      );
    }

    _anim.duration = duration;
    _anim.addListener(tick);
    try {
      await _anim.forward(from: 0).orCancel;
    } on TickerCanceled {
      // Disposed mid-swipe.
    } finally {
      _anim.removeListener(tick);
    }
  }

  Future<void> _frames(int count) async {
    for (var i = 0; i < count; i++) {
      final done = Completer<void>();
      SchedulerBinding.instance.addPostFrameCallback((_) => done.complete());
      SchedulerBinding.instance.scheduleFrame();
      await done.future;
    }
  }

  void _end() {
    final model = _model;
    final metrics = _metrics;
    _model = null;
    _metrics = null;
    _settling = false;
    _committing = false;
    _showStarted = false;
    _captureDone = null;
    CompassSwipe.active = false;
    ctrl.overlaysHidden.value = false;
    if (model == null) {
      metrics?.detach();
      return;
    }
    if (metrics != null) _report(model, metrics);
    _follow.stop();
    if (ctrl.stage.value == model) ctrl.stage.value = null;
    unawaited(ctrl.settlePlane());
    for (final tile in model.tiles) {
      tile.image?.dispose();
      tile.image = null;
    }
    model.dispose();
  }

  /// One log line per swipe: the snapshot's wait and the frames drawn
  /// while it moved. Release builds batch FrameTiming deliveries once a
  /// second, so each swipe holds its own listener past the 1s batch window.
  void _report(CompassStageModel model, _SwipeMetrics metrics) {
    final total = metrics.clock.elapsedMilliseconds;
    final capture = metrics.captureMs;
    final page = metrics.landingMs < 0 ? '' : ', page ${metrics.landingMs}ms';
    final from = metrics.motionFrom;
    final to = metrics.motionTo == 0 ? 1 << 62 : metrics.motionTo;
    final slotFrom = model.from;
    final slotTarget = model.target;
    final bounceMove = model.bounce ? model.move : null;
    final landed = model.progress > 0.5;
    late final Timer timer;
    timer = Timer(const Duration(milliseconds: 1100), () {
      _pendingMetrics.remove(timer);
      metrics.detach();
      final all = metrics.timings;
      final frames = [
        for (final f in all)
          if (f.timestampInMicroseconds(ui.FramePhase.vsyncStart) >= from &&
              f.timestampInMicroseconds(ui.FramePhase.vsyncStart) <= to)
            f,
      ];
      if (frames.isEmpty) {
        ctrl.c.log.info(
          'compass',
          'swipe: ${all.length} frames, none in motion',
        );
        return;
      }
      final motionMs = (to == 1 << 62 ? 0 : to - from) ~/ 1000;
      double ms(Duration d) => d.inMicroseconds / 1000;
      final build = frames.map((f) => ms(f.buildDuration)).toList();
      final raster = frames.map((f) => ms(f.rasterDuration)).toList();
      final span = frames.map((f) => ms(f.totalSpan)).toList();
      double avg(List<double> v) => v.reduce((a, b) => a + b) / v.length;
      double max(List<double> v) => v.reduce(math.max);
      String f1(double v) => v.toStringAsFixed(1);
      final slow = span.where((v) => v > 16.7).length;
      final summary = bounceMove != null
          ? '$slotFrom bounced (${bounceMove.name})'
          : '$slotFrom->$slotTarget ${landed ? 'landed' : 'went back'}';
      ctrl.c.log.info(
        'compass',
        'swipe $summary in ${total}ms, '
            'snapshot ${capture}ms$page, moving ${motionMs}ms in ${frames.length} '
            'frames (${all.length} in all), '
            'build ${f1(avg(build))}/${f1(max(build))}ms, '
            'raster ${f1(avg(raster))}/${f1(max(raster))}ms, '
            'over 16.7ms $slow',
      );
    });
    _pendingMetrics[timer] = metrics;
  }

  /// A fresh snapshot of the view just landed on, for a later swipe that
  /// shows it as a neighbor without starting on it. Skipped when the cache
  /// already holds a shot of [slot] unless the page moved.
  void _scheduleLandingShot(CompassSlot slot, {bool force = true}) {
    _landingShot?.cancel();
    _landingShot = Timer(const Duration(milliseconds: 500), () {
      if (!mounted || _positions.isNotEmpty || _model != null) return;
      if (ctrl.current.value != slot || !ctrl.swipeReady) return;
      final view = ctrl.currentView;
      if (!force && ctrl.shotOf(view) != null) return;
      final size = MediaQuery.sizeOf(context);
      final ratio = MediaQuery.devicePixelRatioOf(context);
      final width = math.min(size.width * ratio, 1280).round();
      unawaited(
        ctrl.capture(view, width: width).then((image) => image?.dispose()),
      );
    });
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onDown,
          child: widget.child,
        ),
      );
}

/// The swipe on screen: the snapshots and stand-ins of the views, over
/// everything Compass shows, while a swipe moves. Nothing here takes a
/// touch; the finger keeps talking to whatever it went down on.
class CompassStageView extends StatelessWidget {
  const CompassStageView({super.key, required this.controller});

  final CompassController controller;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<CompassStageModel?>(
        valueListenable: controller.stage,
        builder: (context, model, _) {
          if (model == null) return const SizedBox.shrink();
          final scheme = Theme.of(context).colorScheme;
          final dark = Theme.of(context).brightness == Brightness.dark;
          return Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _StagePainter(
                    model: model,
                    layout: controller.layout,
                    showPosition: controller.showPosition,
                    colors: _StageColors(
                      ground: dark
                          ? const Color(0xFF060607)
                          : Color.lerp(scheme.surface, Colors.black, 0.42)!,
                      card: scheme.surfaceContainer,
                      ink: scheme.onSurfaceVariant,
                      dot: scheme.outline,
                      here: scheme.secondary,
                      ring: scheme.onSecondaryContainer,
                    ),
                    textDirection: Directionality.of(context),
                  ),
                  size: Size.infinite,
                ),
              ),
            ),
          );
        },
      );
}

class _StageColors {
  const _StageColors({
    required this.ground,
    required this.card,
    required this.ink,
    required this.dot,
    required this.here,
    required this.ring,
  });

  final Color ground;
  final Color card;
  final Color ink;
  final Color dot;
  final Color here;
  final Color ring;
}

/// One picture per frame: a few image draws and rounded rectangles, no
/// layers, blurs or shaders, which is what keeps it smooth on an Echo
/// Show 5.
class _StagePainter extends CustomPainter {
  _StagePainter({
    required this.model,
    required this.layout,
    required this.showPosition,
    required this.colors,
    required this.textDirection,
  }) : super(repaint: model);

  final CompassStageModel model;
  final CompassLayout layout;
  final bool showPosition;
  final _StageColors colors;
  final TextDirection textDirection;

  static final _labels = Expando<(TextPainter, TextPainter, double, int)>();
  final _fillPaint = Paint();
  final _imagePaint = Paint()..filterQuality = FilterQuality.low;
  final _ringPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    if (!model.ready) return;
    final s = model.scale;
    final gap = model.zoom ? size.shortestSide * 0.035 : 0.0;
    final pitch = Offset(size.width * s + gap, size.height * s + gap);
    // The whole cross slides by the target's place, which is more than one
    // step when a view between could not show.
    final travel = model.travel;
    final base =
        size.center(Offset.zero) -
        Offset(travel.dx * pitch.dx, travel.dy * pitch.dy) * model.progress;
    final alpha = model.opacity.clamp(0.0, 1.0);
    final screen = Offset.zero & size;
    // Under the tiles only while it shows between them. Once a view fills
    // the screen again (at rest, landed or fading out over the live view)
    // it is left out: faded along with the snapshot, it would darken the
    // live view for the length of the fade, a dark flash on every landing.
    final settled =
        s > 0.999 && (model.progress < 0.001 || model.progress > 0.999);
    if (!settled) {
      _fillPaint.color = colors.ground.withValues(alpha: alpha);
      canvas.drawRect(screen, _fillPaint);
    }
    // Keep the corner radius snapped to integer pixels (and constant at the
    // full card radius during a bounce) so Skia's OpenGL ES RRect mask cache
    // reuses a single cached entry instead of rasterizing new masks mid-swipe.
    final double radius;
    if (!model.zoom || settled) {
      radius = 0.0;
    } else if (model.bounce) {
      radius = (size.shortestSide * 0.04).roundToDouble();
    } else {
      radius =
          (size.shortestSide * 0.04 * ((1 - s) / (1 - _zoomScale)).clamp(0, 1))
              .roundToDouble();
    }
    final targetKey = layout.viewAt(model.target)?.key;
    for (final tile in model.tiles) {
      final center = base + Offset(tile.dx * pitch.dx, tile.dy * pitch.dy);
      final rect = Rect.fromCenter(
        center: center,
        width: size.width * s,
        height: size.height * s,
      );
      if (!rect.overlaps(screen)) continue;
      final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
      // The views around dim a little, so the one in hand reads first.
      final isHere = tile.dx == 0 && tile.dy == 0;
      final isTarget = tile.view.key == targetKey && !isHere;
      final dim = model.zoom && !model.bounce
          ? (isHere
                ? 0.28 * model.progress
                : isTarget
                ? 0.28 * (1 - model.progress)
                : 0.28)
          : 0.0;
      final image = tile.image;
      if (image != null) {
        if (radius > 0.5) {
          canvas.save();
          canvas.clipRRect(rrect);
        }
        final shade = (1.0 - dim).clamp(0.0, 1.0);
        if (shade < 0.995 || alpha < 0.999) {
          _imagePaint.colorFilter = ColorFilter.matrix(<double>[
            shade, 0, 0, 0, 0, //
            0, shade, 0, 0, 0,
            0, 0, shade, 0, 0,
            0, 0, 0, alpha, 0,
          ]);
        } else {
          _imagePaint.colorFilter = null;
        }
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          rect,
          _imagePaint,
        );
        if (radius > 0.5) canvas.restore();
      } else {
        _placeholder(canvas, tile, rrect, alpha, dim);
      }
    }
    final mapAlpha = model.bounce
        ? alpha * (model.progress / 0.035).clamp(0.0, 1.0)
        : alpha;
    if (showPosition && (model.bounce ? mapAlpha > 0.02 : alpha > 0.5)) {
      _position(canvas, size, mapAlpha);
    }
  }

  /// A view never seen yet: its glyph and name on a card, until a visit
  /// leaves a snapshot behind.
  void _placeholder(
    Canvas canvas,
    CompassTile tile,
    RRect rrect,
    double a,
    double dim,
  ) {
    final cardColor = dim > 0.01
        ? Color.lerp(colors.card, Colors.black, dim)!
        : colors.card;
    canvas.drawRRect(rrect, Paint()..color = cardColor.withValues(alpha: a));
    if (a <= 0.02) return;
    final rect = rrect.outerRect;
    final cached = _labels[tile];
    final unit = rect.shortestSide;
    final bucket = (a * 20).round();
    final TextPainter icon;
    final TextPainter label;
    if (cached != null && (cached.$3 - unit).abs() < 1 && cached.$4 == bucket) {
      icon = cached.$1;
      label = cached.$2;
    } else {
      final ink = colors.ink.withValues(alpha: bucket / 20);
      icon = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(tile.icon.codePoint),
          style: TextStyle(
            fontFamily: tile.icon.fontFamily,
            package: tile.icon.fontPackage,
            fontSize: unit * 0.16,
            color: ink,
          ),
        ),
        textDirection: textDirection,
      )..layout();
      label = TextPainter(
        text: TextSpan(
          text: tile.label,
          style: TextStyle(
            fontSize: unit * 0.055,
            fontWeight: FontWeight.w600,
            color: ink,
          ),
        ),
        textDirection: textDirection,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: rect.width * 0.8);
      _labels[tile] = (icon, label, unit, bucket);
    }
    final total = icon.height + unit * 0.03 + label.height;
    final top = rect.center.dy - total / 2;
    icon.paint(canvas, Offset(rect.center.dx - icon.width / 2, top));
    label.paint(
      canvas,
      Offset(rect.center.dx - label.width / 2, top + icon.height + unit * 0.03),
    );
  }

  /// The little map in the corner: a dot per view that can show, the one
  /// in hand marked.
  void _position(Canvas canvas, Size size, double a) {
    final slots = model.positionSlots;
    if (slots.length < 2) return;
    final minX = model.posMinX, maxX = model.posMaxX;
    final minY = model.posMinY, maxY = model.posMaxY;
    final unit = (size.shortestSide * 0.014).clamp(5.0, 9.0);
    final step = unit * 1.7;
    final pad = unit * 1.3;
    final w = (maxX - minX) * step + unit + pad * 2;
    final h = (maxY - minY) * step + unit + pad * 2;
    final inset = size.shortestSide * 0.03;
    final box = Rect.fromLTWH(size.width - inset - w, inset, w, h);
    _fillPaint.color = Colors.black.withValues(alpha: 0.55 * a);
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, Radius.circular(pad + unit / 2)),
      _fillPaint,
    );
    final here = model.progress < 0.5 ? model.from : model.target;
    final bounceOffset = model.bounce
        ? model.travel *
              (model.progress / _bounceMax).clamp(0.0, 1.0) *
              (step * 0.35)
        : Offset.zero;
    for (final slot in slots) {
      final on = slot == here;
      final c =
          Offset(
            box.left + pad + unit / 2 + (slot.grid.x - minX) * step,
            box.top + pad + unit / 2 + (slot.grid.y - minY) * step,
          ) +
          (on ? bounceOffset : Offset.zero);
      _fillPaint.color = (on ? colors.here : colors.dot).withValues(alpha: a);
      canvas.drawCircle(c, unit / 2, _fillPaint);
      if (on) {
        _ringPaint.color = colors.ring.withValues(alpha: a);
        canvas.drawCircle(c, unit / 2 + 1.5, _ringPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StagePainter old) =>
      old.model != model || old.colors.ground != colors.ground;
}
