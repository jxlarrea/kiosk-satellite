import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart'
    show TouchFeedback, takesTypedValue;
import '../compass/compass_touch_claims.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'light_card.dart' show lightColor;
import 'more_info.dart' show ChangedAgoBuilder;
import 'scrolling_cards.dart';
import 'volume_range.dart';

/// What a Pill card is, by its `button_type`:
/// `switch` (the default) turns its entity on and off and fills with its
/// color while on, `slider` sets a level by a drag across the whole card,
/// `state` only shows its entity, and `name` is a title with no entity.
const pillTypes = ['switch', 'slider', 'state', 'name'];

String pillType(Object? v) => pillTypes.contains(v) ? v as String : 'switch';

/// What a Pill slider sets on [s], and how: the level from 0 to 1 it
/// stands at, and the action that sets a new level. Null for an entity it
/// cannot set, which still shows its level when it is a number (read only).
class PillLevel {
  PillLevel._(this.fraction, this.min, this.max, this.step, this._set);

  /// The level, from 0 to 1.
  final double fraction;
  final double min;
  final double max;
  final double step;
  final Map<String, Object?>? Function(double fraction)? _set;

  bool get readOnly => _set == null;

  /// The value at [fraction], rounded to the step.
  double valueAt(double fraction) {
    final raw = min + (max - min) * fraction.clamp(0, 1);
    return _stepped(raw, step);
  }

  /// [raw] at the nearest [step], or as it is when the step is none or
  /// too fine to count by.
  static double _stepped(double raw, double step) {
    final steps = step > 0 ? raw / step : double.nan;
    return steps.isFinite && steps.abs() < 1e9 ? steps.round() * step : raw;
  }

  /// The action that sets [fraction], or null when read only.
  Map<String, Object?>? actionFor(double fraction) => _set?.call(fraction);

  /// Reads [s] for a slider set by [config]: a light's brightness, a
  /// cover's position, a media player's volume, a fan's speed, a
  /// climate's target, an input_number's or number's value, or any number
  /// between `min_value` and `max_value`, read only.
  static PillLevel of(EntityState? s, Map<String, Object?> config) {
    double attr(String key, double fallback) => s?.attributes[key] is num
        ? (s!.attributes[key] as num).toDouble()
        : fallback;
    double own(String key, double fallback) =>
        config[key] is num ? (config[key] as num).toDouble() : fallback;
    final id = s?.entityId;
    Map<String, Object?> call(String service, Map<String, Object?> data) => {
      'action': 'perform-action',
      'perform_action': service,
      'target': {'entity_id': id},
      'data': data,
    };
    final readOnly = config['read_only_slider'] == true;
    final down = s == null || s.unavailable;
    switch (s?.domain) {
      case 'light':
        final b = s?.state == 'on' ? attr('brightness', 255) : 0.0;
        // It stops at 1% unless the light may go off this way.
        final toZero = config['allow_light_slider_to_0'] == true;
        return PillLevel._(
          (b / 255).clamp(0, 1),
          0,
          100,
          1,
          readOnly || down
              ? null
              : (f) {
                  var pct = (f * 100).round();
                  if (!toZero) pct = math.max(1, pct);
                  return pct == 0
                      ? call('light.turn_off', {})
                      : call('light.turn_on', {'brightness_pct': pct});
                },
        );
      case 'cover':
        return PillLevel._(
          attr('current_position', s?.state == 'open' ? 100 : 0) / 100,
          0,
          100,
          1,
          readOnly || down
              ? null
              : (f) => call('cover.set_cover_position', {
                  'position': (f * 100).round(),
                }),
        );
      case 'media_player':
        // In percent, and the whole range unless the card keeps it to a
        // part of it, such as up to 50%.
        final range = VolumeRange.of(config);
        return PillLevel._(
          range.fractionOf(attr('volume_level', 0)),
          range.min,
          range.max,
          range.step,
          readOnly || down
              ? null
              : (f) => call('media_player.volume_set', {
                  'volume_level': range.levelAt(f),
                }),
        );
      case 'fan':
        return PillLevel._(
          (s?.state == 'on' ? attr('percentage', 100) : 0) / 100,
          0,
          100,
          attr('percentage_step', 1),
          // To the nearest of the fan's own speeds.
          readOnly || down ? null : (f) => fanSpeedAction(s, fanSpeedAt(s, f)),
        );
      case 'climate':
        final lo = own('min_value', attr('min_temp', 7));
        final hi = own('max_value', attr('max_temp', 35));
        final step = own('step', attr('target_temp_step', .5));
        final t = attr('temperature', lo);
        return PillLevel._(
          hi > lo ? ((t - lo) / (hi - lo)).clamp(0, 1) : 0,
          lo,
          hi,
          step,
          readOnly || down
              ? null
              : (f) => call('climate.set_temperature', {
                  'temperature': _value(lo, hi, step, f),
                }),
        );
      case 'input_number' || 'number':
        final lo = own('min_value', attr('min', 0));
        final hi = own('max_value', attr('max', 100));
        final step = own('step', attr('step', 1));
        final v = double.tryParse(s?.state ?? '') ?? lo;
        return PillLevel._(
          hi > lo ? ((v - lo) / (hi - lo)).clamp(0, 1) : 0,
          lo,
          hi,
          step,
          readOnly || down
              ? null
              : (f) => call('${s.domain}.set_value', {
                  'value': _value(lo, hi, step, f),
                }),
        );
      default:
        // A sensor or any number: shown, never set.
        final lo = own('min_value', 0);
        final hi = own('max_value', 100);
        final v = double.tryParse(s?.state ?? '') ?? lo;
        return PillLevel._(
          hi > lo ? ((v - lo) / (hi - lo)).clamp(0, 1) : 0,
          lo,
          hi,
          own('step', 1),
          null,
        );
    }
  }

