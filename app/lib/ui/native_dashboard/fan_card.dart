import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart' show measuredCardHeights;
import 'dashboard_theme.dart';
import 'dial_cards.dart';
import 'light_card.dart' show lightColor;
import 'more_info.dart' show ChangedAgoBuilder;
import 'scrolling_cards.dart';
import 'template_cards.dart' show reportCardHeight;

/// Home Assistant's fan features, by their `supported_features` bits. The
/// speed's is read by [fanHasSpeed].
const _oscillate = 2, _direction = 4, _presetMode = 8;

/// The controls a Fan card shows, in the order it draws them.
const fanControlNames = [
  'speed',
  'preset_modes',
  'oscillate',
  'direction',
  'power',
];

/// The controls a compact Fan card has room for.
const fanCompactControls = ['speed', 'power'];

/// The layouts of a Fan card: `horizontal`, the icon beside the name with
/// the controls under them, `vertical`, the icon over the name, `compact`,
/// one row with the speed beside the name, and `ring`, the speed as a ring
/// to drag around a large icon.
const fanLayouts = ['horizontal', 'vertical', 'compact', 'ring'];

/// A Fan card's layout, by its `layout`: horizontal unless set.
String fanLayoutOf(Map<String, Object?> config) =>
    fanLayouts.contains(config['layout'])
    ? config['layout'] as String
    : 'horizontal';

/// The preset modes the fan [s] takes, none for one that takes none.
List<String> fanPresetModes(EntityState? s) {
  if (!_supports(s, _presetMode)) return const [];
  return [
    if (s?.attributes['preset_modes'] case final List list)
      for (final mode in list)
        if (mode is String) mode,
  ];
}

/// Whether the fan [s] turns from side to side, and whether its blades run
/// both ways.
bool fanOscillates(EntityState? s) => _supports(s, _oscillate);
bool fanReverses(EntityState? s) => _supports(s, _direction);

bool _supports(EntityState? s, int bit) {
  final f = s?.attributes['supported_features'];
  return f is num && f.toInt() & bit != 0;
}

/// The controls to show for the fan [s], of those [wanted] (all of them
/// when it is no list), kept to what the fan supports.
Set<String> fanControls(EntityState? s, [Object? wanted]) => {
  for (final name in fanControlNames)
    if (wanted is! List || wanted.contains(name))
      if (switch (name) {
        'speed' => fanHasSpeed(s),
        'preset_modes' => fanPresetModes(s).isNotEmpty,
        'oscillate' => fanOscillates(s),
        'direction' => fanReverses(s),
        _ => true,
      })
        name,
};

/// A preset mode's icon, or null for one that has none.
String? fanPresetIcon(String mode) => switch (mode.toLowerCase()) {
  'auto' || 'smart' => 'mdi:fan-auto',
  'sleep' => 'mdi:power-sleep',
  'night' => 'mdi:weather-night',
  'eco' => 'mdi:leaf',
  'pet' => 'mdi:paw',
  'breeze' ||
  'nature' ||
  'natural' ||
  'natural wind' ||
  'wind' => 'mdi:weather-windy',
  'boost' || 'turbo' => 'mdi:rocket-launch',
  _ => null,
};

/// Calls the fan service [service] on the fan [s] with [data].
void callFan(
  CardScope scope,
  EntityState s,
  String service, [
  Map<String, Object?>? data,
]) => unawaited(
  scope.run({
    'action': 'perform-action',
    'perform_action': 'fan.$service',
    'target': {'entity_id': s.entityId},
    'data': ?data,
  }),
);

/// What a screen reader says for a fan's attribute [field] at [value], in
/// Home Assistant's words: "Direction: Reverse".
String fanAttributeLabel(CardScope scope, String field, Object? value) {
  final m = scope.manager;
  final name = m.attributeName(
    'fan',
    field,
    field == 'direction' ? 'Direction' : 'Oscillating',
  );
  final word = m.attributeWord('fan', field, '$value');
  return word.isEmpty ? name : '$name: $word';
}

