/// What an Energy flow card reads and how it adds it up: the card's parts
/// and devices as its settings write them, the watts of a power sensor or
/// the watt hours of an energy sensor, and what moves on each line between
/// solar, the grid, the battery and the home.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'dashboard_model.dart';
import 'entity_store.dart';

/// The ways an Energy flow card lays itself out: the diagram, the same
/// numbers as rows, and one row of the grid.
const energyLayouts = ['flow', 'list', 'compact'];

/// The card's layout: `flow` unless it names another.
String energyLayoutOf(Map<String, Object?> config) =>
    energyLayouts.contains(config['layout']) ? '${config['layout']}' : 'flow';

/// The parts of the card that are not devices, each an object of its own
/// in the card's settings.
const energyParts = [
  'grid',
  'solar',
  'battery',
  'home',
  'low_carbon',
  'gas',
  'water',
];

/// How lines with no power on them draw: dimmed unless set.
const energyIdleLines = ['dim', 'show', 'hide'];

String energyIdleLinesOf(Map<String, Object?> config) =>
    energyIdleLines.contains(config['idle_lines'])
    ? '${config['idle_lines']}'
    : 'dim';

/// The most devices a card shows.
const energyMaxDevices = 8;

/// The watts from which a reading is written in kW, 1000 unless set, and
/// the power at which a line's dot moves its fastest, 2000 W unless set,
/// as power-flow-card-plus has it, so a dot here keeps the pace of one
/// there.
const energyKiloFrom = 1000;
const energyMaxPower = 2000;

int energyKiloFromOf(Map<String, Object?> config) =>
    switch (config['kilo_from']) {
      final num n when n.isFinite && n >= 0 => n.round(),
      _ => energyKiloFrom,
    };

int energyMaxPowerOf(Map<String, Object?> config) =>
    switch (config['max_power']) {
      final num n when n.isFinite && n >= 100 => n.round(),
      _ => energyMaxPower,
    };

/// How thick the diagram's lines and the rings of its circles are, in
/// pixels: 2 and 3 unless set, from 1 to 8.
const energyLineWidth = 2;
const energyCircleWidth = 3;

double energyLineWidthOf(Map<String, Object?> config) =>
    switch (config['line_width']) {
      final num n when n.isFinite => n.clamp(1, 8).toDouble(),
      _ => energyLineWidth.toDouble(),
    };

double energyCircleWidthOf(Map<String, Object?> config) =>
    switch (config['circle_width']) {
      final num n when n.isFinite => n.clamp(1, 8).toDouble(),
      _ => energyCircleWidth.toDouble(),
    };

/// Where a card with a period takes its meters from: its own settings
/// (`card`), or the sources of Home Assistant's Energy settings
/// (`energy`), as Home Assistant's energy distribution card does.
const energySources = ['card', 'energy'];

String energySourceOf(Map<String, Object?> config) =>
    config['source'] == 'energy' ? 'energy' : 'card';

/// The period the card adds up, as Home Assistant writes one and a
/// Statistic card keeps it, such as `{calendar: {period: day}}` for today.
/// Null with none: the card then shows what each sensor reads now. A card
/// on Home Assistant's Energy settings always has one, today unless set,
/// since those meters only count up.
Map<String, Object?>? energyPeriodOf(Map<String, Object?> config) =>
    switch (config['period']) {
      final Map p when p.isNotEmpty => p.cast<String, Object?>(),
      _ =>
        energySourceOf(config) == 'energy' ? statisticPeriodOf('today') : null,
    };

/// Which period the card's settings show for it: `now` with none, one of
/// [statisticPeriods], or `custom` for one written by hand.
String energyPeriodName(Map<String, Object?> config) =>
    switch (energyPeriodOf(config)) {
      null => 'now',
      final period => statisticPeriodName(period) ?? 'custom',
    };

/// The decimals of a reading in kW or kWh: 1 unless set, 0 to 3.
int energyKiloDecimalsOf(Map<String, Object?> config) =>
    switch (config['kw_decimals']) {
      final num n when n.isFinite => n.round().clamp(0, 3),
      _ => 1,
    };

/// The settings of [part] of the card, empty when it has none.
Map<String, Object?> energyPart(Map<String, Object?> config, String part) =>
    switch (config[part]) {
      final Map m => m.cast<String, Object?>(),
      _ => const {},
    };

String? _id(Object? v) => v is String && v.isNotEmpty ? v : null;

/// The card's devices that name a sensor, the first [energyMaxDevices].
List<Map<String, Object?>> energyDevicesOf(Map<String, Object?> config) => [
  if (config['devices'] case final List list)
    for (final d in list)
      if (d is Map && _id(d['entity']) != null) d.cast<String, Object?>(),
].take(energyMaxDevices).toList();

/// The keys of a part that name a sensor.
const _partEntities = [
  'entity',
  'return_entity',
  'charging_entity',
  'level_entity',
  'outage_entity',
  'detail',
];

/// The meters a card with a period adds up, each a statistic of Home
/// Assistant: the card's own sensors, or the sources of Home Assistant's
/// Energy settings, which can hold several of a kind.
class EnergyMeters {
  const EnergyMeters({
    this.fromGrid = const [],
    this.toGrid = const [],
    this.gridSign = 0,
    this.solar = const [],
    this.fromBattery = const [],
    this.toBattery = const [],
    this.batterySign = 0,
    this.home,
    this.gas = const [],
    this.water = const [],
    this.fossil,
    this.devices = const [],
  });

  final List<String> fromGrid;
  final List<String> toGrid;
  final List<String> solar;
  final List<String> fromBattery;
  final List<String> toBattery;
  final List<String> gas;
  final List<String> water;
  final List<String> devices;

  /// A meter of what the home uses, in place of adding it up.
  final String? home;

  /// The fossil fuel percentage of the grid's power.
  final String? fossil;

  /// 0 for a meter each way. 1 for one meter that counts both ways, up
  /// from the grid and down to it, and -1 for one that counts the other
  /// way around. The battery's likewise: up as it discharges.
  final int gridSign;
  final int batterySign;

  bool get hasGrid => fromGrid.isNotEmpty || toGrid.isNotEmpty;
  bool get hasSolar => solar.isNotEmpty;
  bool get hasBattery => fromBattery.isNotEmpty || toBattery.isNotEmpty;

  /// Whether there is anything to draw.
  bool get any =>
      hasGrid || hasSolar || hasBattery || gas.isNotEmpty || water.isNotEmpty;

  /// Every statistic the card asks the change of.
  Set<String> get ids => {
    ...fromGrid,
    ...toGrid,
    ...solar,
    ...fromBattery,
    ...toBattery,
    ?home,
    ...gas,
    ...water,
    ...devices,
  };
}

