import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_fields.dart';

/// docs/native-dashboard-keys.md is written from the keys the code editor
/// checks against, so the page never names a key the app does not take or
/// leaves one out. After a key is added or changed, write it again:
///
///     KS_WRITE_DOCS=1 flutter test test/native_dashboard_keys_doc_test.dart
const _page = '../docs/native-dashboard-keys.md';

const _cardNames = {
  'heading': 'Heading',
  'button': 'Button',
  'sensor': 'Sensor',
  'statistic': 'Statistic',
  'entities': 'Entities',
  'tile': 'Tile',
  'glance': 'Glance',
  'badges': 'Badges',
  'picture': 'Picture',
  'picture-entity': 'Camera',
  'markdown': 'Markdown',
  'template': 'Template',
  'light': 'Light',
  'thermostat': 'Thermostat',
  'cover': 'Cover',
  'vacuum': 'Vacuum',
  'fan': 'Fan',
  'mini-graph': 'Mini graph',
  'clock-weather': 'Clock and weather',
  'clock': 'Clock',
  'gauge': 'Gauge',
  'map': 'Map',
  'separator': 'Separator',
  'pill': 'Pill',
  'popup': 'Popup',
  'swipe': 'Swipe',
  'tabs': 'Tabs',
  'grid': 'Grid',
  'vertical-stack': 'Vertical stack',
  'horizontal-stack': 'Horizontal stack',
  'navigation': 'Navigation',
  'mini-media-player': 'Mini media player',
  'timers': 'Timers',
  'time-alarm': 'Time Alarm',
  'calendar': 'Calendar',
  'todo': 'To-do',
  'profile-switcher': 'Profile switcher',
  'energy-flow': 'Energy flow',
};

const _kinds = {
  's': 'text',
  'n': 'number',
  'i': 'whole number',
  'b': '`true` or `false`',
  'l': 'list',
  'm': 'object',
};

/// What a key holds, in words.
String _value(Field f, String key) {
  if (f.kinds == '*') return 'anything';
  if (f.ref == 'action') return 'an [action](#actions)';
  if (f.items?.ref == 'condition') {
    return 'list of [conditions](#visibility-conditions)';
  }
  // A list by its name. The `cards` and `sections` of a `spacing` are
  // numbers.
  final list = f.kinds.contains('l');
  if (list && key == 'cards') return 'list of cards';
  if (key == 'views') return 'list of [views](#view)';
  if (key == 'docks') return 'list of [docks](#dock)';
  if (list && key == 'sections') return 'list of [sections](#section)';
  if (key == 'header' || key == 'footer') return 'a [section](#section)';
  if (f.format == 'kiosk_entities') {
    return '[entities per kiosk](native-dashboards.md#per-kiosk-entities)';
  }
  // A popup's sizes: pixels as a number, or a percent of the screen.
  if (f.format == 'size')
    return 'pixels as a number or a percent such as `70%`';
  if (f.format == 'height') {
    return '`content`, `full`, pixels as a number or a percent such as `70%`';
  }
  String plain(num n) => n == n.roundToDouble() ? '${n.round()}' : '$n';
  final range = f.min != null && f.max != null
      ? ', ${plain(f.min!)} to ${plain(f.max!)}'
      : f.min != null
      ? ', at least ${plain(f.min!)}'
      : '';
  final text = switch (f.format) {
    'entity' => 'entity ID',
    'color' => 'color',
    'icon' => 'icon',
    'time' => 'time such as `08:30`',
    'service' => 'action such as `light.turn_on`',
    'path' => 'view path, `#popup` or link',
    'bound' => '`~` and a number for a soft bound',
    'gradient' => 'gradient name such as `aurora` or a CSS gradient',
    _ => 'text',
  };
  final parts = <String>[];
  for (final k in f.kinds.split('')) {
    if (k == 's' && f.values != null) {
      parts.add([for (final v in f.values!) '`$v`'].join(', '));
    } else if (k == 's') {
      parts.add(text);
    } else if ((k == 'n' || k == 'i') && f.numbersToo) {
      // Said with the texts.
    } else if (k == 'n' || k == 'i') {
      parts.add('${_kinds[k]}$range');
    } else if (k == 'l' && f.items != null) {
      final item = f.items!;
      final of = item.shape != null && !item.kinds.contains('s')
          ? 'objects'
          : item.shape != null
          ? '${item.format == 'entity' ? 'entity IDs' : 'texts'} or objects'
          : item.values != null
          ? [for (final v in item.values!) '`$v`'].join(', ')
          : item.format == 'color'
          ? 'colors'
          : item.kinds == 's' || item.kinds == 'sn'
          ? 'texts'
          : item.kinds == 'n'
          ? 'numbers${item.min != null && item.max != null
                ? ', ${plain(item.min!)} to ${plain(item.max!)}'
                : item.min != null
                ? ', at least ${plain(item.min!)}'
                : ''}'
          : 'values';
      parts.add('list of $of');
    } else {
      parts.add(_kinds[k]!);
    }
  }
  final needs = f.items?.needs ?? f.needs;
  return [
    parts.join(' or '),
    if (needs.isNotEmpty)
      'Needs ${[for (final n in needs) '`$n`'].join(' and ')}.',
  ].join('. ').replaceAll('..', '.');
}

