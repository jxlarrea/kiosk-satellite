import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/plugin_cards.dart';

/// A template Start from template offers.
typedef DashboardTemplateChoice = ({
  String id,
  String name,
  String description,
  Uint8List? preview,

  /// The Skin setting's value for the skin it is made for, or null.
  String? skin,
  Map<String, Object?> template,

  /// The name of the plugin that offers it, or null for the built-in one.
  String? plugin,
});

/// The templates Start from template offers: the built-in ones for a
/// tablet, an 8 inch and a 5 inch screen, then those of the enabled plugins.
List<DashboardTemplateChoice> dashboardTemplateChoices(BuildContext context) {
  final l = l10n(context);
  return [
    for (final (id, name, description, template) in [
      (
        'tablet',
        l.nativeDashboardsTemplateTablet,
        l.nativeDashboardsTemplateTabletHint,
        tabletTemplate,
      ),
      (
        'small',
        l.nativeDashboardsTemplateSmall,
        l.nativeDashboardsTemplateSmallHint,
        smallTemplate,
      ),
      (
        'extra-small',
        l.nativeDashboardsTemplateExtraSmall,
        l.nativeDashboardsTemplateExtraSmallHint,
        extraSmallTemplate,
      ),
    ])
      (
        id: id,
        name: name,
        description: description,
        preview: null,
        skin: null,
        template: template,
        plugin: null,
      ),
    for (final t in pluginDashboardTemplates.value.values)
      (
        id: t.id,
        name: t.name,
        description: t.description,
        preview: t.preview,
        skin: t.skin,
        template: t.template,
        plugin: t.plugin,
      ),
  ];
}

/// What the built-in templates pick from Home Assistant: few of each, as a
/// panel shows a handful of things well rather than everything.
const _slots = <String, Object?>{
  'weather': {'domain': 'weather'},
  'climates': {'domain': 'climate', 'count': 2},
  'temps': {
    'domain': 'sensor',
    'device_class': 'temperature',
    'numeric': true,
    'count': 2,
    'prefer': [
      'living',
      'indoor',
      'inside',
      'interior',
      'outdoor',
      'outside',
      'exterior',
    ],
  },
  'humidity': {
    'domain': 'sensor',
    'device_class': 'humidity',
    'numeric': true,
    'count': 2,
    'prefer': ['living', 'indoor', 'inside'],
  },
  // The scenes and scripts used last, which are the ones that matter.
  'scenes': {
    'domain': ['scene', 'script'],
    'count': 5,
    'recent': true,
  },
  // A kiosk's own screen can be a light in Home Assistant: not a room's.
  'lights': {
    'domain': 'light',
    'count': 12,
    'avoid': ['screen', 'display', 'backlight'],
  },
  'fans': {'domain': 'fan', 'count': 2},
  'covers': {'domain': 'cover', 'count': 2},
  // A camera at a door, for the Entrances.
  'cameras': {
    'domain': 'camera',
    'prefer': ['door', 'front', 'entr', 'porch', 'gate', 'driveway', 'garage'],
  },
  'locks': {'domain': 'lock', 'count': 2},
  'people': {'domain': 'person', 'count': 3},
};

Map<String, Object?> _heading(String text) => {
  'type': 'heading',
  'heading': text,
};