  static num _value(double lo, double hi, double step, double f) {
    final raw = lo + (hi - lo) * f.clamp(0, 1);
    final v = _stepped(raw, step);
    return v == v.roundToDouble()
        ? v.round()
        : double.parse(v.toStringAsFixed(3));
  }
}

/// A Pill card's sub-button, from its `sub_button` list.
class PillSub {
  PillSub(Map<String, Object?> c)
    : entity = c['entity'] is String && (c['entity'] as String).isNotEmpty
          ? c['entity'] as String
          : null,
      name = c['name'] is String && (c['name'] as String).trim().isNotEmpty
          ? (c['name'] as String).trim()
          : null,
      icon = c['icon'] is String && (c['icon'] as String).isNotEmpty
          ? c['icon'] as String
          : null,
      showName = c['show_name'] == true,
      showState = c['show_state'] == true,
      showIcon = c['show_icon'] != false,
      showBackground = c['show_background'] != false,
      tap = c['tap_action'] is Map
          ? (c['tap_action'] as Map).cast<String, Object?>()
          : null,
      hold = c['hold_action'] is Map
          ? (c['hold_action'] as Map).cast<String, Object?>()
          : null;

  final String? entity;
  final String? name;
  final String? icon;
  final bool showName;
  final bool showState;
  final bool showIcon;
  final bool showBackground;
  final Map<String, Object?>? tap;
  final Map<String, Object?>? hold;

  static List<PillSub> of(Map<String, Object?> config) => [
    if (config['sub_button'] case final List list)
      for (final b in list)
        if (b is Map) PillSub(b.cast<String, Object?>()),
  ];
}

/// A pill shaped button: the icon in a circle at its start, the
/// name and state beside it and its sub-buttons at its end. A switch fills
/// with its color while on (a light's own color), and a slider fills up to
/// its level, set by a drag anywhere across the card.
class PillCard extends StatelessWidget {
  const PillCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final id = card.entity;
    final type = pillType(card.config['button_type']);
    if (id == null || type == 'name') return _PillBody(card, scope, null);
    return ValueListenableBuilder<EntityState?>(
      valueListenable: scope.manager.entities.watch(id),
      builder: (context, s, _) => _PillBody(card, scope, s),
    );
  }
}