/// The meters of [config]'s card. With [prefs], what Home Assistant's
/// `energy/get_prefs` answers, the grid, solar, the battery, the home, gas
/// and water come from its sources, and the card keeps its own devices
/// and fossil fuel sensor.
EnergyMeters energyMetersOf(
  Map<String, Object?> config, {
  Map<Object?, Object?>? prefs,
}) {
  final devices = [
    for (final d in energyDevicesOf(config)) d['entity'] as String,
  ];
  final fossil = _id(energyPart(config, 'low_carbon')['entity']);
  if (prefs == null) {
    final grid = energyPart(config, 'grid');
    final battery = energyPart(config, 'battery');
    int sign(Map<String, Object?> part, String other) =>
        _id(part['entity']) == null || _id(part[other]) != null
        ? 0
        : part['invert'] == true
        ? -1
        : 1;
    return EnergyMeters(
      fromGrid: [?_id(grid['entity'])],
      toGrid: [?_id(grid['return_entity'])],
      gridSign: sign(grid, 'return_entity'),
      solar: [?_id(energyPart(config, 'solar')['entity'])],
      fromBattery: [?_id(battery['entity'])],
      toBattery: [?_id(battery['charging_entity'])],
      batterySign: sign(battery, 'charging_entity'),
      home: _id(energyPart(config, 'home')['entity']),
      gas: [?_id(energyPart(config, 'gas')['entity'])],
      water: [?_id(energyPart(config, 'water')['entity'])],
      fossil: fossil,
      devices: devices,
    );
  }
  final fromGrid = <String>[], toGrid = <String>[], solar = <String>[];
  final fromBattery = <String>[], toBattery = <String>[];
  final gas = <String>[], water = <String>[];
  String? home;
  void add(List<String> to, Object? id) {
    if (_id(id) case final id? when !to.contains(id)) to.add(id);
  }

  for (final source in prefs['energy_sources'] as List? ?? const []) {
    if (source is! Map) continue;
    switch (source['type']) {
      case 'grid':
        add(fromGrid, source['stat_energy_from']);
        add(toGrid, source['stat_energy_to']);
        // As Home Assistant kept a grid before 2026: a list each way.
        for (final flow in source['flow_from'] as List? ?? const []) {
          if (flow is Map) add(fromGrid, flow['stat_energy_from']);
        }
        for (final flow in source['flow_to'] as List? ?? const []) {
          if (flow is Map) add(toGrid, flow['stat_energy_to']);
        }
      case 'solar':
        add(solar, source['stat_energy_from']);
      case 'battery':
        add(fromBattery, source['stat_energy_from']);
        add(toBattery, source['stat_energy_to']);
        // A battery with a meter for each way it charges and discharges.
        add(toBattery, source['stat_energy_from_grid']);
        add(toBattery, source['stat_energy_from_solar']);
        add(fromBattery, source['stat_energy_to_home']);
        add(fromBattery, source['stat_energy_to_grid']);
      case 'home':
        home ??= _id(source['stat_energy_to']);
      case 'gas':
        add(gas, source['stat_energy_from']);
      case 'water':
        add(water, source['stat_energy_from']);
    }
  }
  return EnergyMeters(
    fromGrid: fromGrid,
    toGrid: toGrid,
    solar: solar,
    fromBattery: fromBattery,
    toBattery: toBattery,
    home: home,
    gas: gas,
    water: water,
    fossil: fossil,
    devices: devices,
  );
}

/// What decides what a card with a period asks Home Assistant: its
/// period, where its meters come from and the meters of its own. The
/// answer is kept under it, and a card whose question changes asks again.
String energyPeriodQuestion(Map<String, Object?> config) {
  final meters = energyMetersOf(config);
  return jsonEncode([
    energyPeriodOf(config),
    energySourceOf(config),
    if (energySourceOf(config) == 'card') ...[
      meters.fromGrid,
      meters.toGrid,
      meters.gridSign,
      meters.solar,
      meters.fromBattery,
      meters.toBattery,
      meters.batterySign,
      meters.home,
      meters.gas,
      meters.water,
    ],
    meters.fossil,
    meters.devices,
  ]);
}

/// When a period starts and ends at [now], the end not included: Home
/// Assistant's `calendar` period with its `offset`, where a week starts on
/// Monday as a Statistic card's does, a `fixed_period` or a
/// `rolling_window`. Null for one that names none of them.
({DateTime start, DateTime end})? energyPeriodRange(
  Map<String, Object?> period,
  DateTime now,
) {
  int whole(Object? v) => v is num && v.isFinite ? v.round() : 0;
  Duration span(Object? v) => v is! Map
      ? Duration.zero
      : Duration(
          days: whole(v['days']),
          hours: whole(v['hours']),
          minutes: whole(v['minutes']),
          seconds: whole(v['seconds']),
        );
  if (period['calendar'] case final Map calendar) {
    final by = whole(calendar['offset']);
    final (y, m, d, h) = (now.year, now.month, now.day, now.hour);
    return switch (calendar['period']) {
      'hour' => (
        start: DateTime(y, m, d, h + by),
        end: DateTime(y, m, d, h + by + 1),
      ),
      'day' => (start: DateTime(y, m, d + by), end: DateTime(y, m, d + by + 1)),
      'week' => (
        start: DateTime(y, m, d - (now.weekday - 1) + 7 * by),
        end: DateTime(y, m, d - (now.weekday - 1) + 7 * (by + 1)),
      ),
      'month' => (start: DateTime(y, m + by), end: DateTime(y, m + by + 1)),
      'year' => (start: DateTime(y + by), end: DateTime(y + by + 1)),
      _ => null,
    };
  }
  if (period['fixed_period'] case final Map fixed) {
    final start = DateTime.tryParse('${fixed['start_time'] ?? ''}');
    if (start == null) return null;
    return (
      start: start,
      end: DateTime.tryParse('${fixed['end_time'] ?? ''}') ?? now,
    );
  }
  if (period['rolling_window'] case final Map rolling) {
    final length = span(rolling['duration']);
    if (length <= Duration.zero) return null;
    final end = now.add(span(rolling['offset']));
    return (start: end.subtract(length), end: end);
  }
  return null;
}

/// How long each row of statistics asked for a period is, as Home
/// Assistant's energy cards pick it: an hour up to three days, a day up
/// to five weeks, and a month for whole months beyond that. The card
/// splits each row on its own, so shorter rows tell better where the
/// energy went.
String energyBucketOf(DateTime start, DateTime end) {
  final days =
      end.difference(start).inMinutes ~/ (24 * 60) -
      (end.difference(start).inMinutes % (24 * 60) == 0 ? 1 : 0);
  if (days > 35 && start.day == 1 && end.day == 1) return 'month';
  return days > 2 ? 'day' : 'hour';
}