/// A tablet's panel, 1920 by 1080 pixels or so (1280 by 720 to lay out):
/// an Overview in three columns with the one camera, then Lights by area
/// and Climate, each showing only what fits.
final tabletTemplate = <String, Object?>{
  'icon': 'mdi:tablet-dashboard',
  'screen': [1280, 720],
  'slots': _slots,
  'views': [
    {
      'path': 'overview',
      'title': 'Overview',
      'icon': 'mdi:home',
      'max_columns': 3,
      'column_widths': [36, 26, 38],
      'fit': true,
      'header': {
        'cards': [
          {
            'type': 'badges',
            'show_name': true,
            'entities': [
              {'for_each': 'people', 'entity': '@item'},
              {'entity': '@temps.0'},
            ],
          },
        ],
      },
      'sections': [
        {
          'column': 0,
          'cards': [
            _heading('Weather'),
            {'type': 'clock-weather', 'entity': '@weather.0'},
          ],
        },
        {
          'column': 0,
          'cards': [
            _heading('Climate'),
            {
              'for_each': 'climates',
              'type': 'tile',
              'entity': '@item',
              'grid_options': {'columns': 6, 'rows': 1},
            },
            {
              'type': 'mini-graph',
              'name': 'Temperature',
              'entities': [
                {'for_each': 'temps', 'entity': '@item'},
              ],
            },
          ],
        },
        {
          'column': 1,
          'cards': [
            _heading('Scenes'),
            {
              'type': 'button',
              'entity': '@scenes.0',
              'grid_options': {'columns': 12},
            },
            {
              'for_each': 'scenes',
              'skip': 1,
              'limit': 4,
              'type': 'button',
              'entity': '@item',
              'grid_options': {'columns': 6},
            },
          ],
        },
        {
          'column': 1,
          'cards': [
            _heading('Covers'),
            {
              'for_each': 'covers',
              'type': 'cover',
              'entity': '@item',
              'show_buttons_control': true,
              'grid_options': {'columns': 12},
            },
          ],
        },
        {
          'column': 2,
          'cards': [
            _heading('Entrances'),
            {'type': 'picture-entity', 'entity': '@cameras.0'},
            {
              'for_each': 'locks',
              'type': 'tile',
              'entity': '@item',
              'grid_options': {'columns': 6, 'rows': 1},
            },
          ],
        },
        {
          'column': 2,
          'cards': [
            {'type': 'mini-media-player'},
          ],
        },
      ],
    },
    {
      'path': 'lights',
      'title': 'Lights',
      'icon': 'mdi:lightbulb-group',
      'max_columns': 3,
      'fit': true,
      'sections': [
        {
          'for_each': 'lights',
          'by': 'area',
          'cards': [
            _heading('@area'),
            {
              'for_each': '@group',
              'type': 'tile',
              'entity': '@item',
              'features': [
                {'type': 'light-brightness'},
              ],
              'grid_options': {'columns': 6},
            },
          ],
        },
      ],
    },
    {
      'path': 'climate',
      'title': 'Climate',
      'icon': 'mdi:thermostat',
      'max_columns': 3,
      'fit': true,
      'sections': [
        {
          'for_each': 'climates',
          'cards': [
            {
              'type': 'thermostat',
              'entity': '@item',
              'features': [
                {'type': 'climate-hvac-modes'},
              ],
            },
          ],
        },
        {
          'cards': [
            _heading('Sensors'),
            {
              'for_each': 'temps',
              'type': 'sensor',
              'entity': '@item',
              'grid_options': {'columns': 6},
            },
            {
              'for_each': 'humidity',
              'type': 'sensor',
              'entity': '@item',
              'grid_options': {'columns': 6},
            },
            {
              'for_each': 'fans',
              'type': 'tile',
              'entity': '@item',
              'grid_options': {'columns': 6, 'rows': 1},
            },
          ],
        },
      ],
    },
  ],
  'docks': [
    {
      'id': 'navigation',
      'edge': 'bottom',
      'cards': [
        {'type': 'navigation'},
      ],
    },
  ],
};

