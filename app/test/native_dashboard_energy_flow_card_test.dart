import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_energy.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/entity_store.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/mdi_icon.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/energy_flow_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// The Energy flow card shows live power between the grid, solar, a
/// battery, the home and devices on a native dashboard, as a diagram, as
/// rows or as one row. A tap on a part opens more info for its sensor.

EntityState _sensor(String id, String state, [String unit = 'W']) =>
    EntityState(
      entityId: id,
      state: state,
      attributes: {'unit_of_measurement': unit},
    );

/// The states [values] give, by entity id: a number of watts, or a state
/// with its unit.
EntityState? Function(String) _states(Map<String, Object> values) =>
    (id) => switch (values[id]) {
      null => null,
      final num n => _sensor(id, '$n'),
      final (String, String) own => _sensor(id, own.$1, own.$2),
      final other => EntityState(entityId: id, state: '$other'),
    };

const _grid = 'sensor.grid_power';
const _solar = 'sensor.solar_power';
const _battery = 'sensor.battery_power';
const _level = 'sensor.battery_level';
const _fossil = 'sensor.grid_fossil_fuel_percentage';
const _ac = 'sensor.office_ac_power';
const _washer = 'sensor.washer_power';

/// A card with every part: a grid, solar, a battery with its charge, a
/// low-carbon share and two devices.
Map<String, Object?> get _full => {
  'grid': {'entity': _grid},
  'solar': {'entity': _solar},
  'battery': {'entity': _battery, 'level_entity': _level},
  'low_carbon': {'entity': _fossil},
  'devices': [
    {'entity': _ac, 'name': 'Office AC'},
    {'entity': _washer, 'name': 'Washer'},
  ],
};

/// Early evening: the sun is low and the battery and the grid make up
/// the rest.
const _evening = <String, Object>{
  _grid: 740,
  _solar: 620,
  _battery: 480,
  _level: ('76', '%'),
  _fossil: ('39', '%'),
  _ac: 640,
  _washer: 410,
};

