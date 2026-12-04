import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';

/// The more info dialog of the entity in
/// [NativeDashboardManager.moreInfo], over the native dashboards. A hold on
/// a card opens it, and a tap where the card has nothing to toggle. Its
/// control words are Home Assistant's own, in the app's language.
class NativeMoreInfoLayer extends StatelessWidget {
  const NativeMoreInfoLayer({super.key, required this.manager});

  final NativeDashboardManager manager;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: manager.moreInfo,
    builder: (context, id, _) => id == null
        ? const SizedBox.shrink()
        : Positioned.fill(
            child: MoreInfoDialog(
              key: ValueKey(id),
              manager: manager,
              entityId: id,
            ),
          ),
  );
}

class MoreInfoDialog extends StatefulWidget {
  const MoreInfoDialog({
    super.key,
    required this.manager,
    required this.entityId,
  });

  final NativeDashboardManager manager;
  final String entityId;

  @override
  State<MoreInfoDialog> createState() => _MoreInfoDialogState();
}

class _MoreInfoDialogState extends State<MoreInfoDialog> {
  late final Future<String?> _area = widget.manager.areaName(widget.entityId);

  /// Which light control the swatches show: color temperature or color.
  String _lightTab = 'temp';

  NativeDashboardManager get m => widget.manager;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final screen = screenClassOf(size);
    final metrics = DashboardMetrics.of(screen);
    final t = DashboardTheme.of(context);
    final scope = CardScope(m, t, metrics);
    final panelColor = Theme.of(context).colorScheme.surfaceContainerHigh;
    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            button: true,
            label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: m.closeMoreInfo,
              child: const ColoredBox(color: Color(0x8A000000)),
            ),
          ),
        ),
        ListenableBuilder(
          listenable: Listenable.merge([
            m.entities.watch(widget.entityId),
            m.words,
          ]),
          builder: (context, _) {
            final s = m.entities.watch(widget.entityId).value;
            final phone = screen == ScreenClass.phone;
            final wide = moreInfoSideBySide(size);
            final content = _content(context, scope, s, size, screen);
            final panel = Material(
              color: panelColor,
              borderRadius: phone
                  ? const BorderRadius.vertical(top: Radius.circular(28))
                  : BorderRadius.circular(28),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: size.height - (phone ? 48 : 32),
                ),
                child: SingleChildScrollView(
                  padding: phone
                      ? const EdgeInsets.fromLTRB(24, 12, 24, 28)
                      : wide
                      ? const EdgeInsets.symmetric(horizontal: 28, vertical: 20)
                      : const EdgeInsets.all(28),
                  child: content,
                ),
              ),
            );
            if (phone) {
              return Align(alignment: Alignment.bottomCenter, child: panel);
            }
            return Center(
              child: SizedBox(
                width: math.min(wide ? 640.0 : 460.0, size.width - 32),
                child: panel,
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _content(
    BuildContext context,
    CardScope scope,
    EntityState? s,
    Size size,
    ScreenClass screen,
  ) {
    final t = scope.theme;
    final phone = screen == ScreenClass.phone;
    final wide = moreInfoSideBySide(size);
    final domain = s?.domain ?? widget.entityId.split('.').first;
    final color = t.domainColor(s);
    final active = entityIsActive(s);
    // The tall control: brightness, position, a toggle or a temperature.
    final sliderHeight = wide
        ? math.min(330.0, size.height - 150)
        : math.min(phone ? 280.0 : 320.0, size.height - 420);
    final big = _big(context, scope, s, domain, color, sliderHeight);
    final controls = _controls(context, scope, s, domain, color);
    final header = Row(
      children: [
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? t.soft(color) : t.box,
          ),
          child: MdiIcon(
            name: s?.icon ?? domainIcon(s, fallbackDomain: domain),
            size: 24,
            color: active ? color : t.muted,
            fallback: Icons.circle_outlined,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s?.friendlyName ?? widget.entityId,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: t.text,
                ),
              ),
              Text(
                _stateLine(context, scope, s),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, color: t.muted),
              ),
            ],
          ),
        ),
      ],
    );
    final area = FutureBuilder<String?>(
      future: _area,
      builder: (context, snap) {
        final name = snap.data;
        if (name == null || name.isEmpty) return const SizedBox.shrink();
        return Container(
          padding: const EdgeInsets.only(top: 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: t.cardBorder)),
          ),
          child: Row(
            children: [
              MdiIcon(
                name: 'mdi:texture-box',
                size: 18,
                color: t.muted,
                fallback: Icons.crop_square,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: t.text,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
    // Side by side on a short panel: the tall control left, the rest
    // right.
    if (wide && big != null) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          big,
          const SizedBox(width: 32),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                header,
                for (final c in controls) ...[const SizedBox(height: 20), c],
                const SizedBox(height: 20),
                area,
              ],
            ),
          ),
        ],
      );
    }
    // Stacked, in Home Assistant's order: the header, the tall control,
    // the buttons, then the area.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (phone)
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: t.muted.withValues(alpha: .4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        header,
        if (big != null) ...[const SizedBox(height: 20), Center(child: big)],
        for (final c in controls) ...[const SizedBox(height: 20), c],
        const SizedBox(height: 20),
        area,
      ],
    );
  }

  /// "On · 12 minutes ago": the state in Home Assistant's words and how
  /// long it has held.
  String _stateLine(BuildContext context, CardScope scope, EntityState? s) {
    if (s == null) return '';
    final word = s.domain == 'light' || s.domain == 'cover'
        ? scope.manager.stateWord(
            s.domain,
            s.state,
            deviceClass: s.attributes['device_class'] as String?,
          )
        : stateText(scope, s);
    final since = s.lastChanged;
    if (since == null) return word;
    return '$word · ${changedAgo(context, since)}';
  }

  Widget? _big(
    BuildContext context,
    CardScope scope,
    EntityState? s,
    String domain,
    Color color,
    double height,
  ) {
    final t = scope.theme;
    final id = widget.entityId;
    final off = s == null || s.unavailable;
    switch (domain) {
      case 'light':
        if (!lightHasBrightness(s)) break;
        final on = s?.state == 'on';
        final b = s?.attributes['brightness'];
        return _VerticalSlider(
          theme: t,
          color: color,
          height: height,
          value: on ? (b is num ? (b / 255).clamp(0, 1).toDouble() : 1) : 0,
          label: m.serviceName(
            'light',
            'turn_on',
            'Brightness',
            field: 'brightness_pct',
          ),
          enabled: !off,
          onDone: (v) {
            final pct = (v * 100).round();
            unawaited(
              m.runAction({
                'action': 'perform-action',
                'perform_action': pct == 0 ? 'light.turn_off' : 'light.turn_on',
                'target': {'entity_id': id},
                if (pct > 0) 'data': {'brightness_pct': pct},
              }),
            );
          },
          shown: (v) => on || v > 0
              ? '${(v * 100).round()}%'
              : m.stateWord('light', 'off'),
        );
      case 'cover':
        if (!coverHasPosition(s)) return null;
        final p = s?.attributes['current_position'];
        return _VerticalSlider(
          theme: t,
          color: color,
          height: height,
          value: p is num ? (p / 100).clamp(0, 1).toDouble() : 0,
          label: m.attributeName('cover', 'current_position', 'Position'),
          enabled: !off,
          onDone: (v) => unawaited(
            m.runAction({
              'action': 'perform-action',
              'perform_action': 'cover.set_cover_position',
              'target': {'entity_id': id},
              'data': {'position': (v * 100).round()},
            }),
          ),
          shown: (v) => '${(v * 100).round()}%',
        );
      case 'climate':
        return _Thermostat(manager: m, theme: t, state: s, color: color);
      case 'scene' || 'script' || 'button' || 'input_button':
        return null;
    }
    if (toggleDomains.contains(domain) || domain == 'light') {
      return _BigToggle(
        theme: t,
        color: color,
        height: height,
        on: entityIsActive(s),
        enabled: !off,
        onIcon: domain == 'lock'
            ? 'mdi:lock-open-variant'
            : s?.icon ?? domainIcon(s, fallbackDomain: domain),
        offIcon: domain == 'lock' ? 'mdi:lock' : 'mdi:power',
        onLabel: domain == 'lock'
            ? m.serviceName('lock', 'unlock', 'Unlock')
            : m.serviceName(_serviceDomain(domain), 'turn_on', 'Turn on'),
        offLabel: domain == 'lock'
            ? m.serviceName('lock', 'lock', 'Lock')
            : m.serviceName(_serviceDomain(domain), 'turn_off', 'Turn off'),
        onSet: (on) => unawaited(
          m.runAction({
            'action': 'perform-action',
            'perform_action': domain == 'lock'
                ? (on ? 'lock.unlock' : 'lock.lock')
                : 'homeassistant.${on ? 'turn_on' : 'turn_off'}',
            'target': {'entity_id': id},
          }),
        ),
      );
    }
    // Anything else shows its state large.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        stateText(scope, s),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 40,
          fontWeight: FontWeight.w400,
          color: t.text,
        ),
      ),
    );
  }

  /// The domain whose services name a toggle: its own when Home Assistant
  /// has them, else Home Assistant's generic ones.
  String _serviceDomain(String domain) =>
      const {'switch', 'fan', 'input_boolean', 'automation'}.contains(domain)
      ? domain
      : 'homeassistant';

  List<Widget> _controls(
    BuildContext context,
    CardScope scope,
    EntityState? s,
    String domain,
    Color color,
  ) {
    final t = scope.theme;
    final id = widget.entityId;
    final off = s == null || s.unavailable;
    Map<String, Object?> call(String service, [Map<String, Object?>? data]) => {
      'action': 'perform-action',
      'perform_action': service,
      'target': {'entity_id': id},
      'data': ?data,
    };
    switch (domain) {
      case 'light':
        final modes = lightColorModes(s);
        final temps = modes.contains('color_temp');
        final colors = modes.any(_colorModes.contains);
        final on = s?.state == 'on';
        final tab = !temps ? 'color' : (!colors ? 'temp' : _lightTab);
        return [
          Row(
            children: [
              _CtrlButton(
                theme: t,
                icon: 'mdi:power',
                label: m.serviceName(
                  'light',
                  on ? 'turn_off' : 'turn_on',
                  on ? 'Turn off' : 'Turn on',
                ),
                fill: on ? t.soft(color, t.dark ? .5 : .32) : null,
                onTap: off
                    ? null
                    : () => unawaited(
                        m.runAction(
                          call(on ? 'light.turn_off' : 'light.turn_on'),
                        ),
                      ),
              ),
              if (temps) ...[
                const SizedBox(width: 12),
                _CtrlButton(
                  theme: t,
                  icon: 'mdi:thermometer',
                  label: _tempLabel,
                  selected: tab == 'temp' && colors,
                  onTap: () => setState(() => _lightTab = 'temp'),
                ),
              ],
              if (colors) ...[
                const SizedBox(width: 12),
                _CtrlButton(
                  theme: t,
                  icon: 'mdi:palette',
                  label: _colorLabel,
                  selected: tab == 'color' && temps,
                  onTap: () => setState(() => _lightTab = 'color'),
                ),
              ],
            ],
          ),
          if (temps && tab == 'temp')
            _Swatches(
              theme: t,
              title: _tempLabel,
              swatches: [
                for (final k in colorTempSteps(s))
                  (
                    label: '$k K',
                    color: kelvinColor(k),
                    picked:
                        on &&
                        s?.attributes['color_mode'] == 'color_temp' &&
                        _near(s?.attributes['color_temp_kelvin'], k, s),
                    onTap: off
                        ? null
                        : () => unawaited(
                            m.runAction(
                              call('light.turn_on', {'color_temp_kelvin': k}),
                            ),
                          ),
                  ),
              ],
            ),
          if (colors && tab == 'color')
            _Swatches(
              theme: t,
              title: _colorLabel,
              swatches: [
                for (final hue in _hues)
                  (
                    label: '$_colorLabel $hue°',
                    color: HSVColor.fromAHSV(
                      1,
                      hue.toDouble(),
                      .7,
                      1,
                    ).toColor(),
                    picked: on && _hueNear(s, hue),
                    onTap: off
                        ? null
                        : () => unawaited(
                            m.runAction(
                              call('light.turn_on', {
                                'hs_color': [hue, 70],
                              }),
                            ),
                          ),
                  ),
              ],
            ),
        ];
      case 'cover':
        Widget button(String icon, String service, String fallback) =>
            _CtrlButton(
              theme: t,
              icon: icon,
              label: m.serviceName('cover', service, fallback),
              onTap: off
                  ? null
                  : () => unawaited(m.runAction(call('cover.$service'))),
            );
        return [
          Row(
            children: [
              button('mdi:arrow-up', 'open_cover', 'Open'),
              const SizedBox(width: 12),
              button('mdi:stop', 'stop_cover', 'Stop'),
              const SizedBox(width: 12),
              button('mdi:arrow-down', 'close_cover', 'Close'),
            ],
          ),
        ];
      case 'climate':
        final modes = s?.attributes['hvac_modes'];
        if (modes is! List || modes.isEmpty) return const [];
        return [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final mode in modes.whereType<String>())
                ChoiceChip(
                  label: Text(m.stateWord('climate', mode)),
                  selected: s?.state == mode,
                  onSelected: off
                      ? null
                      : (_) => unawaited(
                          m.runAction(
                            call('climate.set_hvac_mode', {'hvac_mode': mode}),
                          ),
                        ),
                ),
            ],
          ),
        ];
      case 'scene' || 'script' || 'button' || 'input_button':
        final (service, fallback) = switch (domain) {
          'button' || 'input_button' => ('press', 'Press'),
          _ => ('turn_on', 'Turn on'),
        };
        return [
          FilledButton.icon(
            onPressed: off && domain != 'scene' && domain != 'script'
                ? null
                : () => unawaited(m.runAction(call('$domain.$service'))),
            icon: const Icon(Icons.play_arrow),
            label: Text(m.serviceName(domain, service, fallback)),
          ),
        ];
    }
    return const [];
  }

  String get _tempLabel => m.serviceName(
    'light',
    'turn_on',
    'Color temperature',
    field: 'color_temp_kelvin',
  );

  String get _colorLabel =>
      m.serviceName('light', 'turn_on', 'Color', field: 'rgb_color');

  static const _colorModes = {'hs', 'rgb', 'rgbw', 'rgbww', 'xy'};
  static const _hues = [0, 30, 50, 120, 180, 220, 270, 320];

  /// Whether the light's color temperature is the step [k] stands for:
  /// the nearest of the steps.
  bool _near(Object? kelvin, int k, EntityState? s) {
    if (kelvin is! num) return false;
    final steps = colorTempSteps(s);
    var best = steps.first;
    for (final x in steps) {
      if ((x - kelvin).abs() < (best - kelvin).abs()) best = x;
    }
    return best == k;
  }

  bool _hueNear(EntityState? s, int hue) {
    if (!_colorModes.contains(s?.attributes['color_mode'])) return false;
    final hs = s?.attributes['hs_color'];
    if (hs is! List || hs.isEmpty || hs.first is! num) return false;
    final h = (hs.first as num).toDouble();
    var best = _hues.first;
    double gap(int x) {
      final d = (x - h).abs() % 360;
      return d > 180 ? 360 - d : d;
    }

    for (final x in _hues) {
      if (gap(x) < gap(best)) best = x;
    }
    return best == hue;
  }
}