/// An 8 inch panel such as the Echo Show 8, 1280 by 800 pixels (961 by 601
/// to lay out): two columns of fewer, larger cards, no camera.
final smallTemplate = <String, Object?>{
  'icon': 'mdi:tablet',
  'screen': [961, 601],
  'slots': _slots,
  'views': [
    {
      'path': 'overview',
      'title': 'Overview',
      'icon': 'mdi:home',
      'max_columns': 2,
      'fit': true,
      'sections': [
        {
          'column': 0,
          'cards': [
            {'type': 'clock-weather', 'entity': '@weather.0'},
          ],
        },
        {
          'column': 0,
          'cards': [
            {
              'for_each': 'climates',
              'type': 'tile',
              'entity': '@item',
              'grid_options': {'columns': 6, 'rows': 1},
            },
          ],
        },
        {
          'column': 0,
          'cards': [
            {'type': 'mini-media-player'},
          ],
        },
        {
          'column': 1,
          'cards': [
            _heading('Scenes'),
            {
              'for_each': 'scenes',
              'limit': 4,
              'type': 'button',
              'entity': '@item',
              'grid_options': {'columns': 6},
            },
          ],
        },
        {
          'column': 1,
          'cards': [
            {
              'for_each': 'locks',
              'type': 'tile',
              'entity': '@item',
              'grid_options': {'columns': 6, 'rows': 1},
            },
          ],
        },
      ],
    },
    {
      'path': 'lights',
      'title': 'Lights',
      'icon': 'mdi:lightbulb-group',
      'max_columns': 2,
      'fit': true,
      'sections': [
        for (final skip in [0, 6])
          {
            'cards': [
              {
                'for_each': 'lights',
                'skip': skip,
                'limit': 6,
                'type': 'tile',
                'entity': '@item',
                'features': [
                  {'type': 'light-brightness'},
                ],
                'grid_options': {'columns': 6},
              },
            ],
          },
      ],
    },
    {
      'path': 'climate',
      'title': 'Climate',
      'icon': 'mdi:thermostat',
      'max_columns': 2,
      'fit': true,
      'sections': [
        {
          'cards': [
            {
              'type': 'thermostat',
              'entity': '@climates.0',
              'features': [
                {'type': 'climate-hvac-modes'},
              ],
            },
          ],
        },
        {
          'cards': [
            {
              'for_each': 'temps',
              'type': 'sensor',
              'entity': '@item',
              'grid_options': {'columns': 6},
            },
            {
              'for_each': 'humidity',
              'type': 'sensor',
              'entity': '@item',
              'grid_options': {'columns': 6},
            },
            {
              'for_each': 'fans',
              'type': 'tile',
              'entity': '@item',
              'grid_options': {'columns': 6, 'rows': 1},
            },
          ],
        },
      ],
    },
  ],
  'docks': [
    {
      'id': 'navigation',
      'edge': 'bottom',
      'cards': [
        {'type': 'navigation'},
      ],
    },
  ],
};

/// A 5 inch panel such as the Echo Show 5, 960 by 480 pixels (788 by 394
/// to lay out): the essentials in a few large cards, the navigation at the
/// left to keep the screen's little height for them.
final extraSmallTemplate = <String, Object?>{
  'icon': 'mdi:cellphone-screenshot',
  'screen': [788, 394],
  'slots': _slots,
  'views': [
    {
      'path': 'overview',
      'title': 'Overview',
      'icon': 'mdi:home',
      'max_columns': 2,
      'fit': true,
      'sections': [
        {
          'column': 0,
          'cards': [
            {'type': 'clock-weather', 'entity': '@weather.0'},
            {
              'for_each': 'climates',
              'type': 'tile',
              'entity': '@item',
              'grid_options': {'columns': 6, 'rows': 1},
            },
          ],
        },
        {
          'column': 1,
          'cards': [
            {
              'for_each': 'scenes',
              'limit': 4,
              'type': 'button',
              'entity': '@item',
              'grid_options': {'columns': 6},
            },
            {
              'for_each': 'locks',
              'type': 'tile',
              'entity': '@item',
              'grid_options': {'columns': 6, 'rows': 1},
            },
          ],
        },
      ],
    },
    {
      'path': 'lights',
      'title': 'Lights',
      'icon': 'mdi:lightbulb-group',
      'max_columns': 2,
      'fit': true,
      'sections': [
        {
          'cards': [
            {
              'for_each': 'lights',
              'limit': 4,
              'type': 'tile',
              'entity': '@item',
              'grid_options': {'columns': 12, 'rows': 1},
            },
          ],
        },
        {
          'cards': [
            {
              'for_each': 'lights',
              'skip': 4,
              'limit': 4,
              'type': 'tile',
              'entity': '@item',
              'grid_options': {'columns': 12, 'rows': 1},
            },
          ],
        },
      ],
    },
    {
      'path': 'climate',
      'title': 'Climate',
      'icon': 'mdi:thermostat',
      'max_columns': 2,
      'fit': true,
      'sections': [
        {
          'cards': [
            {
              'for_each': 'climates',
              'type': 'thermostat',
              'entity': '@item',
              'layout': 'compact',
              'features': [
                {'type': 'climate-hvac-modes'},
              ],
            },
          ],
        },
        {
          'cards': [
            // Tiles: a Sensor card needs two rows to show its value here.
            for (final slot in ['temps', 'humidity', 'fans'])
              {
                'for_each': slot,
                'limit': slot == 'temps' ? 2 : 1,
                'type': 'tile',
                'entity': '@item',
                'grid_options': {'columns': 12, 'rows': 1},
              },
          ],
        },
      ],
    },
  ],
  'docks': [
    {
      'id': 'navigation',
      'edge': 'left',
      'cards': [
        {'type': 'navigation'},
      ],
    },
  ],
};
