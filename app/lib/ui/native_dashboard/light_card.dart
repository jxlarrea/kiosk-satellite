import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../compass/compass_touch_claims.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'more_info.dart';
import 'settings_schema.dart';

/// The Light card: a room's lights on one card, as the light control card
/// people build from Mushroom cards. The light's icon and name over a wide
/// slider filled in the light's own color, an extra button (such as an
/// Adaptive Lighting switch or the presets of a WLED light) and a power
/// button beside the name, color
/// temperature and color buttons that turn the slider into a warm to cool
/// or a hue slider, and a row of scene chips under it. Without its slider
/// it is one row, as a tile.

/// What the slider of a Light card sets.
enum LightSliderMode { brightness, temperature, color }

/// The color a light shines in: its RGB color, else its color temperature,
/// else [fallback].
Color lightColor(EntityState? s, Color fallback) {
  final rgb = s?.attributes['rgb_color'];
  if (rgb is List && rgb.length == 3 && rgb.every((c) => c is num)) {
    return Color.fromARGB(
      255,
      (rgb[0] as num).round().clamp(0, 255),
      (rgb[1] as num).round().clamp(0, 255),
      (rgb[2] as num).round().clamp(0, 255),
    );
  }
  final k = s?.attributes['color_temp_kelvin'];
  if (k is num) return kelvinColor(k.round());
  return fallback;
}

bool _supportsTemperature(EntityState? s) =>
    lightColorModes(s).contains('color_temp');

bool _supportsColor(EntityState? s) => lightColorModes(
  s,
).any((m) => const {'hs', 'xy', 'rgb', 'rgbw', 'rgbww'}.contains(m));

/// The scene chips of a Light card: its `scenes`, plain ids or rows. A
/// scene or a script is a chip that runs it, and a select or an input
/// select one that opens the list of its options.
List<Map<String, Object?>> lightScenes(DashboardCard card) => [
  if (card.config['scenes'] case final List list)
    for (final row in list)
      if (row is String)
        {'entity': row}
      else if (row is Map && row['entity'] is String)
        row.cast<String, Object?>(),
];

/// Whether a row of a Light card's `scenes` is a select or an input select.
bool lightSceneIsSelect(Map<String, Object?> row) {
  final id = row['entity'];
  return id is String && _isSelectId(id);
}

bool _isSelectId(String id) =>
    id.startsWith('select.') || id.startsWith('input_select.');

/// Opens the list of the options of the select [s] beside the widget of
/// [context] and picks the one tapped.
Future<void> _pickFrom(
  BuildContext context,
  CardScope scope,
  EntityState s, {
  bool alignRight = false,
}) async {
  final picked = await showSkinMenu(
    context,
    scope,
    options: selectOptions(s),
    current: s.pickedOption,
    alignRight: alignRight,
  );
  if (picked != null) pickSelectOption(scope, s, picked);
}

final _lineSizeCache = <(String, TextStyle, TextScaler), Size>{};

