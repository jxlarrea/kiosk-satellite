import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'dial_cards.dart';
import 'more_info.dart';
import 'scrolling_cards.dart';
import 'vacuum_rooms.dart';

/// Home Assistant's vacuum features, by their `supported_features` bits.
const _pause = 4, _stop = 8, _returnHome = 16, _fanSpeed = 32;
const _locate = 512, _cleanSpot = 1024, _start = 8192, _cleanArea = 16384;

/// The commands a vacuum takes from a card, as Home Assistant's
/// vacuum-commands tile feature names them and in the order it draws them.
/// `clean_area` is the kiosk's own: it opens the vacuum's rooms to pick
/// which to clean, as the button in Home Assistant's more info does.
const vacuumCommandNames = [
  'start_pause',
  'stop',
  'clean_spot',
  'clean_area',
  'locate',
  'return_home',
];

/// The most entities a Vacuum card shows of its `entities`.
const vacuumEntitiesMost = 4;

/// The layouts of a Vacuum card: `horizontal`, the icon beside the name as
/// mushroom-vacuum-card, `vertical`, the icon over the name, `compact`,
/// one row with the buttons beside the name, and `large`, the battery and
/// the fan speed over a large icon as vacuum-card.
const vacuumLayouts = ['horizontal', 'vertical', 'compact', 'large'];

/// A Vacuum card's layout, by its `layout`: horizontal unless set.
String vacuumLayoutOf(Map<String, Object?> config) =>
    vacuumLayouts.contains(config['layout'])
    ? config['layout'] as String
    : 'horizontal';

/// One of a vacuum's commands as a button: the service it calls, its icon,
/// its name in English until Home Assistant's words are in, and whether it
/// has anything to do now. `clean_area` calls its service once the rooms
/// are picked.
typedef VacuumCommand = ({
  String name,
  String service,
  String icon,
  String fallback,
  bool enabled,
});

/// The commands to show for the vacuum [s], of those [wanted] names (all
/// of them when it is no list), kept to what the vacuum supports. Start
/// turns into Pause while the vacuum cleans. Stop has nothing to do on a
/// vacuum that is docked or idle, and Return to dock on one that is docked
/// or on its way.
List<VacuumCommand> vacuumCommands(EntityState? s, [Object? wanted]) {
  final features = s?.supportedFeatures;
  bool has(int bit) => features == null || features & bit != 0;
  bool asked(String name) => wanted is! List || wanted.contains(name);
  final state = s?.state;
  final up = s != null && !s.unavailable;
  final cleaning = state == 'cleaning' || state == 'on';
  return [
    if (asked('start_pause') && (has(_start) || has(_pause)))
      cleaning && has(_pause)
          ? (
              name: 'start_pause',
              service: 'pause',
              icon: 'mdi:pause',
              fallback: 'Pause',
              enabled: up,
            )
          : (
              name: 'start_pause',
              service: 'start',
              icon: 'mdi:play',
              fallback: 'Start',
              enabled: up,
            ),
    if (asked('stop') && has(_stop))
      (
        name: 'stop',
        service: 'stop',
        icon: 'mdi:stop',
        fallback: 'Stop',
        enabled: up && state != 'docked' && state != 'idle',
      ),
    if (asked('clean_spot') && has(_cleanSpot))
      (
        name: 'clean_spot',
        service: 'clean_spot',
        icon: 'mdi:target-variant',
        fallback: 'Clean spot',
        enabled: up,
      ),
    if (asked('clean_area') && has(_cleanArea))
      (
        name: 'clean_area',
        service: 'clean_area',
        icon: 'mdi:texture-box',
        fallback: 'Clean rooms',
        enabled: up,
      ),
    if (asked('locate') && has(_locate))
      (
        name: 'locate',
        service: 'locate',
        icon: 'mdi:map-marker',
        fallback: 'Locate',
        enabled: up,
      ),
    if (asked('return_home') && has(_returnHome))
      (
        name: 'return_home',
        service: 'return_to_base',
        icon: 'mdi:home-map-marker',
        fallback: 'Return to dock',
        enabled: up && state != 'docked' && state != 'returning',
      ),
  ];
}

