import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'dial_cards.dart';
import 'fan_card.dart';
import 'light_more_info.dart';
import 'vacuum_card.dart';
import 'volume_range.dart';

/// A Tile card's features this file draws, each as Home Assistant's tile
/// feature of the same name. The light brightness, cover open and close,
/// select options and fan speed features are drawn by the Tile card
/// itself.
const tileFeatureWidgets = {
  'toggle',
  'fan-preset-modes',
  'fan-oscillate',
  'fan-direction',
  'climate-hvac-modes',
  'target-temperature',
  'cover-position',
  'lock-commands',
  'vacuum-commands',
  'alarm-modes',
  'light-color-temp',
  'numeric-input',
  'text-input',
  'media-player-volume-slider',
};

/// The feature [feature] of a tile of [entity], in [color], the tile's
/// own. [name] is the name the tile was given, null for the entity's. A
/// feature made for another kind of entity draws nothing.
Widget tileFeature(
  CardScope scope,
  Map<String, Object?> feature,
  String? entity,
  EntityState? s,
  Color color, {
  String? name,
}) {
  final domain = entity?.split('.').first;
  return switch (feature['type']) {
    'toggle' => _ToggleFeature(scope, entity, s, color),
    'fan-preset-modes' when domain == 'fan' => _FanPresetFeature(
      scope,
      feature,
      s,
      color,
    ),
    // Oscillation and direction: a button for each way, the one the fan
    // runs filled.
    'fan-oscillate' when domain == 'fan' => _FanEitherFeature(
      scope: scope,
      state: s,
      color: color,
      field: 'oscillating',
      service: 'oscillate',
      choices: const [
        (false, 'mdi:arrow-oscillating-off'),
        (true, 'mdi:arrow-oscillating'),
      ],
    ),
    'fan-direction' when domain == 'fan' => _FanEitherFeature(
      scope: scope,
      state: s,
      color: color,
      field: 'direction',
      service: 'set_direction',
      choices: const [
        ('reverse', 'mdi:rotate-left'),
        ('forward', 'mdi:rotate-right'),
      ],
    ),
    'climate-hvac-modes' when domain == 'climate' => _HvacModesFeature(
      scope,
      feature,
      entity,
      s,
    ),
    'target-temperature' when domain == 'climate' => _TargetTemperatureFeature(
      scope: scope,
      entity: entity,
      state: s,
    ),
    'cover-position' when domain == 'cover' => _CoverPositionFeature(
      scope,
      entity,
      s,
      color,
    ),
    'lock-commands' when domain == 'lock' => _LockFeature(
      scope,
      entity,
      s,
      color,
    ),
    // Vacuum commands: a button for each command the feature lists, all
    // of them unless it lists any, of those the vacuum supports.
    'vacuum-commands' when domain == 'vacuum' => VacuumButtons(
      scope: scope,
      entity: entity,
      commands: vacuumCommands(s, feature['commands']),
    ),
    'alarm-modes' when domain == 'alarm_control_panel' => _AlarmModesFeature(
      scope,
      feature,
      entity,
      s,
      color,
    ),
    'light-color-temp' when domain == 'light' => _ColorTempFeature(
      scope,
      entity,
      s,
      color,
    ),
    'numeric-input' when domain == 'number' || domain == 'input_number' =>
      _NumericInputFeature(
        scope: scope,
        feature: feature,
        entity: entity,
        state: s,
        color: color,
      ),
    'text-input' when domain == 'text' || domain == 'input_text' =>
      _TextInputFeature(scope, feature, name, s),
    'media-player-volume-slider' when domain == 'media_player' =>
      _VolumeFeature(scope, feature, entity, s, color),
    _ => const SizedBox.shrink(),
  };
}

/// Calls [service] on [entity] with [data], false when it did not reach
/// Home Assistant.
Future<bool> _call(
  CardScope scope,
  String service,
  String entity, [
  Map<String, Object?> data = const {},
]) => scope.run({
  'action': 'perform-action',
  'perform_action': service,
  'target': {'entity_id': entity},
  if (data.isNotEmpty) 'data': data,
});