/// What Home Assistant's statistics say the [meters] of a card did over
/// its period.
class EnergyPeriod {
  const EnergyPeriod({
    required this.meters,
    this.rows = const {},
    this.energy = const {},
    this.units = const {},
    this.fossil,
    this.current = true,
  });

  final EnergyMeters meters;

  /// What each statistic changed by in each row of the period, by the
  /// row's start: energy in kWh, and anything else in the statistic's own
  /// unit. A statistic Home Assistant has no rows for is not in it.
  final Map<String, Map<int, double>> rows;

  /// The statistics that are meters of energy, and the units of those
  /// that are not, as a gas meter's `m³`, both by Home Assistant's own
  /// records. A statistic in neither is told by its sensor's unit.
  final Set<String> energy;
  final Map<String, String> units;

  /// The fossil part of what the grid gave, in kWh, or null with no
  /// answer for it.
  final double? fossil;

  /// The period has not ended: the battery's charge now belongs on it.
  final bool current;
}

/// Where the energy of one row of a period went, as Home Assistant's
/// energy cards work it out from the five readings of that row. What the
/// grid gives beyond what the home uses charges the battery. Solar then
/// charges the battery and what is left of it goes to the grid, the
/// battery gives the grid what solar did not, and the grid charges what
/// is left of the battery. The home takes solar first, then the battery,
/// then the grid. [usedTotal] is the home's own meter, when it has one.
({
  double usedSolar,
  double usedGrid,
  double usedBattery,
  double usedTotal,
  double gridToBattery,
  double batteryToGrid,
  double solarToBattery,
  double solarToGrid,
})
energySplit({
  double fromGrid = 0,
  double toGrid = 0,
  double solar = 0,
  double toBattery = 0,
  double fromBattery = 0,
  double? usedTotal,
}) {
  double least(double a, double b) => a < b ? a : b;
  double none(double v) => v.isFinite && v > 0 ? v : 0;
  toGrid = none(toGrid);
  toBattery = none(toBattery);
  solar = none(solar);
  fromGrid = none(fromGrid);
  fromBattery = none(fromBattery);
  final total =
      usedTotal ?? fromGrid + solar + fromBattery - toGrid - toBattery;
  var left = none(total);

  final excess = none(least(toBattery, fromGrid - left));
  var gridToBattery = excess;
  toBattery -= excess;
  fromGrid -= excess;

  final solarToBattery = least(solar, toBattery);
  toBattery -= solarToBattery;
  solar -= solarToBattery;

  final solarToGrid = least(solar, toGrid);
  toGrid -= solarToGrid;
  solar -= solarToGrid;

  final batteryToGrid = least(fromBattery, toGrid);
  fromBattery -= batteryToGrid;

  final more = least(fromGrid, toBattery);
  gridToBattery += more;
  fromGrid -= more;

  final usedSolar = least(left, solar);
  left -= usedSolar;
  final usedBattery = least(fromBattery, left);
  left -= usedBattery;
  final usedGrid = least(left, fromGrid);
  return (
    usedSolar: usedSolar,
    usedGrid: usedGrid,
    usedBattery: usedBattery,
    usedTotal: total,
    gridToBattery: gridToBattery,
    batteryToGrid: batteryToGrid,
    solarToBattery: solarToBattery,
    solarToGrid: solarToGrid,
  );
}

/// Every entity the card reads.
Set<String> energyEntityIds(Map<String, Object?> config) => {
  for (final part in energyParts)
    for (final key in _partEntities) ?_id(energyPart(config, part)[key]),
  for (final d in energyDevicesOf(config)) ...[
    d['entity'] as String,
    ?_id(d['detail']),
  ],
};

/// Whether the card has enough to draw: a grid, solar or battery sensor.
/// A card on Home Assistant's Energy settings has what those hold.
bool energyIsSetUp(Map<String, Object?> config) =>
    energySourceOf(config) == 'energy' ||
    _id(energyPart(config, 'grid')['entity']) != null ||
    _id(energyPart(config, 'grid')['return_entity']) != null ||
    _id(energyPart(config, 'solar')['entity']) != null ||
    _id(energyPart(config, 'battery')['entity']) != null ||
    _id(energyPart(config, 'battery')['charging_entity']) != null;

/// The units of power the card adds up, each as watts.
const _powerUnits = {'W': 1.0, 'kW': 1e3, 'MW': 1e6, 'GW': 1e9, 'mW': 1e-3};

/// The units of energy the card adds up, each as watt hours.
const _energyUnits = {
  'Wh': 1.0,
  'kWh': 1e3,
  'MWh': 1e6,
  'GWh': 1e9,
  'TWh': 1e12,
  'mWh': 1e-3,
  'J': 1 / 3600,
  'kJ': 1 / 3.6,
  'MJ': 1e3 / 3.6,
  'GJ': 1e6 / 3.6,
};

/// Whether [s] is an energy sensor, such as a meter in kWh, and not one
/// of power.
bool energyIsEnergy(EntityState? s) =>
    _energyUnits.containsKey(s?.attributes['unit_of_measurement']);

/// The unit of a sensor that is neither one of power nor one of energy,
/// such as a gas meter's `m³`: a device with one shows its own number and
/// unit. Null for a power or an energy sensor and for one with no unit,
/// which is read as watts.
String? energyOwnUnit(EntityState? s) =>
    switch (s?.attributes['unit_of_measurement']) {
      final String unit
          when unit.isNotEmpty &&
              !_powerUnits.containsKey(unit) &&
              !_energyUnits.containsKey(unit) =>
        unit,
      _ => null,
    };

/// What [value] in the unit of [s] is in watts, or in watt hours for an
/// energy sensor. A value in any other unit stays as it is.
double energyInBase(double value, EntityState? s) {
  final unit = s?.attributes['unit_of_measurement'];
  return value * (_powerUnits[unit] ?? _energyUnits[unit] ?? 1);
}

/// The watts a power sensor reads, by its unit: W, kW, MW, GW or mW. An
/// energy sensor gives watt hours the same way, from Wh, kWh, MWh, GWh,
/// TWh, mWh, J, kJ, MJ or GJ. Any other unit is read as watts. Null for
/// a sensor with no state, an unavailable one and a state that is no
/// number.
double? energyWatts(EntityState? s) {
  if (s == null || s.unavailable) return null;
  final v = double.tryParse(s.state);
  if (v == null || !v.isFinite) return null;
  return energyInBase(v, s);
}

