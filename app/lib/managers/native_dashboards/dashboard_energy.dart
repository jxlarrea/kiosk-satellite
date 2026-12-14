/// What an Energy flow card reads and how it adds it up: the card's parts
/// and devices as its settings write them, the watts of a power sensor,
/// and the power on each line between solar, the grid, the battery and
/// the home.
library;

import 'dart:math' as math;

import 'entity_store.dart';

/// The ways an Energy flow card lays itself out: the diagram, the same
/// numbers as rows, and one row of the grid.
const energyLayouts = ['flow', 'list', 'compact'];

/// The card's layout: `flow` unless it names another.
String energyLayoutOf(Map<String, Object?> config) =>
    energyLayouts.contains(config['layout']) ? '${config['layout']}' : 'flow';

/// The parts of the card that are not devices, each an object of its own
/// in the card's settings.
const energyParts = ['grid', 'solar', 'battery', 'home', 'low_carbon'];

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

/// The decimals of a reading in kW: 1 unless set, 0 to 3.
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
bool energyIsSetUp(Map<String, Object?> config) =>
    _id(energyPart(config, 'grid')['entity']) != null ||
    _id(energyPart(config, 'grid')['return_entity']) != null ||
    _id(energyPart(config, 'solar')['entity']) != null ||
    _id(energyPart(config, 'battery')['entity']) != null ||
    _id(energyPart(config, 'battery')['charging_entity']) != null;

/// The units of power the card adds up, each as watts.
const _powerUnits = {'W': 1.0, 'kW': 1e3, 'MW': 1e6, 'GW': 1e9, 'mW': 1e-3};

/// The unit of a sensor that is not one of power, such as a gas meter's
/// `m³/h`: a device with one shows its own number and unit. Null for a
/// power sensor and for one with no unit, which is read as watts.
String? energyOwnUnit(EntityState? s) =>
    switch (s?.attributes['unit_of_measurement']) {
      final String unit
          when unit.isNotEmpty && !_powerUnits.containsKey(unit) =>
        unit,
      _ => null,
    };

/// The watts a power sensor reads, by its unit: W, kW, MW, GW or mW, and
/// watts for any other. Null for a sensor with no state, an unavailable
/// one and a state that is no number.
double? energyWatts(EntityState? s) {
  if (s == null || s.unavailable) return null;
  final v = double.tryParse(s.state);
  if (v == null || !v.isFinite) return null;
  return v * (_powerUnits[s.attributes['unit_of_measurement']] ?? 1);
}

/// A reading as the card writes it: its number and its unit. Watts with
/// no decimals under [kiloFrom], kW with [decimals] from there on.
(String, String) energyPower(
  double watts, {
  int kiloFrom = energyKiloFrom,
  int decimals = 1,
  String Function(double value, int decimals)? format,
}) {
  final write = format ?? (v, d) => v.toStringAsFixed(d);
  final whole = watts.abs().roundToDouble();
  if (whole >= kiloFrom) return (write(watts.abs() / 1000, decimals), 'kW');
  return (write(whole, 0), 'W');
}

/// Less than this many watts is none: a sensor at rest often reads a
/// fraction of a watt.
const energyNone = .5;

/// One device as the card shows it now.
class EnergyDevice {
  const EnergyDevice({
    required this.index,
    required this.config,
    required this.watts,
    this.unit,
  });

  /// Its place in the card's `devices`.
  final int index;
  final Map<String, Object?> config;

  /// What it uses, or null while its sensor has nothing to say. In watts,
  /// or in [unit] for a sensor that is not one of power.
  final double? watts;

  /// The sensor's own unit when it is not one of power, as a gas or a
  /// water meter's: the card then writes the reading as the sensor has it.
  final String? unit;

  String get entity => config['entity'] as String;

  /// Whether it uses anything now. A reading in a unit of its own counts
  /// from anything over zero, since half a cubic meter an hour is a lot.
  bool get live => unit == null ? (watts ?? 0) >= energyNone : (watts ?? 0) > 0;
}

