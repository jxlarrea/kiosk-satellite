import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../managers/native_dashboards/dashboard_conditions.dart';
import 'scrolling_cards.dart';

export '../../managers/native_dashboards/dashboard_conditions.dart'
    show FlashSpec, FlashStyle;

/// Shared phase driver for all flashing icons and backgrounds on screen.
///
/// Every active slot with the same period shares one phase derived from
/// monotonic elapsed milliseconds, so multiple alert cards, rows and badges
/// stay locked in step and ignore Android's `0x` Animator duration scale.
///
/// When only [FlashStyle.blink] slots are in sight, a single coalesced
/// [Timer] wakes only at the next half-period transition (zero FPS between
/// beats). A hardware vsync [Ticker] runs only while at least one visible
/// [FlashStyle.pulse] slot is subscribed, and stops immediately when the
/// last visible subscriber leaves sight.
class DashboardFlashClock {
  DashboardFlashClock._();

  static final DashboardFlashClock instance = DashboardFlashClock._();

  final Map<(int, int), _PulseChannel> _pulses = {};
  final Map<(int, int), _BlinkChannel> _blinks = {};

  Ticker? _ticker;
  int _tickerBaseMs = 0;

  Timer? _blinkTimer;
  final Stopwatch _blinkWatch = Stopwatch();
  int _blinkElapsedMs = 0;
  int _lastWatchMs = 0;

  /// Returns a shared [Animation] for a [FlashStyle.pulse] slot of
  /// [periodMs], oscillating smoothly from [floor] to `1.0`.
  Animation<double> acquirePulse(int periodMs, {double floor = 0}) {
    final floorByte = (floor.clamp(0.0, 1.0) * 255).round();
    final key = (periodMs, floorByte);
    final channel = _pulses.putIfAbsent(
      key,
      () => _PulseChannel(periodMs, floorByte / 255),
    );
    channel.refs++;
    _syncTicker();
    return channel;
  }

  void releasePulse(int periodMs, {double floor = 0}) {
    final floorByte = (floor.clamp(0.0, 1.0) * 255).round();
    final key = (periodMs, floorByte);
    final channel = _pulses[key];
    if (channel == null) return;
    if (--channel.refs <= 0) {
      _pulses.remove(key);
      _syncTicker();
    }
  }

  /// Returns a shared [Animation] for a [FlashStyle.blink] slot of
  /// [periodMs], stepping cleanly between `1.0` and [offValue].
  Animation<double> acquireBlink(int periodMs, {double offValue = 0}) {
    final offByte = (offValue.clamp(0.0, 1.0) * 255).round();
    final key = (periodMs, offByte);
    final channel = _blinks.putIfAbsent(
      key,
      () => _BlinkChannel(periodMs, offByte / 255),
    );
    if (channel.refs == 0) {
      _advanceBlinkClock(0);
      channel.sync(_blinkElapsedMs, notify: false);
    }
    channel.refs++;
    _scheduleNextBlink();
    return channel;
  }

  void releaseBlink(int periodMs, {double offValue = 0}) {
    final offByte = (offValue.clamp(0.0, 1.0) * 255).round();
    final key = (periodMs, offByte);
    final channel = _blinks[key];
    if (channel == null) return;
    if (--channel.refs <= 0) {
      _blinks.remove(key);
      if (_blinks.isEmpty) {
        _blinkTimer?.cancel();
        _blinkTimer = null;
        _blinkWatch
          ..stop()
          ..reset();
        _blinkElapsedMs = 0;
        _lastWatchMs = 0;
      } else {
        _scheduleNextBlink();
      }
    }
  }

  void _syncTicker() {
    if (_pulses.isEmpty) {
      _ticker?.stop();
      _ticker?.dispose();
      _ticker = null;
      return;
    }
    if (_ticker != null) return;
    // Align with the blink clock when one is already running so Pulse and
    // Blink cards share the same beat origin.
    _tickerBaseMs = _blinks.isNotEmpty ? _blinkElapsedMs : 0;
    for (final c in _pulses.values) {
      c.sync(_tickerBaseMs, notify: false);
    }
    _ticker = Ticker(_onTick)..start();
  }

  void _onTick(Duration elapsed) {
    final nowMs = _tickerBaseMs + elapsed.inMilliseconds;
    for (final c in _pulses.values) {
      c.sync(nowMs, notify: true);
    }
  }