/// A reading as the card writes it: its number and its unit. Watts with
/// no decimals under [kiloFrom], kW with [decimals] from there on.
///
/// With [energy] the reading is one of watt hours and is always written
/// in kWh, with the decimals Home Assistant's energy cards give it: one
/// more under 10 kWh, where a tenth says too little, one fewer from 100
/// kWh on, and a plain 0 for none.
(String, String) energyPower(
  double watts, {
  int kiloFrom = energyKiloFrom,
  int decimals = 1,
  bool energy = false,
  String Function(double value, int decimals)? format,
}) {
  final write = format ?? (v, d) => v.toStringAsFixed(d);
  if (energy) {
    final kilo = watts.abs() / 1000;
    final places = kilo < 10
        ? decimals + 1
        : kilo < 100
        ? decimals
        : math.max(0, decimals - 1);
    final none = kilo < .5 * math.pow(10, -places);
    return (none ? write(0, 0) : write(kilo, places), 'kWh');
  }
  final whole = watts.abs().roundToDouble();
  if (whole >= kiloFrom) return (write(watts.abs() / 1000, decimals), 'kW');
  return (write(whole, 0), 'W');
}

/// The most watts `hide_below` takes in a device's settings.
const energyHideBelowMost = 100000;

/// The reading under which [device] is left off the card, in watts, in
/// watt hours for an energy sensor or in the sensor's own unit, or null
/// when the device always shows. `0` leaves it off at no power, as
/// `hide_at_zero: true` does.
double? energyDeviceHideBelow(Map<String, Object?> device) =>
    switch (device['hide_below']) {
      final num n when n.isFinite =>
        n > 0 ? n.clamp(0, energyHideBelowMost).toDouble() : null,
      _ => device['hide_at_zero'] == true ? 0 : null,
    };

/// Less than this many watts, or watt hours, is none: a sensor at rest
/// often reads a fraction of a watt.
const energyNone = .5;

/// One device as the card shows it now.
class EnergyDevice {
  const EnergyDevice({
    required this.index,
    required this.config,
    required this.watts,
    this.unit,
    this.energy = false,
    this.part,
    this.sensor,
  });

  /// Its place in the card's `devices`.
  final int index;
  final Map<String, Object?> config;

  /// What it uses, or null while its sensor has nothing to say. In watts,
  /// in watt hours for an [energy] sensor, or in [unit] for a sensor that
  /// is neither.
  final double? watts;

  /// The sensor's own unit when it is not one of power or energy, as a
  /// gas or a water meter's: the card then writes the reading with it.
  final String? unit;

  /// Its sensor is one of energy, so [watts] holds watt hours.
  final bool energy;

  /// `gas` or `water` for the meter of one, which stands by the home as
  /// a device does and feeds it. Null for a device.
  final String? part;

  /// Its sensor when its settings name none: a meter of Home Assistant's
  /// Energy settings. Null where Home Assistant's settings name none
  /// either.
  final String? sensor;

  String? get entity => sensor ?? config['entity'] as String?;

  /// What names it in the diagram: `gas`, `water` or `device:<index>`.
  String get key => part ?? 'device:$index';

  /// Whether it uses anything now. A reading in a unit of its own counts
  /// from anything over zero, since half a cubic meter an hour is a lot.
  bool get live => unit == null ? (watts ?? 0) >= energyNone : (watts ?? 0) > 0;

  /// Whether it stays on the card, by its `hide_below` or `hide_at_zero`.
  bool get shown => switch (energyDeviceHideBelow(config)) {
    null => true,
    0 => live,
    final below => (watts ?? 0) >= below,
  };
}

/// What an Energy flow card shows: what each source gives and takes, what
/// moves on each line and what the home uses. Power now, in watts, or
/// with [energy] the energy its sensors counted, in watt hours.
class EnergyFlows {
  const EnergyFlows({
    this.energy = false,
    this.hasGrid = false,
    this.hasSolar = false,
    this.hasBattery = false,
    this.fromGrid = 0,
    this.toGrid = 0,
    this.solar = 0,
    this.charging = 0,
    this.discharging = 0,
    this.solarToHome = 0,
    this.solarToGrid = 0,
    this.solarToBattery = 0,
    this.gridToHome = 0,
    this.gridToBattery = 0,
    this.batteryToHome = 0,
    this.batteryToGrid = 0,
    this.home = 0,
    this.level,
    this.lowCarbonShare,
    this.outage = false,
    this.silent = const {},
    this.devices = const [],
    this.gas,
    this.water,
  });

  /// The card adds up energy, not power: it has a period, or its sensors
  /// are energy sensors. Every number here is then in watt hours.
  final bool energy;

  final bool hasGrid;
  final bool hasSolar;
  final bool hasBattery;

  /// What the grid gives and takes, what solar makes and what goes into
  /// and comes out of the battery, in watts and never under 0.
  final double fromGrid;
  final double toGrid;
  final double solar;
  final double charging;
  final double discharging;

  /// The power on each line.
  final double solarToHome;
  final double solarToGrid;
  final double solarToBattery;
  final double gridToHome;
  final double gridToBattery;
  final double batteryToHome;
  final double batteryToGrid;

  /// What the home uses: its own sensor's reading, else what reaches it
  /// on its three lines.
  final double home;

  /// The battery's charge in percent, or null with no sensor for it.
  final double? level;

  /// How much of the grid's power is low-carbon, 0 to 1, or null with no
  /// sensor for it.
  final double? lowCarbonShare;
  bool get hasLowCarbon => lowCarbonShare != null;

  /// The low-carbon power the grid gives.
  double get lowCarbon => fromGrid * (lowCarbonShare ?? 0);

  /// The grid is out, by the card's outage sensor.
  final bool outage;

  /// The parts whose sensor has nothing to say: unavailable, or no number.
  final Set<String> silent;

  /// The devices to show, in the order to show them.
  final List<EnergyDevice> devices;

  /// The gas and the water meter, each with a circle by the home, or null
  /// with none.
  final EnergyDevice? gas;
  final EnergyDevice? water;

  /// The meters that feed the home from beside it, in the order they
  /// take their places.
  List<EnergyDevice> get feeds => [?gas, ?water];

  bool get exporting => toGrid >= energyNone && fromGrid < energyNone;

  /// The battery charges now. A card that adds up energy has both ways
  /// at once, and the battery then counts as charging when more went in
  /// than came out.
  bool get batteryCharging =>
      charging >= energyNone && (!energy || charging > discharging);

  /// What moves on the seven lines between the sources and the home, all
  /// together. The dots of a card that adds up energy pace themselves by
  /// their line's share of it, as those of Home Assistant's energy
  /// distribution card do.
  double get onLines =>
      solarToHome +
      solarToGrid +
      solarToBattery +
      gridToHome +
      gridToBattery +
      batteryToHome +
      batteryToGrid;
}

