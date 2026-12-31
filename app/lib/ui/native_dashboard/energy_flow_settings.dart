import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_editing.dart';
import '../../managers/native_dashboards/dashboard_energy.dart';
import '../../managers/native_dashboards/dashboard_kiosks.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import 'settings_schema.dart';

/// The groups of an Energy flow card's settings after General: one for
/// each part of the diagram, with its sensor first, then its name, icon
/// and colors, and what else it takes once it has a sensor. Then the
/// devices and how the card draws.
List<SettingGroup> energyFlowGroups(
  BuildContext context,
  Map<String, Object?> card, {
  NativeDashboardManager? manager,
}) {
  final l = l10n(context);
  Map<String, Object?> part(String key) => energyPart(card, key);
  // The card with [key] of [of] set. A part with nothing left is dropped.
  Map<String, Object?> keep(String of, Map<String, Object?> next) =>
      withField(card, of, next.isEmpty ? null : next);
  Map<String, Object?> put(String of, String key, Object? value) =>
      keep(of, withField(part(of), key, value));
  bool has(String of, String key) => switch (part(of)[key]) {
    final String id => id.isNotEmpty,
    _ => false,
  };

  SettingRow sensor(
    String of,
    String key,
    String title, {
    List<String>? domains = const ['sensor'],
  }) {
    final row = SettingRow(
      id: '$of.$key',
      kind: 'entity',
      title: title,
      value: textOf(part(of)[key]),
      domains: domains,
      placeholder: l.entityPickerChoose,
      allowClear: true,
      apply: (v) => withField(part(of), key, v),
    ).perKiosk(part(of), key: key);
    return row.withApply((v) => keep(of, row.apply!(v)));
  }

  SettingRow flag(String of, String key, String title) => SettingRow(
    id: '$of.$key',
    kind: 'switch',
    title: title,
    value: part(of)[key] == true,
    apply: (v) => put(of, key, v == true ? true : null),
  );
  SettingRow color(String of, String key, String title) => SettingRow(
    id: '$of.$key',
    kind: 'color',
    title: title,
    value: textOf(part(of)[key]),
    apply: (v) => put(of, key, v),
  );
  SettingRow note(String id, String text) =>
      SettingRow(id: id, kind: 'note', title: text);
  // What every part takes once it shows: a name and an icon of its own.
  List<SettingRow> look(String of, String name) => [
    SettingRow(
      id: '$of.name',
      kind: 'text',
      title: l.calendarEditName,
      value: '${part(of)['name'] ?? ''}',
      placeholder: name,
      merge: true,
      apply: (v) => put(of, 'name', '${v ?? ''}'.trim()),
    ),
    SettingRow(
      id: '$of.icon',
      kind: 'icon',
      title: l.intercomCallButtonIcon,
      value: textOf(part(of)['icon']),
      apply: (v) => put(of, 'icon', v),
    ),
  ];
  SettingRow detail(String of) =>
      sensor(of, 'detail', l.nativeDashboardsEnergyDetail, domains: null);

  // A card on Home Assistant's Energy settings takes its meters from
  // there: its parts keep their look and have no sensor to pick.
  final own = energySourceOf(card) == 'card';
  // Over a period the sensors are meters of energy, one for each way.
  final period = energyPeriodOf(card) != null;
  final power = period
      ? l.nativeDashboardsEnergyEnergy
      : l.nativeDashboardsEnergyPower;
  final hasGrid = !own || has('grid', 'entity') || has('grid', 'return_entity');
  final hasBattery =
      !own || has('battery', 'entity') || has('battery', 'charging_entity');
  final devices = [
    if (card['devices'] case final List list)
      for (final d in list)
        if (d is Map) d.cast<String, Object?>() else {'entity': '$d'},
  ];
  final kiloFrom = energyKiloFromOf(card);
  final maxPower = energyMaxPowerOf(card);
  String watts(int value) => switch (energyPower(value.toDouble())) {
    (final number, final unit) => '$number $unit',
  };

  return [
    SettingGroup('grid', l.nativeDashboardsEnergyGrid, [
      if (own) ...[
        sensor('grid', 'entity', power),
        sensor(
          'grid',
          'return_entity',
          period
              ? l.nativeDashboardsEnergyReturnEnergy
              : l.nativeDashboardsEnergyReturnPower,
        ),
        // One sensor for both ways can read either way around.
        if (has('grid', 'entity') && !has('grid', 'return_entity'))
          flag('grid', 'invert', l.nativeDashboardsEnergyFlip),
        if (!period) note('grid.note', l.nativeDashboardsEnergyGridNote),
      ],
      ...look('grid', l.nativeDashboardsEnergyGrid),
      color('grid', 'color', l.nativeDashboardsEnergyColorFromGrid),
      color('grid', 'return_color', l.nativeDashboardsEnergyColorToGrid),
      if (hasGrid) ...[
        flag('grid', 'both_directions', l.nativeDashboardsEnergyBothDirections),
        detail('grid'),
        sensor(
          'grid',
          'outage_entity',
          l.nativeDashboardsEnergyOutageSensor,
          domains: null,
        ),
        if (has('grid', 'outage_entity'))
          SettingRow(
            id: 'grid.outage_state',
            kind: 'text',
            title: l.nativeDashboardsEnergyOutageState,
            value: '${part('grid')['outage_state'] ?? ''}',
            placeholder: 'off',
            merge: true,
            apply: (v) => put('grid', 'outage_state', '${v ?? ''}'.trim()),
          ),
      ],
    ]),
    SettingGroup('solar', l.nativeDashboardsEnergySolar, [
      if (own) sensor('solar', 'entity', power),
      ...look('solar', l.nativeDashboardsEnergySolar),
      color('solar', 'color', l.calendarEditColor),
      if (!own || has('solar', 'entity')) detail('solar'),
    ]),
    SettingGroup('battery', l.nativeDashboardsEnergyBattery, [
      if (own) ...[
        sensor('battery', 'entity', power),
        sensor(
          'battery',
          'charging_entity',
          period
              ? l.nativeDashboardsEnergyChargingEnergy
              : l.nativeDashboardsEnergyChargingPower,
        ),
        if (has('battery', 'entity') && !has('battery', 'charging_entity'))
          flag('battery', 'invert', l.nativeDashboardsEnergyFlip),
        if (!period) note('battery.note', l.nativeDashboardsEnergyBatteryNote),
      ],
      if (hasBattery)
        sensor('battery', 'level_entity', l.nativeDashboardsEnergyChargeLevel),
      ...look('battery', l.nativeDashboardsEnergyBattery),
      color('battery', 'color', l.nativeDashboardsEnergyColorDischarging),
      color('battery', 'charging_color', l.nativeDashboardsEnergyColorCharging),
      if (hasBattery) detail('battery'),
    ]),
    SettingGroup('home', l.nativeDashboardsEnergyHome, [
      if (own) ...[
        sensor('home', 'entity', power),
        if (!period) note('home.note', l.nativeDashboardsEnergyHomeNote),
      ],
      ...look('home', l.nativeDashboardsEnergyHome),
      // Of its icon and its number: its ring is split by what feeds it.
      color('home', 'color', l.calendarEditColor),
      detail('home'),
    ]),
    SettingGroup('low_carbon', l.nativeDashboardsEnergyLowCarbon, [
      sensor('low_carbon', 'entity', l.nativeDashboardsEnergyFossilSensor),
      note('low_carbon.note', l.nativeDashboardsEnergyLowCarbonNote),
      if (has('low_carbon', 'entity'))
        flag(
          'low_carbon',
          'invert',
          l.nativeDashboardsEnergyLowCarbonPercentage,
        ),
      ...look('low_carbon', l.nativeDashboardsEnergyLowCarbon),
      color('low_carbon', 'color', l.calendarEditColor),
    ]),
    // Gas and water stand by the home and feed it, as on Home Assistant's
    // energy distribution card.
    for (final (key, title) in [
      ('gas', l.nativeDashboardsEnergyGas),
      ('water', l.nativeDashboardsEnergyWater),
    ])
      SettingGroup(key, title, [
        if (own) sensor(key, 'entity', l.screensaverDetectionSensor),
        ...look(key, title),
        color(key, 'color', l.calendarEditColor),
        if (!own || has(key, 'entity')) detail(key),
      ]),
    SettingGroup('devices', l.nativeDashboardsEnergyDevices, [
      SettingRow(
        id: 'devices',
        kind: 'entities',
        title: l.nativeDashboardsEnergyDevices,
        value: devices,
        domains: const ['sensor'],
        // A device opens its own settings: its name, icon, color and the
        // rest.
        opens: true,
        options: [
          for (final d in devices)
            if (d['entity'] case final String id)
              (
                id,
                switch (textOf(d['name'])?.trim()) {
                  final String name when name.isNotEmpty => name,
                  _ => manager?.entities[id]?.friendlyName ?? id,
                },
              ),
        ],
        apply: (v) => withField(
          card,
          'devices',
          v is List ? v.take(energyMaxDevices).toList() : null,
        ),
      ),
      if (devices.length > 1)
        SettingRow(
          id: 'sort_devices',
          kind: 'switch',
          title: l.nativeDashboardsEnergySortDevices,
          value: card['sort_devices'] != false,
          apply: (v) =>
              withField(card, 'sort_devices', v == true ? null : false),
        ),
    ]),
    SettingGroup('display', l.settingsGroupDisplay, [
      SettingRow(
        id: 'dots',
        kind: 'switch',
        title: l.nativeDashboardsEnergyDots,
        value: card['dots'] != false,
        apply: (v) => withField(card, 'dots', v == true ? null : false),
      ),
      SettingRow(
        id: 'idle_lines',
        kind: 'select',
        title: l.nativeDashboardsEnergyIdleLines,
        value: energyIdleLinesOf(card),
        options: [
          ('show', l.nativeDashboardsEnergyIdleShown),
          ('dim', l.nativeDashboardsEnergyIdleDimmed),
          ('hide', l.nativeDashboardsEnergyIdleHidden),
        ],
        apply: (v) => withField(card, 'idle_lines', v == 'dim' ? null : v),
      ),
      SettingRow(
        id: 'line_width',
        kind: 'step',
        title: l.nativeDashboardsLineWidth,
        value: energyLineWidthOf(card).round(),
        shown: '${energyLineWidthOf(card).round()} px',
        min: 1,
        max: 8,
        apply: (v) =>
            withField(card, 'line_width', v == energyLineWidth ? null : v),
      ),
      SettingRow(
        id: 'circle_width',
        kind: 'step',
        title: l.nativeDashboardsEnergyCircleWidth,
        value: energyCircleWidthOf(card).round(),
        shown: '${energyCircleWidthOf(card).round()} px',
        min: 1,
        max: 8,
        apply: (v) =>
            withField(card, 'circle_width', v == energyCircleWidth ? null : v),
      ),
      SettingRow(
        id: 'kilo_from',
        kind: 'step',
        title: l.nativeDashboardsEnergyKiloFrom,
        value: kiloFrom,
        shown: '$kiloFrom W',
        min: 0,
        max: 100000,
        step: 100,
        apply: (v) =>
            withField(card, 'kilo_from', v == energyKiloFrom ? null : v),
      ),
      SettingRow(
        id: 'kw_decimals',
        kind: 'step',
        title: l.nativeDashboardsDecimals,
        value: energyKiloDecimalsOf(card),
        min: 0,
        max: 3,
        apply: (v) => withField(card, 'kw_decimals', v == 1 ? null : v),
      ),
      // Over a period a dot's pace is its line's share of the energy.
      if (card['dots'] != false && energyPeriodOf(card) == null)
        SettingRow(
          id: 'max_power',
          kind: 'step',
          title: l.nativeDashboardsEnergyMaxPower,
          value: maxPower,
          shown: watts(maxPower),
          min: 100,
          max: 100000,
          step: 100,
          apply: (v) =>
              withField(card, 'max_power', v == energyMaxPower ? null : v),
        ),
    ]),
  ];
}

