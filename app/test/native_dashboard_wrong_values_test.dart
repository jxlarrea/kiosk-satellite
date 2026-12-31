import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_fields.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/native_dashboard_overlay.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// A dashboard's values come from anywhere: a file someone shared, a
/// backup, another kiosk of the fleet, code typed in the remote admin. So
/// a card draws, and its settings open, whatever kind of value a key
/// holds. Each card type has a sample here with every key it takes, and
/// each value in it is swapped for one of every other kind in turn.

const _state = {'condition': 'state', 'entity': 'sun.sun', 'state': 'on'};
const _tap = {'action': 'navigate', 'navigation_path': 'main'};
const _hold = {
  'action': 'perform-action',
  'perform_action': 'light.turn_on',
  'data': {'brightness_pct': 50},
  'target': {'entity_id': 'light.a'},
  'confirmation': {'text': 'Sure?'},
};

/// What every sample carries besides its own keys.
const _common = <String, Object?>{
  'id': 'card',
  'name': 'Name',
  'icon': 'mdi:home',
  'color': 'red',
  'background_color': '#112233',
  'visibility': [_state],
  'color_rules': [
    {
      'color': 'green',
      'background_color': 'blue',
      'icon': 'mdi:window-open',
      'flash': 'pulse',
      'flash_speed': 'fast',
      'conditions': [_state],
    },
  ],
  'show_background': true,
  'grid_options': {'columns': 6, 'rows': 2},
  'text_scale': 90,
  'transition': 3,
  'tab_name': 'Tab',
  'tab_icon': 'mdi:tab',
  'kiosk_entities': {
    'entity': {'kiosk': 'sensor.b', 'others': true},
  },
};

const _row = {
  'entity': 'sensor.a',
  'name': 'A',
  'icon': 'mdi:thermometer',
  'color': 'red',
};