/// The fan speeds the vacuum [s] takes, none for one that takes no speed.
List<String> vacuumFanSpeeds(EntityState? s) {
  final features = s?.supportedFeatures;
  if (features != null && features & _fanSpeed == 0) return const [];
  return [
    if (s?.attributes['fan_speed_list'] case final List list)
      for (final speed in list) '$speed',
  ];
}

/// The charge of a vacuum in percent: its battery sensor's reading when a
/// card names one in [sensor], else the vacuum's own `battery_level`,
/// which older integrations still report. Null when neither says.
double? vacuumBattery(EntityState? s, EntityState? sensor) {
  if (sensor != null && !sensor.unavailable) {
    final level = double.tryParse(sensor.state);
    if (level != null) return level.clamp(0, 100).toDouble();
  }
  final own = s?.attributes['battery_level'];
  return own is num ? own.clamp(0, 100).toDouble() : null;
}

/// Whether the vacuum charges, by the entities a card shows beside it:
/// one of them is a charging sensor (`battery_charging`) that is on.
bool vacuumCharging(Iterable<EntityState?> shown) => shown.any(
  (s) =>
      s != null &&
      s.attributes['device_class'] == 'battery_charging' &&
      s.state == 'on',
);

/// The icon of a battery that charges at [level], as Home Assistant picks
/// it: a tenth of the charge a step.
String batteryChargingIcon(double level) {
  final step = ((level / 10).round() * 10).clamp(0, 100);
  return step == 0
      ? 'mdi:battery-charging-outline'
      : 'mdi:battery-charging-$step';
}

/// The entities a Vacuum card shows under its name, from its `entities`:
/// its cleaning progress, the room it is in or whether it charges. None
/// on a compact card, which has no room for them.
List<Map<String, Object?>> vacuumEntities(DashboardCard card) =>
    vacuumLayoutOf(card.config) == 'compact'
    ? const []
    : card.entityRows.take(vacuumEntitiesMost).toList();

/// The height of a Vacuum card's entities: a reading over its name.
double _entitiesHeight(DashboardMetrics m) => (m.name + m.state) * 1.5;

/// Calls the vacuum service [service] on [entity], with [data].
void callVacuum(
  CardScope scope,
  String entity,
  String service, [
  Map<String, Object?>? data,
]) => unawaited(
  scope.run({
    'action': 'perform-action',
    'perform_action': 'vacuum.$service',
    'target': {'entity_id': entity},
    'data': ?data,
  }),
);

/// Whether a Vacuum card shows a row of buttons: unless its `commands`
/// lists none.
bool _showsCommands(Map<String, Object?> config) =>
    switch (config['commands']) {
      final List list => list.isNotEmpty,
      _ => true,
    };

/// The size of the icon of a large Vacuum card.
double _largeDisc(DashboardMetrics m) => m.disc * 2.4;

/// The height of the line over a large Vacuum card's icon, with the fan
/// speed and the battery.
double _largeHeader(DashboardMetrics m) => math.max(22, m.state * 1.8);

/// The height of the name under the icon of a vertical or large Vacuum
/// card, with the line under it when it shows one, at the app font's line
/// height.
double _wordsHeight(DashboardMetrics m, bool info) =>
    (m.name + (info ? m.state : 0)) * 1.5;

/// The least width of a compact Vacuum card's button, and of the room
/// its name keeps beside them.
const _leastButton = 28.0;
const _leastName = 48.0;

/// The height of a Vacuum card sized to its content: its icon, name and
/// state, its entities when it lists any, a row of buttons unless it shows
/// none and a row for the fan speed when it shows it. A compact one is one
/// row of the grid, and a large one stands its large icon under the
/// battery and the fan speed.
double vacuumHeight(DashboardCard card, DashboardMetrics m) {
  final config = card.config;
  final layout = vacuumLayoutOf(config);
  final info = config['secondary_info'] != 'none';
  final commands = _showsCommands(config);
  if (layout == 'compact') return m.rowHeight;
  final entities = vacuumEntities(card).isNotEmpty;
  if (layout == 'large') {
    return 2 * m.inset +
        _largeHeader(m) +
        _largeDisc(m) +
        m.gap +
        _wordsHeight(m, info) +
        (entities ? m.gap + _entitiesHeight(m) : 0) +
        (commands ? m.gap + m.featureHeight : 0);
  }
  // What stands under the name, each with a gap before the next.
  final parts = [
    if (entities) _entitiesHeight(m),
    if (commands) m.featureHeight,
    if (config['show_fan_speed'] == true) m.featureHeight,
  ];
  final under = parts.fold(0.0, (a, b) => a + b);
  if (layout == 'vertical') {
    final head = m.disc + m.gap + _wordsHeight(m, info);
    return 2 * m.inset + head + under + parts.length * m.gap;
  }
  return m.rowHeight +
      under +
      (parts.length > 1 ? (parts.length - 1) * m.gap : 0) +
      (parts.isNotEmpty ? m.inset : 0);
}