/// The gas or the water meter of [config]'s card as its sensor reads now,
/// or null with none.
EnergyDevice? _feedNow(
  Map<String, Object?> config,
  String part,
  EntityState? Function(String id) state,
) {
  final id = _id(energyPart(config, part)['entity']);
  if (id == null) return null;
  final s = state(id);
  return EnergyDevice(
    index: part == 'gas' ? -1 : -2,
    part: part,
    config: energyPart(config, part),
    watts: energyWatts(s)?.abs(),
    unit: energyOwnUnit(s),
    energy: energyIsEnergy(s),
  );
}

/// The devices to show of [all]: without those hidden under their
/// `hide_below` or at nothing, the one using the most first unless the
/// card keeps its own order.
List<EnergyDevice> _shownDevices(
  Map<String, Object?> config,
  List<EnergyDevice> all,
) {
  final devices = [
    for (final d in all)
      if (d.shown) d,
  ];
  if (config['sort_devices'] == false) return devices;
  // The one using the most first, and the rest as the card lists them.
  final order = [for (var i = 0; i < devices.length; i++) i]
    ..sort((a, b) {
      final by = (devices[b].watts ?? 0).compareTo(devices[a].watts ?? 0);
      return by != 0 ? by : a.compareTo(b);
    });
  return [for (final i in order) devices[i]];
}

/// Whether the grid is out, by the card's outage sensor.
bool _outage(
  Map<String, Object?> config,
  EntityState? Function(String id) state,
) {
  final grid = energyPart(config, 'grid');
  final id = _id(grid['outage_entity']);
  return id != null &&
      state(id)?.state ==
          switch (grid['outage_state']) {
            // Written without quotes in code, on and off can arrive as
            // true and false.
            true => 'on',
            false || null || '' => 'off',
            final own => '$own',
          };
}

/// The battery's charge by the card's sensor for it, or null with none.
double? _level(
  Map<String, Object?> config,
  EntityState? Function(String id) state,
) => switch (_id(energyPart(config, 'battery')['level_entity'])) {
  null => null,
  final id => switch (state(id)) {
    final EntityState s when !s.unavailable => double.tryParse(s.state),
    _ => null,
  },
};

/// What [config]'s card shows, by the states [state] gives.
///
/// Solar goes to the grid first, then into the battery and the rest to
/// the home. What the grid takes beyond solar comes from the battery, and
/// what the battery takes beyond solar comes from the grid.
///
/// A card with a period takes its readings from [over] and not from the
/// states: what Home Assistant's statistics say its meters did over the
/// period. Each row of them is split by [energySplit] and the rows are
/// added up, as Home Assistant's energy distribution card does. The
/// battery's charge and the outage sensor are read as they stand now.
EnergyFlows energyFlows(
  Map<String, Object?> config,
  EntityState? Function(String id) state, {
  EnergyPeriod? over,
}) {
  if (over != null) return _periodFlows(config, state, over);
  double? read(Object? id) =>
      _id(id) == null ? null : energyWatts(state(id as String));
  final silent = <String>{};
  // Energy sensors make a card of energy.
  final energy = [
    for (final (part, key) in const [
      ('grid', 'entity'),
      ('grid', 'return_entity'),
      ('solar', 'entity'),
      ('battery', 'entity'),
      ('battery', 'charging_entity'),
    ])
      ?_id(energyPart(config, part)[key]),
  ].any((id) => energyIsEnergy(state(id)));

  // The grid: one sensor that goes below zero as power leaves, or one for
  // each way.
  final grid = energyPart(config, 'grid');
  final hasGrid =
      _id(grid['entity']) != null || _id(grid['return_entity']) != null;
  var fromGrid = 0.0, toGrid = 0.0;
  if (hasGrid) {
    final v = read(grid['entity']);
    if (_id(grid['return_entity']) != null) {
      final back = read(grid['return_entity']);
      if (v == null && back == null) silent.add('grid');
      fromGrid = v == null || v < 0 ? 0 : v;
      toGrid = (back ?? 0).abs();
    } else if (v == null) {
      silent.add('grid');
    } else {
      final signed = grid['invert'] == true ? -v : v;
      fromGrid = signed > 0 ? signed : 0;
      toGrid = signed < 0 ? -signed : 0;
    }
  }
  final outage = hasGrid && _outage(config, state);
  if (outage) fromGrid = toGrid = 0;

  final solarPart = energyPart(config, 'solar');
  final hasSolar = _id(solarPart['entity']) != null;
  var solar = 0.0;
  if (hasSolar) {
    final v = read(solarPart['entity']);
    if (v == null) silent.add('solar');
    solar = (v ?? 0).abs();
  }

  // The battery: above zero as it discharges, or a sensor for each way.
  final battery = energyPart(config, 'battery');
  final hasBattery =
      _id(battery['entity']) != null || _id(battery['charging_entity']) != null;
  var charging = 0.0, discharging = 0.0;
  if (hasBattery) {
    final v = read(battery['entity']);
    if (_id(battery['charging_entity']) != null) {
      final into = read(battery['charging_entity']);
      if (v == null && into == null) silent.add('battery');
      discharging = v == null || v < 0 ? 0 : v;
      charging = (into ?? 0).abs();
    } else if (v == null) {
      silent.add('battery');
    } else {
      final signed = battery['invert'] == true ? -v : v;
      discharging = signed > 0 ? signed : 0;
      charging = signed < 0 ? -signed : 0;
    }
  }

  double least(double a, double b) => a < b ? a : b;
  final solarToGrid = least(solar, toGrid);
  final batteryToGrid = least(toGrid - solarToGrid, discharging);
  final solarToBattery = least(solar - solarToGrid, charging);
  final gridToBattery = least(charging - solarToBattery, fromGrid);
  final solarToHome = solar - solarToGrid - solarToBattery;
  final batteryToHome = discharging - batteryToGrid;
  final gridToHome = fromGrid - gridToBattery;

  final homePart = energyPart(config, 'home');
  var home = solarToHome + batteryToHome + gridToHome;
  if (_id(homePart['entity']) != null) {
    final v = read(homePart['entity']);
    if (v == null) {
      silent.add('home');
    } else {
      home = v.abs();
    }
  } else if ([
        if (hasGrid) 'grid',
        if (hasSolar) 'solar',
        if (hasBattery) 'battery',
      ]
      case final sources
      when sources.isNotEmpty && silent.containsAll(sources)) {
    // With no source to add up there is nothing to say of the home.
    silent.add('home');
  }

  // A fossil fuel percentage, as Electricity Maps gives, or the
  // low-carbon share itself.
  final carbon = energyPart(config, 'low_carbon');
  double? share;
  if (hasGrid && _id(carbon['entity']) != null) {
    final s = state(carbon['entity'] as String);
    final v = s == null || s.unavailable ? null : double.tryParse(s.state);
    if (v == null || !v.isFinite) {
      silent.add('low_carbon');
      share = 0;
    } else {
      final percent = carbon['invert'] == true ? v : 100 - v;
      share = (percent / 100).clamp(0, 1).toDouble();
    }
  }

  return EnergyFlows(
    energy: energy,
    hasGrid: hasGrid,
    hasSolar: hasSolar,
    hasBattery: hasBattery,
    fromGrid: fromGrid,
    toGrid: toGrid,
    solar: solar,
    charging: charging,
    discharging: discharging,
    solarToHome: solarToHome,
    solarToGrid: solarToGrid,
    solarToBattery: solarToBattery,
    gridToHome: gridToHome,
    gridToBattery: gridToBattery,
    batteryToHome: batteryToHome,
    batteryToGrid: batteryToGrid,
    home: home,
    level: _level(config, state),
    lowCarbonShare: share,
    outage: outage,
    silent: silent,
    devices: _shownDevices(config, [
      for (final (i, d) in energyDevicesOf(config).indexed)
        EnergyDevice(
          index: i,
          config: d,
          watts: read(d['entity'])?.abs(),
          unit: energyOwnUnit(state(d['entity'] as String)),
          energy: energyIsEnergy(state(d['entity'] as String)),
        ),
    ]),
    gas: _feedNow(config, 'gas', state),
    water: _feedNow(config, 'water', state),
  );
}