final _samples = <String, Map<String, Object?>>{
  'heading': {
    'heading': 'Lights',
    'heading_style': 'subtitle',
    'alignment': 'center',
    'info': 'entities',
    'entities': [_row, 'light.a'],
    'dot_entity': 'sensor.a',
  },
  'button': {
    'icon_scale': 150,
    'entity': 'light.a',
    'layout': 'horizontal',
    'show_icon': true,
    'show_name': true,
    'show_state': true,
    'state_content': 'state',
    'tap_action': _tap,
    'hold_action': _hold,
  },
  'sensor': {'entity': 'sensor.a', 'tap_action': _tap, 'hold_action': _hold},
  'statistic': {
    'entity': 'sensor.a',
    'stat_type': 'change',
    'period': {
      'calendar': {'period': 'week', 'offset': -1},
    },
    'unit': 'kWh',
    'tap_action': _tap,
    'hold_action': _hold,
  },
  'entities': {
    'icon_scale': 150,
    'title': 'Rooms',
    'entities': [
      {..._row, 'show_name': false},
      'light.a',
    ],
    'color_when_off': true,
    'show_edit_icon': true,
  },
  'tile': {
    'icon_scale': 150,
    'entity': 'light.a',
    'layout': 'square',
    'corner': 'button',
    'corner_entity': 'light.a',
    'corner_icon': 'mdi:power',
    'corner_action': _tap,
    'state_entities': [_row, 'sensor.b'],
    'dot_entity': 'sensor.a',
    'vertical': false,
    'show_name': true,
    'hide_state': false,
    'state_content': 'entities',
    'show_entity_picture': true,
    'features': [
      {'type': 'light-brightness'},
      {
        'type': 'cover-open-close',
        'confirmation': {'open': true, 'close': true, 'text': 'Move it?'},
      },
      {
        'type': 'climate-hvac-modes',
        'style': 'icons',
        'hvac_modes': ['heat'],
      },
      {
        'type': 'fan-preset-modes',
        'style': 'icons',
        'preset_modes': ['auto'],
      },
      {
        'type': 'alarm-modes',
        'modes': ['armed_home', 'disarmed'],
      },
      {
        'type': 'media-player-volume-slider',
        'min_value': 10,
        'max_value': 50,
        'step': 5,
      },
    ],
    'features_position': 'inline',
    'tap_action': _tap,
    'hold_action': _hold,
  },
  'glance': {
    'icon_scale': 150,
    'title': 'Glance',
    'entities': [
      {..._row, 'tap_action': _tap},
      'light.a',
    ],
    'columns': 3,
    'show_name': true,
    'show_icon': true,
    'show_state': true,
    'color_when_off': true,
  },
  'badges': {
    'icon_scale': 150,
    'entities': [
      {
        ..._row,
        'background_color': 'blue',
        'show_name': true,
        'show_state': true,
        'show_icon': true,
        'show_entity_picture': true,
        'visibility': [_state],
        'color_rules': [
          {
            'color': 'green',
            'background_color': 'blue',
            'icon': 'mdi:door-open',
            'flash': 'blink',
            'flash_speed': 750,
            'conditions': [_state],
          },
        ],
        'tap_action': _tap,
        'hold_action': _hold,
      },
      'light.a',
    ],
    'alignment': 'start',
    'show_name': true,
    'show_state': true,
    'show_icon': true,
    'show_entity_picture': true,
    'color_when_off': true,
    'tap_action': _tap,
    'hold_action': _hold,
  },
  'picture': {
    'image': '/local/a.png',
    'image_entity': 'person.a',
    'entity': 'sensor.a',
    'show_name': true,
    'show_state': true,
    'show_last_updated': true,
    'fit_mode': 'contain',
    'aspect_ratio': '16:9',
    'tap_action': _tap,
    'hold_action': _hold,
  },
  'picture-entity': {
    'entity': 'camera.a',
    'camera': 'front',
    'camera_source': 'kiosk',
    'camera_view': 'live',
    'fit_mode': 'cover',
    'aspect_ratio': '4:3',
    'show_name': true,
    'show_state': true,
    'show_fullscreen': true,
    'show_protocol': true,
    'tap_action': _tap,
    'hold_action': _hold,
  },
  'markdown': {
    'title': 'Note',
    'content': '# Hello',
    'text_only': true,
    'refresh_interval': 5,
  },
  'template': {
    'icon_scale': 150,
    'entity': 'light.a',
    'primary': 'Hello',
    'secondary': 'There',
    'icon_color': 'amber',
    'picture': '/local/a.png',
    'badge_icon': 'mdi:alert',
    'badge_color': 'red',
    'layout': 'vertical',
    'multiline_secondary': true,
    'refresh_interval': 5,
    'double_tap_action': _tap,
    'tap_action': _tap,
    'hold_action': _hold,
  },
  'light': {
    'entity': 'light.a',
    'toggle_entity': 'switch.a',
    'toggle_icon': 'mdi:fan',
    'toggle_color': 'blue',
    'show_name': true,
    'show_power': true,
    'show_slider': true,
    'show_color_temp_control': true,
    'show_color_control': true,
    'scenes': [
      {
        'entity': 'scene.a',
        'name': 'Movie',
        'icon': 'mdi:movie',
        'color': 'red',
      },
      'scene.b',
    ],
    'tap_action': _tap,
    'hold_action': _hold,
  },
  'thermostat': {
    'entity': 'climate.a',
    'layout': 'compact',
    'features': [
      {
        'type': 'climate-hvac-modes',
        'style': 'icons',
        'hvac_modes': ['heat', 'off'],
      },
      {
        'type': 'climate-fan-modes',
        'fan_modes': ['low'],
      },
      {
        'type': 'climate-swing-modes',
        'swing_modes': ['on'],
      },
      {
        'type': 'climate-swing-horizontal-modes',
        'swing_horizontal_modes': ['on'],
      },
      {
        'type': 'climate-preset-modes',
        'preset_modes': ['eco'],
      },
    ],
    'tap_action': _tap,
    'hold_action': _hold,
  },
  'cover': {
    'entity': 'cover.a',
    'layout': 'vertical',
    'secondary_info': 'last-changed',
    'show_buttons_control': true,
    'show_position_control': true,
    'invert_position': true,
    'show_tilt_position_control': true,
    'opens': 'both',
    'confirmation': {'open': true, 'close': true, 'text': 'Move it?'},
    'tap_action': _tap,
    'hold_action': _hold,
  },
  'vacuum': {
    'entity': 'vacuum.a',
    'layout': 'large',
    'secondary_info': 'last-changed',
    'commands': [
      'start_pause',
      'stop',
      'clean_spot',
      'clean_area',
      'locate',
      'return_home',
    ],
    'entities': [_row, 'sensor.b'],
    'show_fan_speed': true,
    'battery_entity': 'sensor.a',
    'icon_animation': true,
    'tap_action': _tap,
    'hold_action': _hold,
  },
  'fan': {
    'entity': 'fan.a',
    'layout': 'ring',
    'secondary_info': 'last-changed',
    'controls': ['speed', 'preset_modes', 'oscillate', 'direction', 'power'],
    'light_entity': 'light.a',
    'icon_animation': true,
    'tap_action': _tap,
    'hold_action': _hold,
  },
  'mini-graph': {
    'entities': [
      {..._row, 'show_state': true, 'dashed': true},
      'sensor.b',
    ],
    'hours_to_show': 24,
    'points_per_hour': 2,
    'group_by': 'date',
    'stacked': true,
    'aggregate_func': 'max',
    'decimals': 1,
    'line_width': 4,
    'line_color': ['red', 'blue'],
    'color_thresholds': [
      {'value': 20, 'color': 'red'},
    ],
    'font_size': 100,
    'align_state': 'center',
    'smoothing': true,
    'height': 120,
    'lower_bound': 0,
    'upper_bound': '~100',
    'shade_entity': 'light.a',
    'band': {'from': 20, 'to': 24, 'name': 'Good'},
    'labels_side': 'right',
    'legend_position': 'state',
    'state_position': 'name',
    'name_size': 120,
    'align_name': 'top',
    'compact_header': true,
    'show': {
      'name': true,
      'icon': true,
      'latest': true,
      'state': true,
      'legend': true,
      'fill': true,
      'graph': true,
      'extrema': true,
      'average': true,
      'labels': true,
      'time_labels': true,
    },
  },
  'clock-weather': {
    'entity': 'weather.a',
    'temperature_sensor': 'sensor.a',
    'hide_clock': false,
    'hide_weather': false,
    'hide_forecast_section': false,
    'forecast_rows': 3,
    'time_format': '24',
    'hide_am_pm': true,
    'show_seconds': true,
    'show_current': true,
    'weather_scene': true,
    'weather_scene_animation': true,
    'tap_action': _tap,
    'hold_action': _hold,
  },
  'clock': {
    'title': 'Home',
    'clock_size': 'large',
    'time_format': 'custom',
    'time_pattern': 'h:mm a',
    'hide_am_pm': true,
    'show_seconds': true,
    'show_date': true,
    'date_format': 'custom',
    'date_pattern': 'EEE, d MMM',
    'alignment': 'end',
    'font': 'oswald',
    'font_weight': 'bold',
  },
  'gauge': {
    'entity': 'sensor.a',
    'gauge_style': 'ring',
    'needle': true,
    'min': 0,
    'max': 50,
    'unit': 'C',
    'segments': [
      {'from': 0, 'color': 'green', 'label': 'Low'},
      {'from': 30, 'color': 'red', 'label': 'High'},
    ],
    'severity': {'green': 0, 'yellow': 20, 'red': 30},
    'tap_action': _tap,
    'hold_action': _hold,
  },
  'map': {
    'title': 'Where',
    'entities': [
      {
        'entity': 'person.a',
        'name': 'A',
        'icon': 'mdi:account',
        'color': 'red',
        'label': 'AA',
        'focus': true,
      },
      'zone.home',
    ],
    'theme_mode': 'dark',
    'dark_mode': true,
    'tile_url': 'https://tiles.example/{z}/{x}/{y}.png',
    'marker_style': 'pin',
    'show_names': true,
    'show_accuracy': true,
    'default_zoom': 12,
    'hours_to_show': 2,
    'auto_fit': true,
    'fit_zones': true,
    'interactive': true,
    'show_fullscreen': true,
  },
  'separator': {
    'separator_style': 'line',
    'orientation': 'horizontal',
    'alignment': 'center',
    'line_style': 'dashed',
    'thickness': 2,
    'spacing': 8,
    'height': 24,
  },
  'pill': {
    'entity': 'light.a',
    'button_type': 'slider',
    'show_name': true,
    'show_icon': true,
    'show_state': true,
    'show_last_changed': true,
    'use_accent_color': true,
    'read_only_slider': false,
    'allow_light_slider_to_0': true,
    'min_value': 0,
    'max_value': 100,
    'step': 5,
    'sub_button': [
      {
        'entity': 'switch.a',
        'name': 'Fan',
        'icon': 'mdi:fan',
        'show_name': true,
        'show_state': true,
        'show_icon': true,
        'show_background': true,
        'tap_action': _tap,
        'hold_action': _hold,
      },
    ],
    'tap_action': _tap,
    'hold_action': _hold,
  },
  'popup': {
    'cards': [
      {'type': 'tile', 'entity': 'light.a'},
    ],
    'entity': 'light.a',
    'hash': 'lights',
    'auto_close': 5000,
    'position': 'center',
    'width': 860,
    'height': 'full',
    'max_height': '92%',
    'margins': {'top': 56, 'left': 16, 'bottom': 96, 'right': 16},
    'radius': 32,
    'backdrop': {'dim': 0.6, 'blur': 8},
    'close_button': true,
    'close_on_backdrop': false,
    'anchor': 'tap',
    'show_header': true,
    'subtitle': "{{ states('light.a') }}",
    'sub_button': [
      {
        'entity': 'light.a',
        'name': 'Sub',
        'icon': 'mdi:lamp',
        'show_name': true,
        'show_state': true,
        'show_icon': true,
        'show_background': false,
        'tap_action': _tap,
        'hold_action': _hold,
      },
    ],
    'tap_action': _tap,
  },
  'swipe': {
    'icon_scale': 150,
    'scroll': true,
    'cards': [
      {'type': 'tile', 'entity': 'light.a'},
      {'type': 'clock'},
    ],
    'autoplay': 5,
    'show_dots': true,
    'dots_position': 'heading',
    'loop': true,
  },
  'tabs': {
    'icon_scale': 150,
    'scroll': true,
    'cards': [
      {'type': 'tile', 'entity': 'light.a', 'tab_name': 'One'},
      {'type': 'clock', 'tab_icon': 'mdi:clock'},
    ],
    'default_tab': 1,
    'alignment': 'center',
  },
  'grid': {
    'icon_scale': 150,
    'scroll': true,
    'cards': [
      {'type': 'tile', 'entity': 'light.a'},
      {'type': 'clock'},
      {'type': 'tile', 'entity': 'light.a'},
    ],
    'columns': 2,
    'square': true,
  },
  'vertical-stack': {
    'icon_scale': 150,
    'scroll': true,
    'cards': [
      {'type': 'tile', 'entity': 'light.a'},
      {'type': 'clock'},
    ],
    'frame': true,
  },
  'horizontal-stack': {
    'icon_scale': 150,
    'scroll': true,
    'cards': [
      {'type': 'tile', 'entity': 'light.a'},
      {'type': 'clock'},
    ],
    'frame': true,
  },
  'navigation': {
    'buttons': [
      {
        'icon': 'mdi:home',
        'name': 'Home',
        'navigation_path': 'main',
        'icon_color': 'red',
        'badge_entities': ['light.a', 'sensor.a'],
      },
    ],
    'show_name': true,
    'icon_size': 28,
  },
  'mini-media-player': {
    'entity': 'media_player.den',
    'layout': 'cover',
    'artwork': 'cover',
    'show_controls': true,
    'show_volume': true,
    'show_library': true,
    'show_source': true,
    'show_power': true,
    'tap_action': {'action': 'none'},
    'hold_action': {'action': 'more-info'},
  },
  'timers': {
    'title': 'Timers',
    'style': 'ring',
    'layout': 'vertical',
    'timer_input': 'keypad',
    'quick_timers': [1, 5, 10],
  },
  'time-alarm': {
    'title': 'Alarms',
    'layout': 'tiles',
    'alarms': 4,
    'show_off': false,
    'alarm_input': 'keypad',
    'show_skip': false,
  },
  'calendar': {
    'title': 'Family',
    'layout': 'up-next',
    'calendars': ['calendar.sam'],
    'days': 5,
    'events': 4,
    'show_location': false,
    'calendar_view': 'week',
    'tap_action': {'action': 'none'},
    'hold_action': {'action': 'none'},
  },
  'todo': {
    'title': 'Chores',
    'layout': 'chips',
    'entity': 'todo.chores',
    'lists': ['todo.chores'],
    'more_lists': ['todo.groceries'],
    'items': 6,
    'show_completed': true,
    'show_due': false,
    'add_button': false,
    'confirm': true,
    'tap_action': {'action': 'none'},
    'hold_action': {'action': 'none'},
  },
  'profile-switcher': {'layout': 'chips', 'show_role': true},
  'energy-flow': {
    'title': 'Energy',
    'layout': 'list',
    'period': {
      'calendar': {'period': 'week', 'offset': -1},
    },
    'source': 'energy',
    'gas': {
      'entity': 'sensor.gas',
      'name': 'Boiler',
      'icon': 'mdi:fire',
      'color': 'red',
      'detail': 'sensor.gas_price',
    },
    'water': {
      'entity': 'sensor.water',
      'name': 'Mains',
      'icon': 'mdi:water',
      'color': '#00a6d6',
      'detail': 'sensor.water_price',
    },
    'grid': {
      'entity': 'sensor.grid_power',
      'return_entity': 'sensor.grid_return',
      'invert': true,
      'name': 'Meter',
      'icon': 'mdi:lightning-bolt',
      'color': '#488fc2',
      'return_color': 'purple',
      'both_directions': true,
      'detail': 'sensor.grid_voltage',
      'outage_entity': 'binary_sensor.grid_available',
      'outage_state': 'off',
    },
    'solar': {
      'entity': 'sensor.solar_power',
      'name': 'Roof',
      'icon': 'mdi:solar-power',
      'color': 'orange',
      'detail': 'sensor.solar_today',
    },
    'battery': {
      'entity': 'sensor.battery_power',
      'charging_entity': 'sensor.battery_charging',
      'level_entity': 'sensor.battery_level',
      'invert': true,
      'name': 'Battery',
      'icon': 'mdi:home-battery',
      'color': 'green',
      'charging_color': 'pink',
      'detail': 'sensor.battery_time',
    },
    'home': {
      'entity': 'sensor.home_power',
      'name': 'House',
      'icon': 'mdi:home',
      'color': 'teal',
      'detail': 'sensor.indoor_temperature',
    },
    'low_carbon': {
      'entity': 'sensor.grid_fossil_fuel_percentage',
      'invert': true,
      'name': 'Clean',
      'icon': 'mdi:leaf',
      'color': 'green',
    },
    'devices': [
      {
        'entity': 'sensor.office_ac_power',
        'name': 'Office AC',
        'icon': 'mdi:air-conditioner',
        'color': 'blue',
        'hide_below': 10,
        'hide_at_zero': true,
        'detail': 'sensor.office_temperature',
      },
    ],
    'dots': false,
    'idle_lines': 'hide',
    'sort_devices': false,
    'kilo_from': 500,
    'kw_decimals': 2,
    'max_power': 8000,
    'line_width': 3,
    'circle_width': 4,
    'tap_action': {'action': 'none'},
    'hold_action': {'action': 'none'},
  },
};