/// Whether the dialog lays its tall control beside the rest: on a short
/// panel, such as an Echo Show in landscape, where stacked it would leave
/// the slider no height.
bool moreInfoSideBySide(Size size) =>
    screenClassOf(size) == ScreenClass.compact ||
    (size.width > size.height && size.height < 720);

/// The domains the dialog switches with one big toggle.
const toggleDomains = {
  'switch',
  'input_boolean',
  'fan',
  'automation',
  'siren',
  'humidifier',
  'lock',
};

/// The color modes a light supports, from Home Assistant's
/// `supported_color_modes`.
List<String> lightColorModes(EntityState? s) {
  final modes = s?.attributes['supported_color_modes'];
  return modes is List ? modes.whereType<String>().toList() : const [];
}

/// Whether a light dims: any color mode but on and off, or a brightness.
bool lightHasBrightness(EntityState? s) {
  final modes = lightColorModes(s);
  if (modes.isEmpty) return s?.attributes['brightness'] is num;
  return modes.any((m) => m != 'onoff');
}

/// Whether a cover takes a position: Home Assistant's SET_POSITION bit.
bool coverHasPosition(EntityState? s) {
  final f = s?.attributes['supported_features'];
  return f is num && (f.toInt() & 4) != 0;
}

/// Five color temperatures across what the light supports, in kelvin and
/// rounded to the hundred.
List<int> colorTempSteps(EntityState? s) {
  final lo = s?.attributes['min_color_temp_kelvin'];
  final hi = s?.attributes['max_color_temp_kelvin'];
  final min = lo is num ? lo.toDouble() : 2000.0;
  final max = hi is num ? hi.toDouble() : 6500.0;
  return [
    for (var i = 0; i < 5; i++)
      ((min + (max - min) * i / 4) / 100).round() * 100,
  ];
}