typedef _PeriodTotals = ({
  double fromGrid,
  double toGrid,
  double solar,
  double charging,
  double discharging,
  double home,
  double solarToHome,
  double solarToGrid,
  double solarToBattery,
  double gridToHome,
  double gridToBattery,
  double batteryToHome,
  double batteryToGrid,
  Set<String> silent,
  Map<String, double> meterTotals,
});

final _periodTotalsCache = Map<EnergyPeriod, _PeriodTotals>.identity();

_PeriodTotals _totalsOfPeriod(EnergyPeriod over) {
  if (_periodTotalsCache[over] case final cached?) return cached;
  final m = over.meters;
  bool known(Iterable<String> ids) => ids.any(over.rows.containsKey);
  // Energy comes in kWh, whatever the sensor's own unit.
  Map<int, double> rows(Iterable<String> ids, {double times = 1000}) {
    final out = <int, double>{};
    for (final id in ids) {
      over.rows[id]?.forEach((t, v) => out[t] = (out[t] ?? 0) + v * times);
    }
    return out;
  }

  // One meter that counts both ways is a row each way.
  (Map<int, double>, Map<int, double>) ways(
    List<String> up,
    List<String> down,
    int sign,
  ) {
    if (sign == 0) return (rows(up), rows(down));
    final a = <int, double>{}, b = <int, double>{};
    rows(up).forEach((t, v) {
      final signed = v * sign;
      a[t] = signed > 0 ? signed : 0;
      b[t] = signed < 0 ? -signed : 0;
    });
    return (a, b);
  }

  final (fromGrid, toGrid) = ways(m.fromGrid, m.toGrid, m.gridSign);
  final (fromBattery, toBattery) = ways(
    m.fromBattery,
    m.toBattery,
    m.batterySign,
  );
  final solar = rows(m.solar);
  final homeKnown = m.home != null && known([m.home!]);
  final home = homeKnown ? rows([m.home!]) : const <int, double>{};

  var fromGridSum = 0.0,
      toGridSum = 0.0,
      solarSum = 0.0,
      chargingSum = 0.0,
      dischargingSum = 0.0,
      homeSum = 0.0,
      solarToHome = 0.0,
      solarToGrid = 0.0,
      solarToBattery = 0.0,
      gridToHome = 0.0,
      gridToBattery = 0.0,
      batteryToHome = 0.0,
      batteryToGrid = 0.0;
  for (final t in {
    ...fromGrid.keys,
    ...toGrid.keys,
    ...solar.keys,
    ...fromBattery.keys,
    ...toBattery.keys,
    ...home.keys,
  }) {
    final fg = fromGrid[t] ?? 0;
    final tg = toGrid[t] ?? 0;
    final so = solar[t] ?? 0;
    final tb = toBattery[t] ?? 0;
    final fb = fromBattery[t] ?? 0;
    final split = energySplit(
      fromGrid: fg,
      toGrid: tg,
      solar: so,
      toBattery: tb,
      fromBattery: fb,
      usedTotal: switch (home[t]) {
        null => null,
        final used => used > 0 ? used : 0,
      },
    );
    fromGridSum += fg;
    toGridSum += tg;
    solarSum += so;
    chargingSum += tb;
    dischargingSum += fb;
    homeSum += split.usedTotal;
    solarToHome += split.usedSolar;
    solarToGrid += split.solarToGrid;
    solarToBattery += split.solarToBattery;
    gridToHome += split.usedGrid;
    gridToBattery += split.gridToBattery;
    batteryToHome += split.usedBattery;
    batteryToGrid += split.batteryToGrid;
  }

  final silent = <String>{
    if (m.hasGrid && !known([...m.fromGrid, ...m.toGrid])) 'grid',
    if (m.hasSolar && !known(m.solar)) 'solar',
    if (m.hasBattery && !known([...m.fromBattery, ...m.toBattery])) 'battery',
  };
  final sources = [
    if (m.hasGrid) 'grid',
    if (m.hasSolar) 'solar',
    if (m.hasBattery) 'battery',
  ];
  if (m.home != null ? !homeKnown : silent.containsAll(sources)) {
    silent.add('home');
  }

  final meterTotals = <String, double>{
    for (final e in over.rows.entries)
      e.key: e.value.values.fold(0.0, (a, b) => a + b),
  };

  final result = (
    fromGrid: fromGridSum,
    toGrid: toGridSum,
    solar: solarSum,
    charging: chargingSum,
    discharging: dischargingSum,
    home: homeSum,
    solarToHome: solarToHome,
    solarToGrid: solarToGrid,
    solarToBattery: solarToBattery,
    gridToHome: gridToHome,
    gridToBattery: gridToBattery,
    batteryToHome: batteryToHome,
    batteryToGrid: batteryToGrid,
    silent: silent,
    meterTotals: meterTotals,
  );
  if (_periodTotalsCache.length > 32) _periodTotalsCache.clear();
  return _periodTotalsCache[over] = result;
}

