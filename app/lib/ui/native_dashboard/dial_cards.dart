import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';

/// Where a dial's ring starts, in degrees clockwise from three o'clock,
/// and how far it sweeps: Home Assistant's 270 degree ring, open at the
/// bottom.
const _start = 135.0;
const _sweep = 270.0;

/// The value, 0 to 1, a touch at [local] picks on a dial of [size]. A touch
/// in the open gap at the bottom picks the nearer end.
double dialFraction(Offset local, Size size) {
  final c = size.center(Offset.zero);
  var a = math.atan2(local.dy - c.dy, local.dx - c.dx) * 180 / math.pi;
  if (a < 0) a += 360;
  final rel = (a - _start + 360) % 360;
  if (rel <= _sweep) return rel / _sweep;
  return rel < _sweep + (360 - _sweep) / 2 ? 1 : 0;
}

/// A dial's ring: the track, the value along it, an optional dot for a
/// second reading (a room's temperature) and the knob.
class DialPainter extends CustomPainter {
  DialPainter({
    required this.value,
    required this.track,
    required this.color,
    required this.stroke,
    this.now,
    this.nowColor,
    this.knob = true,
    this.fillAbove = false,
  });

  final double value;

  /// Fills from the value to the end instead of from the start: a
  /// thermostat that cools works down from above its target.
  final bool fillAbove;
  final double? now;
  final Color track;
  final Color color;
  final Color? nowColor;
  final double stroke;
  final bool knob;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - stroke / 2 - 4;
    final rect = Rect.fromCircle(center: c, radius: r);
    double rad(double deg) => deg * math.pi / 180;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, rad(_start), rad(_sweep), false, line..color = track);
    final v = value.clamp(0, 1).toDouble();
    final (from, to) = fillAbove ? (v, 1.0) : (0.0, v);
    if (to > from) {
      canvas.drawArc(
        rect,
        rad(_start + _sweep * from),
        rad(_sweep * (to - from)),
        false,
        line..color = color,
      );
    }
    Offset at(double f) {
      final a = rad(_start + _sweep * f.clamp(0, 1));
      return c + Offset(math.cos(a), math.sin(a)) * r;
    }

    if (now case final n?) {
      canvas.drawCircle(at(n), 3, Paint()..color = nowColor ?? color);
    }
    if (knob) {
      final k = at(v);
      canvas.drawCircle(k, stroke / 2 + 3, Paint()..color = Colors.white);
      canvas.drawCircle(
        k,
        stroke / 2 + 3,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(DialPainter old) =>
      old.value != value ||
      old.now != now ||
      old.track != track ||
      old.color != color ||
      old.nowColor != nowColor ||
      old.stroke != stroke ||
      old.knob != knob ||
      old.fillAbove != fillAbove;
}

/// A ring the finger drags along. [onChanged] follows the finger and
/// [onDone] runs once when it lifts. A touch on the ring band belongs to
/// the dial at once, so a dashboard that scrolls does not take a drag along
/// it. Taps and holds inside the ring go to [onTap] and [onHold].
class _DialGestures extends StatelessWidget {
  const _DialGestures({
    required this.size,
    required this.stroke,
    required this.enabled,
    required this.onChanged,
    required this.onDone,
    required this.child,
    this.onTap,
    this.onHold,
  });

  final double size;
  final double stroke;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final VoidCallback onDone;
  final VoidCallback? onTap;
  final VoidCallback? onHold;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final box = Size.square(size);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onHold,
      child: RawGestureDetector(
        gestures: {
          if (enabled)
            _RingDragRecognizer:
                GestureRecognizerFactoryWithHandlers<_RingDragRecognizer>(
                  () => _RingDragRecognizer(size: size, stroke: stroke),
                  (r) {
                    r
                      ..size = size
                      ..stroke = stroke
                      ..onStart = (d) {
                        onChanged(dialFraction(d.localPosition, box));
                      }
                      ..onUpdate = (d) {
                        onChanged(dialFraction(d.localPosition, box));
                      }
                      ..onEnd = (_) {
                        onDone();
                      }
                      ..onCancel = onDone;
                  },
                ),
        },
        child: SizedBox.square(dimension: size, child: child),
      ),
    );
  }
}