  void _advanceBlinkClock(int expectedStepMs) {
    if (!_blinkWatch.isRunning) {
      _blinkWatch.start();
      _lastWatchMs = 0;
      return;
    }
    final watchNow = _blinkWatch.elapsedMilliseconds;
    final realDelta = watchNow - _lastWatchMs;
    _lastWatchMs = watchNow;
    // Under real execution Stopwatch advances by at least the timer's wait
    // so cycles never drift. Under FakeAsync in widget tests virtual time
    // jumps while Stopwatch barely moves, so expectedStepMs advances the
    // clock instead.
    _blinkElapsedMs += expectedStepMs > 0 && realDelta < expectedStepMs ~/ 2
        ? expectedStepMs
        : realDelta;
  }

  void _scheduleNextBlink() {
    _blinkTimer?.cancel();
    _blinkTimer = null;
    if (_blinks.isEmpty) return;
    if (!_blinkWatch.isRunning) {
      _blinkWatch.start();
      _lastWatchMs = 0;
    } else {
      _advanceBlinkClock(0);
    }
    var nextStep = maxFlashPeriodMs;
    for (final c in _blinks.values) {
      final rem = c.msUntilFlip(_blinkElapsedMs);
      if (rem < nextStep) nextStep = rem;
    }
    if (nextStep < 1) nextStep = 1;
    final step = nextStep;
    _blinkTimer = Timer(Duration(milliseconds: step), () {
      _blinkTimer = null;
      _advanceBlinkClock(step);
      for (final c in _blinks.values) {
        c.sync(_blinkElapsedMs, notify: true);
      }
      _scheduleNextBlink();
    });
  }

  /// Resets all shared channels for tests.
  @visibleForTesting
  void resetForTest() {
    _ticker?.stop();
    _ticker?.dispose();
    _ticker = null;
    _blinkTimer?.cancel();
    _blinkTimer = null;
    _blinkWatch
      ..stop()
      ..reset();
    _blinkElapsedMs = 0;
    _lastWatchMs = 0;
    _pulses.clear();
    _blinks.clear();
  }
}

class _PulseChannel extends Animation<double>
    with
        AnimationEagerListenerMixin,
        AnimationLocalListenersMixin,
        AnimationLocalStatusListenersMixin {
  _PulseChannel(this.periodMs, this.floor);

  final int periodMs;
  final double floor;
  int refs = 0;
  double _value = 1.0;
  int _alphaByte = 255;

  @override
  AnimationStatus get status => AnimationStatus.forward;

  @override
  double get value => _value;

  void sync(int nowMs, {required bool notify}) {
    final phase = (nowMs % periodMs) / periodMs;
    final wave = 0.5 * (1.0 + math.cos(2.0 * math.pi * phase));
    final next = floor + (1.0 - floor) * wave;
    final byte = (next * 255).round();
    if (byte == _alphaByte) return;
    _alphaByte = byte;
    _value = next;
    if (notify) notifyListeners();
  }
}

class _BlinkChannel extends Animation<double>
    with
        AnimationEagerListenerMixin,
        AnimationLocalListenersMixin,
        AnimationLocalStatusListenersMixin {
  _BlinkChannel(this.periodMs, this.offValue)
    : halfMs = math.max(1, periodMs ~/ 2);

  final int periodMs;
  final int halfMs;
  final double offValue;
  int refs = 0;
  bool _on = true;

  bool get isOn => _on;

  @override
  AnimationStatus get status => AnimationStatus.forward;

  @override
  double get value => _on ? 1.0 : offValue;

  int msUntilFlip(int nowMs) {
    final inCycle = nowMs % periodMs;
    return inCycle < halfMs ? halfMs - inCycle : periodMs - inCycle;
  }

  void sync(int nowMs, {required bool notify}) {
    final nextOn = (nowMs % periodMs) < halfMs;
    if (nextOn == _on) return;
    _on = nextOn;
    if (notify) notifyListeners();
  }
}

const double iconPulseFloor = 0.2;
const double iconBlinkOffOpacity = 0.12;

/// Modulates [child]'s composited layer opacity for [spec] without
/// rebuilding or repainting [child] on intermediate frames.
///
/// When [spec] is null or [preview] is true, returns [child] untouched with
/// zero extra widgets or render objects.
class FlashSlot extends StatelessWidget {
  const FlashSlot({
    super.key,
    required this.spec,
    required this.preview,
    required this.child,
    this.pulseFloor = iconPulseFloor,
    this.blinkOff = iconBlinkOffOpacity,
  });

  final FlashSpec? spec;
  final bool preview;
  final double pulseFloor;
  final double blinkOff;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = spec;
    if (s == null || preview) return child;
    return _ActiveFlashSlot(
      spec: s,
      pulseFloor: pulseFloor,
      blinkOff: blinkOff,
      child: child,
    );
  }
}