/// A Vacuum card: the vacuum's icon in a disc tinted while it works, its
/// name and its state or when it last changed (or nothing), its battery,
/// and its controls: a button for each command the vacuum supports, each
/// off while it has nothing to do, and its fan speed. `layout` picks one
/// of [vacuumLayouts]. Its `entities` show under the name, each a reading
/// over its name, as vacuum-card's stats. With `icon_animation` the icon
/// sways while the vacuum cleans and fades in and out on its way back.
class VacuumCard extends StatelessWidget {
  const VacuumCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final store = scope.manager.entities;
    final id = card.entity;
    final sensor = switch (textOf(card.config['battery_entity'])) {
      final String e when e.isNotEmpty => e,
      _ => null,
    };
    // The card follows its vacuum, its battery and the entities it shows.
    return ListenableBuilder(
      listenable: Listenable.merge([
        if (id != null) store.watch(id),
        if (sensor != null) store.watch(sensor),
        for (final row in vacuumEntities(card))
          store.watch(row['entity'] as String),
      ]),
      builder: (context, _) => _build(
        context,
        id == null ? null : store[id],
        sensor == null ? null : store[sensor],
      ),
    );
  }

  Widget _build(BuildContext context, EntityState? s, EntityState? sensor) {
    final m = scope.metrics, t = scope.theme;
    final config = card.config;
    final id = card.entity;
    final layout = vacuumLayoutOf(config);
    final color = t.namedColor(config['color']) ?? t.domainColor(s);
    final active = entityIsActive(s);
    final down = s == null || s.unavailable;
    final commands = _showsCommands(config)
        ? vacuumCommands(s, config['commands'])
        : const <VacuumCommand>[];
    final speeds = config['show_fan_speed'] == true && layout != 'compact'
        ? vacuumFanSpeeds(s)
        : const <String>[];
    final battery = vacuumBattery(s, sensor);
    final rows = vacuumEntities(card);
    final shown = [
      for (final row in rows) scope.manager.entities[row['entity'] as String],
    ];
    // The battery follows the state, but on a large card, which has a
    // line of its own for it.
    final inWords = layout != 'large';
    final batteryWord =
        inWords && battery != null && config['secondary_info'] != 'none'
        ? '${battery.round()}%'
        : null;
    final centered = layout == 'vertical' || layout == 'large';

    Widget disc(double size) => _Sway(
      // A still picture for the remote admin's editor.
      mode: config['icon_animation'] == true && !scope.preview && !down
          ? switch (s.state) {
              'cleaning' || 'on' => _SwayMode.cleaning,
              'returning' => _SwayMode.returning,
              _ => _SwayMode.still,
            }
          : _SwayMode.still,
      child: CardDisc(
        scope: scope,
        icon: card.icon ?? s?.icon ?? domainIcon(s, fallbackDomain: 'vacuum'),
        color: color,
        // A color rule's color shows whatever the state.
        active: active || card.holdsColor,
        size: size,
        flash: card.ruled?.iconFlash,
      ),
    );
    final name = Text(
      card.name ?? scope.nameOf(s) ?? id ?? '',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: centered ? TextAlign.center : TextAlign.start,
      style: scope.titleText,
    );
    final Widget? info = switch (config['secondary_info']) {
      'none' => null,
      'last-changed' => ChangedAgoBuilder(
        since: s?.lastChanged,
        preview: scope.preview,
        builder: (context, ago) => Text(
          [if (ago.isNotEmpty) ago, ?batteryWord].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: scope.secondaryText,
        ),
      ),
      _ => Text(
        [
          stateText(scope, s),
          ?batteryWord,
        ].where((w) => w.isNotEmpty).join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: centered ? TextAlign.center : TextAlign.start,
        style: scope.secondaryText,
      ),
    };
    final charge = battery == null || inWords
        ? null
        : _Battery(
            scope: scope,
            level: battery,
            charging: vacuumCharging(shown),
          );
    final entities = rows.isEmpty
        ? null
        : IgnorePointer(
            child: SizedBox(
              height: _entitiesHeight(m),
              child: Row(
                children: [
                  for (final (i, row) in rows.indexed)
                    Expanded(
                      child: _Reading(
                        scope: scope,
                        state: shown[i],
                        name: textOf(row['name']),
                      ),
                    ),
                ],
              ),
            ),
          );
    Widget buttons() =>
        VacuumButtons(scope: scope, entity: id, commands: commands);
    Widget fan({bool chip = false}) => _FanSpeed(
      scope: scope,
      entity: id,
      state: s,
      speeds: speeds,
      chip: chip,
    );
    final words = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [name, ?info],
    );

    final Widget body = switch (layout) {
      // One row: the buttons beside the name, which keeps a third of the
      // room beside the icon and never less than a few letters. The
      // buttons narrow to fit, and those that still do not fit are left
      // out from the end.
      'compact' => Padding(
        padding: EdgeInsets.symmetric(horizontal: m.inset),
        child: LayoutBuilder(
          builder: (context, box) {
            final beside = box.maxWidth - m.disc - m.inset - m.gap;
            final room =
                beside - math.max(_leastName, beside / 3) + featureButtonGap;
            final fit = math.max(1, room ~/ (_leastButton + featureButtonGap));
            final shown = commands.take(fit).toList();
            return Row(
              children: [
                IgnorePointer(child: disc(m.disc)),
                SizedBox(width: m.inset),
                Expanded(child: IgnorePointer(child: words)),
                if (shown.isNotEmpty) ...[
                  SizedBox(width: m.gap),
                  SizedBox(
                    height: m.featureHeight,
                    child: VacuumButtons(
                      scope: scope,
                      entity: id,
                      commands: shown,
                      width: (room / shown.length - featureButtonGap).clamp(
                        _leastButton,
                        m.featureHeight,
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
      // The battery and the fan speed over a large icon, the name and the
      // state under it and the buttons along the bottom.
      'large' => Padding(
        padding: EdgeInsets.all(m.inset),
        child: Column(
          children: [
            SizedBox(
              height: _largeHeader(m),
              child: Row(
                children: [
                  Expanded(
                    child: speeds.isEmpty
                        ? const SizedBox.shrink()
                        : Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: fan(chip: true),
                          ),
                  ),
                  if (charge != null) IgnorePointer(child: charge),
                ],
              ),
            ),
            // The icon gives way first in a card of too few rows.
            Expanded(
              child: IgnorePointer(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: disc(_largeDisc(m)),
                ),
              ),
            ),
            SizedBox(height: m.gap),
            IgnorePointer(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [name, ?info],
              ),
            ),
            if (entities != null) ...[SizedBox(height: m.gap), entities],
            if (commands.isNotEmpty) ...[
              SizedBox(height: m.gap),
              SizedBox(height: m.featureHeight, child: buttons()),
            ],
          ],
        ),
      ),
      _ => Padding(
        // Beside its name the disc is centered in a row of the grid,
        // which already leaves the card's inset over and under it.
        padding: layout == 'vertical'
            ? EdgeInsets.all(m.inset)
            : EdgeInsets.fromLTRB(
                m.inset,
                0,
                m.inset,
                commands.isEmpty && speeds.isEmpty && entities == null
                    ? 0
                    : m.inset,
              ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IgnorePointer(
              child: layout == 'vertical'
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        disc(m.disc),
                        SizedBox(height: m.gap),
                        name,
                        ?info,
                      ],
                    )
                  : ConstrainedBox(
                      constraints: BoxConstraints(minHeight: m.rowHeight),
                      child: Row(
                        children: [
                          disc(m.disc),
                          SizedBox(width: m.inset),
                          Expanded(child: words),
                        ],
                      ),
                    ),
            ),
            // Each with a gap before it, but the first under a name
            // that stands beside its icon.
            for (final (i, part) in [
              ?entities,
              if (commands.isNotEmpty)
                SizedBox(height: m.featureHeight, child: buttons()),
              if (speeds.isNotEmpty)
                SizedBox(height: m.featureHeight, child: fan()),
            ].indexed) ...[
              if (layout == 'vertical' || i > 0) SizedBox(height: m.gap),
              part,
            ],
          ],
        ),
      ),
    };
    final content = Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          // The ink under the whole card, as a tile's: the controls sit
          // above it and take their own taps.
          Positioned.fill(
            child: InkWell(
              onTap: runCardAction(scope, tapAction(card, id), id),
              onLongPress: runCardAction(scope, holdAction(card, id), id),
            ),
          ),
          Positioned.fill(child: body),
        ],
      ),
    );
    return CardShell(
      scope: scope,
      on: active,
      unavailable: s?.unavailable ?? false,
      child: down ? Opacity(opacity: .5, child: content) : content,
    );
  }
}