/// A pan that only touches on a dial's ring band start, and that wins its
/// pointer at once.
class _RingDragRecognizer extends PanGestureRecognizer {
  _RingDragRecognizer({required this.size, required this.stroke});

  double size;
  double stroke;

  /// Whether [local] is on the ring, with a finger's width either side.
  static bool onRing(Offset local, double size, double stroke) {
    final r = size / 2 - stroke / 2 - 4;
    final d = (local - Offset(size / 2, size / 2)).distance;
    final reach = math.max(stroke, 24.0);
    return (d - r).abs() <= reach;
  }

  @override
  bool isPointerAllowed(PointerEvent event) =>
      onRing(event.localPosition, size, stroke) &&
      super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

@visibleForTesting
bool dialTouchOnRing(Offset local, double size, double stroke) =>
    _RingDragRecognizer.onRing(local, size, stroke);

/// Home Assistant's Light card: a ring for the brightness with the
/// percentage and the name in it. Drag along the ring to dim, tap to
/// toggle and hold for more info.
class LightDialCard extends StatefulWidget {
  const LightDialCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<LightDialCard> createState() => _LightDialCardState();
}

class _LightDialCardState extends State<LightDialCard> {
  double? _drag;
  late final _ticks = StepTicks(
    () => widget.scope.feedback(TouchFeedback.tick),
  );

  /// Where the last drag ended, shown until the light's state reaches it.
  double? _sent;