/// Calls [service] on an alarm or a lock. With [ask] it asks for the
/// entity's code first, on a keypad for a code of [digits], and calls
/// nothing when the dialog is left. A code left empty is not sent.
Future<void> _protected(
  CardScope scope,
  String service,
  String entity, {
  required bool ask,
  required bool digits,
  required String title,
}) async {
  String? code;
  if (ask) {
    code = await scope.manager.askCode(title: title, digits: digits);
    if (code == null) return;
  }
  await _call(scope, service, entity, {
    if (code != null && code.isNotEmpty) 'code': code,
  });
}

/// A row of buttons as wide as each other. Its ends stand where a
/// slider's do.
Widget _buttons(List<Widget> buttons) => Row(
  spacing: featureButtonGap,
  children: [for (final b in buttons) Expanded(child: b)],
);

double? _number(EntityState? s, String key) {
  final v = s?.attributes[key];
  return v is num ? v.toDouble() : null;
}

/// Toggle: off and on side by side, the one the entity is in filled.
class _ToggleFeature extends StatelessWidget {
  const _ToggleFeature(this.scope, this.entity, this.state, this.color);
  final CardScope scope;
  final String? entity;
  final EntityState? state;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final s = state, id = entity;
    final down = s == null || s.unavailable || id == null;
    final domain = id?.split('.').first ?? '';
    final on = !down && s.state == 'on';
    final off = !down && s.state == 'off';
    // A light's own service, which takes the seconds it fades over.
    final of = domain == 'light' ? 'light' : 'homeassistant';
    VoidCallback? send(String service) => down
        ? null
        : scope.tapped(() => unawaited(_call(scope, '$of.$service', id)));
    return _buttons([
      ModeButton(
        key: const ValueKey('toggle-off'),
        scope: scope,
        icon: 'mdi:power-off',
        label: scope.manager.stateWord(domain, 'off'),
        on: off,
        color: scope.theme.muted,
        onTap: send('turn_off'),
      ),
      ModeButton(
        key: const ValueKey('toggle-on'),
        scope: scope,
        icon: 'mdi:power',
        label: scope.manager.stateWord(domain, 'on'),
        on: on,
        color: color,
        onTap: send('turn_on'),
      ),
    ]);
  }
}

/// Fan preset modes: a dropdown of the fan's modes, or a button for each
/// with `style: icons`, as Home Assistant's fan-preset-modes feature.
/// `preset_modes` on the feature picks which ones show.
class _FanPresetFeature extends StatelessWidget {
  const _FanPresetFeature(this.scope, this.feature, this.state, this.color);
  final CardScope scope;
  final Map<String, Object?> feature;
  final EntityState? state;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final own = feature['preset_modes'];
    final modes = [
      for (final m in fanPresetModes(s))
        if (own is! List || own.contains(m)) m,
    ];
    // A dropdown, or past six modes buttons would not fit.
    if (feature['style'] != 'icons' || modes.length > 6) {
      return FanPresetDropdown(scope: scope, state: s, modes: modes);
    }
    final icons = [for (final m in modes) fanPresetIcon(m)];
    // Icons only when every mode has one, else Home Assistant's words.
    final withIcons = icons.every((i) => i != null);
    final current = s?.attributes['preset_mode'];
    final down = s == null || s.unavailable;
    return _buttons([
      for (final (i, mode) in modes.indexed)
        ModeButton(
          key: ValueKey('fan-preset-$mode'),
          scope: scope,
          icon: withIcons ? icons[i] : null,
          label: scope.manager.attributeWord('fan', 'preset_mode', mode),
          on: !down && s.state == 'on' && current == mode,
          color: color,
          onTap: down
              ? null
              : scope.tapped(
                  () => callFan(scope, s, 'set_preset_mode', {
                    'preset_mode': mode,
                  }),
                ),
        ),
    ]);
  }
}

/// A fan's oscillation or its direction as Home Assistant's features of
/// the same name: a button for each of its two [choices], the one the
/// fan's attribute [field] is at filled.
class _FanEitherFeature extends StatelessWidget {
  const _FanEitherFeature({
    required this.scope,
    required this.state,
    required this.color,
    required this.field,
    required this.service,
    required this.choices,
  });
  final CardScope scope;
  final EntityState? state;
  final Color color;
  final String field;
  final String service;
  final List<(Object value, String icon)> choices;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final down = s == null || s.unavailable;
    return _buttons([
      for (final (value, icon) in choices)
        ModeButton(
          key: ValueKey('fan-$field-$value'),
          scope: scope,
          icon: icon,
          label: fanAttributeLabel(scope, field, value),
          on: !down && s.attributes[field] == value,
          color: color,
          onTap: down
              ? null
              : scope.tapped(() => callFan(scope, s, service, {field: value})),
        ),
    ]);
  }
}