/// How large [text] draws on one line in [style].
Size _lineSize(BuildContext context, String text, TextStyle style) {
  final merged = DefaultTextStyle.of(context).style.merge(style);
  final scaler = MediaQuery.textScalerOf(context);
  final key = (text, merged, scaler);
  final hit = _lineSizeCache[key];
  if (hit != null) return hit;
  final painter = TextPainter(
    text: TextSpan(text: text, style: merged),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();
  final size = painter.size;
  painter.dispose();
  if (_lineSizeCache.length >= 256) {
    _lineSizeCache.remove(_lineSizeCache.keys.first);
  }
  return _lineSizeCache[key] = size;
}

/// The share of the chips' row a select's chip may take, so a long option
/// leaves the next chip in sight.
const _selectChipShare = .58;

/// Whether a Light card has its slider, and with it the color temperature
/// and color buttons, which change what it sets.
bool lightShowsSlider(DashboardCard card) =>
    card.config['show_slider'] != false;

/// The height of a Light card: its header, its slider and its scene chips.
/// The header alone is one row, as tall as the tile beside it.
double lightCardHeight(DashboardCard card, DashboardMetrics m) {
  final slider = lightShowsSlider(card);
  final scenes = lightScenes(card).isNotEmpty;
  if (!slider && !scenes) return m.rowHeight;
  return 2 * m.inset -
      _headerAround(m) +
      _headerHeight(m) +
      (slider ? m.gap * 1.5 + m.rowHeight : 0) +
      (scenes ? _chipsGap(slider, m) + _chipHeight(m) : 0);
}

/// The room over the scene chips, less right under the header.
double _chipsGap(bool slider, DashboardMetrics m) =>
    m.gap * (slider ? 2.5 : 1.5);

double _headerHeight(DashboardMetrics m) => m.rowHeight * .85;

/// A header button's share of the header's height, and the room the
/// header leaves over and under one. The card keeps that much less room
/// over its header, so a button stands as far from the card's top as from
/// its side.
const _headerButton = .8;
double _headerAround(DashboardMetrics m) =>
    _headerHeight(m) * (1 - _headerButton) / 2;
double _chipHeight(DashboardMetrics m) => m.rowHeight * .68;

class LightCard extends StatefulWidget {
  const LightCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<LightCard> createState() => _LightCardState();
}

class _LightCardState extends State<LightCard> {
  LightSliderMode _mode = LightSliderMode.brightness;

  /// The scene chips start at their first: a scroll position kept from
  /// the card at another width would cut it off.
  final _chips = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _chips.dispose();
    super.dispose();
  }

  /// Where a drag on the slider is, 0 to 1, and where the last one ended,
  /// shown until the light's state reaches it.
  double? _drag;
  double? _sent;
  late final _ticks = StepTicks(
    () => widget.scope.feedback(TouchFeedback.tick),
  );

  String? get _id => widget.card.entity;

  void _setMode(LightSliderMode mode) => setState(() {
    _mode = _mode == mode ? LightSliderMode.brightness : mode;
    _drag = _sent = null;
  });

  /// What the slider shows of [s] now, 0 to 1.
  double _live(EntityState? s) {
    switch (_mode) {
      case LightSliderMode.brightness:
        if (s?.state != 'on') return 0;
        final b = s?.attributes['brightness'];
        return b is num ? (b / 255).clamp(0, 1).toDouble() : 1;
      case LightSliderMode.temperature:
        final (lo, hi) = _kelvinRange(s);
        final k = s?.attributes['color_temp_kelvin'];
        return k is num ? ((k - lo) / (hi - lo)).clamp(0, 1).toDouble() : .5;
      case LightSliderMode.color:
        final hs = s?.attributes['hs_color'];
        return hs is List && hs.isNotEmpty && hs.first is num
            ? ((hs.first as num) / 360).clamp(0, 1).toDouble()
            : 0;
    }
  }

  (double, double) _kelvinRange(EntityState? s) {
    final lo = s?.attributes['min_color_temp_kelvin'];
    final hi = s?.attributes['max_color_temp_kelvin'];
    final a = lo is num ? lo.toDouble() : 2000.0;
    final b = hi is num ? hi.toDouble() : 6500.0;
    return b > a ? (a, b) : (2000, 6500);
  }

  void _done(EntityState? s) {
    if (!_ticks.end()) widget.scope.feedback(TouchFeedback.tap);
    final v = _drag;
    final id = _id;
    setState(() {
      _sent = v;
      _drag = null;
    });
    if (v == null || id == null) return;
    final data = switch (_mode) {
      LightSliderMode.brightness => {'brightness_pct': (v * 100).round()},
      LightSliderMode.temperature => () {
        final (lo, hi) = _kelvinRange(s);
        return {'color_temp_kelvin': (lo + (hi - lo) * v).round()};
      }(),
      LightSliderMode.color => {
        'hs_color': [(v * 360).round() % 360, 100],
      },
    };
    final off =
        _mode == LightSliderMode.brightness && data['brightness_pct'] == 0;
    unawaited(
      widget.scope.run({
        'action': 'perform-action',
        'perform_action': off ? 'light.turn_off' : 'light.turn_on',
        'target': {'entity_id': id},
        if (!off) 'data': data,
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, card = widget.card;
    final id = _id;
    if (id == null) return CardShell(scope: scope, child: const SizedBox());
    return ValueListenableBuilder<EntityState?>(
      valueListenable: scope.manager.entities.watch(id),
      builder: (context, s, _) {
        final m = scope.metrics, t = scope.theme;
        final ctl = t.controls;
        final on = s?.state == 'on';
        final unavailable = s == null || s.unavailable;
        final shine = lightColor(s, t.domainColor(s));
        final live = _live(s);
        if (_sent != null && (live - _sent!).abs() < .02) _sent = null;
        final value = _drag ?? _sent ?? live;
        // A `name` of no text hides the name and names nothing, so the
        // buttons' labels say the entity's.
        final own = card.name;
        final name = own != null && own.isNotEmpty
            ? own
            : scope.nameOf(s) ?? id;
        final scenes = lightScenes(card);
        final hasSlider = lightShowsSlider(card);
        // The header alone stands in the middle of the card.
        final alone = !hasSlider && scenes.isEmpty;
        final temperature =
            card.config['show_color_temp_control'] != false &&
            _supportsTemperature(s);
        final color =
            card.config['show_color_control'] != false && _supportsColor(s);
        // A mode the light no longer offers falls back to brightness.
        if (_mode == LightSliderMode.temperature && !temperature ||
            _mode == LightSliderMode.color && !color) {
          _mode = LightSliderMode.brightness;
        }
        final header = _headerHeight(m);
        final slider = m.rowHeight;

        Widget roundButton({
          required String icon,
          required bool lit,
          required Color accent,
          required String label,
          required VoidCallback? onTap,
          bool circle = true,
          double? size,
          // A button that opens a list is never lit: its icon's color,
          // and the option picked for a screen reader.
          Color? listIcon,
          String? option,
        }) {
          // The header's power and extra buttons a little smaller than
          // the header, their icons the size of the slider's buttons'.
          final d = size ?? (circle ? header * _headerButton : header);
          final box = Size.square(d);
          return Semantics(
            button: true,
            toggled: listIcon == null ? lit : null,
            label: label,
            value: option,
            child: SizedBox.square(
              dimension: d,
              child: LiftedControl(
                theme: t,
                corners: ctl.corners(box),
                child: Material(
                  // On Wood a lit button is an inlay in the light's color:
                  // a pale light's own color does not read on pale wood.
                  color: lit
                      ? t.wood
                            ? ctl.onFill(accent)
                            : accent.withValues(alpha: t.dark ? .28 : .22)
                      : t.box,
                  shape: circle && !t.linen
                      ? CircleBorder(
                          side: ctl.rim == null
                              ? BorderSide.none
                              : BorderSide(
                                  color: ctl.rim!,
                                  width: ctl.rimWidth,
                                ),
                        )
                      : ctl.shape(box),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onTap,
                    child: Center(
                      child: MdiIcon(
                        name: icon,
                        size: header * .46,
                        color: lit
                            ? t.wood
                                  ? ctl.onIcon(accent)
                                  : accent
                            : listIcon ?? ctl.mutedIcon,
                        fallback: Icons.circle_outlined,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        final extra = textOf(card.config['toggle_entity']);
        final select = extra != null && _isSelectId(extra) ? extra : null;
        // No name with Show name off or a `name` of no text. The buttons
        // keep their place, and their labels still say the name.
        final title = Text(
          showsOwnName(card.config) ? name : '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: scope.titleText,
        );
        return Opacity(
          opacity: unavailable ? .5 : 1,
          child: CardShell(
            scope: scope,
            on: on,
            unavailable: unavailable,
            child: Padding(
              padding: alone
                  ? EdgeInsets.symmetric(horizontal: m.inset)
                  : EdgeInsets.fromLTRB(
                      m.inset,
                      m.inset - _headerAround(m),
                      m.inset,
                      m.inset,
                    ),
              child: Column(
                mainAxisAlignment: alone
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: header,
                    child: Row(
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
                              onLongPress: runCardAction(
                                scope,
                                holdAction(card, id),
                                id,
                              ),
                              child: Row(
                                children: [
                                  // The controls keep the card's inset.
                                  // The plain icon stands where words
                                  // do, a little further in.
                                  SizedBox(width: m.pad - m.inset),
                                  FlashSlot(
                                    spec: card.ruled?.iconFlash,
                                    preview: scope.preview,
                                    child: MdiIcon(
                                      name:
                                          card.icon ??
                                          s?.icon ??
                                          domainIcon(
                                            s,
                                            fallbackDomain: 'light',
                                          ),
                                      size: header * .5,
                                      color: t.text,
                                      fallback: Icons.lightbulb_outline,
                                    ),
                                  ),
                                  SizedBox(width: m.inset),
                                  Expanded(
                                    child: select == null
                                        ? title
                                        : _TitleWithOption(
                                            select: select,
                                            title: title,
                                            named: showsOwnName(card.config),
                                            height: header,
                                            scope: scope,
                                          ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (extra != null) ...[
                          SizedBox(width: m.gap),
                          ValueListenableBuilder<EntityState?>(
                            valueListenable: scope.manager.entities.watch(
                              extra,
                            ),
                            builder: (context, x, _) {
                              final own = textOf(card.config['toggle_icon']);
                              if (select != null) {
                                final option = x?.pickedOption;
                                final down =
                                    x == null ||
                                    x.unavailable ||
                                    selectOptions(x).isEmpty;
                                return Opacity(
                                  opacity: down ? .5 : 1,
                                  child: roundButton(
                                    icon:
                                        own ??
                                        x?.icon ??
                                        'mdi:format-list-bulleted',
                                    lit: false,
                                    accent: t.text,
                                    listIcon:
                                        t.namedColor(
                                          card.config['toggle_color'],
                                        ) ??
                                        (option == null
                                            ? ctl.mutedIcon
                                            : t.text),
                                    label: scope.nameOf(x) ?? select,
                                    option: option,
                                    onTap: down
                                        ? null
                                        : () => unawaited(
                                            _pickFrom(
                                              context,
                                              scope,
                                              x,
                                              alignRight: true,
                                            ),
                                          ),
                                  ),
                                );
                              }
                              return roundButton(
                                icon: own ?? x?.icon ?? domainIcon(x),
                                lit: entityIsActive(x),
                                accent:
                                    settingColor(card.config['toggle_color']) ??
                                    const Color(0xFFFFC107),
                                label: scope.nameOf(x) ?? extra,
                                onTap: x == null || x.unavailable
                                    ? null
                                    : scope.tapped(
                                        () => unawaited(
                                          scope.run(const {
                                            'action': 'toggle',
                                          }, entity: extra),
                                        ),
                                      ),
                              );
                            },
                          ),
                        ],
                        if (card.config['show_power'] != false) ...[
                          SizedBox(width: m.gap),
                          roundButton(
                            icon: 'mdi:power',
                            lit: on,
                            accent: shine,
                            label: name,
                            onTap: unavailable
                                ? null
                                : scope.tapped(
                                    () => unawaited(
                                      scope.run(const {
                                        'action': 'toggle',
                                      }, entity: id),
                                    ),
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (hasSlider) ...[
                    SizedBox(height: m.gap * 1.5),
                    SizedBox(
                      height: slider,
                      child: Row(
                        children: [
                          Expanded(
                            child: _LightSlider(
                              mode: _mode,
                              value: value,
                              lit: on || _drag != null,
                              shine: shine,
                              kelvin: _kelvinRange(s),
                              scope: scope,
                              enabled:
                                  !unavailable &&
                                  (_mode != LightSliderMode.brightness ||
                                      lightHasBrightness(s)),
                              label: name,
                              onChanged: (v) {
                                if (_mode == LightSliderMode.brightness) {
                                  _ticks.move(v);
                                }
                                setState(() => _drag = v);
                              },
                              onDone: () => _done(s),
                            ),
                          ),
                          if (temperature) ...[
                            SizedBox(width: m.gap * 1.5),
                            roundButton(
                              icon: 'mdi:thermometer',
                              lit: _mode == LightSliderMode.temperature,
                              accent: t.primary,
                              label: scope.manager.serviceName(
                                'light',
                                'turn_on',
                                'Color temperature',
                                field: 'color_temp_kelvin',
                              ),
                              circle: false,
                              size: slider,
                              onTap: scope.tapped(
                                () => _setMode(LightSliderMode.temperature),
                              ),
                            ),
                          ],
                          if (color) ...[
                            SizedBox(width: m.gap * 1.5),
                            roundButton(
                              icon: 'mdi:palette',
                              lit: _mode == LightSliderMode.color,
                              accent: t.primary,
                              label: scope.manager.serviceName(
                                'light',
                                'turn_on',
                                'Color',
                                field: 'rgb_color',
                              ),
                              circle: false,
                              size: slider,
                              onTap: scope.tapped(
                                () => _setMode(LightSliderMode.color),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (scenes.isNotEmpty) ...[
                    SizedBox(height: _chipsGap(hasSlider, m)),
                    SizedBox(
                      height: _chipHeight(m),
                      child: LayoutBuilder(
                        builder: (context, box) => ListView(
                          controller: _chips,
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (final (i, row) in scenes.indexed) ...[
                              if (i > 0) SizedBox(width: m.gap),
                              if (lightSceneIsSelect(row))
                                _SelectChip(
                                  row: row,
                                  scope: scope,
                                  maxWidth: box.maxWidth * _selectChipShare,
                                )
                              else
                                _SceneChip(row: row, scope: scope),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The name of a Light card over the option picked in the select on its
/// extra button. The header keeps its height, so at a Text scale where two
/// lines do not fit the name stands alone.
class _TitleWithOption extends StatelessWidget {
  const _TitleWithOption({
    required this.select,
    required this.title,
    required this.named,
    required this.height,
    required this.scope,
  });

  final String select;
  final Text title;

  /// Whether [title] says a name. The option has the line without one.
  final bool named;
  final double height;
  final CardScope scope;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<EntityState?>(
    valueListenable: scope.manager.entities.watch(select),
    builder: (context, s, _) {
      final option = s?.pickedOption;
      if (option == null) return title;
      final style = scope.secondaryText;
      final line = Text(
        option,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
      if (!named) return line;
      final both =
          _lineSize(context, title.data!, scope.titleText).height +
          _lineSize(context, option, style).height;
      if (both > height) return title;
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [title, line],
      );
    },
  );
}

/// The wide slider of a Light card: the brightness filled in the light's
/// color, or the warm to cool or hue range with a knob at the value.
class _LightSlider extends StatelessWidget {
  const _LightSlider({
    required this.mode,
    required this.value,
    required this.lit,
    required this.shine,
    required this.kelvin,
    required this.scope,
    required this.enabled,
    required this.label,
    required this.onChanged,
    required this.onDone,
  });

  final LightSliderMode mode;
  final double value;
  final bool lit;
  final Color shine;
  final (double, double) kelvin;
  final CardScope scope;
  final bool enabled;
  final String label;
  final ValueChanged<double> onChanged;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, ctl = t.controls;
    // A drag on the slider moves it, never a Compass swipe.
    return CompassClaimTouches(
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth, h = box.maxHeight;
          final radius = BorderRadius.circular(
            math.min(h * .3, ctl.maxRadius > 12 ? 16 : ctl.maxRadius + 4),
          );
          double at(double dx) => (dx / w).clamp(0, 1).toDouble();
          final Gradient? range = switch (mode) {
            LightSliderMode.temperature => LinearGradient(
              colors: [
                for (var i = 0; i <= 4; i++)
                  kelvinColor(
                    (kelvin.$1 + (kelvin.$2 - kelvin.$1) * i / 4).round(),
                  ),
              ],
            ),
            LightSliderMode.color => LinearGradient(
              colors: [
                for (var i = 0; i <= 6; i++)
                  HSVColor.fromAHSV(1, (i * 60) % 360, .75, 1).toColor(),
              ],
            ),
            LightSliderMode.brightness => null,
          };
          final pct = (value * 100).round();
          return Semantics(
            slider: true,
            label: label,
            value: mode == LightSliderMode.brightness ? '$pct%' : '',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: enabled
                  ? (d) => onChanged(at(d.localPosition.dx))
                  : null,
              onHorizontalDragUpdate: enabled
                  ? (d) => onChanged(at(d.localPosition.dx))
                  : null,
              onHorizontalDragEnd: enabled ? (_) => onDone() : null,
              onTapUp: enabled
                  ? (d) {
                      onChanged(at(d.localPosition.dx));
                      onDone();
                    }
                  : null,
              child: LiftedControl(
                theme: t,
                corners: radius,
                child: ClipRRect(
                  borderRadius: radius,
                  child: CustomPaint(
                    painter: _SliderPainter(
                      value: value,
                      track: t.box,
                      fill: range != null || !lit
                          ? null
                          : t.linen
                          ? ctl.sliderFill(shine)
                          : shine,
                      range: range,
                      knob: t.linen
                          ? ctl.knob(shine)
                          : t.dark || t.glass
                          ? Colors.white
                          : t.text,
                      rim: ctl.rim,
                      rimWidth: ctl.rimWidth,
                      radius: radius,
                    ),
                    child: SizedBox(
                      width: w,
                      height: h,
                      child: range == null && lit
                          ? _SliderLabel(
                              text: '$pct%',
                              fill: value * w,
                              width: w,
                              shine: shine,
                              scope: scope,
                            )
                          : null,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The percentage on a Light card's slider, always on one line. It stands
/// on the fill, or past the fill's edge while the fill is too short to hold
/// it. A slider too narrow for either has it across the edge, each part in
/// the color that reads on what is under it. One narrower than the words
/// has none.
class _SliderLabel extends StatelessWidget {
  const _SliderLabel({
    required this.text,
    required this.fill,
    required this.width,
    required this.shine,
    required this.scope,
  });

  final String text;

  /// How far the fill reaches, and the slider's width.
  final double fill;
  final double width;
  final Color shine;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    final style = TextStyle(
      fontSize: scope.metrics.name,
      fontWeight: FontWeight.w600,
    );
    final words = _lineSize(context, text, style).width;
    if (words > width) return const SizedBox.shrink();
    final past = fill < 60 && fill + 10 + words + 4 <= width;
    final left = past ? fill + 10 : math.min(16.0, (width - words) / 2);
    final onTrack = t.text;
    final onFill = t.linen
        ? t.text
        : shine.computeLuminance() > .45
        ? Colors.black.withValues(alpha: .62)
        : Colors.white;
    Widget label(Color color, {List<Shadow>? shadows}) => Text(
      text,
      maxLines: 1,
      softWrap: false,
      style: style.copyWith(color: color, shadows: shadows),
    );
    final splitX = fill - left;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: EdgeInsets.only(left: left),
        child: splitX <= 0
            ? label(onTrack)
            : splitX >= words || onFill == onTrack
            ? label(onFill)
            : Text(
                text,
                maxLines: 1,
                softWrap: false,
                style: style.copyWith(
                  shadows: const [],
                  foreground: Paint()
                    ..shader = ui.Gradient.linear(
                      Offset(splitX - .25, 0),
                      Offset(splitX + .25, 0),
                      [onFill, onTrack],
                    ),
                ),
              ),
      ),
    );
  }
}

class _SliderPainter extends CustomPainter {
  const _SliderPainter({
    required this.value,
    required this.track,
    required this.fill,
    required this.range,
    required this.knob,
    required this.rim,
    required this.rimWidth,
    required this.radius,
  });

  final double value;
  final Color track;
  final Color? fill;
  final Gradient? range;
  final Color knob;
  final Color? rim;
  final double rimWidth;
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final shape = radius.toRRect(box);
    if (range != null) {
      canvas.drawRRect(shape, Paint()..shader = range!.createShader(box));
      // A knob at the value: a bar with a soft shadow.
      final x = (size.width * value).clamp(6, size.width - 6).toDouble();
      final bar = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(x, size.height / 2),
          width: 6,
          height: size.height * .62,
        ),
        const Radius.circular(3),
      );
      canvas.drawRRect(
        bar.shift(const Offset(0, 1)),
        Paint()
          ..color = Colors.black.withValues(alpha: .3)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      );
      canvas.drawRRect(bar, Paint()..color = Colors.white);
    } else {
      canvas.drawRRect(shape, Paint()..color = track);
      if (fill != null && value > 0) {
        canvas.save();
        canvas.clipRRect(shape);
        canvas.drawRect(
          Rect.fromLTWH(0, 0, size.width * value, size.height),
          Paint()..color = fill!,
        );
        canvas.restore();
      }
    }
    if (rim != null) {
      canvas.drawRRect(
        shape.deflate(rimWidth / 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = rimWidth
          ..color = rim!,
      );
    }
  }

  @override
  bool shouldRepaint(_SliderPainter old) =>
      old.value != value ||
      old.fill != fill ||
      old.range != range ||
      old.track != track;
}

/// A scene chip: the scene's (or script's) icon in its color and its name.
/// A tap runs it.
class _SceneChip extends StatelessWidget {
  const _SceneChip({required this.row, required this.scope});

  final Map<String, Object?> row;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, m = scope.metrics;
    final id = row['entity'] as String;
    final h = _chipHeight(m);
    return ValueListenableBuilder<EntityState?>(
      valueListenable: scope.manager.entities.watch(id),
      builder: (context, s, _) {
        // The skin's own color of that name, as on a tile: Linen's are
        // quiet.
        final color = t.namedColor(row['color']) ?? t.text;
        final chip = Material(
          color: Colors.transparent,
          shape: StadiumBorder(
            side: BorderSide(
              color: t.sketch ? t.cardBorder : t.muted.withValues(alpha: .35),
              width: t.sketch ? 1.4 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: s == null || s.unavailable
                ? null
                : scope.tapped(
                    () => unawaited(
                      scope.run(const {'action': 'toggle'}, entity: id),
                    ),
                  ),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: h * .36),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MdiIcon(
                    name: textOf(row['icon']) ?? s?.icon ?? 'mdi:palette',
                    size: h * .5,
                    color: color,
                    fallback: Icons.palette_outlined,
                  ),
                  SizedBox(width: h * .18),
                  Text(
                    textOf(row['name']) ?? scope.nameOf(s) ?? id,
                    maxLines: 1,
                    style: scope.captionText,
                  ),
                ],
              ),
            ),
          ),
        );
        return SizedBox(height: h, child: chip);
      },
    );
  }
}

/// A select's chip among the scene chips: its icon in its color, the
/// option picked and a drop arrow. A tap opens the list of its options, as
/// a tile's Select options feature does. With none picked, as a WLED
/// light's preset is while the light is not on a saved preset, it shows
/// the select's name and still opens.
class _SelectChip extends StatelessWidget {
  const _SelectChip({
    required this.row,
    required this.scope,
    required this.maxWidth,
  });

  final Map<String, Object?> row;
  final CardScope scope;

  /// The widest the chip gets. A longer option is cut short.
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, m = scope.metrics;
    final id = row['entity'] as String;
    final h = _chipHeight(m);
    return ValueListenableBuilder<EntityState?>(
      valueListenable: scope.manager.entities.watch(id),
      builder: (context, s, _) {
        final options = selectOptions(s);
        final option = s?.pickedOption;
        final name = textOf(row['name']) ?? scope.nameOf(s) ?? id;
        final down = s == null || s.unavailable || options.isEmpty;
        final color = t.namedColor(row['color']) ?? t.text;
        final chip = Material(
          color: Colors.transparent,
          shape: StadiumBorder(
            side: BorderSide(
              color: t.sketch ? t.cardBorder : t.muted.withValues(alpha: .35),
              width: t.sketch ? 1.4 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: down ? null : () => unawaited(_pickFrom(context, scope, s)),
            child: Padding(
              // Less room after the arrow, which has its own around it.
              padding: EdgeInsets.only(left: h * .36, right: h * .14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MdiIcon(
                    name:
                        textOf(row['icon']) ??
                        s?.icon ??
                        'mdi:format-list-bulleted',
                    size: h * .5,
                    color: color,
                    fallback: Icons.format_list_bulleted,
                  ),
                  SizedBox(width: h * .18),
                  Flexible(
                    child: Text(
                      option ?? name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: option == null
                          ? scope.captionText.copyWith(color: t.muted)
                          : scope.captionText,
                    ),
                  ),
                  Icon(Icons.arrow_drop_down, size: h * .6, color: t.muted),
                ],
              ),
            ),
          ),
        );
        return Opacity(
          opacity: down ? .5 : 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: SizedBox(
              height: h,
              child: Semantics(
                button: true,
                enabled: !down,
                label: name,
                value: option,
                child: chip,
              ),
            ),
          ),
        );
      },
    );
  }
}