/// A fan's oscillation and its direction as one button each, where there is
/// no room for a button for each way: whether it is lit, the icon of the
/// way the fan runs now, and the call a tap makes. A fan that runs in
/// reverse, as a ceiling fan does in winter, has its button lit.
typedef FanSwitch = ({
  String name,
  String field,
  Object? value,
  String icon,
  bool on,
  String service,
  Map<String, Object?> data,
});

/// The buttons of [controls] that switch something on the fan [s].
List<FanSwitch> fanSwitches(EntityState? s, Set<String> controls) {
  final sways = s?.attributes['oscillating'] == true;
  final reverse = s?.attributes['direction'] == 'reverse';
  return [
    if (controls.contains('oscillate'))
      (
        name: 'oscillate',
        field: 'oscillating',
        value: sways,
        icon: sways ? 'mdi:arrow-oscillating' : 'mdi:arrow-oscillating-off',
        on: sways,
        service: 'oscillate',
        data: {'oscillating': !sways},
      ),
    if (controls.contains('direction'))
      (
        name: 'direction',
        field: 'direction',
        value: reverse ? 'reverse' : 'forward',
        icon: reverse ? 'mdi:rotate-left' : 'mdi:rotate-right',
        on: reverse,
        service: 'set_direction',
        data: {'direction': reverse ? 'forward' : 'reverse'},
      ),
  ];
}

/// The words of a Fan card's second line: the fan's speed while it runs at
/// one, else its state, and the preset mode it runs in. With no [speed]
/// the state stands in for it, on a card that shows the speed itself.
String fanStateText(CardScope scope, EntityState? s, {bool speed = true}) {
  if (s == null) return '';
  final preset = s.attributes['preset_mode'];
  return [
    speed ? stateText(scope, s) : scope.manager.stateWord('fan', s.state),
    if (s.state == 'on' &&
        preset is String &&
        preset.isNotEmpty &&
        fanPresetModes(s).contains(preset))
      scope.manager.attributeWord('fan', 'preset_mode', preset),
  ].join(' · ');
}

/// The least room a name keeps beside its buttons on a card with rows
/// under it.
const _leastTitle = 110.0;

/// The least room a name keeps beside a compact card's controls, a button
/// of its speed and its bar, and the most its speed takes.
const _leastName = 48.0;
const _leastButton = 32.0;
const _leastBar = 72.0;
const _mostSpeed = 260.0;

/// The least width of a preset mode's dropdown beside other buttons.
const _leastDropdown = 132.0;

/// The width and height of a Fan card's ring at most.
double _ringMost(DashboardMetrics m) => m.rowHeight * 3;

/// The entity of a Fan card's light, or null for none.
String? _lightOf(DashboardCard card) =>
    switch (textOf(card.config['light_entity'])) {
      final String id when id.isNotEmpty => id,
      _ => null,
    };

/// The height of a Fan card sized to its content at [width]: what it
/// measured once drawn, since its rows depend on what the fan supports.
/// Until then a fan with a speed and its light when it has one.
double fanCardHeight(DashboardCard card, double width, DashboardMetrics m) {
  final measured = measuredCardHeights.of(card, width);
  if (measured != null) return measured;
  final layout = fanLayoutOf(card.config);
  if (layout == 'compact') return m.rowHeight;
  final wanted = card.config['controls'];
  final speed = wanted is! List || wanted.contains('speed');
  final row = m.featureHeight + m.gap;
  final rows =
      (speed && layout != 'ring' ? 1 : 0) + (_lightOf(card) == null ? 0 : 1);
  final info = card.config['secondary_info'] != 'none';
  final words = (m.name + (info ? m.state : 0)) * 1.25;
  return switch (layout) {
    'ring' =>
      2 * m.inset +
          math.min(width - 2 * m.inset, _ringMost(m)) +
          words +
          rows * row,
    'vertical' => 2 * m.inset + m.disc + m.gap + words + rows * row,
    _ => m.rowHeight + (rows == 0 ? 0 : rows * row - m.gap + m.inset),
  };
}