/// An approximate sRGB color of light at [kelvin], for the swatches.
Color kelvinColor(int kelvin) {
  final t = kelvin / 100;
  double r, g, b;
  if (t <= 66) {
    r = 255;
    g = 99.4708025861 * math.log(t) - 161.1195681661;
    b = t <= 19 ? 0 : 138.5177312231 * math.log(t - 10) - 305.0447927307;
  } else {
    r = 329.698727446 * math.pow(t - 60, -0.1332047592);
    g = 288.1221695283 * math.pow(t - 60, -0.0755148492);
    b = 255;
  }
  int c(double v) => v.clamp(0, 255).round();
  // Paler, as Home Assistant's own swatches are.
  return Color.lerp(Color.fromARGB(255, c(r), c(g), c(b)), Colors.white, .25)!;
}

/// How long ago [since] was, in the app's words: "just now",
/// "12 minutes ago".
String changedAgo(BuildContext context, DateTime since) {
  final l = l10n(context);
  final s = DateTime.now().difference(since).inSeconds;
  if (s < 10) return cameraText(context, 'just now');
  if (s < 60) return l.cameraSecondsAgo('$s');
  final min = s ~/ 60;
  if (min < 60) {
    return min == 1
        ? cameraText(context, '1 minute ago')
        : l.cameraMinutesAgo('$min');
  }
  final h = min ~/ 60;
  if (h < 24) {
    return h == 1 ? cameraText(context, '1 hour ago') : l.cameraHoursAgo('$h');
  }
  final d = h ~/ 24;
  return d == 1 ? cameraText(context, '1 day ago') : l.cameraDaysAgo('$d');
}

