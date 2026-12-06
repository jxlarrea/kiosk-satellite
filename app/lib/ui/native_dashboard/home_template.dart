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

/// The templates Start from template offers: the built-in Home, then those
/// of the enabled plugins.
List<DashboardTemplateChoice> dashboardTemplateChoices(BuildContext context) {
  final l = l10n(context);
  return [
    (
      id: 'home',
      name: l.nativeDashboardsHomeTemplate,
      description: l.nativeDashboardsHomeTemplateHint,
      preview: null,
      skin: null,
      template: homeTemplate,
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

/// The template Start from template offers first: an Overview of the home,
/// its Lights by area and its Climate, filled with the person's entities.
/// It is written in the same format plugins write theirs in (see
/// `fillDashboardTemplate`), in English.
const homeTemplate = <String, Object?>{
  'icon': 'mdi:home',
  'slots': {
    'weather': {'domain': 'weather'},
    'climates': {'domain': 'climate', 'count': 4},
    'temps': {
      'domain': 'sensor',
      'device_class': 'temperature',
      'numeric': true,
      'count': 4,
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
      'count': 4,
      'prefer': ['living', 'indoor', 'inside'],
    },
    'scenes': {
      'domain': ['scene', 'script'],
      'count': 6,
    },
    'lights': {'domain': 'light', 'count': 32},
    'fans': {'domain': 'fan', 'count': 6},
    'covers': {'domain': 'cover', 'count': 2},
    'cameras': {'domain': 'camera'},
    'locks': {'domain': 'lock', 'count': 2},
    'people': {'domain': 'person', 'count': 4},
  },
  'views': [
    {
      'path': 'overview',
      'title': 'Overview',
      'icon': 'mdi:home',
      'max_columns': 'auto',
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
          'cards': [
            {'type': 'heading', 'heading': 'Weather'},
            {'type': 'clock-weather', 'entity': '@weather.0'},
          ],
        },
        {
          'cards': [
            {'type': 'heading', 'heading': 'Climate'},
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
                {'entity': '@temps.0'},
                {'entity': '@temps.1'},
              ],
            },
          ],
        },
        {
          'cards': [
            {'type': 'heading', 'heading': 'Scenes'},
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
          'cards': [
            {'type': 'heading', 'heading': 'Covers'},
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
          'cards': [
            {'type': 'heading', 'heading': 'Entrances'},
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
      'max_columns': 'auto',
      'sections': [
        {
          'cards': [
            {'type': 'heading', 'heading': 'Scenes'},
            {
              'for_each': 'scenes',
              'type': 'button',
              'entity': '@item',
              'grid_options': {'columns': 6},
            },
          ],
        },
        {
          'for_each': 'lights',
          'by': 'area',
          'cards': [
            {'type': 'heading', 'heading': '@area'},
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
      'max_columns': 'auto',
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
            {'type': 'heading', 'heading': 'Temperature'},
            {
              'type': 'mini-graph',
              'name': 'Temperature',
              'entities': [
                {'for_each': 'temps', 'entity': '@item'},
              ],
            },
            {
              'for_each': 'temps',
              'type': 'sensor',
              'entity': '@item',
              'grid_options': {'columns': 6},
            },
          ],
        },
        {
          'cards': [
            {'type': 'heading', 'heading': 'Humidity'},
            {
              'for_each': 'humidity',
              'type': 'sensor',
              'entity': '@item',
              'grid_options': {'columns': 6},
            },
          ],
        },
        {
          'cards': [
            {'type': 'heading', 'heading': 'Fans'},
            {
              'for_each': 'fans',
              'type': 'tile',
              'entity': '@item',
              'grid_options': {'columns': 6},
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