  void _done() {
    if (!_ticks.end()) widget.scope.feedback(TouchFeedback.tap);
    final v = _drag;
    final id = widget.card.entity;
    setState(() {
      _sent = v;
      _drag = null;
    });
    if (v == null || id == null) return;
    final pct = (v * 100).round();
    unawaited(
      widget.scope.manager.runAction({
        'action': 'perform-action',
        'perform_action': pct == 0 ? 'light.turn_off' : 'light.turn_on',
        'target': {'entity_id': id},
        if (pct > 0) 'data': {'brightness_pct': pct},
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, card = widget.card;
    final id = card.entity;
    if (id == null) return const SizedBox.shrink();
    return ValueListenableBuilder<EntityState?>(
      valueListenable: scope.manager.entities.watch(id),
      builder: (context, s, _) {
        final m = scope.metrics, t = scope.theme;
        final on = s?.state == 'on';
        final b = s?.attributes['brightness'];
        final live = on
            ? (b is num ? (b / 255).clamp(0, 1).toDouble() : 1.0)
            : 0.0;
        if (_sent != null && (live - _sent!).abs() < .02) _sent = null;
        final value = _drag ?? _sent ?? live;
        final color = t.domainColor(s);
        final off = s == null || s.unavailable;
        final name = card.name ?? s?.friendlyName ?? id;
        final pct = (value * 100).round();
        final shown = on || _drag != null
            ? '$pct'
            : scope.manager.stateWord('light', s?.state ?? 'off');
        return _Card(
          scope: scope,
          dimmed: off,
          child: LayoutBuilder(
            builder: (context, box) {
              final d = math.max(
                0.0,
                math.min(box.maxWidth - 32, box.maxHeight - 28),
              );
              return Stack(
                children: [
                  Center(
                    child: Semantics(
                      slider: true,
                      label: name,
                      value: on ? '$pct%' : shown,
                      child: _DialGestures(
                        size: d,
                        stroke: m.ring,
                        enabled: !off && lightHasBrightness(s),
                        onChanged: (v) {
                          _ticks.move(v);
                          setState(() => _drag = v);
                        },
                        onDone: _done,
                        onTap: runCardAction(scope, tapAction(card, id), id),
                        onHold: runCardAction(scope, holdAction(card, id), id),
                        child: CustomPaint(
                          painter: DialPainter(
                            value: value,
                            track: t.box,
                            color: color,
                            stroke: m.ring,
                            knob: lightHasBrightness(s),
                          ),
                          child: Center(
                            child: Padding(
                              padding: EdgeInsets.all(m.ring + 12),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  FittedBox(
                                    child: Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(text: shown),
                                          if (on || _drag != null)
                                            TextSpan(
                                              text: '%',
                                              style: TextStyle(
                                                fontSize: m.big / 2,
                                                color: t.muted,
                                              ),
                                            ),
                                        ],
                                      ),
                                      style: TextStyle(
                                        fontSize: on || _drag != null
                                            ? m.big
                                            : m.big * .6,
                                        height: 1,
                                        color: t.text,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: m.state,
                                      color: t.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 12,
                    left: 12,
                    child: CardDisc(
                      scope: scope,
                      icon:
                          card.icon ??
                          s?.icon ??
                          domainIcon(s, fallbackDomain: 'light'),
                      color: color,
                      active: on,
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

/// A climate entity's target temperature as the person changes it: shown at
/// once, and sent to Home Assistant once they stop.
class ClimateTargetDraft {
  ClimateTargetDraft(this.manager, this.onChange);

  final NativeDashboardManager manager;
  final VoidCallback onChange;

  double? _value;
  Timer? _send;

  static double? number(EntityState? s, String key) {
    final v = s?.attributes[key];
    return v is num ? v.toDouble() : null;
  }

  static double step(EntityState? s) =>
      number(s, 'target_temp_step') ??
      (s?.attributes['temperature_unit'] == '°F' ? 1 : .5);

  static double min(EntityState? s) => number(s, 'min_temp') ?? 7;
  static double max(EntityState? s) => number(s, 'max_temp') ?? 35;

  /// The target on screen: the one being picked, else Home Assistant's.
  double? target(EntityState? s) {
    final live = number(s, 'temperature');
    if (_value != null &&
        _send?.isActive != true &&
        live != null &&
        (live - _value!).abs() < .01) {
      _value = null;
    }
    return _value ?? live;
  }

  /// Sets the target to [v], on the entity's steps and inside its range,
  /// and sends it after [delay] unless another change comes first.
  void set(
    EntityState s,
    double v, {
    Duration delay = const Duration(milliseconds: 800),
  }) {
    final st = step(s);
    final next = ((v / st).round() * st).clamp(min(s), max(s)).toDouble();
    _value = next;
    onChange();
    _send?.cancel();
    _send = Timer(delay, () {
      unawaited(
        manager.runAction({
          'action': 'perform-action',
          'perform_action': 'climate.set_temperature',
          'target': {'entity_id': s.entityId},
          'data': {'temperature': next},
        }),
      );
      onChange();
    });
  }

  /// [v] as the entity shows it: one decimal on half steps, else whole.
  static String shown(EntityState? s, double v) =>
      '${step(s) < 1 ? v.toStringAsFixed(1) : v.round()}°';

  void dispose() => _send?.cancel();
}

/// The MDI icon Home Assistant shows for an HVAC mode.
String hvacModeIcon(String mode) => switch (mode) {
  'heat' => 'mdi:fire',
  'cool' => 'mdi:snowflake',
  'heat_cool' => 'mdi:sun-snowflake-variant',
  'auto' => 'mdi:thermostat-auto',
  'dry' => 'mdi:water-percent',
  'fan_only' => 'mdi:fan',
  'off' => 'mdi:power',
  _ => 'mdi:thermostat',
};

/// Home Assistant's Thermostat card: a ring for the target temperature with
/// steps down and up beside it, what the thermostat is doing and the room's
/// temperature, and the HVAC modes under it when the card has that
/// feature.
class ThermostatCard extends StatefulWidget {
  const ThermostatCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<ThermostatCard> createState() => _ThermostatCardState();
}

class _ThermostatCardState extends State<ThermostatCard> {
  late final _draft = ClimateTargetDraft(
    widget.scope.manager,
    () => mounted ? setState(() {}) : null,
  );

  /// The target the last tick was for, while a drag moves it.
  double? _tickedAt;
  bool _ticked = false;

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  /// A tick each time a drag moves the target a step.
  void _dragTo(EntityState s, double v) {
    _draft.set(s, v, delay: const Duration(seconds: 30));
    final target = _draft.target(s);
    if (_tickedAt != null && target != _tickedAt) {
      _ticked = true;
      widget.scope.feedback(TouchFeedback.tick);
    }
    _tickedAt = target;
  }

  /// The modes the card's HVAC modes feature shows: its own list, else
  /// every mode the entity has.
  List<String>? _featureModes(EntityState? s) {
    final features = widget.card.config['features'];
    if (features is! List) return null;
    for (final f in features) {
      if (f is Map && f['type'] == 'climate-hvac-modes') {
        final own = f['hvac_modes'];
        final all = s?.attributes['hvac_modes'];
        final list = own is List ? own : (all is List ? all : const []);
        return list.whereType<String>().toList();
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, card = widget.card;
    final id = card.entity;
    if (id == null) return const SizedBox.shrink();
    final mgr = scope.manager;
    return ValueListenableBuilder<EntityState?>(
      valueListenable: mgr.entities.watch(id),
      builder: (context, s, _) {
        final m = scope.metrics, t = scope.theme;
        final off = s == null || s.unavailable;
        final target = _draft.target(s);
        final current = ClimateTargetDraft.number(s, 'current_temperature');
        final lo = ClimateTargetDraft.min(s), hi = ClimateTargetDraft.max(s);
        double frac(double v) => ((v - lo) / (hi - lo)).clamp(0, 1).toDouble();
        final color = s?.state == 'off' ? t.muted : t.domainColor(s);
        final action = s?.attributes['hvac_action'];
        final doing = action is String
            ? mgr.attributeWord('climate', 'hvac_action', action)
            : mgr.stateWord('climate', s?.state ?? '');
        final name = card.name ?? s?.friendlyName ?? id;
        final modes = _featureModes(s);
        final step = ClimateTargetDraft.step(s);
        final setName = mgr.serviceName(
          'climate',
          'set_temperature',
          'Target temperature',
          field: 'temperature',
        );
        final pad = m.inset - 2;
        final stepSize = m.rowHeight == 48 ? 36.0 : 44.0;
        Widget stepButton(IconData icon, double by) => Semantics(
          button: true,
          label: target == null
              ? setName
              : '$setName ${ClimateTargetDraft.shown(s, target + by)}',
          child: SizedBox.square(
            dimension: stepSize,
            child: IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: t.controls.fill,
                foregroundColor: t.controls.icon,
                side: t.controls.rim == null
                    ? null
                    : BorderSide(
                        color: t.controls.rim!,
                        width: t.controls.rimWidth,
                      ),
              ),
              padding: EdgeInsets.zero,
              iconSize: stepSize * .5,
              onPressed: off || target == null
                  ? null
                  : scope.tapped(() => _draft.set(s, target + by)),
              icon: Icon(icon),
            ),
          ),
        );
        return _Card(
          scope: scope,
          dimmed: off,
          child: Padding(
            padding: EdgeInsets.all(pad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: m.name,
                    fontWeight: FontWeight.w600,
                    color: t.text,
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final d = math.max(
                        0.0,
                        math.min(
                          box.maxWidth - 2 * stepSize - 24,
                          box.maxHeight,
                        ),
                      );
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Padding(
                            padding: EdgeInsets.only(top: d * .35),
                            child: stepButton(Icons.remove, -step),
                          ),
                          const SizedBox(width: 12),
                          Semantics(
                            slider: true,
                            label: setName,
                            value: target == null
                                ? ''
                                : ClimateTargetDraft.shown(s, target),
                            child: _DialGestures(
                              size: d,
                              stroke: m.ring,
                              enabled: !off && target != null,
                              onChanged: (v) {
                                if (s != null) _dragTo(s, lo + (hi - lo) * v);
                              },
                              onDone: () {
                                if (!_ticked) {
                                  scope.feedback(TouchFeedback.tap);
                                }
                                _tickedAt = null;
                                _ticked = false;
                                final v = _draft.target(s);
                                if (s != null && v != null) {
                                  _draft.set(s, v, delay: Duration.zero);
                                }
                              },
                              onTap: runCardAction(
                                scope,
                                card.config['tap_action'] is Map
                                    ? tapAction(card, id)
                                    : const {'action': 'more-info'},
                                id,
                              ),
                              onHold: runCardAction(
                                scope,
                                holdAction(card, id),
                                id,
                              ),
                              child: CustomPaint(
                                painter: DialPainter(
                                  value: target == null ? 0 : frac(target),
                                  now: current == null ? null : frac(current),
                                  nowColor: t.text,
                                  track: t.box,
                                  color: color,
                                  stroke: m.ring,
                                  knob: target != null,
                                  fillAbove: s?.state == 'cool',
                                ),
                                child: Center(
                                  child: Padding(
                                    padding: EdgeInsets.all(m.ring + 10),
                                    child: FittedBox(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            doing,
                                            style: TextStyle(
                                              fontSize: m.state,
                                              fontWeight: FontWeight.w600,
                                              color: color,
                                            ),
                                          ),
                                          Text(
                                            target == null
                                                ? (current == null
                                                      ? ''
                                                      : ClimateTargetDraft.shown(
                                                          s,
                                                          current,
                                                        ))
                                                : ClimateTargetDraft.shown(
                                                    s,
                                                    target,
                                                  ),
                                            style: TextStyle(
                                              fontSize: m.big * 1.25,
                                              height: 1.1,
                                              color: t.text,
                                            ),
                                          ),
                                          if (current != null && target != null)
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                MdiIcon(
                                                  name: 'mdi:thermometer',
                                                  size: m.state + 2,
                                                  color: t.muted,
                                                  fallback: Icons.thermostat,
                                                ),
                                                Text(
                                                  ClimateTargetDraft.shown(
                                                    s,
                                                    current,
                                                  ),
                                                  style: TextStyle(
                                                    fontSize: m.state,
                                                    color: t.muted,
                                                  ),
                                                ),
                                              ],
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Padding(
                            padding: EdgeInsets.only(top: d * .35),
                            child: stepButton(Icons.add, step),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (modes != null && modes.isNotEmpty) ...[
                  SizedBox(height: m.gap),
                  SizedBox(
                    height: m.featureHeight,
                    child: Row(
                      children: [
                        for (final mode in modes)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                              ),
                              child: _ModeButton(
                                scope: scope,
                                icon: hvacModeIcon(mode),
                                label: mgr.stateWord('climate', mode),
                                on: s?.state == mode,
                                color: mode == 'off'
                                    ? t.muted
                                    : t.domainColor(s),
                                onTap: off
                                    ? null
                                    : scope.tapped(
                                        () => unawaited(
                                          mgr.runAction({
                                            'action': 'perform-action',
                                            'perform_action':
                                                'climate.set_hvac_mode',
                                            'target': {'entity_id': id},
                                            'data': {'hvac_mode': mode},
                                          }),
                                        ),
                                      ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.scope,
    required this.icon,
    required this.label,
    required this.on,
    required this.color,
    required this.onTap,
  });

  final CardScope scope;
  final String icon;
  final String label;
  final bool on;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ctl = scope.theme.controls;
    final size = Size.square(scope.metrics.featureHeight);
    return Semantics(
      button: true,
      selected: on,
      label: label,
      child: Material(
        color: ctl.fillFor(on, color),
        shape: ctl.shape(size, on: on, accent: color),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Center(
            child: MdiIcon(
              name: icon,
              size: scope.metrics.rowHeight == 48 ? 20 : 22,
              color: on ? ctl.onIcon(color) : ctl.mutedIcon,
              fallback: Icons.circle_outlined,
            ),
          ),
        ),
      ),
    );
  }
}

/// The card box, dimmed while the entity is unavailable.
class _Card extends StatelessWidget {
  const _Card({required this.scope, required this.dimmed, required this.child});

  final CardScope scope;
  final bool dimmed;
  final Widget child;

  @override
  Widget build(BuildContext context) => CardShell(
    scope: scope,
    child: Opacity(
      opacity: dimmed ? .5 : 1,
      child: Material(type: MaterialType.transparency, child: child),
    ),
  );
}