class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}

  /// What Home Assistant's statistics say each meter changed by in each
  /// hour of the period asked for, in kWh for a meter of energy, and the
  /// unit of each meter that is not one of energy.
  Map<String, List<double>> statistics = const {};
  Map<String, String> units = const {};

  /// Home Assistant's Energy settings, or null for none saved yet.
  Map<String, Object?>? prefs;

  /// The fossil part of the grid's energy, in kWh, by hour.
  List<double>? fossil;

  /// The connection is not up: nothing is answered.
  bool down = false;
  final asks = <Map<String, Object?>>[];

  /// The asks of one type.
  List<Map<String, Object?>> asked(String type) => [
    for (final m in asks)
      if (m['type'] == type) m,
  ];

  static const _hour = 3600000;
  static final _base = DateTime(2026, 12, 14).millisecondsSinceEpoch;

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    asks.add(message);
    if (down) return null;
    switch (message['type']) {
      case 'energy/get_prefs':
        return prefs == null
            ? {
                'success': false,
                'error': {'code': 'not_found'},
              }
            : {'success': true, 'result': prefs};
      case 'recorder/statistics_during_period':
        return {
          'success': true,
          'result': {
            for (final id in message['statistic_ids'] as List)
              if (statistics[id] case final changes?)
                id: [
                  for (final (i, change) in changes.indexed)
                    {
                      'start': _base + i * _hour,
                      'end': _base + (i + 1) * _hour,
                      'change': change,
                    },
                ],
          },
        };
      case 'recorder/get_statistics_metadata':
        return {
          'success': true,
          'result': [
            for (final id in message['statistic_ids'] as List)
              if (statistics.containsKey(id))
                {
                  'statistic_id': id,
                  'unit_class': units.containsKey(id) ? 'volume' : 'energy',
                  'statistics_unit_of_measurement': units[id] ?? 'kWh',
                  'display_unit_of_measurement': units[id] ?? 'kWh',
                },
          ],
        };
      case 'energy/fossil_energy_consumption':
        return fossil == null
            ? {'success': false}
            : {
                'success': true,
                'result': {
                  for (final (i, part) in fossil!.indexed)
                    DateTime.fromMillisecondsSinceEpoch(
                      _base + i * _hour,
                    ).toUtc().toIso8601String(): part,
                },
              };
    }
    return null;
  }

  @override
  int subscribe(
    Map<String, Object?> message,
    void Function(Map) onEvent, {
    void Function(String error)? onError,
  }) => 1;

  @override
  void unsubscribe(int handle) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('what a sensor reads', () {
    test('watts by the unit', () {
      expect(energyWatts(_sensor('sensor.a', '640')), 640);
      expect(energyWatts(_sensor('sensor.a', '1.5', 'kW')), 1500);
      expect(energyWatts(_sensor('sensor.a', '0.002', 'MW')), 2000);
      expect(energyWatts(_sensor('sensor.a', '500', 'mW')), .5);
      // No unit is read as watts.
      expect(
        energyWatts(const EntityState(entityId: 'sensor.a', state: '12')),
        12,
      );
      expect(energyWatts(_sensor('sensor.a', 'unavailable')), isNull);
      expect(energyWatts(_sensor('sensor.a', 'charging')), isNull);
      expect(energyWatts(null), isNull);
    });

    test('a unit that is not one of power is the sensor\'s own', () {
      expect(energyOwnUnit(_sensor('sensor.gas', '0.4', 'm³/h')), 'm³/h');
      expect(energyOwnUnit(_sensor('sensor.a', '5', 'kW')), isNull);
      expect(
        energyOwnUnit(const EntityState(entityId: 'sensor.a', state: '5')),
        isNull,
      );
    });

    test('a reading is in watts until kW', () {
      expect(energyPower(740), ('740', 'W'));
      expect(energyPower(999.6), ('1.0', 'kW'));
      expect(energyPower(1879), ('1.9', 'kW'));
      expect(energyPower(1879, decimals: 2), ('1.88', 'kW'));
      expect(energyPower(1879, kiloFrom: 5000), ('1879', 'W'));
      expect(energyPower(40, kiloFrom: 0), ('0.0', 'kW'));
      expect(energyPower(-300), ('300', 'W'));
    });

    test('a card\'s own numbers are held to what it can take', () {
      expect(energyKiloFromOf({}), 1000);
      expect(energyKiloFromOf({'kilo_from': 0}), 0);
      expect(energyKiloFromOf({'kilo_from': -5}), 1000);
      expect(energyMaxPowerOf({'max_power': 12000}), 12000);
      expect(energyMaxPowerOf({'max_power': 3}), 2000);
      expect(energyMaxPowerOf({}), 2000);
      expect(energyKiloDecimalsOf({'kw_decimals': 9}), 3);
      expect(energyLayoutOf({'layout': 'list'}), 'list');
      expect(energyLayoutOf({'layout': 'tall'}), 'flow');
      expect(energyIdleLinesOf({}), 'dim');
      expect(energyIdleLinesOf({'idle_lines': 'hide'}), 'hide');
      // Lines 2 thick and rings 3, from 1 to 8.
      expect((energyLineWidthOf({}), energyCircleWidthOf({})), (2, 3));
      expect(energyLineWidthOf({'line_width': 4}), 4);
      expect(energyLineWidthOf({'line_width': 40}), 8);
      expect(energyCircleWidthOf({'circle_width': 0}), 1);
      expect(energyCircleWidthOf({'circle_width': 'thick'}), 3);
    });

    test('a battery\'s icon follows its charge', () {
      expect(energyBatteryIcon(76), 'mdi:battery-80');
      expect(energyBatteryIcon(100), 'mdi:battery');
      expect(energyBatteryIcon(3), 'mdi:battery-10');
      expect(energyBatteryIcon(54, charging: true), 'mdi:battery-charging-50');
      expect(energyBatteryIcon(null), 'mdi:battery');
    });

    test('a card reads the sensors of every part and device', () {
      expect(energyEntityIds(_full), {
        _grid,
        _solar,
        _battery,
        _level,
        _fossil,
        _ac,
        _washer,
      });
      expect(
        energyEntityIds({
          'grid': {
            'entity': _grid,
            'return_entity': 'sensor.back',
            'outage_entity': 'binary_sensor.grid',
            'detail': 'sensor.volts',
          },
          'devices': [
            {'entity': _ac, 'detail': 'sensor.temp'},
            {'name': 'No sensor'},
          ],
        }),
        {
          _grid,
          'sensor.back',
          'binary_sensor.grid',
          'sensor.volts',
          _ac,
          'sensor.temp',
        },
      );
      expect(energyIsSetUp({}), isFalse);
      expect(
        energyIsSetUp({
          'home': {'entity': 'sensor.home'},
        }),
        isFalse,
      );
      expect(
        energyIsSetUp({
          'solar': {'entity': _solar},
        }),
        isTrue,
      );
    });
  });

  group('the power on each line', () {
    test('the sun, the battery and the grid run the home', () {
      final f = energyFlows(_full, _states(_evening));
      expect(
        (f.hasGrid, f.hasSolar, f.hasBattery, f.hasLowCarbon),
        (true, true, true, true),
      );
      expect((f.solarToHome, f.batteryToHome, f.gridToHome), (620, 480, 740));
      expect((f.solarToGrid, f.solarToBattery), (0, 0));
      expect((f.gridToBattery, f.batteryToGrid), (0, 0));
      expect(f.home, 1840);
      expect(f.level, 76);
      // 39% fossil is 61% low-carbon.
      expect(f.lowCarbonShare, closeTo(.61, 1e-9));
      expect(f.lowCarbon, closeTo(451.4, 1e-9));
      expect(f.exporting, isFalse);
      expect(f.batteryCharging, isFalse);
      expect(f.silent, isEmpty);
    });

    test('the sun runs the home, fills the battery and sends the rest out', () {
      final f = energyFlows(
        _full,
        _states({..._evening, _solar: 4100, _grid: -1300, _battery: -1600}),
      );
      expect(
        (f.solarToHome, f.solarToBattery, f.solarToGrid),
        (1200, 1600, 1300),
      );
      expect((f.gridToHome, f.batteryToHome), (0, 0));
      expect(f.home, 1200);
      expect(f.exporting, isTrue);
      expect(f.batteryCharging, isTrue);
      // Nothing comes from the grid, so none of it is low-carbon.
      expect(f.lowCarbon, 0);
    });

    test('the grid fills the battery where the sun does not', () {
      final f = energyFlows(
        _full,
        _states({..._evening, _solar: 200, _grid: 1700, _battery: -600}),
      );
      expect((f.solarToBattery, f.gridToBattery), (200, 400));
      expect((f.solarToHome, f.gridToHome), (0, 1300));
      expect(f.home, 1300);
    });

    test('the battery sends out what the sun cannot', () {
      final f = energyFlows(
        _full,
        _states({..._evening, _solar: 500, _grid: -2000, _battery: 2500}),
      );
      expect((f.solarToGrid, f.batteryToGrid), (500, 1500));
      expect((f.solarToHome, f.batteryToHome), (0, 1000));
      expect(f.home, 1000);
    });

    test('a sensor that reads the other way is flipped', () {
      final f = energyFlows({
        'grid': {'entity': _grid, 'invert': true},
        'battery': {'entity': _battery, 'invert': true},
      }, _states({_grid: -900, _battery: -300}));
      expect((f.fromGrid, f.toGrid), (900, 0));
      expect((f.discharging, f.charging), (300, 0));
      expect(f.home, 1200);
    });

    test('a sensor each way', () {
      // The card on a battery with one sensor out and one in, as an
      // EcoFlow panel has.
      final config = {
        'grid': {'entity': _grid, 'return_entity': 'sensor.grid_return'},
        'battery': {'entity': _battery, 'charging_entity': 'sensor.charging'},
      };
      var f = energyFlows(
        config,
        _states({
          _grid: 1879,
          'sensor.grid_return': 0,
          _battery: 0,
          'sensor.charging': 600,
        }),
      );
      expect((f.fromGrid, f.toGrid), (1879, 0));
      expect((f.charging, f.discharging), (600, 0));
      expect((f.gridToBattery, f.gridToHome), (600, 1279));
      f = energyFlows(
        config,
        _states({
          _grid: 0,
          'sensor.grid_return': 250,
          _battery: 1340,
          'sensor.charging': 0,
        }),
      );
      expect((f.batteryToGrid, f.batteryToHome), (250, 1090));
      // Only the second sensor set still makes the part.
      f = energyFlows({
        'battery': {'charging_entity': 'sensor.charging'},
      }, _states({'sensor.charging': 600}));
      expect(f.hasBattery, isTrue);
      expect(f.charging, 600);
    });

    test('an outage stops the grid', () {
      Map<String, Object?> config([Object? state]) => {
        'grid': {
          'entity': _grid,
          'outage_entity': 'binary_sensor.grid_available',
          'outage_state': ?state,
        },
        'battery': {'entity': _battery},
      };
      EntityState? Function(String) at(String available) => _states({
        _grid: 12,
        _battery: 1340,
        'binary_sensor.grid_available': available,
      });
      // Off is the outage until the card names another state.
      var f = energyFlows(config(), at('off'));
      expect(f.outage, isTrue);
      expect((f.fromGrid, f.gridToHome, f.home), (0, 0, 1340));
      expect(energyFlows(config(), at('on')).outage, isFalse);
      expect(energyFlows(config('on'), at('on')).outage, isTrue);
      // Off typed without quotes arrives as false.
      expect(energyFlows(config(false), at('off')).outage, isTrue);
      expect(energyFlows(config(true), at('on')).outage, isTrue);
      expect(energyFlows(config('problem'), at('problem')).outage, isTrue);
    });

    test('the home\'s own sensor is what the home reads', () {
      final f = energyFlows({
        ..._full,
        'home': {'entity': 'sensor.home_power'},
      }, _states({..._evening, 'sensor.home_power': 1790}));
      expect(f.home, 1790);
      // Its ring still splits by what reaches it.
      expect((f.solarToHome, f.batteryToHome, f.gridToHome), (620, 480, 740));
    });

    test('a sensor with the low-carbon share itself', () {
      final f = energyFlows({
        'grid': {'entity': _grid},
        'low_carbon': {'entity': _fossil, 'invert': true},
      }, _states({_grid: 1000, _fossil: ('61', '%')}));
      expect(f.lowCarbonShare, closeTo(.61, 1e-9));
      expect(f.lowCarbon, closeTo(610, 1e-9));
    });

    test('a sensor with nothing to say leaves its part silent', () {
      final f = energyFlows(
        {
          ..._full,
          'home': {'entity': 'sensor.home_power'},
        },
        _states({
          _grid: 'unavailable',
          _battery: 480,
          _fossil: 'unknown',
          _ac: 640,
        }),
      );
      // Solar's and the home's sensors have no state at all.
      expect(f.silent, {'grid', 'solar', 'home', 'low_carbon'});
      expect((f.fromGrid, f.solar), (0, 0));
      expect(f.home, 480);
      expect(f.hasLowCarbon, isTrue);
      expect(f.devices.map((d) => d.watts), [640, null]);
    });

    test('devices: the one using the most first', () {
      Map<String, Object?> config([Map<String, Object?> more = const {}]) => {
        'grid': {'entity': _grid},
        'devices': [
          {'entity': 'sensor.a'},
          {'entity': 'sensor.b', 'hide_at_zero': true},
          {'entity': 'sensor.c'},
          {'entity': 'sensor.d'},
        ],
        ...more,
      };
      final read = _states({
        _grid: 2000,
        'sensor.a': 287,
        'sensor.b': 0,
        'sensor.c': 707,
        'sensor.d': 0,
      });
      // By power, the hidden one out and the rest as listed.
      expect(energyFlows(config(), read).devices.map((d) => d.entity), [
        'sensor.c',
        'sensor.a',
        'sensor.d',
      ]);
      expect(energyFlows(config(), read).devices.map((d) => d.index), [
        2,
        0,
        3,
      ]);
      expect(
        energyFlows(
          config({'sort_devices': false}),
          read,
        ).devices.map((d) => d.entity),
        ['sensor.a', 'sensor.c', 'sensor.d'],
      );
      // No more than eight.
      final many = energyFlows({
        'grid': {'entity': _grid},
        'devices': [
          for (var i = 0; i < 12; i++) {'entity': 'sensor.d$i'},
        ],
      }, _states({}));
      expect(many.devices, hasLength(energyMaxDevices));
    });

    test('devices: hide_below hides idle standby power below the threshold', () {
      final config = <String, Object?>{
        'grid': {'entity': _grid},
        'devices': [
          {'entity': 'sensor.ev_idle', 'hide_below': 5},
          {'entity': 'sensor.ev_active_kw', 'hide_below': 5},
          {'entity': 'sensor.ev_exact', 'hide_below': 5},
          {'entity': 'sensor.ev_missing', 'hide_below': 5},
          {'entity': 'sensor.ev_disabled', 'hide_below': 0, 'hide_at_zero': true},
        ],
        'sort_devices': false,
      };
      final read = _states({
        _grid: 8000,
        'sensor.ev_idle': ('0.004', 'kW'),
        'sensor.ev_active_kw': ('7.2', 'kW'),
        'sensor.ev_exact': 5,
        'sensor.ev_missing': 'unavailable',
        'sensor.ev_disabled': 0,
      });
      expect(energyFlows(config, read).devices.map((d) => d.entity), [
        'sensor.ev_active_kw',
        'sensor.ev_exact',
        'sensor.ev_disabled',
      ]);

      // Over a period, energy meters compare watt hours against hide_below.
      final period = energyFlows(
        {
          'grid': {'entity': _grid},
          'devices': [
            {'entity': 'sensor.ev_standby_energy', 'hide_below': 100},
            {'entity': 'sensor.ev_charged_energy', 'hide_below': 100},
          ],
          'period': statisticPeriodOf('today'),
          'sort_devices': false,
        },
        _states({}),
        over: const EnergyPeriod(
          meters: EnergyMeters(
            fromGrid: [_grid],
            devices: ['sensor.ev_standby_energy', 'sensor.ev_charged_energy'],
          ),
          rows: {
            _grid: {0: 12.0},
            'sensor.ev_standby_energy': {0: 0.08},
            'sensor.ev_charged_energy': {0: 0.15},
          },
          energy: {
            _grid,
            'sensor.ev_standby_energy',
            'sensor.ev_charged_energy',
          },
        ),
      );
      expect(period.devices.map((d) => d.entity), ['sensor.ev_charged_energy']);
    });

    test('a gas meter keeps its own unit', () {
      final f = energyFlows({
        'grid': {'entity': _grid},
        'devices': [
          {'entity': 'sensor.gas_flow'},
          {'entity': _ac},
        ],
      }, _states({_grid: 900, 'sensor.gas_flow': ('0.4', 'm³/h'), _ac: 640}));
      final gas = f.devices.firstWhere((d) => d.entity == 'sensor.gas_flow');
      expect((gas.watts, gas.unit), (.4, 'm³/h'));
      // Under half a watt is nothing, and under half a cubic meter is not.
      expect(gas.live, isTrue);
      final line = energyLayout(
        f,
        366,
      ).lines.firstWhere((l) => l.key == 'home>device:0');
      expect(line.on, isTrue);
      expect(line.live, isTrue);
    });
  });

  group('the diagram', () {
    EnergyNode node(EnergyLayout lay, String key) =>
        lay.nodes.firstWhere((n) => n.key == key);

    test('three columns: the grid, solar over the battery, the home', () {
      final f = energyFlows(_full, _states(_evening));
      final lay = energyLayout(f, 366);
      expect(lay.width, closeTo(366, 1e-9));
      expect(lay.column, closeTo(122, 1e-9));
      expect(lay.circle, 76);
      // Three rows of circles with a name over the top one and under the
      // others: 6 rows of the grid with the card's own room.
      expect(lay.height, 18 + 76 + 39 + 76 + 39 + 76 + 18);
      expect(lay.rest, isEmpty);
      final grid = node(lay, 'grid'), home = node(lay, 'home');
      final solar = node(lay, 'solar'), battery = node(lay, 'battery');
      expect(grid.x, lessThan(solar.x));
      expect(solar.x, lessThan(home.x));
      expect(solar.x, battery.x);
      expect(grid.y, home.y);
      expect(solar.y, lessThan(home.y));
      expect(battery.y, greaterThan(home.y));
      expect(solar.labelAbove, isTrue);
      expect(home.labelAbove, isFalse);
      // The low-carbon share over the grid, and the two devices over and
      // under the home.
      expect(
        (node(lay, 'low_carbon').x, node(lay, 'low_carbon').y),
        (grid.x, solar.y),
      );
      expect(
        (node(lay, 'device:0').x, node(lay, 'device:0').y),
        (home.x, solar.y),
      );
      expect(
        (node(lay, 'device:1').x, node(lay, 'device:1').y),
        (home.x, battery.y),
      );
      expect(lay.lines.map((l) => l.key), [
        'grid>home',
        'solar>home',
        'solar>grid',
        'battery>home',
        'battery>grid',
        'solar>battery',
        'low_carbon>grid',
        'home>device:0',
        'home>device:1',
      ]);
      expect(
        {
          for (final l in lay.lines)
            if (l.live) l.key,
        },
        {
          'grid>home',
          'solar>home',
          'battery>home',
          'low_carbon>grid',
          'home>device:0',
          'home>device:1',
        },
      );
    });

    test('the line between the grid and the battery runs the way of the '
        'power', () {
      final f = energyFlows(
        _full,
        _states({..._evening, _solar: 0, _grid: 1700, _battery: -600}),
      );
      final keys = energyLayout(f, 366).lines.map((l) => l.key);
      expect(keys, contains('grid>battery'));
      expect(keys, isNot(contains('battery>grid')));
    });

    test('each two more devices take a column while one fits', () {
      Map<String, Object?> config(int devices) => {
        'grid': {'entity': _grid},
        'battery': {'entity': _battery},
        'sort_devices': false,
        'devices': [
          for (var i = 0; i < devices; i++) {'entity': 'sensor.d$i'},
        ],
      };
      EnergyLayout lay(int devices, double room, {bool compact = false}) =>
          energyLayout(
            energyFlows(config(devices), _states({_grid: 1879})),
            room,
            compact: compact,
          );
      // Four devices in a tablet's section: a fourth column of 91.5.
      var four = lay(4, 366);
      expect(four.column, closeTo(91.5, 1e-9));
      expect(four.circle, 68);
      expect(four.rest, isEmpty);
      expect(
        four.nodes.where((n) => n.key.startsWith('device')).map((n) => n.key),
        ['device:0', 'device:1', 'device:2', 'device:3'],
      );
      expect(node(four, 'device:2').x, greaterThan(node(four, 'home').x));
      expect(node(four, 'device:2').y, lessThan(node(four, 'home').y));
      expect(node(four, 'device:3').y, greaterThan(node(four, 'home').y));
      // Home's line to a device of the next column turns once.
      final up = four.lines.firstWhere((l) => l.key == 'home>device:2').points;
      final down = four.lines
          .firstWhere((l) => l.key == 'home>device:3')
          .points;
      expect(up, hasLength(3));
      // The two lines to that column each keep a lane, one over the
      // middle and one under it, so they never lie on one another.
      final home = node(four, 'home');
      expect(up.first.$2, home.y - 6);
      expect(down.first.$2, home.y + 6);
      expect(up[1].$2, up.first.$2);
      expect(down[1].$2, down.first.$2);
      // Each leaves the home's circle on its edge.
      for (final (x, y) in [up.first, down.first]) {
        final dx = x - home.x, dy = y - home.y;
        expect(dx * dx + dy * dy, closeTo(34 * 34, 1e-6));
      }
      // Thicker lines keep further apart.
      final thick = energyLayout(
        energyFlows(config(4), _states({_grid: 1879})),
        366,
        lineWidth: 4,
      );
      expect(
        thick.lines.firstWhere((l) => l.key == 'home>device:2').points.first.$2,
        node(thick, 'home').y - 10,
      );
      // On a phone a fourth column would be under 84 wide: two devices
      // keep their circles and two are left for the chips.
      four = lay(4, 308);
      expect(four.column, closeTo(308 / 3, 1e-9));
      expect(four.rest.map((d) => d.index), [2, 3]);
      // The shorter grid's columns go down to 74.
      expect(lay(4, 296, compact: true).rest, isEmpty);
      expect(lay(4, 277, compact: true).rest, hasLength(2));
      expect(lay(4, 277, compact: true).circle, 64);
      // Wide, every device has a circle and a column is never over 168.
      final wide = lay(8, 1198);
      expect(wide.rest, isEmpty);
      expect(wide.column, 168);
      expect(wide.width, 6 * 168);
      // Three columns past the home's: the nearest takes the lanes
      // farthest from the middle, so no line crosses another.
      double lane(int device) =>
          wide.lines
              .firstWhere((l) => l.key == 'home>device:$device')
              .points
              .first
              .$2 -
          node(wide, 'home').y;
      expect([lane(2), lane(4), lane(6)], [-18, -12, -6]);
      expect([lane(3), lane(5), lane(7)], [18, 12, 6]);
    });

    test('a row with nothing in it is left out', () {
      // The grid and the home alone are one row.
      var lay = energyLayout(
        energyFlows({
          'grid': {'entity': _grid},
        }, _states({_grid: 1320})),
        366,
      );
      expect(lay.height, 76 + 18);
      expect(lay.nodes.map((n) => n.key), ['grid', 'home']);
      // Solar adds the row over it, and no battery leaves out the one
      // under.
      lay = energyLayout(
        energyFlows({
          'grid': {'entity': _grid},
          'solar': {'entity': _solar},
        }, _states({_grid: -820, _solar: 2270})),
        366,
      );
      expect(lay.height, 18 + 76 + 39 + 76 + 18);
      // One device and no solar goes under the home, with the battery.
      lay = energyLayout(
        energyFlows({
          'grid': {'entity': _grid},
          'battery': {'entity': _battery},
          'devices': [
            {'entity': _ac},
          ],
        }, _states({_grid: 1700, _battery: -600, _ac: 640})),
        366,
      );
      expect(lay.height, 76 + 39 + 76 + 18);
      expect(node(lay, 'device:0').y, node(lay, 'battery').y);
    });

    test('rows set on the card spread the circles', () {
      final f = energyFlows(_full, _states(_evening));
      final lay = energyLayout(f, 366, height: 470);
      expect(lay.height, closeTo(470, 1e-9));
      // Less room than it needs leaves it as tall as it is.
      expect(energyLayout(f, 366, height: 200).height, 342);
    });

    test('a dot is faster as the power rises', () {
      expect(energyDotSeconds(0, 175, 5000), 6);
      expect(energyDotSeconds(5000, 175, 5000), .75);
      expect(energyDotSeconds(9000, 175, 5000), .75);
      expect(energyDotSeconds(2500, 175, 5000), closeTo(3.375, 1e-9));
      // Four times as long takes twice the time.
      expect(energyDotSeconds(5000, 700, 5000), closeTo(1.5, 1e-9));
      // At the pace power-flow-card-plus sets until told otherwise:
      // 1.4 kW of its 2 kW crosses in 2.3 seconds.
      expect(
        energyDotSeconds(1400, 175, energyMaxPowerOf({})),
        closeTo(2.325, 1e-9),
      );
    });
  });

  group('energy', () {
    const from = 'sensor.grid_energy_from';
    const to = 'sensor.grid_energy_to';
    const sun = 'sensor.solar_energy';
    const out = 'sensor.battery_energy_out';
    const into = 'sensor.battery_energy_in';
    final meters = <String, Object?>{
      'grid': {'entity': from, 'return_entity': to},
      'solar': {'entity': sun},
      'battery': {'entity': out, 'charging_entity': into},
    };
    // A day as Home Assistant's energy distribution card shows one.
    const day = <String, Object>{
      from: ('6.61', 'kWh'),
      to: ('0', 'kWh'),
      sun: ('1.32', 'kWh'),
      out: ('0.01', 'kWh'),
      into: ('440', 'Wh'),
    };

    test('an energy sensor reads watt hours by its unit', () {
      expect(
        energyWatts(_sensor('sensor.e', '6.61', 'kWh')),
        closeTo(6610, 1e-9),
      );
      expect(energyWatts(_sensor('sensor.e', '440', 'Wh')), 440);
      expect(
        energyWatts(_sensor('sensor.e', '1.2', 'MWh')),
        closeTo(1.2e6, 1e-6),
      );
      expect(
        energyWatts(_sensor('sensor.e', '3.6', 'MJ')),
        closeTo(1000, 1e-9),
      );
      expect(energyIsEnergy(_sensor('sensor.e', '1', 'kWh')), isTrue);
      expect(energyIsEnergy(_sensor('sensor.p', '1', 'kW')), isFalse);
      expect(energyIsEnergy(null), isFalse);
      // An energy unit is one the card adds up, not a unit of its own.
      expect(energyOwnUnit(_sensor('sensor.e', '1', 'kWh')), isNull);
      expect(energyOwnUnit(_sensor('sensor.gas', '1', 'm³')), 'm³');
    });

    test('energy is written in kWh, finer under 10', () {
      (String, String) write(double wh, {int decimals = 1}) =>
          energyPower(wh, energy: true, decimals: decimals);
      expect(write(440), ('0.44', 'kWh'));
      expect(write(7500), ('7.50', 'kWh'));
      expect(write(36300), ('36.3', 'kWh'));
      // From 100 kWh on a decimal fewer, as Home Assistant writes it.
      expect(write(124000), ('124', 'kWh'));
      expect(write(124000, decimals: 2), ('124.0', 'kWh'));
      expect(write(6), ('0.01', 'kWh'));
      // None is a plain 0, and so is what rounds to none.
      expect(write(0), ('0', 'kWh'));
      expect(write(4), ('0', 'kWh'));
      // The threshold of kW does not apply: 440 Wh is not written in Wh.
      expect(energyPower(440, energy: true, kiloFrom: 10000).$2, 'kWh');
      expect(write(7500, decimals: 0), ('7.5', 'kWh'));
      expect(write(36300, decimals: 0), ('36', 'kWh'));
    });

    test('energy sensors make a card of energy', () {
      final f = energyFlows(meters, _states(day));
      expect(f.energy, isTrue);
      expect(f.fromGrid, closeTo(6610, 1e-9));
      expect(f.solar, closeTo(1320, 1e-9));
      expect(f.charging, 440);
      expect(f.discharging, closeTo(10, 1e-9));
      expect(f.solarToBattery, 440);
      expect(f.solarToHome, closeTo(880, 1e-9));
      expect(f.batteryToHome, closeTo(10, 1e-9));
      expect(f.gridToHome, closeTo(6610, 1e-9));
      expect(f.home, closeTo(7500, 1e-9));
      expect(f.onLines, closeTo(7940, 1e-9));
      // Both ways at once: it charged more than it gave.
      expect(f.batteryCharging, isTrue);
      expect(energyFlows(_full, _states(_evening)).energy, isFalse);
    });

    test('a device keeps what its own sensor measures', () {
      // An energy meter on a card of power, and a power sensor on a card
      // of energy.
      final power = energyFlows({
        'grid': {'entity': _grid},
        'devices': [
          {'entity': 'sensor.car_energy'},
        ],
      }, _states({_grid: 740, 'sensor.car_energy': ('7.2', 'kWh')}));
      expect(power.energy, isFalse);
      expect(power.devices.single.energy, isTrue);
      expect(power.devices.single.watts, closeTo(7200, 1e-9));
      final line = energyLayout(power, 400).lines.last;
      expect(line.key, 'home>device:0');
      // Its dot keeps a steady pace: watt hours are no watts.
      expect(line.on, isTrue);
      final energy = energyFlows({
        ...meters,
        'devices': [
          {'entity': _ac},
          {'entity': 'sensor.car_energy'},
        ],
      }, _states({...day, _ac: 640, 'sensor.car_energy': ('7.2', 'kWh')}));
      expect(energy.devices.map((d) => d.energy), [true, false]);
      final lines = energyLayout(energy, 400).lines;
      expect(lines.firstWhere((l) => l.key == 'home>device:1').on, isNull);
      expect(lines.firstWhere((l) => l.key == 'home>device:0').on, isTrue);
    });

    test('a period and where its meters come from', () {
      expect(energyPeriodOf(meters), isNull);
      expect(energyPeriodName(meters), 'now');
      final today = {...meters, 'period': statisticPeriodOf('today')};
      expect(energyPeriodOf(today), {
        'calendar': {'period': 'day'},
      });
      expect(energyPeriodName(today), 'today');
      expect(
        energyPeriodName({
          'period': {
            'rolling_window': {
              'duration': {'hours': 6},
            },
          },
        }),
        'custom',
      );
      // Home Assistant's meters only count up, so they always have a
      // period: today unless the card names another.
      expect(energySourceOf(meters), 'card');
      expect(energySourceOf({'source': 'energy'}), 'energy');
      expect(energyPeriodName({'source': 'energy'}), 'today');
      expect(
        energyPeriodName({
          'source': 'energy',
          'period': statisticPeriodOf('last_week'),
        }),
        'last_week',
      );
      expect(energyIsSetUp({'source': 'energy'}), isTrue);
      // The question changes with the period and the meters, not with a
      // name or a color.
      expect(
        energyPeriodQuestion(today),
        energyPeriodQuestion({
          ...today,
          'solar': {'entity': sun, 'name': 'Roof', 'color': 'red'},
        }),
      );
      expect(
        energyPeriodQuestion(today),
        isNot(
          energyPeriodQuestion({
            ...today,
            'period': statisticPeriodOf('yesterday'),
          }),
        ),
      );
      expect(
        energyPeriodQuestion(today),
        isNot(
          energyPeriodQuestion({
            ...today,
            'solar': {'entity': 'sensor.other'},
          }),
        ),
      );
    });

    test('the meters of the card and of Home Assistant', () {
      final own = energyMetersOf({
        ...meters,
        'home': {'entity': 'sensor.home_energy'},
        'gas': {'entity': 'sensor.gas'},
        'water': {'entity': 'sensor.water'},
        'low_carbon': {'entity': _fossil},
        'devices': [
          {'entity': 'sensor.car_energy'},
        ],
      });
      expect(own.fromGrid, [from]);
      expect(own.toGrid, [to]);
      expect(own.solar, [sun]);
      expect(own.fromBattery, [out]);
      expect(own.toBattery, [into]);
      expect(own.home, 'sensor.home_energy');
      expect(own.gas, ['sensor.gas']);
      expect(own.water, ['sensor.water']);
      expect(own.fossil, _fossil);
      expect(own.gridSign, 0);
      expect(own.ids, {
        from,
        to,
        sun,
        out,
        into,
        'sensor.home_energy',
        'sensor.gas',
        'sensor.water',
        'sensor.car_energy',
      });
      // One meter that counts both ways, and one that counts the other
      // way around.
      final net = energyMetersOf({
        'grid': {'entity': 'sensor.net'},
        'battery': {'entity': 'sensor.bat', 'invert': true},
      });
      expect((net.gridSign, net.batterySign), (1, -1));
      expect(net.toGrid, isEmpty);

      // Home Assistant's Energy settings, as it keeps them now and as it
      // kept a grid before, with several sources of a kind.
      final prefs = {
        'energy_sources': [
          {
            'type': 'grid',
            'stat_energy_from': 'sensor.import',
            'stat_energy_to': 'sensor.export',
          },
          {
            'type': 'grid',
            'flow_from': [
              {'stat_energy_from': 'sensor.import_2'},
            ],
            'flow_to': [
              {'stat_energy_to': 'sensor.export_2'},
            ],
          },
          {'type': 'solar', 'stat_energy_from': 'sensor.roof'},
          {'type': 'solar', 'stat_energy_from': 'sensor.garage'},
          {
            'type': 'battery',
            'stat_energy_from': 'sensor.bat_out',
            'stat_energy_to': 'sensor.bat_in',
          },
          {
            'type': 'battery',
            'stat_energy_from_grid': 'sensor.b2_from_grid',
            'stat_energy_from_solar': 'sensor.b2_from_solar',
            'stat_energy_to_home': 'sensor.b2_to_home',
            'stat_energy_to_grid': 'sensor.b2_to_grid',
          },
          {'type': 'home', 'stat_energy_to': 'sensor.house'},
          {'type': 'gas', 'stat_energy_from': 'sensor.gas_meter'},
          {'type': 'water', 'stat_energy_from': 'sensor.water_meter'},
          {'type': 'heat', 'stat_energy_from': 'sensor.heat'},
        ],
        'device_consumption': [
          {'stat_consumption': 'sensor.oven'},
        ],
      };
      final theirs = energyMetersOf({
        'source': 'energy',
        // The card's own sensors stand aside, but for its devices and the
        // fossil fuel percentage.
        ...meters,
        'low_carbon': {'entity': _fossil},
        'devices': [
          {'entity': 'sensor.car_energy'},
        ],
      }, prefs: prefs);
      expect(theirs.fromGrid, ['sensor.import', 'sensor.import_2']);
      expect(theirs.toGrid, ['sensor.export', 'sensor.export_2']);
      expect(theirs.solar, ['sensor.roof', 'sensor.garage']);
      expect(theirs.fromBattery, [
        'sensor.bat_out',
        'sensor.b2_to_home',
        'sensor.b2_to_grid',
      ]);
      expect(theirs.toBattery, [
        'sensor.bat_in',
        'sensor.b2_from_grid',
        'sensor.b2_from_solar',
      ]);
      expect(theirs.home, 'sensor.house');
      expect(theirs.gas, ['sensor.gas_meter']);
      expect(theirs.water, ['sensor.water_meter']);
      expect(theirs.fossil, _fossil);
      expect(theirs.devices, ['sensor.car_energy']);
      expect(theirs.any, isTrue);
      // Settings never saved hold nothing.
      expect(energyMetersOf({'source': 'energy'}, prefs: {}).any, isFalse);
    });

    test('when a period starts and ends', () {
      // A Wednesday.
      final now = DateTime(2026, 12, 16, 15, 30);
      (DateTime, DateTime)? range(String name) =>
          switch (energyPeriodRange(statisticPeriodOf(name), now)) {
            null => null,
            final r => (r.start, r.end),
          };
      expect(range('today'), (DateTime(2026, 12, 16), DateTime(2026, 12, 17)));
      expect(range('yesterday'), (
        DateTime(2026, 12, 15),
        DateTime(2026, 12, 16),
      ));
      // A week starts on Monday, as a Statistic card's.
      expect(range('this_week'), (
        DateTime(2026, 12, 14),
        DateTime(2026, 12, 21),
      ));
      expect(range('last_week'), (
        DateTime(2026, 12, 7),
        DateTime(2026, 12, 14),
      ));
      expect(range('this_month'), (DateTime(2026, 12), DateTime(2027)));
      expect(range('last_month'), (DateTime(2026, 11), DateTime(2026, 12)));
      expect(range('this_year'), (DateTime(2026), DateTime(2027)));
      expect(range('last_year'), (DateTime(2025), DateTime(2026)));
      expect(
        energyPeriodRange({
          'rolling_window': {
            'duration': {'hours': 6},
          },
        }, now),
        (start: DateTime(2026, 12, 16, 9, 30), end: now),
      );
      expect(
        energyPeriodRange({
          'fixed_period': {
            'start_time': '2026-12-01T00:00:00',
            'end_time': '2026-12-04T00:00:00',
          },
        }, now),
        (start: DateTime(2026, 12), end: DateTime(2026, 12, 4)),
      );
      expect(
        energyPeriodRange({'rolling_window': <String, Object?>{}}, now),
        isNull,
      );
      expect(energyPeriodRange({}, now), isNull);

      // Rows of an hour up to three days, of a day up to five weeks, and
      // of a month for whole months beyond.
      String bucket(String name) => switch (range(name)!) {
        (final start, final end) => energyBucketOf(start, end),
      };
      expect(bucket('today'), 'hour');
      expect(bucket('this_week'), 'day');
      expect(bucket('this_month'), 'day');
      expect(bucket('this_year'), 'month');
      expect(energyBucketOf(DateTime(2026, 12), DateTime(2026, 12, 4)), 'hour');
      expect(energyBucketOf(DateTime(2026, 12), DateTime(2026, 12, 5)), 'day');
      expect(
        energyBucketOf(DateTime(2026, 10, 3), DateTime(2026, 12, 3)),
        'day',
      );
    });

    test('one row is split as Home Assistant splits it', () {
      // Solar covers the home and the rest goes to the grid.
      var s = energySplit(solar: 5, toGrid: 3);
      expect((s.usedSolar, s.solarToGrid, s.usedTotal), (2, 3, 2));
      // Solar charges the battery before it goes to the grid.
      s = energySplit(solar: 5, toGrid: 2, toBattery: 2);
      expect((s.solarToBattery, s.solarToGrid, s.usedSolar), (2, 2, 1));
      // What the grid gives beyond what the home uses charges the battery.
      s = energySplit(fromGrid: 4, toBattery: 3);
      expect((s.gridToBattery, s.usedGrid, s.usedTotal), (3, 1, 1));
      // The battery gives the grid what solar did not.
      s = energySplit(solar: 1, fromBattery: 3, toGrid: 2);
      expect((s.solarToGrid, s.batteryToGrid, s.usedBattery), (1, 1, 2));
      // The home takes solar first, then the battery, then the grid.
      s = energySplit(solar: 1, fromBattery: 2, fromGrid: 4);
      expect(
        (s.usedSolar, s.usedBattery, s.usedGrid, s.usedTotal),
        (1, 2, 4, 7),
      );
      // The home's own meter says what it used.
      s = energySplit(fromGrid: 4, usedTotal: 3);
      expect((s.usedGrid, s.usedTotal), (3, 3));
      // A meter that ran backwards counts as nothing.
      s = energySplit(fromGrid: -1, solar: 2);
      expect((s.usedGrid, s.usedSolar), (0, 2));
    });

    test('a period adds up its rows, each split on its own', () {
      final config = {...meters, 'period': statisticPeriodOf('today')};
      // At noon solar feeds the grid. At night the grid charges the
      // battery. Added up first, solar would seem to charge it.
      final f = energyFlows(
        config,
        _states({}),
        over: EnergyPeriod(
          meters: energyMetersOf(config),
          rows: {
            sun: {12: 5.0},
            to: {12: 4.0},
            from: {12: 0.0, 23: 3.5},
            into: {23: 3.0},
            out: {12: 0.0, 23: 0.0},
          },
        ),
      );
      expect(f.energy, isTrue);
      expect(f.solar, 5000);
      expect(f.toGrid, 4000);
      expect(f.fromGrid, 3500);
      expect(f.charging, 3000);
      expect(f.solarToGrid, 4000);
      expect(f.solarToBattery, 0);
      expect(f.gridToBattery, 3000);
      expect(f.solarToHome, 1000);
      expect(f.gridToHome, 500);
      expect(f.home, 1500);
      expect(f.silent, isEmpty);
    });

    test('a period is read from the statistics, not the states', () {
      final config = {
        ...meters,
        'grid': {
          'entity': from,
          'return_entity': to,
          'outage_entity': 'binary_sensor.grid',
        },
        'battery': {
          'entity': out,
          'charging_entity': into,
          'level_entity': _level,
        },
        'low_carbon': {'entity': _fossil},
        'gas': {'entity': 'sensor.gas'},
        'devices': [
          {'entity': 'sensor.car_energy'},
          {'entity': 'sensor.pool'},
        ],
        'period': statisticPeriodOf('today'),
      };
      // The meters stand at their lifetime totals, in units of their own.
      final states = _states({
        from: ('18230.4', 'kWh'),
        into: ('900000', 'Wh'),
        'sensor.gas': ('4410', 'm³'),
        'sensor.pool': ('120', 'L'),
        _level: ('76', '%'),
        _fossil: ('80', '%'),
        'binary_sensor.grid': 'off',
      });
      EnergyPeriod period({bool current = true, double? fossil = 2.5}) =>
          EnergyPeriod(
            meters: energyMetersOf(config),
            rows: {
              from: {0: 6.0, 1: .61},
              to: {0: 0.0},
              sun: {0: 1.32},
              out: {0: .01},
              into: {0: .44},
              'sensor.car_energy': {0: 1.0, 1: 2.0},
              'sensor.gas': {0: 3.0, 1: .4},
              'sensor.pool': {1: 40.0},
            },
            energy: {from, to, sun, out, into, 'sensor.car_energy'},
            units: {'sensor.gas': 'm³'},
            fossil: fossil,
            current: current,
          );
      final f = energyFlows(config, states, over: period());
      expect(f.energy, isTrue);
      // Energy comes in kWh whatever the sensor's own unit.
      expect(f.fromGrid, closeTo(6610, 1e-9));
      expect(f.charging, closeTo(440, 1e-9));
      expect(f.home, closeTo(7500, 1e-9));
      // What the grid gave less its fossil part.
      expect(f.lowCarbonShare, closeTo((6.61 - 2.5) / 6.61, 1e-9));
      expect(f.level, 76);
      // An outage now takes nothing from what the period counted.
      expect(f.outage, isTrue);
      expect(f.fromGrid, closeTo(6610, 1e-9));
      expect(f.devices.map((d) => (d.entity, d.watts, d.unit, d.energy)), [
        ('sensor.car_energy', 3000.0, null, true),
        // With no record of its unit at Home Assistant, its sensor's.
        ('sensor.pool', 40.0, 'L', false),
      ]);
      expect(f.gas!.part, 'gas');
      expect(f.gas!.watts, closeTo(3.4, 1e-9));
      expect(
        (f.gas!.unit, f.gas!.energy, f.gas!.entity),
        ('m³', false, 'sensor.gas'),
      );
      expect(f.water, isNull);
      // A sensor of the low-carbon share is the part itself.
      final own = energyFlows(
        {
          ...config,
          'low_carbon': {'entity': _fossil, 'invert': true},
        },
        states,
        over: period(),
      );
      expect(own.lowCarbonShare, closeTo(2.5 / 6.61, 1e-9));
      // No answer for it leaves the circle with no number.
      final none = energyFlows(config, states, over: period(fossil: null));
      expect(none.silent, contains('low_carbon'));
      // A period that is over has no charge of now to show.
      expect(
        energyFlows(config, states, over: period(current: false)).level,
        isNull,
      );
      // Until Home Assistant answers there is nothing to show.
      final waiting = energyFlows(
        config,
        states,
        over: EnergyPeriod(meters: energyMetersOf(config)),
      );
      expect(waiting.energy, isTrue);
      expect(waiting.silent, containsAll(['grid', 'solar', 'battery', 'home']));
      expect(waiting.devices.every((d) => d.watts == null), isTrue);
      expect(waiting.gas!.watts, isNull);
    });

    test('one meter that counts both ways, over a period', () {
      final config = {
        'grid': {'entity': 'sensor.net'},
        'period': statisticPeriodOf('today'),
      };
      final f = energyFlows(
        config,
        _states({}),
        over: EnergyPeriod(
          meters: energyMetersOf(config),
          rows: {
            'sensor.net': {0: 2.0, 1: -1.5, 2: .5},
          },
        ),
      );
      expect(f.fromGrid, 2500);
      expect(f.toGrid, 1500);
      // The hour that went to the grid with no solar takes from the home,
      // as on Home Assistant's card.
      expect(f.home, 1000);
    });

    test('gas and water stand by the home and feed it', () {
      final config = {
        'grid': {'entity': _grid},
        'gas': {'entity': 'sensor.gas_flow'},
        'water': {'entity': 'sensor.water_flow'},
        'devices': [
          {'entity': _ac},
          {'entity': _washer},
        ],
      };
      final f = energyFlows(
        config,
        _states({
          _grid: 740,
          'sensor.gas_flow': ('0.4', 'm³/h'),
          'sensor.water_flow': ('0', 'L/min'),
          _ac: 640,
          _washer: 410,
        }),
      );
      expect(f.feeds.map((d) => (d.key, d.watts, d.unit, d.live)), [
        ('gas', .4, 'm³/h', true),
        ('water', 0.0, 'L/min', false),
      ]);
      final lay = energyLayout(f, 500);
      EnergyNode node(String key) => lay.nodes.firstWhere((n) => n.key == key);
      // Gas over the home and water under it, and the devices one column
      // further out.
      expect(node('gas').x, node('home').x);
      expect(node('gas').y, lessThan(node('home').y));
      expect(node('water').x, node('home').x);
      expect(node('water').y, greaterThan(node('home').y));
      expect(node('device:0').x, greaterThan(node('home').x));
      expect(node('device:1').x, node('device:0').x);
      // Their lines run to the home.
      final gas = lay.lines.firstWhere((l) => l.key == 'gas>home');
      expect(gas.points.first.$2, lessThan(gas.points.last.$2));
      expect(
        gas.points.last.$2,
        closeTo(node('home').y - lay.circle / 2, 1e-9),
      );
      expect((gas.color, gas.live), ('gas', true));
      final water = lay.lines.firstWhere((l) => l.key == 'water>home');
      expect(water.points.first.$2, greaterThan(water.points.last.$2));
      expect(water.live, isFalse);
      expect(lay.lines.any((l) => l.key == 'home>device:0'), isTrue);
      // Water alone stands over the home, as on Home Assistant's card.
      final alone = energyLayout(
        energyFlows({
          'grid': {'entity': _grid},
          'water': {'entity': 'sensor.water_flow'},
        }, _states({_grid: 740, 'sensor.water_flow': ('3', 'L/min')})),
        400,
      );
      expect(
        alone.nodes.firstWhere((n) => n.key == 'water').y,
        lessThan(alone.nodes.firstWhere((n) => n.key == 'home').y),
      );
    });

    test('a dot paces itself by its line\'s share of the energy', () {
      final f = energyFlows(meters, _states(day));
      // The whole of it on one line is the fastest a dot goes, and none
      // of it the slowest.
      expect(energyDotSeconds(f.onLines, 175, f.onLines), closeTo(.75, 1e-9));
      expect(energyDotSeconds(0, 175, f.onLines), closeTo(6, 1e-9));
      expect(
        energyDotSeconds(f.gridToHome, 175, f.onLines),
        lessThan(energyDotSeconds(f.solarToHome, 175, f.onLines)),
      );
      // Nothing on any line divides by nothing.
      expect(energyDotSeconds(0, 175, 0), closeTo(6, 1e-9));
    });
  });

  group('the card', () {
    late Directory dir;
    late NativeDashboardManager manager;
    late _FakeSocket socket;
    final ran = <Map<String, Object?>>[];

    setUpAll(() async {
      final font = FontLoader('Rubik')
        ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
      await font.load();
      dir = await Directory.systemTemp.createTemp('native-dashboards-energy');
      final log = Logger();
      manager = NativeDashboardManager(
        EventBus(),
        CommandRegistry(log),
        log,
        baseUrl: () => '',
        token: () => '',
        language: () => 'en',
        directory: () async => dir,
        socket: socket = _FakeSocket(log),
      );
      await manager.init();
      manager.runKioskAction = (action) async {
        ran.add(action);
        return CommandResult.ok();
      };
    });

    /// Home Assistant says [values], as a number of watts or a state with
    /// its unit.
    void say(Map<String, Object> values) => manager.entities.applyCompressed({
      'a': {
        for (final MapEntry(:key, :value) in values.entries)
          key: switch (value) {
            final num n => {
              's': '$n',
              'a': {'unit_of_measurement': 'W'},
            },
            (final String state, final String unit) => {
              's': state,
              'a': {'unit_of_measurement': unit},
            },
            final other => {'s': '$other', 'a': <String, Object?>{}},
          },
      },
    });

    setUp(() {
      ran.clear();
      socket
        ..statistics = const {}
        ..units = const {}
        ..prefs = null
        ..fossil = null
        ..down = false
        ..asks.clear();
      manager.moreInfo.value = null;
      manager.entities.applyCompressed({
        'r': [for (final s in manager.entities.states) s.entityId],
      });
      say(_evening);
    });

    Future<void> pumpCard(
      WidgetTester tester,
      Map<String, Object?> config, {
      double width = 400,
      double? height,
      Brightness brightness = Brightness.light,
      ScreenClass screen = ScreenClass.regular,
    }) async {
      final card = DashboardCard.fromJson({
        'type': 'energy-flow',
        ...config,
      }, 'c');
      final metrics = DashboardMetrics.of(screen);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness),
          home: Builder(
            builder: (context) => Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: width,
                // The view gives Compact its one row and a card with rows
                // set their height. The others take what they show.
                height:
                    height ??
                    (config['layout'] == 'compact' ? metrics.rowHeight : null),
                child: DashboardCardView(
                  card: card,
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(context),
                    metrics,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    Finder reading(String text) => find.text(text, findRichText: true);

    testWidgets('the diagram names every part with what it reads', (
      tester,
    ) async {
      await pumpCard(tester, _full);
      for (final name in [
        'Grid',
        'Solar',
        'Battery',
        'Home',
        'Low-carbon',
        'Office AC',
        'Washer',
      ]) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      expect(reading('740 W'), findsOneWidget);
      expect(reading('620 W'), findsOneWidget);
      expect(reading('480 W'), findsOneWidget);
      expect(reading('1.8 kW'), findsOneWidget);
      expect(reading('451 W'), findsOneWidget);
      expect(reading('640 W'), findsOneWidget);
      expect(reading('410 W'), findsOneWidget);
      // The battery's charge over its icon.
      expect(find.text('76%'), findsOneWidget);
      // Power comes from the grid and out of the battery.
      expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
      expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsNothing);
      // Three rows of circles: 6 rows of the grid.
      expect(tester.getSize(find.byType(EnergyFlowCard)).height, 374);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the diagram follows the sensors', (tester) async {
      await pumpCard(tester, _full);
      say({_solar: 4100, _grid: -1300, _battery: -1600});
      await tester.pump();
      expect(reading('4.1 kW'), findsOneWidget);
      expect(reading('1.3 kW'), findsOneWidget);
      expect(reading('1.6 kW'), findsOneWidget);
      expect(reading('1.2 kW'), findsOneWidget);
      // To the grid and into the battery.
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);
      expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a part with no sensor is left out', (tester) async {
      await pumpCard(tester, {
        'grid': {'entity': _grid, 'name': 'SHP2'},
        'battery': {'entity': _battery, 'name': 'DPU'},
      });
      expect(find.text('SHP2'), findsOneWidget);
      expect(find.text('DPU'), findsOneWidget);
      expect(find.text('Solar'), findsNothing);
      expect(find.text('Low-carbon'), findsNothing);
      // The grid's row and the battery's under it.
      expect(
        tester.getSize(find.byType(EnergyFlowCard)).height,
        32 + 76 + 39 + 76 + 18,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('both grid directions, a detail and a title', (tester) async {
      say({'sensor.grid_return': 350, 'sensor.solar_today': ('18.4', 'kWh')});
      await pumpCard(tester, {
        ..._full,
        'title': 'Energy',
        'grid': {
          'entity': _grid,
          'return_entity': 'sensor.grid_return',
          'both_directions': true,
        },
        'solar': {'entity': _solar, 'detail': 'sensor.solar_today'},
      });
      expect(find.text('Energy'), findsOneWidget);
      expect(reading('350 W'), findsOneWidget);
      expect(reading('740 W'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
      expect(find.text('18.4 kWh'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an outage leaves the grid with no reading', (tester) async {
      say({'binary_sensor.grid_available': 'off', _grid: 0});
      await pumpCard(tester, {
        'grid': {
          'entity': _grid,
          'outage_entity': 'binary_sensor.grid_available',
        },
        'battery': {'entity': _battery},
      });
      expect(find.text('Grid'), findsOneWidget);
      // The battery's and the home's, and none for the grid.
      expect(reading('480 W'), findsNWidgets(2));
      expect(reading('0 W'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a sensor with nothing to say shows no number', (tester) async {
      say({_solar: 'unavailable'});
      await pumpCard(tester, _full);
      expect(find.text('Solar'), findsOneWidget);
      expect(reading('620 W'), findsNothing);
      expect(reading('0 W'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('devices with no column are chips under the diagram', (
      tester,
    ) async {
      say({'sensor.fridge_power': 120, 'sensor.dishwasher_power': 0});
      final config = {
        ..._full,
        'devices': [
          {'entity': _ac, 'name': 'Office AC'},
          {'entity': _washer, 'name': 'Washer'},
          {'entity': 'sensor.fridge_power', 'name': 'Fridge'},
          {'entity': 'sensor.dishwasher_power', 'name': 'Dishwasher'},
        ],
      };
      // A phone's width has three columns.
      await pumpCard(tester, config, width: 342);
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(top('Fridge'), greaterThan(top('Battery')));
      expect(top('Dishwasher'), greaterThan(top('Battery')));
      expect(top('Washer'), lessThan(top('Fridge')));
      expect(find.text('120 W'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // A section's width has a fourth, and every device a circle.
      await pumpCard(tester, config);
      expect(top('Fridge'), lessThan(top('Home')));
      expect(reading('120 W'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a gas meter shows its own number and unit', (tester) async {
      say({'sensor.gas_flow': ('0.4', 'm³/h')});
      await pumpCard(tester, {
        'grid': {'entity': _grid},
        'devices': [
          {'entity': 'sensor.gas_flow', 'name': 'Gas', 'icon': 'mdi:fire'},
        ],
      });
      expect(find.text('Gas'), findsOneWidget);
      expect(reading('0.4 m³/h'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('energy sensors read in kWh', (tester) async {
      say({
        'sensor.grid_energy_from': ('6.61', 'kWh'),
        'sensor.grid_energy_to': ('0', 'kWh'),
        'sensor.solar_energy': ('1.32', 'kWh'),
        'sensor.battery_energy_out': ('0.01', 'kWh'),
        'sensor.battery_energy_in': ('440', 'Wh'),
        'sensor.car_energy': ('36.3', 'kWh'),
      });
      final config = {
        'grid': {
          'entity': 'sensor.grid_energy_from',
          'return_entity': 'sensor.grid_energy_to',
        },
        'solar': {'entity': 'sensor.solar_energy'},
        'battery': {
          'entity': 'sensor.battery_energy_out',
          'charging_entity': 'sensor.battery_energy_in',
          'level_entity': _level,
        },
        'devices': [
          {'entity': 'sensor.car_energy', 'name': 'Car'},
        ],
      };
      await pumpCard(tester, config);
      expect(reading('6.61 kWh'), findsOneWidget);
      expect(reading('1.32 kWh'), findsOneWidget);
      // The battery shows what went in and what came out.
      expect(reading('0.44 kWh'), findsOneWidget);
      expect(reading('0.01 kWh'), findsOneWidget);
      expect(reading('7.50 kWh'), findsOneWidget);
      expect(reading('36.3 kWh'), findsOneWidget);
      expect(find.text('76%'), findsOneWidget);
      // The bolt is for a battery that charges now.
      expect(
        tester
            .widgetList<MdiIcon>(find.byType(MdiIcon))
            .map((i) => i.name)
            .where((n) => n.startsWith('mdi:battery')),
        ['mdi:battery-80'],
      );
      expect(socket.asks, isEmpty);
      // The rows and the one row write the same.
      await pumpCard(tester, {...config, 'layout': 'list'});
      expect(reading('7.50 kWh'), findsOneWidget);
      expect(reading('0.44 kWh'), findsOneWidget);
      expect(reading('0.01 kWh'), findsOneWidget);
      await pumpCard(tester, {...config, 'layout': 'compact'}, width: 400);
      expect(find.text('7.50 kWh'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a period shows what the meters counted over it', (
      tester,
    ) async {
      // The meters stand at their lifetime totals.
      say({
        'sensor.grid_energy_from': ('182.4', 'kWh'),
        'sensor.grid_energy_to': ('12', 'kWh'),
        'sensor.solar_energy': ('5400', 'kWh'),
        'sensor.car_energy': ('2100', 'kWh'),
        'sensor.gas': ('4410', 'm³'),
      });
      socket
        ..statistics = {
          'sensor.grid_energy_from': [6, .61],
          'sensor.grid_energy_to': [0, 0],
          'sensor.solar_energy': [1.32],
          'sensor.car_energy': [1, 2],
          'sensor.gas': [3, .4],
        }
        ..units = {'sensor.gas': 'm³'}
        ..fossil = [2, .5];
      final config = {
        'grid': {
          'entity': 'sensor.grid_energy_from',
          'return_entity': 'sensor.grid_energy_to',
        },
        'solar': {'entity': 'sensor.solar_energy'},
        'low_carbon': {'entity': _fossil},
        'gas': {'entity': 'sensor.gas'},
        'devices': [
          {'entity': 'sensor.car_energy', 'name': 'Car'},
        ],
        'period': statisticPeriodOf('today'),
      };
      await pumpCard(tester, config, width: 500);
      expect(reading('6.61 kWh'), findsOneWidget);
      expect(reading('1.32 kWh'), findsOneWidget);
      expect(reading('7.93 kWh'), findsOneWidget);
      expect(reading('3.00 kWh'), findsOneWidget);
      // What the grid gave less its fossil part.
      expect(reading('4.11 kWh'), findsOneWidget);
      // Gas has a circle of its own, with what its meter counted and not
      // where it stands.
      expect(find.text('Gas'), findsOneWidget);
      expect(reading('3.40 m³'), findsOneWidget);
      expect(reading('182 kWh'), findsNothing);
      // Asked as Home Assistant's energy cards ask.
      final ask = socket.asked('recorder/statistics_during_period').single;
      expect(ask['statistic_ids'], [
        'sensor.grid_energy_from',
        'sensor.grid_energy_to',
        'sensor.solar_energy',
        'sensor.gas',
        'sensor.car_energy',
      ]);
      expect(ask['period'], 'hour');
      expect(ask['types'], ['change']);
      expect(ask['units'], {'energy': 'kWh'});
      final start = DateTime.parse(ask['start_time'] as String).toLocal();
      final end = DateTime.parse(ask['end_time'] as String).toLocal();
      final now = DateTime.now();
      expect(start, DateTime(now.year, now.month, now.day));
      expect(end, DateTime(now.year, now.month, now.day + 1));
      final fossil = socket.asked('energy/fossil_energy_consumption').single;
      expect(fossil['energy_statistic_ids'], ['sensor.grid_energy_from']);
      expect(fossil['co2_statistic_id'], _fossil);
      expect(fossil['period'], 'hour');
      expect(fossil['start_time'], ask['start_time']);
      expect(socket.asked('energy/get_prefs'), isEmpty);

      // Another period asks again, in rows of a day.
      socket.asks.clear();
      socket.statistics = {
        'sensor.grid_energy_from': [41.2],
        'sensor.grid_energy_to': [3.1],
        'sensor.solar_energy': [20],
      };
      await pumpCard(tester, {
        ...config,
        'period': statisticPeriodOf('last_week'),
      }, width: 500);
      expect(
        socket.asked('recorder/statistics_during_period').single['period'],
        'day',
      );
      // What a meter counted has both ways at once.
      expect(reading('41.2 kWh'), findsOneWidget);
      expect(reading('3.10 kWh'), findsOneWidget);
      expect(reading('20.0 kWh'), findsOneWidget);
      expect(energyDotsMoving, 1);
      // With no period the card reads the states again.
      await pumpCard(tester, {...config}..remove('period'), width: 500);
      expect(reading('182 kWh'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a period with no statistics shows no number', (tester) async {
      say({'sensor.grid_energy_from': ('182.4', 'kWh')});
      await pumpCard(tester, {
        'grid': {'entity': 'sensor.grid_energy_from'},
        'period': statisticPeriodOf('yesterday'),
      });
      expect(find.text('Grid'), findsOneWidget);
      // Not where the meter stands, and no home made of nothing.
      expect(reading('182 kWh'), findsNothing);
      expect(find.textContaining('kWh', findRichText: true), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a card that comes up before the connection asks again', (
      tester,
    ) async {
      socket
        ..down = true
        ..statistics = {
          'sensor.grid_energy_from': [6, .61],
        };
      await pumpCard(tester, {
        'grid': {'entity': 'sensor.grid_energy_from'},
        'period': statisticPeriodOf('today'),
      });
      expect(find.text('Grid'), findsOneWidget);
      expect(find.textContaining('kWh', findRichText: true), findsNothing);
      // After 2 seconds, then 4.
      await tester.pump(const Duration(seconds: 2));
      expect(socket.asked('recorder/statistics_during_period'), hasLength(2));
      socket.down = false;
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(socket.asked('recorder/statistics_during_period'), hasLength(3));
      expect(reading('6.61 kWh'), findsNWidgets(2));
      // An answer ends it: the next ask is the one every five minutes.
      await tester.pump(const Duration(seconds: 30));
      expect(socket.asked('recorder/statistics_during_period'), hasLength(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the home\'s icon goes with its ring', (tester) async {
      Color? homeIcon() => tester
          .widgetList<MdiIcon>(find.byType(MdiIcon))
          .firstWhere((i) => i.name == 'mdi:home')
          .color;
      Color? iconOf(String name) => tester
          .widgetList<MdiIcon>(find.byType(MdiIcon))
          .firstWhere((i) => i.name == name)
          .color;
      // The grid gives the most of what reaches the home.
      await pumpCard(tester, _full);
      expect(homeIcon(), iconOf('mdi:transmission-tower'));
      // Then solar does.
      say({_solar: 2400});
      await pumpCard(tester, _full);
      expect(homeIcon(), iconOf('mdi:solar-power'));
      expect(homeIcon(), isNot(iconOf('mdi:transmission-tower')));
      // With nothing reaching it, the color of the card's text.
      say({_grid: 0, _solar: 0, _battery: 0});
      await pumpCard(tester, _full);
      final context = tester.element(find.byType(EnergyFlowCard));
      expect(homeIcon(), DashboardTheme.of(context).text);
      // A color of the home's own is that of its icon and its number.
      // Its ring stays split by what feeds it.
      say(_evening);
      await pumpCard(tester, {
        ..._full,
        'home': {'color': '#8E44AD'},
      });
      expect(homeIcon(), const Color(0xFF8E44AD));
      Color? numberOf(String text) =>
          tester.widget<RichText>(reading(text)).text.style?.color;
      expect(numberOf('1.8 kW'), const Color(0xFF8E44AD));
      expect(numberOf('620 W'), isNot(const Color(0xFF8E44AD)));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a card on Home Assistant\'s Energy settings', (tester) async {
      socket
        ..prefs = {
          'energy_sources': [
            {
              'type': 'grid',
              'stat_energy_from': 'sensor.import',
              'stat_energy_to': 'sensor.export',
            },
            {'type': 'solar', 'stat_energy_from': 'sensor.roof'},
            {'type': 'solar', 'stat_energy_from': 'sensor.garage'},
            {
              'type': 'battery',
              'stat_energy_from': 'sensor.bat_out',
              'stat_energy_to': 'sensor.bat_in',
            },
            {'type': 'gas', 'stat_energy_from': 'sensor.gas_meter'},
            {'type': 'water', 'stat_energy_from': 'sensor.water_meter'},
          ],
          'device_consumption': <Object?>[],
        }
        // The day of the request this card was made for.
        ..statistics = {
          'sensor.import': [6, .61],
          'sensor.export': [0, 0],
          'sensor.roof': [1, .12],
          'sensor.garage': [.2],
          'sensor.bat_out': [.01],
          'sensor.bat_in': [.44],
          'sensor.gas_meter': [36.3],
          'sensor.water_meter': [120],
        }
        ..units = {'sensor.water_meter': 'L'};
      // Nothing to pick on the card, and today with no period named.
      final config = <String, Object?>{'source': 'energy'};
      await pumpCard(tester, config, width: 500);
      for (final name in ['Grid', 'Solar', 'Battery', 'Home', 'Gas', 'Water']) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      expect(reading('6.61 kWh'), findsOneWidget);
      // Two solar sources are one circle.
      expect(reading('1.32 kWh'), findsOneWidget);
      expect(reading('0.44 kWh'), findsOneWidget);
      expect(reading('0.01 kWh'), findsOneWidget);
      expect(reading('7.50 kWh'), findsOneWidget);
      // A gas meter of energy reads in kWh, and the water meter in its
      // own unit.
      expect(reading('36.3 kWh'), findsOneWidget);
      expect(reading('120.0 L'), findsOneWidget);
      expect(socket.asked('energy/get_prefs'), hasLength(1));
      final ask = socket.asked('recorder/statistics_during_period').single;
      expect(ask['statistic_ids'], [
        'sensor.import',
        'sensor.export',
        'sensor.roof',
        'sensor.garage',
        'sensor.bat_out',
        'sensor.bat_in',
        'sensor.gas_meter',
        'sensor.water_meter',
      ]);
      // A tap on a circle opens more info for its first meter.
      await tester.tap(find.text('7.50 kWh', findRichText: true));
      await tester.pump();
      expect(manager.moreInfo.value, isNull);
      await tester.tap(find.text('6.61 kWh', findRichText: true));
      await tester.pump();
      expect(manager.moreInfo.value, 'sensor.import');
      manager.moreInfo.value = null;
      // The rows show the same.
      await pumpCard(tester, {...config, 'layout': 'list'});
      expect(reading('7.50 kWh'), findsOneWidget);
      expect(reading('36.3 kWh'), findsOneWidget);
      expect(find.text('Water'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Energy settings with no sources say so', (tester) async {
      // Never saved, and saved with nothing in them.
      await pumpCard(tester, {'source': 'energy'});
      expect(
        find.text("Home Assistant's Energy settings have no sources yet"),
        findsOneWidget,
      );
      socket.prefs = {'energy_sources': <Object?>[]};
      await pumpCard(tester, {
        'source': 'energy',
        'period': statisticPeriodOf('yesterday'),
      });
      expect(
        find.text("Home Assistant's Energy settings have no sources yet"),
        findsOneWidget,
      );
      expect(socket.asked('recorder/statistics_during_period'), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the list has the same readings as rows', (tester) async {
      await pumpCard(tester, {..._full, 'layout': 'list'});
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(find.text('Home'), findsOneWidget);
      expect(reading('1.8 kW'), findsOneWidget);
      expect(top('Home'), lessThan(top('Solar')));
      expect(top('Solar'), lessThan(top('Grid')));
      expect(reading('Battery  76%'), findsOneWidget);
      expect(top('Grid'), lessThan(top('Low-carbon')));
      expect(top('Low-carbon'), lessThan(top('Office AC')));
      expect(top('Office AC'), lessThan(top('Washer')));
      expect(reading('740 W'), findsOneWidget);
      expect(reading('410 W'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('too narrow for its columns, the diagram draws the list', (
      tester,
    ) async {
      await pumpCard(tester, _full, width: 196);
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      // One under the other, where the diagram has them side by side.
      expect(top('Solar'), lessThan(top('Grid')));
      expect(top('Office AC'), lessThan(top('Washer')));
      expect(tester.takeException(), isNull);
    });

    testWidgets('compact is one row with the sources that fit', (tester) async {
      await pumpCard(tester, {..._full, 'layout': 'compact'});
      expect(tester.getSize(find.byType(EnergyFlowCard)).height, 56);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('1.8 kW'), findsOneWidget);
      expect(find.text('620 W'), findsOneWidget);
      expect(find.text('740 W'), findsOneWidget);
      expect(find.text('76%'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Half a section keeps the home alone.
      await pumpCard(tester, {..._full, 'layout': 'compact'}, width: 196);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('1.8 kW'), findsOneWidget);
      expect(find.text('620 W'), findsNothing);
      expect(find.text('76%'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a card with no source says what it needs', (tester) async {
      await pumpCard(tester, {
        'home': {'entity': 'sensor.home_power'},
      });
      expect(find.text('Add a grid, solar or battery sensor'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tap on a part opens more info for its sensor', (
      tester,
    ) async {
      await pumpCard(tester, _full);
      await tester.tap(reading('620 W'));
      await tester.pump();
      expect(manager.moreInfo.value, _solar);
      await tester.tap(reading('640 W'));
      await tester.pump();
      expect(manager.moreInfo.value, _ac);
      // A row of the list does the same.
      manager.moreInfo.value = null;
      await pumpCard(tester, {..._full, 'layout': 'list'});
      await tester.tap(find.text('Washer'));
      await tester.pump();
      expect(manager.moreInfo.value, _washer);
      // The compact row opens the first source's, with no sensor for the
      // home.
      manager.moreInfo.value = null;
      await pumpCard(tester, {..._full, 'layout': 'compact'});
      await tester.tap(find.text('Home'));
      await tester.pump();
      expect(manager.moreInfo.value, _grid);
    });

    testWidgets('a tap of the card\'s own runs anywhere on it', (tester) async {
      await pumpCard(tester, {
        ..._full,
        'tap_action': {
          'action': 'navigate',
          'navigation_path': 'ks://calendar',
        },
      });
      await tester.tap(reading('620 W'));
      await tester.pump();
      expect(manager.moreInfo.value, isNull);
      expect(ran, hasLength(1));
    });

    testWidgets('dots move only while a line carries power', (tester) async {
      await pumpCard(tester, _full);
      expect(energyDotsMoving, 1);
      // They are drawn again as they move, and nothing else is built.
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      // Turned off, nothing moves.
      await pumpCard(tester, {..._full, 'dots': false});
      expect(energyDotsMoving, 0);
      // Nor with no power anywhere.
      say({_grid: 0, _solar: 0, _battery: 0, _ac: 0, _washer: 0});
      await pumpCard(tester, _full);
      await tester.pump();
      expect(energyDotsMoving, 0);
      // Power back on a line starts them again, and a card kept off
      // screen stops them.
      say({_grid: 740});
      await tester.pump();
      expect(energyDotsMoving, 1);
      await tester.pumpWidget(
        MaterialApp(
          home: TickerMode(
            enabled: false,
            child: DashboardCardView(
              card: DashboardCard.fromJson({
                'type': 'energy-flow',
                ..._full,
              }, 'c'),
              scope: CardScope(
                manager,
                DashboardTheme.of(tester.element(find.byType(EnergyFlowCard))),
                DashboardMetrics.of(ScreenClass.regular),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(energyDotsMoving, 0);
      expect(tester.takeException(), isNull);
      // Gone with the card.
      await pumpCard(tester, _full);
      expect(energyDotsMoving, 1);
      // Equal geometry reuses its cached Path so static lines do not
      // repaint when watt readings change.
      const lineA = EnergyLine(
        'solar>home',
        [(20, 10), (20, 80), (140, 80)],
        620,
        'solar',
        radius: 18,
      );
      const lineB = EnergyLine(
        'solar>home',
        [(20, 10), (20, 80), (140, 80)],
        910,
        'solar',
        radius: 18,
      );
      expect(identical(energyLinePath(lineA), energyLinePath(lineB)), isTrue);
      // Sub-10ms 120Hz half-frames skip work and full 16.7ms frames step
      // smoothly without exceptions.
      await tester.pump(const Duration(milliseconds: 8));
      await tester.pump(const Duration(milliseconds: 9));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      expect(energyDotsMoving, 0);
    });

    testWidgets('a dark card, the shorter grid and rows of its own', (
      tester,
    ) async {
      await pumpCard(tester, _full, brightness: Brightness.dark);
      expect(tester.takeException(), isNull);
      await pumpCard(tester, _full, width: 301, screen: ScreenClass.compact);
      expect(reading('740 W'), findsOneWidget);
      // Smaller circles: 64 for 76.
      expect(tester.getSize(find.byType(EnergyFlowCard)).height, lessThan(330));
      expect(tester.takeException(), isNull);
      // Rows set on the card: it fills them, and draws smaller in fewer.
      final rows = {
        ..._full,
        'grid_options': {'rows': 8},
      };
      await pumpCard(tester, rows, height: 504);
      expect(tester.getSize(find.byType(EnergyFlowCard)).height, 504);
      expect(tester.takeException(), isNull);
      await pumpCard(tester, rows, height: 248);
      expect(reading('740 W'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('its size on the grid', (tester) async {
      DashboardCard card(Map<String, Object?> config) =>
          DashboardCard.fromJson({'type': 'energy-flow', ...config}, 'c');
      final m = DashboardMetrics.of(ScreenClass.regular);
      expect(card({}).grid, (columns: 12, rows: 6));
      expect(card({'layout': 'compact'}).grid, (columns: 12, rows: 1));
      expect(card({}).autoHeight, isTrue);
      expect(card(_full).entityIds, energyEntityIds(_full));
      // Before it draws, at a width no card here was drawn at: what its
      // settings alone say.
      expect(energyFlowCardHeight(card(_full), 444, m), 374);
      expect(
        energyFlowCardHeight(card({..._full, 'layout': 'compact'}), 444, m),
        56,
      );
      expect(
        energyFlowCardHeight(card({..._full, 'layout': 'list'}), 444, m),
        32 + 48 + 8 + 6 * 34 + 13,
      );
    });

    testWidgets('its settings', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const SizedBox(),
        ),
      );
      final context = tester.element(find.byType(SizedBox));
      List<SettingGroup> groups(Map<String, Object?> card) => cardSettings(
        context,
        {'type': 'energy-flow', ...card},
        h24: false,
        manager: manager,
      );
      List<SettingRow> rows(Map<String, Object?> card) =>
          groups(card).expand((g) => g.rows).toList();
      SettingRow row(Map<String, Object?> card, String id) =>
          rows(card).firstWhere((r) => r.id == id);
      bool has(Map<String, Object?> card, String id) =>
          rows(card).any((r) => r.id == id);

      expect(
        groups({}).map((g) => g.key),
        containsAllInOrder([
          'general',
          'grid',
          'solar',
          'battery',
          'home',
          'low_carbon',
          'devices',
          'display',
          'actions',
        ]),
      );
      final layout = row({}, 'layout');
      expect(layout.value, 'flow');
      expect(layout.options, [
        ('flow', 'Flow'),
        ('list', 'List'),
        ('compact', 'Compact'),
      ]);
      expect(layout.apply!('list')['layout'], 'list');
      expect(layout.apply!('flow').containsKey('layout'), isFalse);
      // Now, or a period that energy sensors are added up over.
      final period = row({}, 'period');
      expect(period.value, 'now');
      expect(period.options.map((o) => o.$1), [
        'now',
        'today',
        'yesterday',
        'this_week',
        'last_week',
        'this_month',
        'last_month',
        'this_year',
        'last_year',
      ]);
      expect(period.options.first.$2, 'Now');
      expect(period.apply!('today')['period'], {
        'calendar': {'period': 'day'},
      });
      final today = {'period': statisticPeriodOf('today')};
      expect(row(today, 'period').value, 'today');
      expect(row(today, 'period').apply!('now').containsKey('period'), isFalse);
      final rolling = {
        'period': {
          'rolling_window': {
            'duration': {'hours': 6},
          },
        },
      };
      expect(row(rolling, 'period').value, 'custom');
      expect(row(rolling, 'period').options.last.$1, 'custom');
      expect(
        row({}, 'period.note').title,
        startsWith('Now shows what each sensor reads.'),
      );
      // Over a period a dot's pace needs no fastest power.
      expect(has({}, 'max_power'), isTrue);
      expect(has(today, 'max_power'), isFalse);
      // Over a period the sensors are meters of energy, one each way.
      expect(row({}, 'grid.entity').title, 'Power');
      expect(row({}, 'grid.return_entity').title, 'Power to the grid');
      expect(row({}, 'battery.charging_entity').title, 'Power while charging');
      expect(has({}, 'grid.note'), isTrue);
      expect(row(today, 'grid.entity').title, 'Energy');
      expect(row(today, 'grid.return_entity').title, 'Energy to the grid');
      expect(
        row(today, 'battery.charging_entity').title,
        'Energy while charging',
      );
      expect(row(today, 'solar.entity').title, 'Energy');
      expect(row(today, 'home.entity').title, 'Energy');
      expect(has(today, 'grid.note'), isFalse);
      expect(has(today, 'battery.note'), isFalse);

      // The card's own sensors, or Home Assistant's Energy settings.
      final source = row({}, 'source');
      expect(source.title, 'Sensors');
      expect(source.value, 'card');
      expect(source.options, [
        ('card', 'Set on this card'),
        ('energy', "Home Assistant's Energy settings"),
      ]);
      expect(source.apply!('energy')['source'], 'energy');
      final theirs = <String, Object?>{'source': 'energy'};
      expect(
        row(theirs, 'source').apply!('card').containsKey('source'),
        isFalse,
      );
      // Their meters only count up: today unless set, and never Now.
      expect(row(theirs, 'period').value, 'today');
      expect(row(theirs, 'period').options.first.$1, 'today');
      expect(
        row(theirs, 'period.note').title,
        startsWith('Uses the grid, solar, battery, gas and water sources'),
      );
      // Nothing to pick: each part keeps its look.
      for (final id in [
        'grid.entity',
        'grid.return_entity',
        'solar.entity',
        'battery.entity',
        'battery.charging_entity',
        'home.entity',
        'gas.entity',
        'water.entity',
      ]) {
        expect(has(theirs, id), isFalse, reason: id);
      }
      for (final id in [
        'grid.name',
        'grid.color',
        'grid.outage_entity',
        'solar.color',
        'battery.level_entity',
        'battery.charging_color',
        'gas.name',
        'gas.icon',
        'gas.color',
        'water.name',
        'low_carbon.entity',
        'devices',
      ]) {
        expect(has(theirs, id), isTrue, reason: id);
      }

      // The home takes a color of its own, with or without a sensor.
      expect(row({}, 'home.color').apply!('#8E44AD')['home'], {
        'color': '#8E44AD',
      });

      // Gas and water: a sensor, then a look.
      expect(
        groups({}).map((g) => (g.key, g.title)),
        containsAllInOrder([('gas', 'Gas'), ('water', 'Water')]),
      );
      expect(row({}, 'gas.entity').title, 'Sensor');
      // Its name, icon and color are there before it has one.
      expect(has({}, 'gas.name'), isTrue);
      expect(has({}, 'gas.color'), isTrue);
      expect(has({}, 'gas.detail'), isFalse);
      expect(row({}, 'water.color').apply!('teal')['water'], {'color': 'teal'});
      final gas = {
        'gas': {'entity': 'sensor.gas'},
      };
      expect(row(gas, 'gas.name').placeholder, 'Gas');
      expect(has(gas, 'gas.color'), isTrue);
      expect(row(gas, 'gas.color').apply!('red')['gas'], {
        'entity': 'sensor.gas',
        'color': 'red',
      });

      // A part's sensor first, then its name, icon and colors, which are
      // there before it has one, and the rest once it does.
      expect(has({}, 'grid.entity'), isTrue);
      for (final id in [
        'grid.name',
        'grid.icon',
        'grid.color',
        'grid.return_color',
        'solar.name',
        'solar.color',
        'battery.color',
        'battery.charging_color',
        'home.color',
        'low_carbon.name',
        'low_carbon.color',
      ]) {
        expect(has({}, id), isTrue, reason: id);
      }
      for (final id in [
        'grid.invert',
        'grid.both_directions',
        'grid.detail',
        'grid.outage_entity',
        'solar.detail',
        'battery.level_entity',
        'battery.detail',
      ]) {
        expect(has({}, id), isFalse, reason: id);
      }
      expect(row({}, 'solar.color').apply!('red')['solar'], {'color': 'red'});
      final grid = {
        'grid': {'entity': _grid},
      };
      expect(row(grid, 'grid.entity').value, _grid);
      expect(row(grid, 'grid.entity').domains, ['sensor']);
      for (final id in [
        'grid.invert',
        'grid.name',
        'grid.icon',
        'grid.color',
        'grid.return_color',
        'grid.both_directions',
        'grid.detail',
        'grid.outage_entity',
      ]) {
        expect(has(grid, id), isTrue, reason: id);
      }
      expect(row(grid, 'grid.name').placeholder, 'Grid');
      expect(row(grid, 'grid.name').apply!(' SHP2 ')['grid'], {
        'entity': _grid,
        'name': 'SHP2',
      });
      expect(row(grid, 'grid.invert').apply!(true)['grid'], {
        'entity': _grid,
        'invert': true,
      });
      // A part emptied is gone from the card.
      expect(
        row(grid, 'grid.entity').apply!(null).containsKey('grid'),
        isFalse,
      );
      // A sensor each way has nothing to flip, and the state of an outage
      // comes with its sensor.
      final both = {
        'grid': {
          'entity': _grid,
          'return_entity': 'sensor.back',
          'outage_entity': 'binary_sensor.grid',
        },
      };
      expect(has(both, 'grid.invert'), isFalse);
      expect(has(grid, 'grid.outage_state'), isFalse);
      expect(row(both, 'grid.outage_state').placeholder, 'off');
      expect(
        (row(both, 'grid.outage_state').apply!('on')['grid']
            as Map)['outage_state'],
        'on',
      );
      // The battery's charge and its two colors.
      final battery = {
        'battery': {'entity': _battery},
      };
      for (final id in [
        'battery.charging_entity',
        'battery.invert',
        'battery.level_entity',
        'battery.color',
        'battery.charging_color',
      ]) {
        expect(has(battery, id), isTrue, reason: id);
      }
      // The home takes a name with no sensor, since it always shows.
      expect(has({}, 'home.name'), isTrue);
      expect(has({}, 'low_carbon.invert'), isFalse);
      expect(
        has({
          'low_carbon': {'entity': _fossil},
        }, 'low_carbon.invert'),
        isTrue,
      );

      // Devices open settings of their own, eight at most.
      final devices = row(_full, 'devices');
      expect(devices.kind, 'entities');
      expect(devices.opens, isTrue);
      expect(devices.options, [(_ac, 'Office AC'), (_washer, 'Washer')]);
      expect(
        (devices.apply!([
              for (var i = 0; i < 12; i++) {'entity': 'sensor.d$i'},
            ])['devices']
            as List),
        hasLength(8),
      );
      expect(devices.apply!(const []).containsKey('devices'), isFalse);
      expect(row(_full, 'sort_devices').value, isTrue);
      expect(row(_full, 'sort_devices').apply!(false)['sort_devices'], isFalse);
      expect(
        row(_full, 'sort_devices').apply!(true).containsKey('sort_devices'),
        isFalse,
      );
      final device = rowSettings(
        context,
        {'type': 'energy-flow', ..._full},
        1,
        manager: manager,
      )!;
      expect(device.title, 'Device');
      expect(device.back, 'devices');
      final deviceRows = device.groups.expand((g) => g.rows).toList();
      expect(deviceRows.map((r) => r.id), [
        'entity',
        'name',
        'icon',
        'color',
        'hide_below',
        'detail',
      ]);
      expect(deviceRows[1].value, 'Washer');
      expect((deviceRows[4].value, deviceRows[4].shown), (0, 'Off'));
      final hidden = deviceRows[4].apply!(5);
      expect((hidden['devices'] as List)[1], {
        'entity': _washer,
        'name': 'Washer',
        'hide_below': 5,
      });
      expect((hidden['devices'] as List)[0], {
        'entity': _ac,
        'name': 'Office AC',
      });
      final shownAgain = rowSettings(
        context,
        hidden,
        1,
        manager: manager,
      )!.groups.expand((g) => g.rows).toList()[4];
      expect((shownAgain.value, shownAgain.shown), (5, '5 W'));
      expect(
        ((shownAgain.apply!(0)['devices'] as List)[1] as Map).containsKey(
          'hide_below',
        ),
        isFalse,
      );
      // Saved cards with hide_at_zero: true open at 1 W and clear it on Off.
      final legacyRow = rowSettings(
        context,
        {
          'type': 'energy-flow',
          'grid': {'entity': _grid},
          'devices': [
            {'entity': _washer, 'hide_at_zero': true},
          ],
        },
        0,
        manager: manager,
      )!.groups.expand((g) => g.rows).toList()[4];
      expect((legacyRow.value, legacyRow.shown), (1, '1 W'));
      expect((legacyRow.apply!(0)['devices'] as List)[0], {'entity': _washer});
      // Over a period, the device setting formats in Wh.
      final periodRow = rowSettings(
        context,
        {
          'type': 'energy-flow',
          'grid': {'entity': _grid},
          'period': statisticPeriodOf('today'),
          'devices': [
            {'entity': _washer, 'hide_below': 80},
          ],
        },
        0,
        manager: manager,
      )!.groups.expand((g) => g.rows).toList()[4];
      expect((periodRow.value, periodRow.shown), (80, '80 Wh'));
      // A row past the list, or of a card whose rows open nothing.
      expect(
        rowSettings(context, {'type': 'energy-flow', ..._full}, 2),
        isNull,
      );
      expect(rowSettings(context, {'type': 'tile'}, 0), isNull);

      // How it draws.
      expect(row({}, 'dots').value, isTrue);
      expect(row({}, 'dots').apply!(false)['dots'], isFalse);
      expect(row({}, 'idle_lines').value, 'dim');
      expect(row({}, 'idle_lines').options, [
        ('show', 'Shown'),
        ('dim', 'Dimmed'),
        ('hide', 'Hidden'),
      ]);
      expect(
        row({}, 'idle_lines').apply!('dim').containsKey('idle_lines'),
        isFalse,
      );
      expect(row({}, 'line_width').value, 2);
      expect(row({}, 'line_width').title, 'Line width');
      expect(row({}, 'line_width').shown, '2 px');
      expect(row({}, 'line_width').apply!(4)['line_width'], 4);
      expect(
        row({}, 'line_width').apply!(2).containsKey('line_width'),
        isFalse,
      );
      expect(row({}, 'circle_width').value, 3);
      expect(row({}, 'circle_width').title, 'Circle width');
      expect(row({}, 'circle_width').apply!(5)['circle_width'], 5);
      expect(
        row({}, 'circle_width').apply!(3).containsKey('circle_width'),
        isFalse,
      );
      expect(row({}, 'kilo_from').value, 1000);
      expect(row({}, 'kilo_from').shown, '1000 W');
      expect(row({}, 'kilo_from').apply!(500)['kilo_from'], 500);
      expect(row({}, 'kw_decimals').value, 1);
      expect(row({}, 'max_power').shown, '2.0 kW');
      expect(
        row({}, 'max_power').apply!(2000).containsKey('max_power'),
        isFalse,
      );
      // The pace of the dots has no meaning with none.
      expect(has({'dots': false}, 'max_power'), isFalse);
      // A tap opens more info until the card has one of its own.
      expect(row({}, 'tap_action').value, 'default');
      expect(row({}, 'tap_action').options.first.$2, contains('More info'));
    });
  });
}