/// A vacuum's commands as a row of buttons in the theme's control look,
/// each faded while it has nothing to do: as wide as each other across
/// the row, or each [width] wide.
class VacuumButtons extends StatelessWidget {
  const VacuumButtons({
    super.key,
    required this.scope,
    required this.entity,
    required this.commands,
    this.width,
  });

  final CardScope scope;
  final String? entity;
  final List<VacuumCommand> commands;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final ctl = scope.theme.controls;
    final side = scope.metrics.featureHeight;
    final size = Size.square(side);
    final shape = ctl.shape(size);
    final id = entity;
    Widget button(VacuumCommand c) {
      final onTap = c.enabled && id != null
          ? scope.tapped(
              // Rooms are picked first.
              () => c.name == 'clean_area'
                  ? unawaited(showVacuumRooms(context, scope, id))
                  : callVacuum(scope, id, c.service),
            )
          : null;
      return Semantics(
        button: true,
        enabled: onTap != null,
        label: scope.manager.serviceName('vacuum', c.service, c.fallback),
        child: LiftedControl(
          theme: scope.theme,
          corners: ctl.corners(size),
          child: Material(
            key: ValueKey('vacuum-${c.service}'),
            color: ctl.fill,
            shape: shape,
            child: InkWell(
              customBorder: shape,
              onTap: onTap,
              child: Center(
                child: MdiIcon(
                  name: c.icon,
                  size: scope.metrics.rowHeight == 48 ? 20 : 22,
                  color: onTap == null
                      ? ctl.mutedIcon.withValues(alpha: .45)
                      : ctl.icon,
                  fallback: Icons.circle_outlined,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: width == null ? MainAxisSize.max : MainAxisSize.min,
      spacing: featureButtonGap,
      children: [
        for (final c in commands)
          width == null
              ? Expanded(child: button(c))
              : SizedBox(width: width, child: button(c)),
      ],
    );
  }
}

/// A vacuum's fan speed, which opens the list of the others: a dropdown
/// as wide as its row, or a [chip] of words for a large card's top line.
class _FanSpeed extends StatelessWidget {
  const _FanSpeed({
    required this.scope,
    required this.entity,
    required this.state,
    required this.speeds,
    required this.chip,
  });

  final CardScope scope;
  final String? entity;
  final EntityState? state;
  final List<String> speeds;
  final bool chip;

  String _word(String speed) =>
      scope.manager.attributeWord('vacuum', 'fan_speed', speed);

  void _pick(String speed) {
    final id = entity;
    if (id == null || speed == state?.attributes['fan_speed']) return;
    scope.feedback(TouchFeedback.tap);
    callVacuum(scope, id, 'set_fan_speed', {'fan_speed': speed});
  }

  @override
  Widget build(BuildContext context) {
    final s = state;
    final current = switch (s?.attributes['fan_speed']) {
      final String speed when speed.isNotEmpty => speed,
      _ => null,
    };
    final enabled = s != null && !s.unavailable && entity != null;
    if (!chip) {
      return ModeDropdown(
        key: const ValueKey('vacuum-fan-speed'),
        scope: scope,
        modes: speeds,
        current: current,
        label: _word,
        title: null,
        featureIcon: 'mdi:fan',
        onPick: _pick,
        enabled: enabled,
      );
    }
    final t = scope.theme;
    return Semantics(
      button: true,
      label: scope.manager.attributeName('vacuum', 'fan_speed', 'Fan speed'),
      value: current == null ? null : _word(current),
      child: InkWell(
        key: const ValueKey('vacuum-fan-speed'),
        borderRadius: BorderRadius.circular(8),
        onTap: !enabled
            ? null
            : () async {
                final picked = await showSkinMenu(
                  context,
                  scope,
                  options: speeds,
                  current: current,
                  label: _word,
                );
                if (picked != null) _pick(picked);
              },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MdiIcon(
              name: 'mdi:fan',
              size: scope.metrics.state * 1.3,
              color: t.muted,
              fallback: Icons.air,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                current == null ? '' : _word(current),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: scope.secondaryText,
              ),
            ),
            Icon(
              Icons.arrow_drop_down,
              size: scope.metrics.state * 1.5,
              color: t.muted,
            ),
          ],
        ),
      ),
    );
  }
}

/// A vacuum's charge: a battery at its level and the percent.
class _Battery extends StatelessWidget {
  const _Battery({
    required this.scope,
    required this.level,
    this.charging = false,
  });

  final CardScope scope;
  final double level;
  final bool charging;

  @override
  Widget build(BuildContext context) => Row(
    key: const ValueKey('vacuum-battery'),
    mainAxisSize: MainAxisSize.min,
    children: [
      MdiIcon(
        name: charging ? batteryChargingIcon(level) : batteryIcon(level),
        size: scope.metrics.state * 1.3,
        color: scope.theme.muted,
        fallback: Icons.battery_std,
      ),
      const SizedBox(width: 2),
      Text('${level.round()}%', maxLines: 1, style: scope.secondaryText),
    ],
  );
}

/// One of a Vacuum card's entities: its state over its name, each on a
/// line of its own and centered in its share of the card.
class _Reading extends StatelessWidget {
  const _Reading({required this.scope, required this.state, this.name});

  final CardScope scope;
  final EntityState? state;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final s = state;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          s == null || s.unavailable ? '-' : stateText(scope, s),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: scope.bodyText.copyWith(fontWeight: FontWeight.w600),
        ),
        Text(
          name ?? scope.nameOf(s) ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: scope.secondaryText,
        ),
      ],
    );
  }
}