class _PillBody extends StatefulWidget {
  const _PillBody(this.card, this.scope, this.state);

  final DashboardCard card;
  final CardScope scope;
  final EntityState? state;

  @override
  State<_PillBody> createState() => _PillBodyState();
}

class _PillBodyState extends State<_PillBody> {
  /// The level under the finger while a slider is dragged.
  final _dragging = ValueNotifier<double?>(null);
  final _held = SentLevel();
  late final _ticks = StepTicks(
    () => widget.scope.feedback(TouchFeedback.tick),
  );

  @override
  void dispose() {
    _dragging.dispose();
    _held.clear();
    super.dispose();
  }

  Map<String, Object?> get _config => widget.card.config;

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, card = widget.card, s = widget.state;
    final t = scope.theme, m = scope.metrics;
    final type = pillType(_config['button_type']);
    final named = t.namedColor(_config['color']);
    final light = s?.domain == 'light';
    final color =
        named ??
        (light && _config['use_accent_color'] != true
            ? lightColor(s, t.domainColor(s))
            : light
            ? t.primary
            : t.domainColor(s));
    final active = entityIsActive(s);
    final level = type == 'slider' ? PillLevel.of(s, _config) : null;
    final heldFraction = level == null ? 0.0 : _held.of(level.fraction);
    final showName = _config['show_name'] != false;
    final showIcon = _config['show_icon'] != false;
    final showState =
        _config['show_state'] ?? (type != 'name' && card.entity != null);
    final subs = PillSub.of(_config);