/// What a card with a period shows: [over]'s rows, each split on its own
/// and added up, in watt hours.
EnergyFlows _periodFlows(
  Map<String, Object?> config,
  EntityState? Function(String id) state,
  EnergyPeriod over,
) {
  final m = over.meters;
  final sums = _totalsOfPeriod(over);
  bool known(Iterable<String> ids) => ids.any(over.rows.containsKey);
  double none(double v) => v > 0 ? v : 0;
  final silent = {...sums.silent};

  // What the grid gave less its fossil part, or the part itself for a
  // sensor of the low-carbon share.
  double? share;
  if (m.hasGrid && m.fossil != null) {
    final fossil = over.fossil;
    final given = none(sums.fromGrid);
    if (fossil == null || silent.contains('grid')) {
      silent.add('low_carbon');
      share = 0;
    } else if (given <= 0) {
      share = 0;
    } else {
      final part = energyPart(config, 'low_carbon')['invert'] == true
          ? fossil * 1000
          : given - fossil * 1000;
      share = (part / given).clamp(0, 1).toDouble();
    }
  }

  // A meter of anything but energy keeps its own unit: Home Assistant's
  // record of it, else its sensor's.
  EnergyDevice meter(
    List<String> ids,
    Map<String, Object?> part, {
    required int index,
    String? name,
  }) {
    final first = ids.first;
    final unit = over.energy.contains(first)
        ? null
        : over.units[first] ?? energyOwnUnit(state(first));
    final times = unit == null ? 1000.0 : 1.0;
    var sum = 0.0;
    for (final id in ids) {
      sum += sums.meterTotals[id] ?? 0;
    }
    return EnergyDevice(
      index: index,
      part: name,
      sensor: first,
      config: part,
      watts: known(ids) ? (sum * times).abs() : null,
      unit: unit,
      energy: unit == null,
    );
  }

  return EnergyFlows(
    energy: true,
    hasGrid: m.hasGrid,
    hasSolar: m.hasSolar,
    hasBattery: m.hasBattery,
    fromGrid: none(sums.fromGrid),
    toGrid: none(sums.toGrid),
    solar: none(sums.solar),
    charging: none(sums.charging),
    discharging: none(sums.discharging),
    solarToHome: sums.solarToHome,
    solarToGrid: sums.solarToGrid,
    solarToBattery: sums.solarToBattery,
    gridToHome: sums.gridToHome,
    gridToBattery: sums.gridToBattery,
    batteryToHome: sums.batteryToHome,
    batteryToGrid: sums.batteryToGrid,
    home: none(sums.home),
    // A period that is over has no charge of now to show.
    level: over.current ? _level(config, state) : null,
    lowCarbonShare: share,
    // An outage now takes nothing from what the period counted.
    outage: m.hasGrid && _outage(config, state),
    silent: silent,
    devices: _shownDevices(config, [
      for (final (i, d) in energyDevicesOf(config).indexed)
        meter([d['entity'] as String], d, index: i),
    ]),
    gas: m.gas.isEmpty
        ? null
        : meter(m.gas, energyPart(config, 'gas'), index: -1, name: 'gas'),
    water: m.water.isEmpty
        ? null
        : meter(m.water, energyPart(config, 'water'), index: -2, name: 'water'),
  );
}

/// The icon of a battery at [level] percent: fuller as it fills, with a
/// bolt while it charges.
String energyBatteryIcon(double? level, {bool charging = false}) {
  if (level == null) return charging ? 'mdi:battery-charging' : 'mdi:battery';
  final step = ((level / 10).round() * 10).clamp(10, 100);
  if (charging) return 'mdi:battery-charging-$step';
  return step == 100 ? 'mdi:battery' : 'mdi:battery-$step';
}

/// Where a part of the diagram stands and what joins it to the others.
class EnergyNode {
  const EnergyNode(this.key, this.x, this.y, {this.labelAbove = false});

  /// `grid`, `solar`, `battery`, `home`, `low_carbon`, `gas`, `water` or
  /// `device:<index>`.
  final String key;

  /// Its circle's center.
  final double x;
  final double y;
  final bool labelAbove;
}

/// One line of the diagram, from the part power leaves to the one it
/// reaches: its points in turn, where a turn between two is rounded by
/// [radius], the watts on it and the color it takes by [color], one of
/// `solar`, `from_grid`, `to_grid`, `charging`, `discharging`,
/// `low_carbon`, `gas`, `water` or `device:<index>`.
class EnergyLine {
  const EnergyLine(
    this.key,
    this.points,
    this.watts,
    this.color, {
    this.radius = 0,
    this.on,
  });

  final String key;
  final List<(double, double)> points;
  final double watts;
  final String color;
  final double radius;

  /// For a line whose reading is not in what the card adds up, as to a
  /// gas meter, or to an energy meter on a card of power: whether anything
  /// moves on it. Its dot then keeps a steady pace.
  final bool? on;

  bool get live => on ?? watts >= energyNone;
}

/// The diagram laid out in the room it has.
class EnergyLayout {
  const EnergyLayout({
    required this.width,
    required this.height,
    required this.column,
    required this.circle,
    required this.label,
    required this.nodes,
    required this.lines,
    required this.rest,
  });

  final double width;
  final double height;

  /// A column's width, a circle's diameter and the height of the name
  /// over or under a circle.
  final double column;
  final double circle;
  final double label;
  final List<EnergyNode> nodes;
  final List<EnergyLine> lines;

  /// The devices with no column of their own, for the chips under the
  /// diagram.
  final List<EnergyDevice> rest;
}

/// Under this much room the diagram cannot hold its three columns, so the
/// card draws its list.
const energyFlowLeastRoom = 250.0;