/// A Fan card: the fan's icon in a disc tinted while it runs, its name and
/// its speed, state or when it last changed (or nothing), and its controls:
/// the speed, the preset modes, oscillation, direction and power, of those
/// the fan supports. `light_entity` adds the light of a ceiling fan with
/// its brightness. `layout` picks one of [fanLayouts]. With
/// `icon_animation` the icon turns while the fan runs, faster at a higher
/// speed and the other way in reverse.
class FanCard extends StatelessWidget {
  const FanCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final store = scope.manager.entities;
    final id = card.entity;
    final light = _lightOf(card);
    return ListenableBuilder(
      listenable: Listenable.merge([
        if (id != null) store.watch(id),
        if (light != null) store.watch(light),
      ]),
      builder: (context, _) => _build(id == null ? null : store[id], light),
    );
  }

  Widget _build(EntityState? s, String? lightId) {
    final m = scope.metrics, t = scope.theme;
    final config = card.config;
    final id = card.entity;
    final layout = fanLayoutOf(config);
    final color = t.namedColor(config['color']) ?? t.domainColor(s);
    final active = entityIsActive(s);
    final down = s == null || s.unavailable;
    final controls = fanControls(s, config['controls']);
    final light = lightId == null ? null : scope.manager.entities[lightId];
    final centered = layout == 'vertical' || layout == 'ring';
    final onTap = runCardAction(scope, tapAction(card, id), id);
    final onHold = runCardAction(scope, holdAction(card, id), id);
    final icon = card.icon ?? s?.icon ?? domainIcon(s, fallbackDomain: 'fan');

    Widget turning(Widget child) => _Turning(
      // A still picture for the remote admin's editor.
      on:
          config['icon_animation'] == true &&
          !scope.preview &&
          s?.state == 'on',
      speed: fanPercentage(s) ?? 50,
      reverse: s?.attributes['direction'] == 'reverse',
      child: child,
    );
    final disc = turning(
      CardDisc(
        scope: scope,
        icon: icon,
        color: color,
        // A color rule's color shows whatever the state.
        active: active || card.holdsColor,
        flash: card.ruled?.iconFlash,
      ),
    );
    Widget line(String text, TextStyle style) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: centered ? TextAlign.center : TextAlign.start,
      style: style,
    );
    final name = line(
      card.name ?? scope.nameOf(s) ?? id ?? '',
      scope.titleText,
    );
    final Widget? info = switch (config['secondary_info']) {
      'none' => null,
      'last-changed' => ChangedAgoBuilder(
        since: s?.lastChanged,
        preview: scope.preview,
        builder: (context, ago) => line(ago, scope.secondaryText),
      ),
      // The ring says the speed itself.
      _ => line(
        fanStateText(
          scope,
          s,
          speed: layout != 'ring' || !controls.contains('speed'),
        ),
        scope.secondaryText,
      ),
    };
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [name, ?info],
    );

    final power = ModeButton(
      key: const ValueKey('fan-power'),
      scope: scope,
      icon: 'mdi:power',
      label: scope.manager.serviceName(
        'fan',
        active ? 'turn_off' : 'turn_on',
        active ? 'Turn off' : 'Turn on',
      ),
      on: active,
      color: color,
      onTap: down
          ? null
          : scope.tapped(
              () => callFan(scope, s, active ? 'turn_off' : 'turn_on'),
            ),
    );
    FanSpeedFeature speed({bool bar = false}) => FanSpeedFeature(
      scope: scope,
      entity: id,
      state: s,
      color: color,
      bar: bar,
    );
    // The light's button: a tap turns it on or off and a hold opens its
    // more info, where its colors are.
    Widget bulb() {
      final on = entityIsActive(light);
      return ModeButton(
        key: const ValueKey('fan-light'),
        scope: scope,
        icon: on ? 'mdi:lightbulb' : 'mdi:lightbulb-outline',
        label: scope.nameOf(light) ?? lightId!,
        on: on,
        color: lightColor(light, t.domainColor(light)),
        onTap: light == null || light.unavailable
            ? null
            : scope.tapped(
                () => unawaited(
                  scope.run(const {'action': 'toggle'}, entity: lightId),
                ),
              ),
        onHold: runCardAction(scope, const {'action': 'more-info'}, lightId),
      );
    }

    if (layout == 'compact') {
      return _shell(
        s,
        onTap: onTap,
        onHold: onHold,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: m.rowHeight),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: m.inset),
            child: LayoutBuilder(
              builder: (context, box) {
                // What the icon and the buttons leave: the name keeps a
                // third of it beside the speed, which is left out where it
                // would be too short to drag.
                var room = box.maxWidth - m.disc - m.inset;
                final button = m.disc + m.gap;
                final hasPower = controls.contains('power');
                if (hasPower) room -= button;
                final hasBulb = lightId != null && room - button >= _leastName;
                if (hasBulb) room -= button;
                final wide = math.min(
                  _mostSpeed,
                  room - math.max(_leastName, room / 3) - m.gap,
                );
                final count = fanSpeedCount(s) + 1;
                final buttons =
                    count * _leastButton + (count - 1) * featureButtonGap;
                return Row(
                  children: [
                    IgnorePointer(child: disc),
                    SizedBox(width: m.inset),
                    Expanded(child: IgnorePointer(child: words)),
                    if (controls.contains('speed') && wide >= _leastBar) ...[
                      SizedBox(width: m.gap),
                      SizedBox(
                        width: wide,
                        height: m.disc,
                        child: speed(bar: wide < buttons),
                      ),
                    ],
                    if (hasBulb) ...[
                      SizedBox(width: m.gap),
                      SizedBox.square(dimension: m.disc, child: bulb()),
                    ],
                    if (hasPower) ...[
                      SizedBox(width: m.gap),
                      SizedBox.square(dimension: m.disc, child: power),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      );
    }

    final modes = controls.contains('preset_modes')
        ? fanPresetModes(s)
        : const <String>[];
    final switches = [
      for (final c in fanSwitches(s, controls))
        ModeButton(
          key: ValueKey('fan-${c.name}'),
          scope: scope,
          icon: c.icon,
          label: fanAttributeLabel(scope, c.field, c.value),
          on: c.on,
          color: color,
          onTap: down
              ? null
              : scope.tapped(() => callFan(scope, s, c.service, c.data)),
        ),
    ];

    // The rows under the name at [width], each as tall as a feature, with
    // [buttons] beside the preset modes or in a row of their own.
    List<Widget> rows(double width, List<Widget> buttons) {
      final presets = modes.isEmpty
          ? null
          : FanPresetDropdown(scope: scope, state: s, modes: modes);
      final side = m.featureHeight;
      final beside =
          presets != null &&
          buttons.isNotEmpty &&
          width - buttons.length * (side + featureButtonGap) >= _leastDropdown;
      return [
        if (controls.contains('speed') && layout != 'ring') speed(),
        if (beside)
          Row(
            spacing: featureButtonGap,
            children: [
              Expanded(child: presets),
              for (final b in buttons)
                SizedBox.square(dimension: side, child: b),
            ],
          )
        else ...[
          ?presets,
          if (buttons.isNotEmpty)
            Row(
              spacing: featureButtonGap,
              children: [for (final b in buttons) Expanded(child: b)],
            ),
        ],
        // A light that dims has its brightness beside its button.
        if (lightId != null && light != null && lightHasBrightness(light))
          Row(
            spacing: featureButtonGap,
            children: [
              SizedBox.square(dimension: side, child: bulb()),
              Expanded(
                child: BrightnessFeature(
                  scope: scope,
                  entity: lightId,
                  state: light,
                  color: lightColor(light, t.domainColor(light)),
                ),
              ),
            ],
          )
        else if (lightId != null)
          bulb(),
      ];
    }

    // The name over the rows, with [buttons] beside it.
    Widget header(List<Widget> buttons) => switch (layout) {
      'vertical' => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          disc,
          SizedBox(height: m.gap),
          words,
        ],
      ),
      'ring' => words,
      _ => ConstrainedBox(
        constraints: BoxConstraints(minHeight: m.rowHeight),
        child: Row(
          children: [
            IgnorePointer(child: disc),
            SizedBox(width: m.inset),
            Expanded(child: IgnorePointer(child: words)),
            for (final b in buttons) ...[
              SizedBox(width: m.gap),
              SizedBox.square(dimension: m.disc, child: b),
            ],
          ],
        ),
      ),
    };
    // The ring and its icon in the colors of a Thermostat card: the state's,
    // and muted while the fan is off.
    final ringColor = active || card.holdsColor ? color : t.muted;
    Widget ring(double size) => _FanRing(
      scope: scope,
      state: s,
      color: ringColor,
      size: size,
      enabled: !down && controls.contains('speed'),
      onTap: onTap,
      onHold: onHold,
      child: turning(
        FlashSlot(
          spec: card.ruled?.iconFlash,
          preview: scope.preview,
          child: MdiIcon(
            name: icon,
            size: size * .36,
            color: ringColor,
            fallback: Icons.circle_outlined,
          ),
        ),
      ),
    );

    return _shell(
      s,
      onTap: onTap,
      onHold: onHold,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth - 2 * m.inset;
          final hasPower = controls.contains('power');
          // Beside its name a card has its power button there, and the
          // buttons with no preset modes to stand beside once the name
          // keeps room.
          final beside =
              !centered &&
              modes.isEmpty &&
              width -
                      m.disc -
                      m.inset -
                      (switches.length + (hasPower ? 1 : 0)) *
                          (m.disc + m.gap) >=
                  _leastTitle;
          final top = [
            if (!centered) ...[if (beside) ...switches, if (hasPower) power],
          ];
          final all = rows(width, [
            if (centered && hasPower) power,
            if (!beside) ...switches,
          ]);
          final info = config['secondary_info'] != 'none';
          final lines = (m.name + (info ? m.state : 0)) * 1.5;
          final most = math.max(0.0, math.min(width, _ringMost(m)));
          // On a card of a height of its own the rows that do not fit are
          // left out from the end, and the ring takes what they leave.
          var shown = all.length;
          var size = most;
          if (!card.autoHeight) {
            final head = switch (layout) {
              'vertical' => 2 * m.inset + m.disc + m.gap + lines,
              'ring' => 2 * m.inset + m.disc * 2 + lines,
              _ => m.rowHeight + m.inset - m.gap,
            };
            shown = ((box.maxHeight - head) / (m.featureHeight + m.gap))
                .floor()
                .clamp(0, all.length);
            size = math.max(
              0,
              math.min(
                most,
                box.maxHeight -
                    2 * m.inset -
                    lines -
                    shown * (m.featureHeight + m.gap),
              ),
            );
          }
          return Padding(
            // Beside its name the disc is centered in a row of the grid,
            // which already leaves the card's inset over and under it.
            padding: centered
                ? EdgeInsets.all(m.inset)
                : EdgeInsets.fromLTRB(
                    m.inset,
                    0,
                    m.inset,
                    shown == 0 ? 0 : m.inset,
                  ),
            child: Column(
              mainAxisSize: card.autoHeight
                  ? MainAxisSize.min
                  : MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (layout == 'ring') ring(size),
                if (centered)
                  // Smaller on a card too short for it.
                  Flexible(
                    flex: card.autoHeight ? 0 : 1,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                        width: math.max(1, width),
                        child: IgnorePointer(child: header(top)),
                      ),
                    ),
                  )
                else
                  header(top),
                for (final (i, row) in all.take(shown).indexed) ...[
                  // The first row stands right under a name beside its
                  // icon.
                  if (centered || i > 0) SizedBox(height: m.gap),
                  SizedBox(height: m.featureHeight, child: row),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  /// The card's box with the ink of a tap under the whole of it, as a
  /// tile's: the controls sit above it and take their own taps.
  Widget _shell(
    EntityState? s, {
    required VoidCallback? onTap,
    required VoidCallback? onHold,
    required Widget child,
  }) {
    final stack = Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: InkWell(onTap: onTap, onLongPress: onHold),
        ),
        if (card.autoHeight) child else Positioned.fill(child: child),
      ],
    );
    final unavailable = s == null || s.unavailable;
    final content = Material(
      type: MaterialType.transparency,
      child: card.autoHeight ? reportCardHeight(card, stack) : stack,
    );
    return CardShell(
      scope: scope,
      on: entityIsActive(s),
      unavailable: s?.unavailable ?? false,
      child: unavailable ? Opacity(opacity: .5, child: content) : content,
    );
  }
}