/// A value of each kind, to put where another kind belongs.
const _others = <Object?>[
  'x',
  '',
  7,
  0,
  -3.5,
  1e-9,
  1e9,
  1e300,
  true,
  ['x', 3],
  {'x': 1},
  [
    {'x': 1},
  ],
];

String _kind(Object? v) => switch (v) {
  String() => 'text',
  bool() => 'flag',
  num() => 'number',
  List() => 'list',
  Map() => 'map',
  _ => 'none',
};

/// Every place in [value] that holds a value, as the keys and list places
/// on the way to it.
Iterable<List<Object>> _places(
  Object? value, [
  List<Object> at = const [],
]) sync* {
  if (at.isNotEmpty) yield at;
  if (value is Map) {
    for (final e in value.entries) {
      yield* _places(e.value, [...at, e.key as Object]);
    }
  } else if (value is List) {
    for (final (i, item) in value.indexed) {
      yield* _places(item, [...at, i]);
    }
  }
}

Object? _at(Object? value, List<Object> place) {
  for (final step in place) {
    value = step is int ? (value as List)[step] : (value as Map)[step];
  }
  return value;
}

/// [value] with [next] at [place].
Object? _with(Object? value, List<Object> place, Object? next) {
  if (place.isEmpty) return next;
  final step = place.first;
  if (step is int) {
    final list = [...value as List];
    list[step] = _with(list[step], place.sublist(1), next);
    return list;
  }
  return {...value as Map, step: _with((value)[step], place.sublist(1), next)};
}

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

  @override
  Future<bool> callService(
    String domain,
    String service, {
    Map<String, Object?> data = const {},
    Map<String, Object?>? target,
  }) async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late NativeDashboardManager manager;

  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
  });

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('native-dashboards-values');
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
    manager.entities.applyCompressed({
      'a': {
        'light.a': {
          's': 'on',
          'a': {
            'brightness': 128,
            'supported_color_modes': ['color_temp', 'hs'],
            'color_mode': 'hs',
            'hs_color': [30, 80],
            'min_color_temp_kelvin': 2000,
            'max_color_temp_kelvin': 6500,
          },
        },
        'switch.a': {'s': 'on', 'a': <String, Object?>{}},
        'sensor.a': {
          's': '21.5',
          'a': {'unit_of_measurement': 'C'},
        },
        'sensor.b': {'s': '40', 'a': <String, Object?>{}},
        'cover.a': {
          's': 'open',
          'a': {'current_position': 50, 'supported_features': 255},
        },
        'climate.a': {
          's': 'heat',
          'a': {
            'temperature': 21,
            'current_temperature': 20,
            'min_temp': 7,
            'max_temp': 35,
            'hvac_modes': ['heat', 'cool', 'off'],
            'fan_modes': ['low', 'high'],
            'swing_modes': ['on', 'off'],
            'swing_horizontal_modes': ['on', 'off'],
            'preset_modes': ['eco', 'away'],
            'supported_features': 441,
          },
        },
        'fan.a': {
          's': 'on',
          'a': {
            'percentage': 33,
            'percentage_step': 33.3,
            'oscillating': true,
            'direction': 'reverse',
            'preset_mode': 'auto',
            'preset_modes': ['auto', 'sleep'],
            'supported_features': 63,
          },
        },
        'weather.a': {
          's': 'sunny',
          'a': {'temperature': 20, 'temperature_unit': 'C'},
        },
        'camera.a': {'s': 'idle', 'a': <String, Object?>{}},
        'person.a': {
          's': 'home',
          'a': {'latitude': 1.0, 'longitude': 2.0, 'gps_accuracy': 10},
        },
        'zone.home': {
          's': '1',
          'a': {'latitude': 1.0, 'longitude': 2.0, 'radius': 100},
        },
        'scene.a': {'s': 'on', 'a': <String, Object?>{}},
        'scene.b': {'s': 'on', 'a': <String, Object?>{}},
        'sun.sun': {'s': 'on', 'a': <String, Object?>{}},
      },
    });
  });

  tearDown(() async {
    manager.dispose();
    await dir.delete(recursive: true);
  });

  test('every key of every card type has a value in its sample', () {
    expect(_samples.keys.toSet(), cardFields.keys.toSet());
    for (final MapEntry(key: type, value: sample) in _samples.entries) {
      // A key a type gives its own meaning, as a Template card's icon, is
      // among the keys of every card in the sample.
      expect(
        sample.keys.toSet(),
        cardFields[type]!.keys.toSet().difference(
          commonCardFields.keys.toSet(),
        ),
        reason: 'the $type sample',
      );
      expect(
        unknownDashboardKeys(CodeScope.card, {
          'type': type,
          ..._common,
          ...sample,
        }),
        isEmpty,
        reason: 'the $type sample',
      );
    }
    expect(_common.keys.toSet(), {...commonCardFields.keys}..remove('type'));
  });

  for (final MapEntry(key: type, value: sample) in _samples.entries) {
    testWidgets('a $type card draws whatever its values are', (tester) async {
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final thrown = <String>[];
      // What a wrong value throws, wherever it is thrown, build or not. A
      // card too large for its box is a matter of the sample's size, not
      // of its values. Several errors in one frame come back as one line
      // that names none of them: true then, for the frame to be drawn
      // again with each one kept.
      bool collect() {
        final e = tester.takeException();
        if (e == null) return false;
        final text = '$e'.split('\n').first;
        if (text.startsWith('Multiple exceptions')) return true;
        if (!text.contains('overflowed')) thrown.add(text);
        return false;
      }

      final whole = <String, Object?>{'type': type, ..._common, ...sample};
      late BuildContext context;
      Future<void> pumpCard(Map<String, Object?> config) async {
        final card = DashboardCard.fromJson(config, 'card');
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Builder(
              builder: (c) {
                context = c;
                return Center(
                  child: SizedBox(
                    width: 600,
                    height: 400,
                    child: DashboardCardView(
                      // A card of its own each time, state and all.
                      key: UniqueKey(),
                      card: card,
                      scope: CardScope(
                        manager,
                        DashboardTheme.of(c),
                        DashboardMetrics.of(ScreenClass.regular),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();
      }

      Future<void> draw(Map<String, Object?> config) async {
        await pumpCard(config);
        if (collect()) {
          // Drawn again with every error of the frame kept, as a card at
          // the largest Text scale overflows more than one of its rows.
          final handler = FlutterError.onError;
          final each = <String>[];
          FlutterError.onError = (details) =>
              each.add(details.exceptionAsString().split('\n').first);
          try {
            await pumpCard(config);
          } finally {
            FlutterError.onError = handler;
          }
          thrown.addAll(each.where((text) => !text.contains('overflowed')));
          collect();
        }
        // The card's settings open on the same values.
        try {
          cardSettings(context, config, h24: false, manager: manager);
        } catch (e) {
          thrown.add('settings: ${'$e'.split('\n').first}');
        }
      }

      await draw(whole);
      expect(thrown, isEmpty, reason: 'the sample as it is');

      final failures = <String>[];
      for (final place in _places(whole)) {
        // The type is what picks the card.
        if (place.length == 1 && place.first == 'type') continue;
        final was = _at(whole, place);
        for (final other in _others) {
          if (_kind(other) == _kind(was) && other is! num && other != '') {
            continue;
          }
          final config = (_with(whole, place, other) as Map)
              .cast<String, Object?>();
          await draw(config);
          if (thrown.isNotEmpty) {
            failures.add(
              '${place.join('.')} = ${jsonEncode(other)}: ${thrown.first}',
            );
            thrown.clear();
          }
        }
      }
      // The timers a card starts are done with it.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      collect();
      expect(thrown, isEmpty, reason: 'after the last card');
      expect(failures, isEmpty);
    });
  }

  // The dashboard around the cards: its views, sections and docks.
  final whole = <String, Object?>{
    'schema': 1,
    'id': 'home',
    'path': 'home',
    'title': 'Home',
    'icon': 'mdi:home',
    'theme': 'default',
    'close_button': false,
    'popup_position': 'center',
    'popup_width': '70%',
    'popup_height': 420,
    'popup_max_height': '92%',
    'popup_margins': {'top': 56, 'left': 16, 'bottom': 96, 'right': 16},
    'popup_radius': 32,
    'popup_background_color': '#141415',
    'popup_backdrop': {'dim': 0.6, 'blur': 8},
    'popup_close_button': true,
    'popup_close_on_backdrop': false,
    'short_names': true,
    'skin': 'wood',
    'spacing': {'cards': 4, 'sections': 20},
    'background': {'type': 'color', 'color': '#112233'},
    'created_size': {'width': 1280, 'height': 800},
    'idle_return': {'view': 'main', 'seconds': 60},
    'views': [
      {
        'path': 'main',
        'title': 'Main',
        'icon': 'mdi:home',
        'max_columns': 2,
        'column_widths': [60, 40],
        'margins': {'top': 8, 'left': 8, 'bottom': 8, 'right': 8},
        'spacing': {'cards': 6, 'sections': 24},
        'background': {'type': 'image', 'image': '/local/wall.jpg'},
        'ui_scale': 125,
        'text_scale': 90,
        'visibility': [_state],
        'sections': [
          {
            'id': 'one',
            'column': 0,
            'column_span': 1,
            'spacing': {'cards': 6},
            'visibility': [_state],
            'cards': [
              {'type': 'heading', 'heading': 'Lights'},
              {'type': 'tile', 'entity': 'light.a'},
            ],
          },
          {
            'column': 1,
            'cards': [
              {'type': 'clock'},
            ],
          },
        ],
        'header': {
          'cards': [
            {'type': 'clock'},
          ],
        },
        'footer': {
          'cards': [
            {'type': 'heading', 'heading': 'Foot'},
          ],
        },
      },
      {'path': 'second', 'title': 'Second', 'sections': <Object?>[]},
    ],
    'docks': [
      {
        'id': 'rail',
        'edge': 'left',
        'size': 80,
        'style': 'flat',
        'alignment': 'center',
        'margins': {'top': 4, 'left': 4, 'bottom': 4, 'right': 4},
        'spacing': {'cards': 6},
        'visibility': [_state],
        'cards': [
          {'type': 'navigation'},
        ],
      },
      {
        'edge': 'bottom',
        'cards': [
          {'type': 'navigation'},
        ],
      },
    ],
  };

  test('the sample dashboard has every key of a dashboard and its parts', () {
    final views = whole['views']! as List;
    final view = views.first as Map;
    expect(
      {...whole.keys}..removeAll(dashboardOwnKeys),
      dashboardFields.keys.toSet(),
    );
    expect(view.keys.toSet(), viewFields.keys.toSet());
    expect(
      ((view['sections'] as List).first as Map).keys.toSet(),
      sectionFields.keys.toSet(),
    );
    expect(
      ((whole['docks']! as List).first as Map).keys.toSet(),
      dockFields.keys.toSet(),
    );
  });

  for (final size in const [Size(1280, 800), Size(390, 844)]) {
    testWidgets('a dashboard draws at ${size.width.round()} wide whatever '
        'its values are', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final thrown = <String>[];
      void collect() {
        final e = tester.takeException();
        if (e == null) return;
        final text = '$e'.split('\n').first;
        if (!text.contains('overflowed')) thrown.add(text);
      }

      var drawn = 0, refused = 0;
      Future<void> draw(Map<String, Object?> doc) async {
        final NativeDashboard d;
        try {
          d = NativeDashboard.fromJson(doc);
        } on FormatException {
          // Refused whole is fine: nothing of it reaches a screen.
          refused++;
          return;
        }
        drawn++;
        // Each error on its own: several cards too large for a thin dock
        // would else read as one failure with no name.
        final report = FlutterError.onError;
        FlutterError.onError = (details) {
          final text = details.exceptionAsString().split('\n').first;
          if (!text.contains('overflowed')) thrown.add(text);
        };
        addTearDown(() => FlutterError.onError = report);
        for (final view in [d.views.first.path, d.views.last.path]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: buildTheme(Brightness.light),
              home: Stack(
                children: [
                  NativeDashboardScreen(
                    key: UniqueKey(),
                    manager: manager,
                    dashboard: d,
                    viewPath: ValueNotifier(view),
                    onClose: () {},
                  ),
                ],
              ),
            ),
          );
          await tester.pump();
        }
        FlutterError.onError = report;
        collect();
      }

      await draw(whole);
      expect(thrown, isEmpty, reason: 'the sample as it is');
      expect(drawn, 1);

      final failures = <String>[];
      for (final place in _places(whole)) {
        // What is inside a card is the cards' own test.
        final card = place.indexOf('cards');
        if (card >= 0 && place.length > card + 2) continue;
        if (place.length == 1 && place.first == 'schema') continue;
        final was = _at(whole, place);
        for (final other in _others) {
          if (_kind(other) == _kind(was) && other is! num && other != '') {
            continue;
          }
          await draw((_with(whole, place, other) as Map).cast());
          if (thrown.isNotEmpty) {
            failures.add(
              '${place.join('.')} = ${jsonEncode(other)}: ${thrown.first}',
            );
            thrown.clear();
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      collect();
      expect(thrown, isEmpty, reason: 'after the last dashboard');
      expect(failures, isEmpty);
      expect(drawn, greaterThan(refused));
    });
  }
}