/// The settings of the device at [index] of the Energy flow card [card],
/// one level down from the card's Devices. Each row gives the card with
/// the device changed.
List<SettingGroup> energyDeviceSettings(
  BuildContext context,
  Map<String, Object?> card,
  int index, {
  NativeDashboardManager? manager,
}) {
  final l = l10n(context);
  final list = [
    for (final d in listOf(card['devices']))
      if (d is Map) d.cast<String, Object?>() else {'entity': '$d'},
  ];
  if (index < 0 || index >= list.length) {
    throw RangeError.index(index, list, 'device');
  }
  final device = list[index];
  final entity = textOf(device['entity']) ?? '';
  final state = manager?.entities[entity];
  final unit =
      energyOwnUnit(state) ??
      (energyPeriodOf(card) != null || energyIsEnergy(state) ? 'Wh' : 'W');
  final below = energyDeviceHideBelow(device);
  Map<String, Object?> keep(Map<String, Object?> next) => {
    ...card,
    'devices': [for (final (i, d) in list.indexed) i == index ? next : d],
  };
  Map<String, Object?> put(String key, Object? value) =>
      keep(withField(device, key, value));
  SettingRow perKiosk(SettingRow plain) {
    final row = plain.perKiosk(device);
    return row.withApply((v) => keep(row.apply!(v)));
  }

  return [
    SettingGroup('general', l.voiceGeneral, [
      perKiosk(
        SettingRow(
          id: 'entity',
          kind: 'entity',
          title: energyPeriodOf(card) != null
              ? l.nativeDashboardsEnergyEnergy
              : l.nativeDashboardsEnergyPower,
          value: entity,
          domains: const ['sensor'],
          placeholder: l.entityPickerChoose,
          // A device is its sensor: one cleared stays as it was.
          apply: (v) => switch ('${v ?? ''}'.trim()) {
            '' => device,
            final id => withField(device, 'entity', id),
          },
        ),
      ),
      SettingRow(
        id: 'name',
        kind: 'text',
        title: l.calendarEditName,
        value: '${device['name'] ?? ''}',
        placeholder:
            (device[kioskEntitiesKey] == null
                ? manager?.entities[entity]?.friendlyName
                : null) ??
            l.nativeDashboardsFromEntity,
        merge: true,
        apply: (v) => put('name', '${v ?? ''}'.trim()),
      ),
      SettingRow(
        id: 'icon',
        kind: 'icon',
        title: l.intercomCallButtonIcon,
        value: textOf(device['icon']),
        placeholder: l.nativeDashboardsFromEntity,
        apply: (v) => put('icon', v),
      ),
      SettingRow(
        id: 'color',
        kind: 'color',
        title: l.calendarEditColor,
        value: textOf(device['color']),
        apply: (v) => put('color', v),
      ),
      SettingRow(
        id: 'hide_below',
        kind: 'step',
        title: l.nativeDashboardsEnergyHideBelow,
        value: below == null ? 0 : math.max(1, below.round()),
        shown: below == null
            ? l.screensaverOff
            : () {
                final n = below == 0 ? 1 : below;
                final text = n == n.roundToDouble() ? '${n.round()}' : '$n';
                return '$text $unit';
              }(),
        min: 0,
        max: energyHideBelowMost,
        apply: (v) {
          final n = v is num && v.isFinite ? v.round() : 0;
          var next = withField(device, 'hide_at_zero', null);
          next = withField(next, 'hide_below', n > 0 ? n : null);
          return keep(next);
        },
      ),
      perKiosk(
        SettingRow(
          id: 'detail',
          kind: 'entity',
          title: l.nativeDashboardsEnergyDetail,
          value: textOf(device['detail']),
          placeholder: l.entityPickerChoose,
          allowClear: true,
          apply: (v) => withField(device, 'detail', v),
        ),
      ),
    ]),
  ];
}