/// A fan's preset modes as a dropdown, the mode now shown. With a [title]
/// it stands over the mode, as in more info.
class FanPresetDropdown extends StatelessWidget {
  const FanPresetDropdown({
    super.key,
    required this.scope,
    required this.state,
    required this.modes,
    this.title,
  });

  final CardScope scope;
  final EntityState? state;
  final List<String> modes;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final s = state;
    return ModeDropdown(
      key: const ValueKey('fan-preset-modes'),
      scope: scope,
      modes: modes,
      current: switch (s?.attributes['preset_mode']) {
        final String mode when mode.isNotEmpty => mode,
        // A dropdown with no words of its own says what it picks.
        _ => null,
      },
      label: (o) => scope.manager.attributeWord('fan', 'preset_mode', o),
      // With no mode on, what the dropdown picks.
      title:
          title ??
          (s?.attributes['preset_mode'] is String
              ? null
              : scope.manager.attributeName(
                  'fan',
                  'preset_mode',
                  'Preset mode',
                )),
      featureIcon: 'mdi:tune-variant',
      icon: fanPresetIcon,
      onPick: (o) {
        if (s == null) return;
        scope.feedback(TouchFeedback.tap);
        callFan(scope, s, 'set_preset_mode', {'preset_mode': o});
      },
      enabled: s != null && !s.unavailable && modes.isNotEmpty,
    );
  }
}