/// HVAC modes: a dropdown of the thermostat's modes, or a button for each
/// with `style: icons`, as the Thermostat card's feature of the same name.
/// `hvac_modes` on the feature picks which ones show.
class _HvacModesFeature extends StatelessWidget {
  const _HvacModesFeature(this.scope, this.feature, this.entity, this.state);
  final CardScope scope;
  final Map<String, Object?> feature;
  final String? entity;
  final EntityState? state;

  @override
  Widget build(BuildContext context) {
    final s = state, id = entity, mgr = scope.manager, t = scope.theme;
    final own = feature['hvac_modes'];
    final all = s?.attributes['hvac_modes'];
    final modes = [
      for (final m in (own is List ? own : (all is List ? all : const [])))
        if (m is String) m,
    ];
    final down = s == null || s.unavailable || id == null;
    void pick(String mode) {
      if (down) return;
      unawaited(_call(scope, 'climate.set_hvac_mode', id, {'hvac_mode': mode}));
    }

    // A dropdown, or past six modes buttons would not fit.
    if (feature['style'] != 'icons' || modes.length > 6) {
      return ModeDropdown(
        scope: scope,
        modes: modes,
        current: s?.state,
        label: (m) => mgr.stateWord('climate', m),
        title: null,
        featureIcon: 'mdi:thermostat',
        icon: hvacModeIcon,
        onPick: pick,
        enabled: !down && modes.isNotEmpty,
      );
    }
    return _buttons([
      for (final mode in modes)
        ModeButton(
          key: ValueKey('hvac-$mode'),
          scope: scope,
          icon: hvacModeIcon(mode),
          label: mgr.stateWord('climate', mode),
          on: s?.state == mode,
          color: mode == 'off' ? t.muted : t.domainColor(s),
          onTap: down ? null : scope.tapped(() => pick(mode)),
        ),
    ]);
  }
}

/// Values a person steps through before Home Assistant has them: each
/// step shows at once and the last one is sent after a pause, so a run
/// of taps makes one call. A value Home Assistant did not take goes back
/// to its own.
class ValueDraft {
  ValueDraft(this.onChange);

  final VoidCallback onChange;
  final _values = <String, double>{};
  Timer? _send;
  Timer? _settle;
  bool _disposed = false;

  /// The value of [key] on screen: the one being picked, else [live],
  /// Home Assistant's.
  double? of(String key, double? live) {
    final v = _values[key];
    if (v != null &&
        _send?.isActive != true &&
        live != null &&
        (live - v).abs() < .0001) {
      _values.remove(key);
      return live;
    }
    return v ?? live;
  }

  /// Sets [key] to [v] and, after [delay] with no other change, hands
  /// every value picked to [send], which answers whether Home Assistant
  /// got them.
  void set(
    String key,
    double v,
    Future<bool> Function(Map<String, double> values) send, {
    Duration delay = const Duration(milliseconds: 800),
  }) {
    _values[key] = v;
    onChange();
    _send?.cancel();
    _settle?.cancel();
    _send = Timer(delay, () async {
      final sent = Map.of(_values);
      final ok = await send(sent);
      if (_disposed || _send?.isActive == true) return;
      if (!ok) {
        if (mapEquals(sent, _values)) _values.clear();
        onChange();
        return;
      }
      // Home Assistant may settle on another value, such as one inside
      // the entity's own range: its value shows again after a moment.
      _settle = Timer(const Duration(seconds: 4), () {
        if (_disposed || _send?.isActive == true) return;
        _values.clear();
        onChange();
      });
    });
  }

  void dispose() {
    _disposed = true;
    _send?.cancel();
    _settle?.cancel();
  }
}