    // Static info line when not dragging.
    Widget? restInfoLine;
    if (s != null) {
      final stateWord = showState == true ? stateText(scope, s) : '';
      if (_config['show_last_changed'] == true && s.lastChanged != null) {
        restInfoLine = ChangedAgoBuilder(
          since: s.lastChanged,
          preview: scope.preview,
          builder: (context, ago) => Text(
            [
              if (stateWord.isNotEmpty) stateWord,
              if (ago.isNotEmpty) ago,
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: scope.secondaryText,
          ),
        );
      } else if (stateWord.isNotEmpty) {
        restInfoLine = Text(
          stateWord,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: scope.secondaryText,
        );
      }
    }
    final infoLine = level == null
        ? restInfoLine
        : ValueListenableBuilder<double?>(
            valueListenable: _dragging,
            builder: (context, dragVal, _) {
              if (dragVal == null) {
                return restInfoLine ?? const SizedBox.shrink();
              }
              final v = level.valueAt(dragVal);
              final unit = s?.attributes['unit_of_measurement'];
              final pct = const {
                'light',
                'cover',
                'media_player',
                'fan',
              }.contains(s?.domain);
              final info = s?.domain == 'media_player'
                  ? VolumeRange.of(_config).textAt(dragVal)
                  : s?.domain == 'fan'
                  ? '${fanSpeedAt(s, dragVal)}%'
                  : pct
                  ? '${(dragVal * 100).round()}%'
                  : '${formatDecimal(v, v == v.roundToDouble() ? 0 : 2)}'
                        '${unit is String ? ' $unit' : ''}';
              if (info.isEmpty) return const SizedBox.shrink();
              return Text(
                info,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: scope.secondaryText,
              );
            },
          );
    final name = card.name ?? scope.nameOf(s) ?? card.entity ?? '';
    final icon =
        card.icon ??
        s?.icon ??
        domainIcon(s, fallbackDomain: card.entity?.split('.').first);

    final tap = _config['tap_action'] is Map
        ? (_config['tap_action'] as Map).cast<String, Object?>()
        : type == 'state' && !takesTypedValue(card.entity)
        ? (card.entity == null ? null : const {'action': 'more-info'})
        : tapAction(card, card.entity);

    return LayoutBuilder(
      builder: (context, box) {
        final h = box.maxHeight.isFinite ? box.maxHeight : m.rowHeight;
        // A card two rows or taller puts its sub-buttons in a row under
        // the name.
        final tall = h >= m.rowHeight * 1.7 && subs.isNotEmpty;
        final top = tall ? math.min(h * .55, m.rowHeight) : h;
        final pad = (top * .12).clamp(4.0, 8.0);
        final disc = (top - pad * 2).clamp(24.0, 56.0);
        final pill = CardScope(
          scope.manager,
          scope.theme,
          m.withRadius(math.min(h, m.rowHeight) / 2),
          preview: scope.preview,
          dashboard: scope.dashboard,
          viewPath: scope.viewPath,
          transition: scope.transition,
          backgroundFlash: scope.backgroundFlash,
        );
        final baseFilled = switch (type) {
          'switch' => active ? 1.0 : 0.0,
          'slider' => heldFraction,
          _ => 0.0,
        };
        final fill = t.soft(color, t.dark ? .42 : .32);
        final row = Row(
          children: [
            if (showIcon) ...[
              FlashSlot(
                spec: card.ruled?.iconFlash,
                preview: scope.preview,
                child: _Disc(
                  scope: scope,
                  icon: icon,
                  size: disc,
                  color: color,
                  // A color rule's color shows whatever the state.
                  active:
                      active ||
                      type == 'name' ||
                      card.holdsColor ||
                      wearsStateColor(s),
                ),
              ),
              SizedBox(width: pad * 1.5),
            ] else
              // With no disc the name stands where a card's words do.
              SizedBox(width: math.max(0, m.pad - pad)),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showName && name.isNotEmpty)
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: scope.titleText,
                    ),
                  ?infoLine,
                ],
              ),
            ),
            if (!tall && subs.isNotEmpty) ...[
              SizedBox(width: pad),
              PillSubButtons(scope: scope, subs: subs, height: disc * .85),
            ],
            SizedBox(width: pad * 1.5),
          ],
        );
        Widget body = Padding(
          padding: EdgeInsets.all(pad),
          child: tall
              ? Column(
                  children: [
                    SizedBox(height: top - pad * 2, child: row),
                    const Spacer(),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: PillSubButtons(
                        scope: scope,
                        subs: subs,
                        height: math.min(disc * .85, h - top - pad),
                      ),
                    ),
                  ],
                )
              : row,
        );
        body = Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: runCardAction(scope, tap, card.entity),
            onLongPress: runCardAction(
              scope,
              holdAction(card, card.entity),
              card.entity,
            ),
            child: body,
          ),
        );
        // A slider follows the finger across the whole card, and gets one
        // call when it lifts. A vertical drag still scrolls the view.
        if (level != null && !level.readOnly) {
          double at(Offset p) => (p.dx / box.maxWidth).clamp(0, 1).toDouble();
          void drag(double v) {
            _ticks.move(v);
            _dragging.value = v;
          }

          body = CompassClaimTouches(
            child: GestureDetector(
              onHorizontalDragStart: (d) => drag(at(d.localPosition)),
              onHorizontalDragUpdate: (d) => drag(at(d.localPosition)),
              onHorizontalDragEnd: (_) {
                _ticks.end();
                final v = _dragging.value;
                final action = v == null ? null : level.actionFor(v);
                _dragging.value = null;
                if (v != null && action != null) {
                  setState(() {
                    _held.sent(v, level.fraction, () {
                      if (mounted) setState(() {});
                    });
                  });
                }
                if (action != null) {
                  unawaited(scope.run(action));
                }
              },
              onHorizontalDragCancel: () => _dragging.value = null,
              child: body,
            ),
          );
        }
        final animate =
            !scope.preview &&
            TickerMode.valuesOf(context).enabled &&
            inScrollersSight(context, scrollersAround(context));
        return CardShell(
          scope: pill,
          on: active,
          unavailable: s?.unavailable ?? false,
          child: CardClip(
            scope: pill,
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: box.maxWidth,
                  child: RepaintBoundary(
                    child: ValueListenableBuilder<double?>(
                      valueListenable: _dragging,
                      builder: (context, dragVal, _) =>
                          TweenAnimationBuilder<double>(
                            tween: Tween(end: dragVal ?? baseFilled),
                            duration: dragVal != null || !animate
                                ? Duration.zero
                                : const Duration(milliseconds: 300),
                            curve: Curves.easeOutCubic,
                            builder: (context, f, _) => Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: f.clamp(0.0, 1.0),
                                heightFactor: 1,
                                child: ColoredBox(color: fill),
                              ),
                            ),
                          ),
                    ),
                  ),
                ),
                Positioned.fill(child: body),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The icon in its circle at the start of the pill.