/// The power an Energy flow card shows now: what each source gives and
/// takes, what moves on each line and what the home uses.
class EnergyFlows {
  const EnergyFlows({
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
  });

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

  bool get exporting => toGrid >= energyNone && fromGrid < energyNone;
  bool get batteryCharging => charging >= energyNone;
}

/// What [config]'s card shows now, by the states [state] gives.
///
/// Solar goes to the grid first, then into the battery and the rest to
/// the home. What the grid takes beyond solar comes from the battery, and
/// what the battery takes beyond solar comes from the grid. That is how
/// Home Assistant's own energy cards split the same five readings.
EnergyFlows energyFlows(
  Map<String, Object?> config,
  EntityState? Function(String id) state,
) {
  double? read(Object? id) =>
      _id(id) == null ? null : energyWatts(state(id as String));
  final silent = <String>{};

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
  final outageId = _id(grid['outage_entity']);
  final outage =
      hasGrid &&
      outageId != null &&
      state(outageId)?.state ==
          switch (grid['outage_state']) {
            // Written without quotes in code, on and off can arrive as
            // true and false.
            true => 'on',
            false || null || '' => 'off',
            final own => '$own',
          };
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
  final levelId = _id(battery['level_entity']);
  final level = levelId == null
      ? null
      : switch (state(levelId)) {
          final EntityState s when !s.unavailable => double.tryParse(s.state),
          _ => null,
        };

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

  var devices = [
    for (final (i, d) in energyDevicesOf(config).indexed)
      EnergyDevice(
        index: i,
        config: d,
        watts: read(d['entity'])?.abs(),
        unit: energyOwnUnit(state(d['entity'] as String)),
      ),
  ];
  devices = [
    for (final d in devices)
      if (d.config['hide_at_zero'] != true || d.live) d,
  ];
  if (config['sort_devices'] != false) {
    // The one using the most first, and the rest as the card lists them.
    final order = [for (var i = 0; i < devices.length; i++) i]
      ..sort((a, b) {
        final by = (devices[b].watts ?? 0).compareTo(devices[a].watts ?? 0);
        return by != 0 ? by : a.compareTo(b);
      });
    devices = [for (final i in order) devices[i]];
  }

  return EnergyFlows(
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
    level: level,
    lowCarbonShare: share,
    outage: outage,
    silent: silent,
    devices: devices,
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

  /// `grid`, `solar`, `battery`, `home`, `low_carbon` or `device:<index>`.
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
/// `low_carbon` or `device:<index>`.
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

  /// For a line whose reading is not in watts, as to a gas meter: whether
  /// anything moves on it. Its dot then keeps a steady pace.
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
  var deviceColumns = (f.devices.length / 2).ceil();
  var columns = 3 + (deviceColumns > 1 ? deviceColumns - 1 : 0);
  while (columns > 3 && columns * leastColumn > room) {
    columns--;
    deviceColumns--;
  }
  final shown = f.devices.take(2 * deviceColumns).toList();
  final rest = f.devices.skip(shown.length).toList();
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
  if (shown.length == 1 && !(f.hasSolar || f.hasLowCarbon)) {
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
        EnergyLine(
          'home>device:${d.index}',
          c == 2
              ? [
                  // Under the home it starts below the home's name.
                  (homeX, above ? midY - r : midY + r + label),
                  (homeX, above ? topY + r : bottomY - r),
                ]
              : [
                  (leaves(laneOf(c, above)), midY + laneOf(c, above)),
                  (cx(c), midY + laneOf(c, above)),
                  (cx(c), above ? topY + r : bottomY - r),
                ],
          d.watts ?? 0,
          'device:${d.index}',
          radius: 18,
          on: d.unit == null ? null : d.live,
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
        'device:${d.index}',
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
double energyDotSeconds(double watts, double length, int maxPower) {
  final share = (watts / maxPower).clamp(0, 1);
  final over = (length < 40 ? 40 : length) / 175;
  return (6 - share * 5.25) * math.sqrt(over);
}
