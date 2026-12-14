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

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async => null;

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

  group('the card', () {
    late Directory dir;
    late NativeDashboardManager manager;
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
        socket: _FakeSocket(log),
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
      // One row has no room for a title.
      expect(has({}, 'title'), isTrue);
      expect(has({'layout': 'compact'}, 'title'), isFalse);

      // A part's sensor first, and its look once it has one.
      expect(has({}, 'grid.entity'), isTrue);
      expect(has({}, 'grid.name'), isFalse);
      expect(has({}, 'grid.invert'), isFalse);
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
        'hide_at_zero',
        'detail',
      ]);
      expect(deviceRows[1].value, 'Washer');
      final hidden = deviceRows[4].apply!(true);
      expect((hidden['devices'] as List)[1], {
        'entity': _washer,
        'name': 'Washer',
        'hide_at_zero': true,
      });
      expect((hidden['devices'] as List)[0], {
        'entity': _ac,
        'name': 'Office AC',
      });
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