class _Disc extends StatelessWidget {
  const _Disc({
    required this.scope,
    required this.icon,
    required this.size,
    required this.color,
    required this.active,
  });

  final CardScope scope;
  final String icon;
  final double size;
  final Color color;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? t.card.withValues(alpha: t.glass ? .5 : .85) : t.box,
        border: t.glass
            ? Border.all(
                color: Colors.white.withValues(alpha: active ? .4 : .26),
                width: 1.2,
              )
            : null,
      ),
      child: MdiIcon(
        name: icon,
        size: size * .55,
        color: active ? color : t.inactive ?? t.muted,
        fallback: Icons.circle_outlined,
      ),
    );
  }
}

/// The sub-buttons at the end of the pill or under it, and in a popup's
/// header: each an icon, and its name or state when asked, on a background
/// that lights with its entity, running its own tap and hold.
class PillSubButtons extends StatelessWidget {
  const PillSubButtons({
    super.key,
    required this.scope,
    required this.subs,
    required this.height,
  });

  final CardScope scope;
  final List<PillSub> subs;
  final double height;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, b) in subs.indexed) ...[
        if (i > 0) const SizedBox(width: 6),
        _SubButton(scope: scope, sub: b, height: height),
      ],
    ],
  );
}

class _SubButton extends StatelessWidget {
  const _SubButton({
    required this.scope,
    required this.sub,
    required this.height,
  });

  final CardScope scope;
  final PillSub sub;
  final double height;

  @override
  Widget build(BuildContext context) {
    final id = sub.entity;
    if (id == null) return _build(context, null);
    return ValueListenableBuilder<EntityState?>(
      valueListenable: scope.manager.entities.watch(id),
      builder: (context, s, _) => _build(context, s),
    );
  }

  Widget _build(BuildContext context, EntityState? s) {
    final t = scope.theme;
    final light = s?.domain == 'light';
    final color = light ? lightColor(s, t.domainColor(s)) : t.domainColor(s);
    final active = entityIsActive(s);
    final icon =
        sub.icon ??
        s?.icon ??
        domainIcon(s, fallbackDomain: id?.split('.').first);
    final words = [
      if (sub.showName) sub.name ?? scope.nameOf(s) ?? '',
      if (sub.showState && s != null) stateText(scope, s),
    ].where((w) => w.isNotEmpty).join(' · ');
    final tap =
        sub.tap ??
        switch (defaultTapKind('pill', id)) {
          null => null,
          'more-info' => const {'action': 'more-info'},
          'edit' => {'action': 'edit-value', 'title': ?sub.name},
          _ => const {'action': 'toggle'},
        };
    final hold =
        sub.hold ?? (id == null ? null : const {'action': 'more-info'});
    final r = BorderRadius.circular(height / 2);
    return Material(
      color: !sub.showBackground
          ? Colors.transparent
          : active
          ? t.soft(color, .45)
          : t.box,
      borderRadius: r,
      child: InkWell(
        borderRadius: r,
        onTap: runCardAction(scope, tap, id),
        onLongPress: runCardAction(scope, hold, id),
        child: Container(
          height: height,
          constraints: BoxConstraints(minWidth: height),
          padding: EdgeInsets.symmetric(
            horizontal: words.isEmpty ? 0 : height * .3,
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (sub.showIcon)
                MdiIcon(
                  name: icon,
                  size: height * .5,
                  color: active || wearsStateColor(s) ? color : t.text,
                  fallback: Icons.circle_outlined,
                ),
              if (words.isNotEmpty) ...[
                if (sub.showIcon) SizedBox(width: height * .15),
                Text(
                  words,
                  maxLines: 1,
                  style: scope.secondaryText.copyWith(color: t.text),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String? get id => sub.entity;
}