/// A number between a step down and a step up, as Home Assistant's
/// number buttons.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.scope,
    required this.text,
    required this.onDown,
    required this.onUp,
    required this.id,
  });
  final CardScope scope;
  final String text;
  final VoidCallback? onDown;
  final VoidCallback? onUp;

  /// Names the stepper's buttons for a test.
  final String id;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, ctl = t.controls, m = scope.metrics;
    final size = Size(200, m.featureHeight);
    Widget step(
      String icon,
      String name,
      String label,
      VoidCallback? onTap,
      double width,
    ) => Semantics(
      button: true,
      label: label,
      child: InkWell(
        key: ValueKey('$id-$name'),
        onTap: scope.tapped(onTap),
        child: SizedBox(
          width: width,
          height: double.infinity,
          child: ExcludeSemantics(
            child: Center(
              child: MdiIcon(
                name: icon,
                size: m.rowHeight == 48 ? 20 : 22,
                color: onTap == null
                    ? ctl.mutedIcon.withValues(alpha: .4)
                    : ctl.icon,
                fallback: Icons.circle_outlined,
              ),
            ),
          ),
        ),
      ),
    );
    return LiftedControl(
      theme: t,
      corners: ctl.corners(size),
      child: Material(
        color: ctl.fill == const Color(0x00000000) ? t.box : ctl.fill,

        shape: ctl.shape(size),
        clipBehavior: Clip.antiAlias,
        // On a narrow tile the steps give way, so the number still shows.
        child: LayoutBuilder(
          builder: (context, box) {
            final width = (box.maxWidth * .3).clamp(0.0, m.featureHeight * 1.3);
            return Row(
              children: [
                step('mdi:minus', 'down', '-', onDown, width),
                Expanded(
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        text,
                        key: ValueKey('$id-value'),
                        maxLines: 1,
                        style: scope.bodyText.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
                step('mdi:plus', 'up', '+', onUp, width),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Target temperature: the thermostat's target between a step down and a
/// step up. A thermostat that holds a range, as in heat and cool, shows
/// its low and its high target side by side.
class _TargetTemperatureFeature extends StatefulWidget {
  const _TargetTemperatureFeature({
    required this.scope,
    required this.entity,
    required this.state,
  });
  final CardScope scope;
  final String? entity;
  final EntityState? state;

  @override
  State<_TargetTemperatureFeature> createState() =>
      _TargetTemperatureFeatureState();
}

class _TargetTemperatureFeatureState extends State<_TargetTemperatureFeature> {
  late final _draft = ValueDraft(() => mounted ? setState(() {}) : null);

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state, id = widget.entity, scope = widget.scope;
    final down = s == null || s.unavailable || id == null;
    final step = ClimateTargetDraft.step(s);
    final lo = ClimateTargetDraft.min(s), hi = ClimateTargetDraft.max(s);
    final single = _number(s, 'temperature');
    final range =
        single == null &&
        _number(s, 'target_temp_low') != null &&
        _number(s, 'target_temp_high') != null;

    Widget stepper(String key) {
      final v = _draft.of(key, _number(s, key));
      void move(double by) {
        if (v == null || id == null) return;
        final next = (((v + by) / step).round() * step)
            .clamp(lo, hi)
            .toDouble();
        _draft.set(
          key,
          next,
          (values) => _call(scope, 'climate.set_temperature', id, {
            // A range is set whole: Home Assistant takes both ends.
            if (range) ...{
              'target_temp_low':
                  values['target_temp_low'] ?? _number(s, 'target_temp_low'),
              'target_temp_high':
                  values['target_temp_high'] ?? _number(s, 'target_temp_high'),
            } else
              'temperature': values['temperature'],
          }),
        );
      }

      final off = down || v == null;
      return _Stepper(
        scope: scope,
        id: key,
        text: v == null ? '-' : ClimateTargetDraft.shown(s, v),
        onDown: off || v <= lo ? null : () => move(-step),
        onUp: off || v >= hi ? null : () => move(step),
      );
    }

    if (!range) return stepper('temperature');
    return Row(
      children: [
        Expanded(child: stepper('target_temp_low')),
        const SizedBox(width: 6),
        Expanded(child: stepper('target_temp_high')),
      ],
    );
  }
}

/// Whether a cover takes a position, Home Assistant's `SET_POSITION`.
bool coverTakesPosition(EntityState? s) =>
    switch (s?.attributes['supported_features']) {
      final int f => f & 4 != 0,
      _ => false,
    };

/// Cover position: a bar from closed to open. A cover that takes no
/// position opens from the bar's upper half and closes from its lower.
class _CoverPositionFeature extends StatelessWidget {
  const _CoverPositionFeature(this.scope, this.entity, this.state, this.color);
  final CardScope scope;
  final String? entity;
  final EntityState? state;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final s = state, id = entity;
    final position =
        _number(s, 'current_position') ??
        (s?.state == 'open' || s?.state == 'opening' ? 100.0 : 0.0);
    return FeatureSlider(
      scope: scope,
      value: (position / 100).clamp(0, 1).toDouble(),
      color: color,
      enabled: s != null && !s.unavailable && id != null,
      onSet: (fraction) {
        if (id == null) return;
        unawaited(
          coverTakesPosition(s)
              ? _call(scope, 'cover.set_cover_position', id, {
                  'position': (fraction * 100).round(),
                })
              : _call(
                  scope,
                  fraction >= .5 ? 'cover.open_cover' : 'cover.close_cover',
                  id,
                ),
        );
      },
    );
  }
}

/// Whether a lock's code, which Home Assistant describes with a pattern
/// in `code_format`, is made of digits alone, so a keypad can type it.
bool lockCodeIsDigits(String pattern) =>
    RegExp(r'^\^?(\\d|\[0-9\])([{}\d,+*?]*)\$?$').hasMatch(pattern);

/// Lock commands: lock and unlock side by side, the one the lock is in
/// filled. A lock that wants a code asks for it first, unless Home
/// Assistant has a default code saved for it.
class _LockFeature extends StatelessWidget {
  const _LockFeature(this.scope, this.entity, this.state, this.color);
  final CardScope scope;
  final String? entity;
  final EntityState? state;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final s = state, id = entity, mgr = scope.manager;
    final down = s == null || s.unavailable || id == null;
    final format = s?.attributes['code_format'];
    final ask = format is String && format.isNotEmpty;
    Future<void> send(String service, String label) async {
      var asks = ask;
      if (asks) {
        // A lock with a default code saved in Home Assistant uses it, as
        // in Home Assistant's own dialogs.
        final entry = await mgr.registryEntry(id!);
        if (entry?['options'] case {
          'lock': {'default_code': final String code},
        } when code.isNotEmpty) {
          asks = false;
        }
      }
      await _protected(
        scope,
        'lock.$service',
        id!,
        ask: asks,
        digits: ask && lockCodeIsDigits(format),
        title: label,
      );
    }

    Widget button(String service, String icon, String fallback, bool on) {
      final label = mgr.serviceName('lock', service, fallback);
      return ModeButton(
        key: ValueKey('lock-$service'),
        scope: scope,
        icon: icon,
        label: label,
        on: on,
        color: color,
        onTap: down
            ? null
            : scope.tapped(() => unawaited(send(service, label))),
      );
    }

    return _buttons([
      button('lock', 'mdi:lock', 'Lock', !down && s.state == 'locked'),
      button(
        'unlock',
        'mdi:lock-open-variant',
        'Unlock',
        !down && s.state == 'unlocked',
      ),
    ]);
  }
}

/// The modes an alarm arms in, in Home Assistant's order, each with the
/// bit of `supported_features` that says the alarm has it, its service
/// and its icon. Disarmed, which every alarm has, comes last.
const alarmModeSpecs =
    <String, ({int bit, String service, String icon, String name})>{
      'armed_home': (
        bit: 1,
        service: 'alarm_arm_home',
        icon: 'mdi:home',
        name: 'Arm home',
      ),
      'armed_away': (
        bit: 2,
        service: 'alarm_arm_away',
        icon: 'mdi:lock',
        name: 'Arm away',
      ),
      'armed_night': (
        bit: 4,
        service: 'alarm_arm_night',
        icon: 'mdi:moon-waning-crescent',
        name: 'Arm night',
      ),
      'armed_vacation': (
        bit: 32,
        service: 'alarm_arm_vacation',
        icon: 'mdi:airplane',
        name: 'Arm vacation',
      ),
      'armed_custom_bypass': (
        bit: 16,
        service: 'alarm_arm_custom_bypass',
        icon: 'mdi:shield',
        name: 'Arm with custom bypass',
      ),
      'disarmed': (
        bit: 0,
        service: 'alarm_disarm',
        icon: 'mdi:shield-off',
        name: 'Disarm',
      ),
    };

/// The modes the alarm [s] has, Disarmed last.
List<String> alarmModesOf(EntityState? s) {
  final supported = switch (s?.attributes['supported_features']) {
    final int f => f,
    _ => 0,
  };
  return [
    for (final e in alarmModeSpecs.entries)
      if (e.value.bit == 0 || supported & e.value.bit != 0) e.key,
  ];
}

/// Whether the alarm [s] wants its code before it goes to [mode]: always
/// to disarm when it has one, and to arm unless it says it needs none.
bool alarmAsksCode(EntityState? s, String mode) {
  final format = s?.attributes['code_format'];
  if (format is! String || format.isEmpty) return false;
  return mode == 'disarmed' || s?.attributes['code_arm_required'] != false;
}

/// Alarm modes: a button for each mode the alarm has, the one it is in
/// filled. `modes` on the feature picks which ones show. An alarm that
/// wants a code asks for it first.
class _AlarmModesFeature extends StatelessWidget {
  const _AlarmModesFeature(
    this.scope,
    this.feature,
    this.entity,
    this.state,
    this.color,
  );
  final CardScope scope;
  final Map<String, Object?> feature;
  final String? entity;
  final EntityState? state;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final s = state, id = entity, mgr = scope.manager;
    final down = s == null || s.unavailable || id == null;
    final own = feature['modes'];
    final modes = [
      for (final m in alarmModesOf(s))
        if (own is! List || own.contains(m)) m,
    ];
    return _buttons([
      for (final mode in modes)
        ModeButton(
          key: ValueKey('alarm-$mode'),
          scope: scope,
          icon: alarmModeSpecs[mode]!.icon,
          label: mgr.stateWord('alarm_control_panel', mode),
          on: s?.state == mode,
          color: mode == 'disarmed' ? scope.theme.muted : color,
          onTap: down
              ? null
              : scope.tapped(() {
                  final spec = alarmModeSpecs[mode]!;
                  unawaited(
                    _protected(
                      scope,
                      'alarm_control_panel.${spec.service}',
                      id,
                      ask: alarmAsksCode(s, mode),
                      digits: s.attributes['code_format'] == 'number',
                      title: mgr.serviceName(
                        'alarm_control_panel',
                        spec.service,
                        spec.name,
                      ),
                    ),
                  );
                }),
        ),
    ]);
  }
}

/// Light color temperature: a bar from the light's warmest white to its
/// coolest. A light that takes no color temperature has it dimmed.
class _ColorTempFeature extends StatelessWidget {
  const _ColorTempFeature(this.scope, this.entity, this.state, this.color);
  final CardScope scope;
  final String? entity;
  final EntityState? state;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final s = state, id = entity;
    final takes = lightSupportsTemperature(s);
    final (lo, hi) = lightKelvinRange(s);
    final k = _number(s, 'color_temp_kelvin');
    // The light shows a white of its own only in this mode.
    final shows =
        s?.state == 'on' &&
        s?.attributes['color_mode'] == 'color_temp' &&
        k != null;
    return Opacity(
      opacity: takes ? 1 : .4,
      child: FeatureSlider(
        scope: scope,
        value: shows ? ((k - lo) / (hi - lo)).clamp(0, 1).toDouble() : .5,
        unset: !shows,
        color: color,
        gradient: [
          for (var i = 0; i <= 6; i++)
            kelvinColor((lo + (hi - lo) * i / 6).round()),
        ],
        enabled: takes && s != null && !s.unavailable && id != null,
        onSet: (fraction) {
          if (id == null) return;
          final kelvin = (((lo + (hi - lo) * fraction) / 50).round() * 50)
              .clamp(lo.ceil(), hi.floor());
          unawaited(
            _call(scope, 'light.turn_on', id, {'color_temp_kelvin': kelvin}),
          );
        },
      ),
    );
  }
}

/// [v] as a number entity shows it: whole on whole steps, else with the
/// decimals of its step.
String numericInputText(double v, double step) {
  if (step == step.roundToDouble() && v == v.roundToDouble()) {
    return '${v.round()}';
  }
  final text = step.toString();
  final dot = text.indexOf('.');
  final decimals = dot < 0 ? 0 : (text.length - dot - 1).clamp(1, 3);
  return v.toStringAsFixed(decimals);
}

/// Numeric input: a number or an input number's value between a step
/// down and a step up, or a bar across its range with `style: slider`.
class _NumericInputFeature extends StatefulWidget {
  const _NumericInputFeature({
    required this.scope,
    required this.feature,
    required this.entity,
    required this.state,
    required this.color,
  });
  final CardScope scope;
  final Map<String, Object?> feature;
  final String? entity;
  final EntityState? state;
  final Color color;

  @override
  State<_NumericInputFeature> createState() => _NumericInputFeatureState();
}

class _NumericInputFeatureState extends State<_NumericInputFeature> {
  late final _draft = ValueDraft(() => mounted ? setState(() {}) : null);

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state, id = widget.entity, scope = widget.scope;
    final down = s == null || s.unavailable || id == null;
    final lo = _number(s, 'min') ?? 0;
    final top = _number(s, 'max') ?? 100;
    final hi = top > lo ? top : lo + 100;
    final raw = _number(s, 'step') ?? 1;
    final step = raw > 0 ? raw : 1.0;
    final live = double.tryParse(s?.state ?? '');
    double stepped(double v) =>
        (lo + ((v - lo) / step).round() * step).clamp(lo, hi).toDouble();
    num sent(double v) =>
        v == v.roundToDouble() ? v.round() : double.parse(v.toStringAsFixed(4));
    Future<bool> send(double v) => _call(
      scope,
      '${id!.split('.').first}.set_value',
      id,
      {'value': sent(v)},
    );

    if (widget.feature['style'] == 'slider') {
      return FeatureSlider(
        scope: scope,
        value: live == null ? 0 : ((live - lo) / (hi - lo)).clamp(0, 1),
        unset: live == null,
        color: widget.color,
        enabled: !down,
        onSet: (fraction) =>
            unawaited(send(stepped(lo + (hi - lo) * fraction))),
      );
    }
    final v = _draft.of('value', live);
    final unit = s?.attributes['unit_of_measurement'];
    final off = down || v == null;
    void move(double by) {
      if (v == null) return;
      _draft.set('value', stepped(v + by), (values) => send(values['value']!));
    }

    return _Stepper(
      scope: scope,
      id: 'number',
      text: v == null
          ? '-'
          : '${numericInputText(v, step)}'
                '${unit is String && unit.isNotEmpty ? ' $unit' : ''}',
      onDown: off || v <= lo ? null : () => move(-step),
      onUp: off || v >= hi ? null : () => move(step),
    );
  }
}

/// Text input: the text of a text entity in a field. A tap asks for
/// another in a dialog, since the keyboard would cover the card. With
/// `show_edit_icon` a pencil stands at its end.
class _TextInputFeature extends StatelessWidget {
  const _TextInputFeature(this.scope, this.feature, this.name, this.state);
  final CardScope scope;
  final Map<String, Object?> feature;
  final String? name;
  final EntityState? state;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, ctl = t.controls, m = scope.metrics, s = state;
    final size = Size(200, m.featureHeight);
    final down = s == null || s.unavailable;
    final text = stateText(scope, s);
    return LiftedControl(
      theme: t,
      corners: ctl.corners(size),
      child: Material(
        color: ctl.fill == const Color(0x00000000) ? t.box : ctl.fill,
        shape: ctl.shape(size),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('text-input'),
          onTap: down
              ? null
              : runCardAction(scope, {
                  'action': 'edit-value',
                  'title': ?name,
                }, s.entityId),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                MdiIcon(
                  name: 'mdi:form-textbox',
                  size: m.rowHeight == 48 ? 20 : 22,
                  color: down ? t.muted : t.primary,
                  fallback: Icons.text_fields,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    s != null && text.isEmpty
                        ? l10n(context).nativeDashboardsValueEmpty
                        : text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.isEmpty || down
                        ? scope.bodyText.copyWith(color: t.muted)
                        : scope.bodyText.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                if (feature['show_edit_icon'] == true && !down) EditIcon(scope),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Media player volume: a bar from silent to full, or over the part of
/// the range the feature's `min_value` and `max_value` keep it to.
class _VolumeFeature extends StatelessWidget {
  const _VolumeFeature(
    this.scope,
    this.feature,
    this.entity,
    this.state,
    this.color,
  );
  final CardScope scope;
  final Map<String, Object?> feature;
  final String? entity;
  final EntityState? state;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final s = state, id = entity;
    final level = _number(s, 'volume_level');
    final range = VolumeRange.of(feature);
    return FeatureSlider(
      scope: scope,
      value: range.fractionOf(level ?? 0),
      unset: level == null,
      color: color,
      enabled: s != null && !s.unavailable && id != null,
      describe: range.textAt,
      onSet: (fraction) {
        if (id == null) return;
        unawaited(
          _call(scope, 'media_player.volume_set', id, {
            'volume_level': range.levelAt(fraction),
          }),
        );
      },
    );
  }
}