/// A Fan card's ring: the fan's speed along it, to drag to another, around
/// its icon and over the speed in percent. It stops at the fan's own
/// speeds, with a tick at each. On a fan that takes no speed it is whole
/// while the fan runs and does not move.
class _FanRing extends StatefulWidget {
  const _FanRing({
    required this.scope,
    required this.state,
    required this.color,
    required this.size,
    required this.enabled,
    required this.onTap,
    required this.onHold,
    required this.child,
  });

  final CardScope scope;
  final EntityState? state;
  final Color color;
  final double size;
  final bool enabled;
  final VoidCallback? onTap;
  final VoidCallback? onHold;
  final Widget child;

  @override
  State<_FanRing> createState() => _FanRingState();
}

class _FanRingState extends State<_FanRing> {
  int? _drag;
  final _held = SentLevel();

  @override
  void dispose() {
    _held.clear();
    super.dispose();
  }

  void _move(double at) {
    final speed = fanSpeedAt(widget.state, at);
    if (speed == _drag) return;
    if (_drag != null) widget.scope.feedback(TouchFeedback.tick);
    setState(() => _drag = speed);
  }

  void _done() {
    final speed = _drag, s = widget.state;
    if (speed == null) return;
    widget.scope.feedback(TouchFeedback.tap);
    setState(() {
      _drag = null;
      _held.sent(speed / 100, (fanPercentage(s) ?? 0) / 100, () {
        if (mounted) setState(() {});
      });
    });
    if (s != null) {
      unawaited(widget.scope.run(fanSpeedAction(s, speed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, m = scope.metrics, t = scope.theme;
    final size = widget.size;
    final live = fanPercentage(widget.state);
    final held = _held.of((live ?? 0) / 100);
    // On in a preset mode that reports no speed.
    final known = live != null || _drag != null || _held.held;
    final value = _drag == null ? held : _drag! / 100;
    final speeds = fanHasSpeed(widget.state);
    // A thinner ring on a small card, so its icon keeps room.
    final stroke = math.min(m.ring, size * .1);
    final text = speeds && known ? '${(value * 100).round()}%' : '';
    return Semantics(
      slider: speeds,
      label: scope.manager.attributeName('fan', 'percentage', 'Speed'),
      value: text,
      child: DialGestures(
        key: const ValueKey('fan-ring'),
        size: size,
        stroke: stroke,
        enabled: widget.enabled,
        onChanged: _move,
        onDone: _done,
        onTap: widget.onTap,
        onHold: widget.onHold,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: DialPainter(
              value: value,
              track: t.box,
              color: widget.color,
              stroke: stroke,
              knob: widget.enabled && known,
            ),
            child: Stack(
              children: [
                Center(child: widget.child),
                // The speed stands in the ring's opening.
                if (text.isNotEmpty)
                  Align(
                    alignment: const Alignment(0, .94),
                    child: ExcludeSemantics(
                      child: SizedBox(
                        width: size * .5,
                        height: size * .2,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            text,
                            style: TextStyle(
                              fontSize: m.title,
                              fontWeight: FontWeight.w600,
                              color: t.text,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A Fan card's icon in motion: it turns while the fan runs, faster at a
/// higher [speed] (0 to 100) and the other way in [reverse]. Only the
/// icon's layer moves, so nothing of the card is drawn again, and it
/// stands still while its view is not on screen.
class _Turning extends StatefulWidget {
  const _Turning({
    required this.on,
    required this.speed,
    required this.reverse,
    required this.child,
  });

  final bool on;
  final double speed;
  final bool reverse;
  final Widget child;

  @override
  State<_Turning> createState() => _TurningState();
}

class _TurningState extends State<_Turning>
    with SingleTickerProviderStateMixin, ViewportSightMixin {
  AnimationController? _turn;

  /// A turn in 2.4 s at the lowest speed and in .8 s at the highest.
  Duration get _period => Duration(
    milliseconds: (2400 - 1600 * widget.speed.clamp(0, 100) / 100).round(),
  );

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void onSightChanged() => _follow();

  @override
  void didUpdateWidget(_Turning old) {
    super.didUpdateWidget(old);
    refreshViewportSight();
    if (old.on != widget.on || old.speed != widget.speed) _follow();
  }

  // One controller for the card's life: it stops with the fan or when scrolled
  // out of sight and goes on from where it stood.
  void _follow() {
    if (!widget.on || !cardInSight) {
      _turn?.stop();
      return;
    }
    final turn = _turn ??= AnimationController(vsync: this);
    if (turn.duration != _period || !turn.isAnimating) {
      turn
        ..duration = _period
        ..repeat();
    }
  }

  @override
  void dispose() {
    _turn?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final turn = _turn;
    if (turn == null || !widget.on) return widget.child;
    return RepaintBoundary(
      child: RotationTransition(
        turns: widget.reverse ? ReverseAnimation(turn) : turn,
        child: RepaintBoundary(child: widget.child),
      ),
    );
  }
}