enum _SwayMode { still, cleaning, returning }

/// A Vacuum card's icon in motion: it sways from side to side while the
/// vacuum cleans and fades in and out while it returns to its dock. Only
/// the icon's layer moves, so nothing of the card is drawn again, and it
/// stands still while its view is not on screen.
class _Sway extends StatefulWidget {
  const _Sway({required this.mode, required this.child});

  final _SwayMode mode;
  final Widget child;

  @override
  State<_Sway> createState() => _SwayState();
}

class _SwayState extends State<_Sway>
    with SingleTickerProviderStateMixin, ViewportSightMixin {
  AnimationController? _turn;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void onSightChanged() => _follow();

  @override
  void didUpdateWidget(_Sway old) {
    super.didUpdateWidget(old);
    refreshViewportSight();
    if (old.mode != widget.mode) _follow();
  }

  // One controller for the card's life: it stops while the icon stands
  // still or is scrolled out of sight and resumes when back in view.
  void _follow() {
    if (widget.mode == _SwayMode.still || !cardInSight) {
      _turn?.stop();
      return;
    }
    final period = Duration(
      milliseconds: widget.mode == _SwayMode.cleaning ? 3200 : 1800,
    );
    final turn = _turn ??= AnimationController(vsync: this);
    if (turn.duration != period || !turn.isAnimating) {
      turn
        ..duration = period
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
    if (turn == null || widget.mode == _SwayMode.still) return widget.child;
    final child = RepaintBoundary(child: widget.child);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: turn,
        child: child,
        builder: (context, child) {
          final wave = math.sin(turn.value * 2 * math.pi);
          return widget.mode == _SwayMode.cleaning
              ? Transform.rotate(angle: wave * .42, child: child)
              : Opacity(opacity: .7 + .3 * wave, child: child);
        },
      ),
    );
  }
}