/// A tall slider: brightness or position. It follows the finger and
/// [onDone] runs once when the finger lifts.
class _VerticalSlider extends StatefulWidget {
  const _VerticalSlider({
    required this.theme,
    required this.color,
    required this.height,
    required this.value,
    required this.label,
    required this.enabled,
    required this.onDone,
    required this.shown,
  });

  final DashboardTheme theme;
  final Color color;
  final double height;
  final double value;
  final String label;
  final bool enabled;
  final ValueChanged<double> onDone;
  final String Function(double value) shown;

  @override
  State<_VerticalSlider> createState() => _VerticalSliderState();
}

class _VerticalSliderState extends State<_VerticalSlider> {
  double? _drag;

  /// Where the last pick went, shown until Home Assistant's state reaches
  /// it so the bar does not jump back while the light changes.
  double? _sent;

  @override
  void didUpdateWidget(_VerticalSlider old) {
    super.didUpdateWidget(old);
    if (_sent != null && (widget.value - _sent!).abs() < .02) _sent = null;
    if (old.value != widget.value && _drag == null) _sent = null;
  }

  void _done(double v) {
    setState(() {
      _drag = null;
      _sent = v;
    });
    widget.onDone(v);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final value = _drag ?? _sent ?? widget.value;
    final h = widget.height;
    double at(Offset p) => (1 - p.dy / h).clamp(0, 1).toDouble();
    const width = 120.0;
    final text = widget.shown(value);
    final number = text.endsWith('%')
        ? text.substring(0, text.length - 1)
        : text;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: number),
              if (text.endsWith('%'))
                TextSpan(
                  text: '%',
                  style: TextStyle(fontSize: 20, color: t.muted),
                ),
            ],
          ),
          style: TextStyle(fontSize: 40, height: 1, color: t.text),
        ),
        const SizedBox(height: 12),
        Semantics(
          slider: true,
          label: widget.label,
          value: text,
          increasedValue: widget.shown((value + .1).clamp(0, 1)),
          decreasedValue: widget.shown((value - .1).clamp(0, 1)),
          onIncrease: widget.enabled
              ? () => _done((value + .1).clamp(0, 1))
              : null,
          onDecrease: widget.enabled
              ? () => _done((value - .1).clamp(0, 1))
              : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: widget.enabled
                ? (d) => setState(() => _drag = at(d.localPosition))
                : null,
            onVerticalDragUpdate: widget.enabled
                ? (d) => setState(() => _drag = at(d.localPosition))
                : null,
            onVerticalDragEnd: widget.enabled
                ? (_) => _done(_drag ?? value)
                : null,
            onTapUp: widget.enabled ? (d) => _done(at(d.localPosition)) : null,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: SizedBox(
                width: width,
                height: h,
                child: Stack(
                  children: [
                    Positioned.fill(child: ColoredBox(color: t.box)),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: h * value,
                      child: ColoredBox(
                        color: t.soft(widget.color, t.dark ? .6 : .5),
                      ),
                    ),
                    Positioned(
                      left: 36,
                      right: 36,
                      bottom: (h * value - 12).clamp(8, h - 12),
                      height: 4,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: t.dark ? Colors.white : widget.color,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A tall two-part toggle: the upper half turns it on, the lower half off,
/// and the lit half shows which it is.
class _BigToggle extends StatelessWidget {
  const _BigToggle({
    required this.theme,
    required this.color,
    required this.height,
    required this.on,
    required this.enabled,
    required this.onIcon,
    required this.offIcon,
    required this.onLabel,
    required this.offLabel,
    required this.onSet,
  });

  final DashboardTheme theme;
  final Color color;
  final double height;
  final bool on;
  final bool enabled;
  final String onIcon;
  final String offIcon;
  final String onLabel;
  final String offLabel;
  final ValueChanged<bool> onSet;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    Widget half(bool forOn) {
      final lit = on == forOn;
      return Expanded(
        child: Semantics(
          button: true,
          selected: lit,
          label: forOn ? onLabel : offLabel,
          child: Material(
            color: lit
                ? (forOn ? t.soft(color, t.dark ? .6 : .5) : t.box)
                : Colors.transparent,
            child: InkWell(
              onTap: enabled ? () => onSet(forOn) : null,
              child: Center(
                child: MdiIcon(
                  name: forOn ? onIcon : offIcon,
                  size: 30,
                  color: lit ? t.text : t.muted,
                  fallback: Icons.power_settings_new,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(32),
      child: Container(
        width: 120,
        height: math.min(height, 260),
        color: t.box.withValues(alpha: .5),
        child: Column(children: [half(true), half(false)]),
      ),
    );
  }
}

/// A rounded square control: power, open, a light's control tabs.
class _CtrlButton extends StatelessWidget {
  const _CtrlButton({
    required this.theme,
    required this.icon,
    required this.label,
    required this.onTap,
    this.fill,
    this.selected = false,
  });

  final DashboardTheme theme;
  final String icon;
  final String label;
  final VoidCallback? onTap;
  final Color? fill;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    final radius = BorderRadius.circular(18);
    return Semantics(
      button: true,
      selected: selected || fill != null,
      label: label,
      child: Tooltip(
        message: label,
        child: Material(
          color: fill ?? t.box,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: selected
                ? BorderSide(color: t.primary, width: 2)
                : BorderSide.none,
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: SizedBox(
              width: 56,
              height: 56,
              child: Center(
                child: MdiIcon(
                  name: icon,
                  size: 26,
                  color: fill != null || selected ? t.text : t.muted,
                  fallback: Icons.circle_outlined,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

typedef _Swatch = ({
  String label,
  Color color,
  bool picked,
  VoidCallback? onTap,
});

class _Swatches extends StatelessWidget {
  const _Swatches({
    required this.theme,
    required this.title,
    required this.swatches,
  });

  final DashboardTheme theme;
  final String title;
  final List<_Swatch> swatches;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: t.text,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final s in swatches)
              Semantics(
                button: true,
                selected: s.picked,
                label: s.label,
                child: GestureDetector(
                  onTap: s.onTap,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: s.color,
                      border: Border.all(color: t.cardBorder),
                    ),
                    foregroundDecoration: s.picked
                        ? BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: t.primary, width: 2),
                          )
                        : null,
                    padding: const EdgeInsets.all(3),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// A climate entity's target temperature with steps down and up, and the
/// room's temperature under it. Taps gather for a moment and go to Home
/// Assistant as one call.
class _Thermostat extends StatefulWidget {
  const _Thermostat({
    required this.manager,
    required this.theme,
    required this.state,
    required this.color,
  });

  final NativeDashboardManager manager;
  final DashboardTheme theme;
  final EntityState? state;
  final Color color;

  @override
  State<_Thermostat> createState() => _ThermostatState();
}

class _ThermostatState extends State<_Thermostat> {
  double? _pending;
  Timer? _send;

  @override
  void dispose() {
    _send?.cancel();
    super.dispose();
  }

  double? _num(String key) {
    final v = widget.state?.attributes[key];
    return v is num ? v.toDouble() : null;
  }

  void _step(double by) {
    final target = _pending ?? _num('temperature');
    if (target == null) return;
    final next = (target + by).clamp(
      _num('min_temp') ?? -100,
      _num('max_temp') ?? 100,
    );
    setState(() => _pending = next.toDouble());
    _send?.cancel();
    _send = Timer(const Duration(milliseconds: 800), () {
      final id = widget.state?.entityId;
      final value = _pending;
      if (id == null || value == null) return;
      unawaited(
        widget.manager.runAction({
          'action': 'perform-action',
          'perform_action': 'climate.set_temperature',
          'target': {'entity_id': id},
          'data': {'temperature': value},
        }),
      );
    });
  }

  @override
  void didUpdateWidget(_Thermostat old) {
    super.didUpdateWidget(old);
    if (_send?.isActive != true && _pending == _num('temperature')) {
      _pending = null;
    }
  }

  String _shown(double v) {
    final step = _num('target_temp_step') ?? .5;
    final text = step < 1 ? v.toStringAsFixed(1) : v.round().toString();
    return '$text°';
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final m = widget.manager;
    final target = _pending ?? _num('temperature');
    final current = _num('current_temperature');
    final step = _num('target_temp_step') ?? .5;
    final off = widget.state == null || widget.state!.unavailable;
    final setName = m.serviceName(
      'climate',
      'set_temperature',
      'Target temperature',
      field: 'temperature',
    );
    Widget stepButton(IconData icon, double by) => Semantics(
      button: true,
      label: target == null ? setName : '$setName ${_shown(target + by)}',
      child: IconButton.filledTonal(
        iconSize: 28,
        onPressed: off || target == null ? null : () => _step(by),
        icon: Icon(icon),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(setName, style: TextStyle(fontSize: 13.5, color: t.muted)),
          const SizedBox(height: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              stepButton(Icons.remove, -step),
              const SizedBox(width: 20),
              Text(
                target == null ? '' : _shown(target),
                style: TextStyle(fontSize: 48, height: 1, color: t.text),
              ),
              const SizedBox(width: 20),
              stepButton(Icons.add, step),
            ],
          ),
          if (current != null) ...[
            const SizedBox(height: 10),
            Text(
              '${m.attributeName('climate', 'current_temperature', 'Current temperature')} ${_shown(current)}',
              style: TextStyle(fontSize: 13.5, color: t.muted),
            ),
          ],
        ],
      ),
    );
  }
}