class _ActiveFlashSlot extends StatefulWidget {
  const _ActiveFlashSlot({
    required this.spec,
    required this.pulseFloor,
    required this.blinkOff,
    required this.child,
  });

  final FlashSpec spec;
  final double pulseFloor;
  final double blinkOff;
  final Widget child;

  @override
  State<_ActiveFlashSlot> createState() => _ActiveFlashSlotState();
}

class _ActiveFlashSlotState extends State<_ActiveFlashSlot>
    with ViewportSightMixin {
  Animation<double>? _animation;
  FlashSpec? _boundSpec;
  double _boundFloor = 0;
  double _boundOff = 0;

  @override
  void onSightChanged() {
    final changed = _rebind();
    if (changed && sightInitialized && mounted) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(_ActiveFlashSlot old) {
    super.didUpdateWidget(old);
    if (old.spec != widget.spec ||
        old.pulseFloor != widget.pulseFloor ||
        old.blinkOff != widget.blinkOff) {
      _release();
      _rebind();
    }
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  bool _rebind() {
    if (!cardInSight) {
      if (_animation == null) return false;
      _release();
      return true;
    }
    if (_animation != null &&
        _boundSpec == widget.spec &&
        _boundFloor == widget.pulseFloor &&
        _boundOff == widget.blinkOff) {
      return false;
    }
    _release();
    final s = widget.spec;
    _boundSpec = s;
    _boundFloor = widget.pulseFloor;
    _boundOff = widget.blinkOff;
    _animation = s.style == FlashStyle.pulse
        ? DashboardFlashClock.instance.acquirePulse(
            s.periodMs,
            floor: widget.pulseFloor,
          )
        : DashboardFlashClock.instance.acquireBlink(
            s.periodMs,
            offValue: widget.blinkOff,
          );
    return true;
  }

  void _release() {
    final s = _boundSpec;
    if (_animation == null || s == null) return;
    if (s.style == FlashStyle.pulse) {
      DashboardFlashClock.instance.releasePulse(s.periodMs, floor: _boundFloor);
    } else {
      DashboardFlashClock.instance.releaseBlink(
        s.periodMs,
        offValue: _boundOff,
      );
    }
    _animation = null;
    _boundSpec = null;
  }

  @override
  Widget build(BuildContext context) {
    final anim = _animation ?? const AlwaysStoppedAnimation<double>(1.0);
    return FadeTransition(
      opacity: anim,
      child: RepaintBoundary(child: widget.child),
    );
  }
}

/// Steps [builder] between `true` (alert on) and `false` (alert off) at
/// [periodMs] using the zero-FPS shared blink timer while in sight. Used
/// only when a blinking background switches between opposite dark/light ink
/// polarities.
class FlashBlinkStepBuilder extends StatefulWidget {
  const FlashBlinkStepBuilder({
    super.key,
    required this.periodMs,
    required this.preview,
    required this.builder,
  });

  final int periodMs;
  final bool preview;
  final Widget Function(BuildContext context, bool on) builder;

  @override
  State<FlashBlinkStepBuilder> createState() => _FlashBlinkStepBuilderState();
}

class _FlashBlinkStepBuilderState extends State<FlashBlinkStepBuilder>
    with ViewportSightMixin {
  Animation<double>? _channel;
  int? _boundPeriod;

  bool get _isOn => (_channel?.value ?? 1.0) >= 0.5;

  void _onBeat() {
    if (mounted) setState(() {});
  }

  @override
  void onSightChanged() {
    final wasOn = _isOn;
    _rebind();
    if (sightInitialized && mounted && _isOn != wasOn) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(FlashBlinkStepBuilder old) {
    super.didUpdateWidget(old);
    if (old.periodMs != widget.periodMs || old.preview != widget.preview) {
      _release();
      _rebind();
    }
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  void _rebind() {
    if (widget.preview || !cardInSight) {
      _release();
      return;
    }
    if (_channel != null && _boundPeriod == widget.periodMs) return;
    _release();
    _boundPeriod = widget.periodMs;
    _channel = DashboardFlashClock.instance.acquireBlink(widget.periodMs)
      ..addListener(_onBeat);
  }

  void _release() {
    final ch = _channel;
    final p = _boundPeriod;
    if (ch == null || p == null) return;
    ch.removeListener(_onBeat);
    DashboardFlashClock.instance.releaseBlink(p);
    _channel = null;
    _boundPeriod = null;
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, widget.preview || !cardInSight || _isOn);
}
