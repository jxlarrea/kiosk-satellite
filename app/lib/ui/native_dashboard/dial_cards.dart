import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../compass/compass_touch_claims.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';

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
        // A drag along the ring turns the dial, never a Compass swipe.
        child: CompassClaimTouches(
          where: (at) =>
              enabled && _RingDragRecognizer.onRing(at, size, stroke),
          child: SizedBox.square(dimension: size, child: child),
        ),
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
    _send = Timer(delay, () async {
      onChange();
      final ok = await manager.runAction({
        'action': 'perform-action',
        'perform_action': 'climate.set_temperature',
        'target': {'entity_id': s.entityId},
        'data': {'temperature': next},
      });
      // Not sent: Home Assistant's own target shows again rather than one
      // it never got. A newer pick in the meantime stays.
      if (!ok && !_disposed && _value == next && _send?.isActive != true) {
        _value = null;
        onChange();
      }
    });
  }

  /// [v] as the entity shows it: one decimal on half steps, else whole.
  static String shown(EntityState? s, double v) =>
      '${step(s) < 1 ? v.toStringAsFixed(1) : v.round()}°';

  // The call may answer after the card is gone.
  bool _disposed = false;

  void dispose() {
    _disposed = true;
    _send?.cancel();
  }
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

  /// The card's feature rows, always in [thermostatFeatures] order: the
  /// HVAC, fan, swing, horizontal swing and preset modes the entity
  /// offers. A feature the entity has no modes for shows nothing.
  List<Widget> _featureRows(EntityState? s, String id, bool off) {
    final own = widget.card.config['features'];
    if (own is! List) return const [];
    final features = [
      for (final type in thermostatFeatures)
        for (final f in own)
          if (f is Map && f['type'] == type) f,
    ];
    final scope = widget.scope, mgr = scope.manager, t = scope.theme;
    final rows = <Widget>[];
    Widget row(List<Widget> buttons) => SizedBox(
      height: scope.metrics.featureHeight,
      child: Row(
        children: [
          for (final b in buttons)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: b,
              ),
            ),
        ],
      ),
    );
    VoidCallback? send(String service, String field, String value) => off
        ? null
        : scope.tapped(
            () => unawaited(
              mgr.runAction({
                'action': 'perform-action',
                'perform_action': 'climate.$service',
                'target': {'entity_id': id},
                'data': {field: value},
              }),
            ),
          );
    for (final f in features) {
      final type = f['type'];
      // A dropdown unless the feature asks for buttons.
      final buttons = f['style'] == 'icons';
      if (type == 'climate-hvac-modes') {
        final modes = _featureModes(s) ?? const [];
        if (modes.isEmpty) continue;
        if (!buttons) {
          rows.add(
            ModeDropdown(
              scope: scope,
              modes: modes,
              current: s?.state,
              label: (m) => mgr.stateWord('climate', m),
              title: mgr.serviceName(
                'climate',
                'set_hvac_mode',
                'HVAC mode',
                field: 'hvac_mode',
              ),
              featureIcon: 'mdi:thermostat',
              icon: hvacModeIcon,
              onPick: (m) => send('set_hvac_mode', 'hvac_mode', m)?.call(),
              enabled: !off,
            ),
          );
          continue;
        }
        rows.add(
          row([
            for (final mode in modes)
              _ModeButton(
                scope: scope,
                icon: hvacModeIcon(mode),
                label: mgr.stateWord('climate', mode),
                on: s?.state == mode,
                color: mode == 'off' ? t.muted : t.domainColor(s),
                onTap: send('set_hvac_mode', 'hvac_mode', mode),
              ),
          ]),
        );
        continue;
      }
      final spec = climateModeFeatures[type];
      if (spec == null) continue;
      final all = s?.attributes[spec.list];
      final own = f[spec.list];
      final modes = [
        for (final m in (own is List ? own : (all is List ? all : const [])))
          if (m is String) m,
      ];
      if (modes.isEmpty) continue;
      final current = s?.attributes[spec.field];
      final icons = [for (final m in modes) spec.icon(m)];
      // Icons only when every mode has one, else Home Assistant's words.
      final withIcons = icons.every((i) => i != null);
      // The state's color, or the theme's while the thermostat is off.
      final accent = s?.state == 'off' || s == null
          ? t.primary
          : t.domainColor(s);
      // A dropdown, or past six modes buttons would not fit.
      if (!buttons || modes.length > 6) {
        rows.add(
          ModeDropdown(
            scope: scope,
            modes: modes,
            current: current is String ? current : null,
            label: (m) => mgr.attributeWord('climate', spec.field, m),
            title: mgr.serviceName(
              'climate',
              spec.service,
              // fan_mode reads Fan mode.
              spec.field[0].toUpperCase() +
                  spec.field.substring(1).replaceAll('_', ' '),
              field: spec.field,
            ),
            featureIcon: switch (type) {
              'climate-fan-modes' => 'mdi:fan',
              'climate-swing-modes' => 'mdi:arrow-oscillating',
              'climate-swing-horizontal-modes' => 'mdi:arrow-left-right',
              _ => 'mdi:tune-variant',
            },
            icon: spec.icon,
            onPick: (m) => send(spec.service, spec.field, m)?.call(),
            enabled: !off,
          ),
        );
        continue;
      }
      rows.add(
        row([
          for (final (i, mode) in modes.indexed)
            _ModeButton(
              scope: scope,
              icon: withIcons ? icons[i]! : null,
              text: withIcons
                  ? null
                  : mgr.attributeWord('climate', spec.field, mode),
              label: mgr.attributeWord('climate', spec.field, mode),
              on: current == mode,
              color: accent,
              onTap: send(spec.service, spec.field, mode),
            ),
        ]),
      );
    }
    return rows;
  }

  /// The compact thermostat: its icon, its name and what it is doing with
  /// the room's temperature, and the target between minus and plus, as
  /// Mushroom's climate card draws it.
  Widget _compactRow({
    required EntityState? s,
    required String id,
    required String name,
    required Color color,
    required String doing,
    required double? target,
    required double? current,
    required double step,
    required bool off,
  }) {
    final scope = widget.scope, card = widget.card;
    final m = scope.metrics, t = scope.theme, ctl = t.controls;
    final size = m.rowHeight * .72;
    Widget stepper(IconData icon, double by) => SizedBox.square(
      dimension: size,
      child: Material(
        color: ctl.fill == const Color(0x00000000) ? t.box : ctl.fill,
        shape: ctl.shape(Size.square(size)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: off || target == null || s == null
              ? null
              : scope.tapped(() => _draft.set(s, target + by)),
          child: Icon(icon, size: size * .5, color: ctl.icon),
        ),
      ),
    );
    final state = [
      doing,
      if (current != null) ClimateTargetDraft.shown(s, current),
    ].join(' · ');
    return Row(
      children: [
        Expanded(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: runCardAction(
                scope,
                card.config['tap_action'] is Map
                    ? tapAction(card, id)
                    : const {'action': 'more-info'},
                id,
              ),
              onLongPress: runCardAction(scope, holdAction(card, id), id),
              child: Row(
                children: [
                  CardDisc(
                    scope: scope,
                    icon: card.icon ?? s?.icon ?? 'mdi:thermostat',
                    color: color,
                    active: s?.state != null && s?.state != 'off',
                  ),
                  SizedBox(width: m.inset - 2),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: scope.titleText,
                        ),
                        Text(
                          state,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: scope.secondaryText,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        stepper(Icons.remove, -step),
        SizedBox(
          width: m.rowHeight * 1.3,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              target == null ? '' : ClimateTargetDraft.shown(s, target),
              style: TextStyle(
                fontSize: m.name + 4,
                fontWeight: FontWeight.w600,
                color: t.text,
              ),
            ),
          ),
        ),
        stepper(Icons.add, step),
      ],
    );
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
        final compact = card.config['layout'] == 'compact';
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
                if (compact)
                  SizedBox(
                    height: m.rowHeight - 2 * (pad - m.gap / 2),
                    child: _compactRow(
                      s: s,
                      id: id,
                      name: name,
                      color: color,
                      doing: doing,
                      target: target,
                      current: current,
                      step: step,
                      off: off,
                    ),
                  )
                else ...[
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: scope.titleText,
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
                                            if (current != null &&
                                                target != null)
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
                                                    style: scope.secondaryText,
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
                ],
                for (final row in _featureRows(s, id, off)) ...[
                  SizedBox(height: m.gap),
                  row,
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A climate mode feature: the attribute listing its modes, the one
/// holding the current mode, the service that sets it and each mode's
/// icon, where Home Assistant has one.
typedef ClimateModeFeature = ({
  String list,
  String field,
  String service,
  String? Function(String mode) icon,
});

/// The Thermostat card's features, in the order it draws them.
const thermostatFeatures = [
  'climate-hvac-modes',
  'climate-fan-modes',
  'climate-swing-modes',
  'climate-swing-horizontal-modes',
  'climate-preset-modes',
];

/// Home Assistant's fan, swing, horizontal swing and preset mode features.
final climateModeFeatures = <String, ClimateModeFeature>{
  'climate-fan-modes': (
    list: 'fan_modes',
    field: 'fan_mode',
    service: 'set_fan_mode',
    icon: (m) => switch (m.toLowerCase()) {
      'auto' => 'mdi:fan-auto',
      'off' => 'mdi:fan-off',
      'on' => 'mdi:fan',
      'low' || 'silent' || 'quiet' => 'mdi:fan-speed-1',
      'medium' || 'mid' || 'middle' => 'mdi:fan-speed-2',
      'high' => 'mdi:fan-speed-3',
      'turbo' || 'strong' || 'max' || 'maximum' => 'mdi:fan-plus',
      'min' || 'minimum' => 'mdi:fan-minus',
      'focus' => 'mdi:target',
      'diffuse' => 'mdi:weather-windy',
      _ => null,
    },
  ),
  'climate-swing-modes': (
    list: 'swing_modes',
    field: 'swing_mode',
    service: 'set_swing_mode',
    icon: _swingIcon,
  ),
  'climate-swing-horizontal-modes': (
    list: 'swing_horizontal_modes',
    field: 'swing_horizontal_mode',
    service: 'set_swing_horizontal_mode',
    icon: _swingIcon,
  ),
  'climate-preset-modes': (
    list: 'preset_modes',
    field: 'preset_mode',
    service: 'set_preset_mode',
    icon: (m) => switch (m.toLowerCase()) {
      'none' => 'mdi:circle-medium',
      'eco' => 'mdi:leaf',
      'away' => 'mdi:account-arrow-right',
      'boost' => 'mdi:rocket-launch',
      'comfort' => 'mdi:sofa',
      'home' => 'mdi:home',
      'sleep' => 'mdi:bed',
      'activity' => 'mdi:motion-sensor',
      _ => null,
    },
  ),
};

String? _swingIcon(String m) => switch (m.toLowerCase()) {
  'off' => 'mdi:arrow-oscillating-off',
  'on' => 'mdi:arrow-oscillating',
  'both' => 'mdi:arrow-all',
  'vertical' => 'mdi:arrow-up-down',
  'horizontal' => 'mdi:arrow-left-right',
  _ => null,
};

/// A climate mode feature as a dropdown, as Home Assistant's select: the
/// feature's name over the mode now, which opens the list of the others.
/// With no [title], the mode alone in a row as tall as a feature's, as a
/// tile's Select options feature shows an input select's option.
class ModeDropdown extends StatelessWidget {
  const ModeDropdown({
    super.key,
    required this.scope,
    required this.modes,
    required this.current,
    required this.label,
    required this.title,
    required this.featureIcon,
    required this.onPick,
    required this.enabled,
    this.icon,
  });

  /// A mode's icon, where Home Assistant has one.
  final String? Function(String mode)? icon;

  /// The feature's name, such as "Swing mode", and its icon, shown while
  /// the mode now has none of its own.
  final String? title;
  final String featureIcon;

  final CardScope scope;
  final List<String> modes;
  final String? current;
  final String Function(String mode) label;
  final ValueChanged<String> onPick;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, ctl = t.controls, m = scope.metrics;
    // Taller than a row of buttons, for the feature's name over its mode.
    final size = Size(
      double.infinity,
      m.featureHeight * (title == null ? 1 : 1.3),
    );
    return SizedBox(
      height: size.height,
      child: PopupMenuButton<String>(
        enabled: enabled,
        onSelected: onPick,
        itemBuilder: (context) => [
          for (final mode in modes)
            CheckedPopupMenuItem(
              value: mode,
              checked: mode == current,
              child: Row(
                children: [
                  if (icon?.call(mode) case final name?) ...[
                    MdiIcon(
                      name: name,
                      size: 20,
                      color: t.muted,
                      fallback: Icons.circle_outlined,
                    ),
                    const SizedBox(width: 12),
                  ],
                  Flexible(child: Text(label(mode))),
                ],
              ),
            ),
        ],
        child: Material(
          color: ctl.fill == const Color(0x00000000) ? t.box : ctl.fill,
          shape: ctl.shape(Size(200, size.height)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                MdiIcon(
                  name:
                      (current == null ? null : icon?.call(current!)) ??
                      featureIcon,
                  size: m.rowHeight == 48 ? 20 : 22,
                  color: t.primary,
                  fallback: Icons.circle_outlined,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (title case final title?) ...[
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: scope.secondaryText.copyWith(height: 1.2),
                        ),
                        const SizedBox(height: 3),
                      ],
                      Text(
                        current == null ? '' : label(current!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: scope.bodyText.copyWith(
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.arrow_drop_down, color: t.muted),
              ],
            ),
          ),
        ),
      ),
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
    this.text,
  });

  final CardScope scope;

  /// The mode's icon, or null to show [text], its word.
  final String? icon;
  final String? text;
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
            child: icon == null
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        text ?? label,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: scope.metrics.state,
                          fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                          color: on ? ctl.onIcon(color) : ctl.mutedIcon,
                        ),
                      ),
                    ),
                  )
                : MdiIcon(
                    name: icon!,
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