/// The diagram of [f] in [room] wide.
///
/// Three columns always: the grid, solar over the battery, and the home.
/// The first two devices stand over and under the home. Each two more
/// take one more column to the right while a column keeps its least
/// width. A row with nothing in it is left out. [compact] is the shorter
/// grid's smaller circles. [label] is the height of a circle's name.
/// [height] is the room the card has when its rows are set: the rows of
/// circles then spread to fill it. [lineWidth] is how thick the lines are
/// drawn, which sets how far apart lines that run side by side keep.
///
/// Lines that reach the home side by side each keep a lane of their own:
/// solar's, the grid's and the battery's on its left, and on its right
/// one for each device of the columns past its own, so the lines to two
/// devices of one column never lie on one another. The nearest column
/// takes the lanes farthest from the middle, so no line crosses another.
EnergyLayout energyLayout(
  EnergyFlows f,
  double room, {
  bool compact = false,
  double label = 18,
  double? height,
  double lineWidth = 2,
}) {
  final leastColumn = compact ? 74.0 : 84.0;
  // The gas and the water meter take the places by the home first, gas
  // over it, and the devices the ones after them.
  final feeds = f.feeds;
  var deviceColumns = ((feeds.length + f.devices.length) / 2).ceil();
  var columns = 3 + (deviceColumns > 1 ? deviceColumns - 1 : 0);
  while (columns > 3 && columns * leastColumn > room) {
    columns--;
    deviceColumns--;
  }
  final shown = [
    ...feeds,
    ...f.devices.take(math.max(0, 2 * deviceColumns - feeds.length)),
  ];
  final rest = f.devices.skip(shown.length - feeds.length).toList();
  final most = compact ? 150.0 : 168.0;
  final column = room / columns < most ? room / columns : most;
  final circle = compact
      ? (column - 22).clamp(52.0, 64.0).roundToDouble()
      : (column - 24).clamp(56.0, 76.0).roundToDouble();
  final r = circle / 2;
  final width = columns * column;
  double cx(int i) => column * (i + .5);

  // Where each device stands: over and under the home's line, from the
  // home's own column outward.
  final slots = [for (var i = 0; i < shown.length; i++) (2 + i ~/ 2, i.isEven)];
  if (shown.length == 1 && feeds.isEmpty && !(f.hasSolar || f.hasLowCarbon)) {
    slots[0] = (2, false);
  }
  final top = f.hasSolar || f.hasLowCarbon || slots.any((s) => s.$2);
  final bottom = f.hasBattery || slots.any((s) => !s.$2);
  final rows = 1 + (top ? 1 : 0) + (bottom ? 1 : 0);
  final labels = label * (top ? 2 : 1);
  var gap = compact ? 36.0 : 39.0;
  if (height != null && rows > 1) {
    final spread = (height - labels - rows * circle) / (rows - 1);
    if (spread > gap) gap = spread;
  }
  final topY = label + r;
  final midY = top ? label + circle + gap + r : r;
  final bottomY = midY + circle + gap;
  final tall = (bottom ? bottomY : midY) + r + label;
  final gridX = cx(0), solarX = cx(1), homeX = cx(2);
  final lane = math.max(compact ? 5.0 : 6.0, lineWidth * 2.5);
  final turn = column - r - lane - 8 < 28 ? column - r - lane - 8 : 28.0;
  // The lanes on the home's right, kept inside the circle's height.
  final outer = columns - 3;
  final deviceLane = outer == 0 ? lane : math.min(lane, r * .7 / outer);
  // How far from the middle the line to a device of column [c] runs.
  double laneOf(int c, bool above) =>
      (above ? -1 : 1) * (outer - (c - 3)) * deviceLane;
  // Where a line that far from the middle leaves the home's circle.
  double leaves(double dy) => homeX + math.sqrt(r * r - dy * dy);

  final lines = <EnergyLine>[
    if (f.hasGrid)
      EnergyLine(
        'grid>home',
        [(gridX + r, midY), (homeX - r, midY)],
        f.gridToHome,
        'from_grid',
      ),
    if (f.hasSolar) ...[
      EnergyLine(
        'solar>home',
        [
          (solarX + lane, topY + r - 1),
          (solarX + lane, midY - lane),
          (homeX - r, midY - lane),
        ],
        f.solarToHome,
        'solar',
        radius: turn,
      ),
      if (f.hasGrid)
        EnergyLine(
          'solar>grid',
          [
            (solarX - lane, topY + r - 1),
            (solarX - lane, midY - lane),
            (gridX + r, midY - lane),
          ],
          f.solarToGrid,
          'to_grid',
          radius: turn,
        ),
    ],
    if (f.hasBattery) ...[
      EnergyLine(
        'battery>home',
        [
          (solarX + lane, bottomY - r + 1),
          (solarX + lane, midY + lane),
          (homeX - r, midY + lane),
        ],
        f.batteryToHome,
        'discharging',
        radius: turn,
      ),
      if (f.hasGrid)
        // One line between the grid and the battery, drawn the way power
        // moves on it.
        if (f.gridToBattery >= energyNone)
          EnergyLine(
            'grid>battery',
            [
              (gridX + r, midY + lane),
              (solarX - lane, midY + lane),
              (solarX - lane, bottomY - r + 1),
            ],
            f.gridToBattery,
            'from_grid',
            radius: turn,
          )
        else
          EnergyLine(
            'battery>grid',
            [
              (solarX - lane, bottomY - r + 1),
              (solarX - lane, midY + lane),
              (gridX + r, midY + lane),
            ],
            f.batteryToGrid,
            'to_grid',
            radius: turn,
          ),
    ],
    if (f.hasSolar && f.hasBattery)
      EnergyLine(
        'solar>battery',
        [(solarX, topY + r), (solarX, bottomY - r)],
        f.solarToBattery,
        'charging',
      ),
    if (f.hasLowCarbon && f.hasGrid)
      EnergyLine(
        'low_carbon>grid',
        [(gridX, topY + r), (gridX, midY - r)],
        f.lowCarbon,
        'low_carbon',
      ),
    for (final (i, d) in shown.indexed)
      if (slots[i] case (final c, final above))
        if ([
              if (c == 2) ...[
                // Under the home it starts below the home's name.
                (homeX, above ? midY - r : midY + r + label),
                (homeX, above ? topY + r : bottomY - r),
              ] else ...[
                (leaves(laneOf(c, above)), midY + laneOf(c, above)),
                (cx(c), midY + laneOf(c, above)),
                (cx(c), above ? topY + r : bottomY - r),
              ],
            ]
            case final points)
          // Gas and water run to the home, at a steady pace as on Home
          // Assistant's card. A device takes from it.
          d.part != null
              ? EnergyLine(
                  '${d.key}>home',
                  points.reversed.toList(),
                  d.watts ?? 0,
                  d.key,
                  radius: 18,
                  on: d.live,
                )
              : EnergyLine(
                  'home>${d.key}',
                  points,
                  d.watts ?? 0,
                  d.key,
                  radius: 18,
                  on: d.unit == null && d.energy == f.energy ? null : d.live,
                ),
  ];

  final nodes = [
    if (f.hasGrid) EnergyNode('grid', gridX, midY),
    if (f.hasLowCarbon && f.hasGrid)
      EnergyNode('low_carbon', gridX, topY, labelAbove: true),
    if (f.hasSolar) EnergyNode('solar', solarX, topY, labelAbove: true),
    if (f.hasBattery) EnergyNode('battery', solarX, bottomY),
    EnergyNode('home', homeX, midY),
    for (final (i, d) in shown.indexed)
      EnergyNode(
        d.key,
        cx(slots[i].$1),
        slots[i].$2 ? topY : bottomY,
        labelAbove: slots[i].$2,
      ),
  ];
  return EnergyLayout(
    width: width,
    height: tall,
    column: column,
    circle: circle,
    label: label,
    nodes: nodes,
    lines: lines,
    rest: rest,
  );
}

/// The seconds a dot takes along a line of [length] with [watts] on it:
/// 6 at no power and .75 at [maxPower], over a line 175 long. A longer
/// line takes the square root longer, so its dot does not crawl.
double energyDotSeconds(double watts, double length, num maxPower) {
  final share = maxPower > 0 ? (watts / maxPower).clamp(0, 1) : 0;
  final over = (length < 40 ? 40 : length) / 175;
  return (6 - share * 5.25) * math.sqrt(over);
}