/// The rows of [fields], an object's or a list entry's own keys under
/// the key that holds them.
List<String> _rows(Map<String, Field> fields, [String under = '']) {
  final rows = <String>[];
  for (final MapEntry(:key, value: field) in fields.entries) {
    final name = '$under$key';
    rows.add('| `$name` | ${_value(field, key)} |');
    if (field.shape != null) rows.addAll(_rows(field.shape!, '$name.'));
    if (field.items?.shape != null) {
      rows.addAll(_rows(field.items!.shape!, '$name[].'));
    }
  }
  return rows;
}

List<String> _table(Map<String, Field> fields) => [
  '| Key | Value |',
  '| --- | --- |',
  ..._rows(fields),
  '',
];

String _write() {
  final out = <String>[
    '# Native dashboard keys',
    '',
    'Every key the [code editor](native-dashboards.md#editing-as-code) of a '
        'native dashboard takes. A key under another is written with a dot, '
        'and a key of each entry of a list with `[]`: `grid_options.columns` '
        'and `entities[].name`. A key left out takes its default. Colors are '
        'a name such as `red` or `deep-orange`, `#rrggbb` or `#rrggbbaa`. '
        'The `color` and `background_color` of a card and of its entities '
        'also take a [color of the skin](native-dashboards.md#colors): '
        '`text`, `primary`, `accent` or `disabled`.',
    '',
    'This page is written from the app, so it matches the version it '
        'ships with. Keys can change between versions. Saved dashboards '
        'are updated automatically.',
    '',
    '## Dashboard',
    '',
    'The app sets `schema`, `id` and `path`. They are not shown in the '
        'editor.',
    '',
    ..._table(dashboardFields),
    '## View',
    '',
    ..._table(viewFields),
    '## Section',
    '',
    "A view's `header` and `footer` take the same keys.",
    '',
    ..._table(sectionFields),
    '## Dock',
    '',
    ..._table(dockFields),
    '## Every card',
    '',
    'A card with no `type` is a Tile. `tab_name` and `tab_icon` name a card '
        'on a tab of a Tabs card.',
    '',
    ..._table(commonCardFields),
    '## Cards',
    '',
    'The keys of each card type, besides those of every card.',
    '',
  ];
  for (final MapEntry(key: type, value: fields) in cardFields.entries) {
    out
      ..add('### ${_cardNames[type]}')
      ..add('')
      ..add('`type: $type`')
      ..add('');
    if (openCardTypes.contains(type)) {
      out
        ..add('Takes any other key too, for its templates to read as `config`.')
        ..add('');
    }
    out.addAll(_table(fields));
  }
  out
    ..addAll([
      '### Plugin cards',
      '',
      "`type: plugin:<plugin>/<card>`. A plugin's card takes `entity`, "
          '`forecast_entity`, `tap_action`, `hold_action` and the keys of '
          'its own settings.',
      '',
      '## Visibility conditions',
      '',
      'An entry of a `visibility` list or of the `conditions` of a color '
          'rule. Each condition uses the keys of its kind.',
      '',
    ])
    ..addAll(_table(conditionFields))
    ..addAll([
      '## Actions',
      '',
      'What `tap_action`, `hold_action` and `double_tap_action` hold. Each '
          'action uses the keys of its kind.',
      '',
    ])
    ..addAll(_table(actionFields));
  return '${out.join('\n').trimRight()}\n';
}

void main() {
  test('the keys page is written from the keys the app takes', () {
    expect(_cardNames.keys.toSet(), cardFields.keys.toSet());
    final page = _write();
    final file = File(_page);
    if (Platform.environment['KS_WRITE_DOCS'] == '1') {
      file.writeAsStringSync(page);
    }
    expect(
      file.existsSync() ? file.readAsStringSync() : '',
      page,
      reason:
          'docs/native-dashboard-keys.md is out of date. Write it again '
          'with KS_WRITE_DOCS=1.',
    );
  });
}
