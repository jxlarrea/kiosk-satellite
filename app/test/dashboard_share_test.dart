import 'dart:convert';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_share.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_template.dart';

/// A dashboard as the editor stores it, with what a share has to handle:
/// the same light on two cards, an action that names a service, a kiosk
/// condition, a kiosk camera card and a plugin card.
Map<String, Object?> homeDoc() => {
  'schema': 1,
  'id': 'home',
  'path': 'home',
  'title': 'Home',
  'views': [
    {
      'path': 'main',
      'title': 'Main',
      'sections': [
        {
          'cards': [
            {'type': 'heading', 'heading': 'Kitchen'},
            {'type': 'tile', 'entity': 'light.kitchen'},
            {'type': 'tile', 'entity': 'light.hall'},
            {
              'type': 'button',
              'name': 'Bright',
              'tap_action': {
                'action': 'perform-action',
                'perform_action': 'light.turn_on',
                'target': {'entity_id': 'light.kitchen'},
              },
            },
            {
              'type': 'sensor',
              'entity': 'sensor.kitchen_temp',
              'visibility': [
                {
                  'condition': 'this_kiosk',
                  'kiosks': ['abc123'],
                },
                {'condition': 'state', 'entity': 'light.hall', 'state': 'on'},
              ],
            },
            {'type': 'picture-entity', 'camera': 'front-door-view'},
            {
              'type': 'button',
              'name': 'Cozy',
              'tap_action': {
                'action': 'perform-action',
                'perform_action': 'script.cozy_lights',
              },
            },
            {'type': 'plugin:wall-panels/poster', 'entity': 'media_player.tv'},
          ],
        },
      ],
    },
  ],
  'docks': <Object?>[],
};

const kinds = <String, EntityKind>{
  'sensor.kitchen_temp': (deviceClass: 'temperature', numeric: true),
};

TemplateEntity e(String id, String state, {Map<String, Object?>? a}) => (
  id: id,
  state: state,
  attributes: a ?? {'friendly_name': id},
  area: null,
  category: null,
  changed: null,
);

void main() {
  test('with entity IDs the dashboard travels as it is', () {
    final file = exportDashboard(
      homeDoc(),
      entityIds: true,
      appVersion: '2026.12.3',
      skin: 'plugin:wall-panels/vivid',
      kinds: kinds,
    );
    expect(file['format'], dashboardFileFormat);
    expect(file['entities'], isTrue);
    expect(file['plugins'], ['wall-panels']);
    expect(file['skin'], 'plugin:wall-panels/vivid');
    final d = file['dashboard'] as Map;
    expect(d.containsKey('id'), isFalse);
    expect(d.containsKey('path'), isFalse);
    expect(jsonEncode(d), contains('light.kitchen'));
    expect((file['kinds'] as Map)['sensor.kitchen_temp'], {
      'device_class': 'temperature',
      'numeric': true,
    });
  });

  test('entities picked per kiosk go only with the entity IDs', () {
    final doc = homeDoc();
    final cards =
        ((((doc['views'] as List).first as Map)['sections'] as List).first
                as Map)['cards']
            as List;
    cards.add({
      'type': 'tile',
      'entity': 'sensor.kitchen_battery',
      'kiosk_entities': {
        'entity': {'kiosk1': 'sensor.hall_battery', 'others': false},
      },
    });
    String file({required bool ids}) => jsonEncode(
      exportDashboard(doc, entityIds: ids, appVersion: '1', kinds: kinds),
    );
    expect(file(ids: true), contains('sensor.hall_battery'));
    expect(file(ids: false), isNot(contains('kiosk1')));
    expect(file(ids: false), isNot(contains('kiosk_entities')));
  });

  test('without entity IDs each entity is a slot and nothing names one', () {
    final file = exportDashboard(
      homeDoc(),
      entityIds: false,
      appVersion: '2026.12.3',
      kinds: kinds,
    );
    expect(file['entities'], isFalse);
    expect(file.containsKey('kinds'), isFalse);
    final d = file['dashboard'] as Map;
    final text = jsonEncode(d);
    for (final id in [
      'light.kitchen',
      'light.hall',
      'sensor.kitchen_temp',
      'media_player.tv',
      'abc123',
      'front-door-view',
      'cozy_lights',
    ]) {
      expect(text, isNot(contains(id)), reason: id);
    }
    // A service is not an entity.
    expect(text, contains('light.turn_on'));
    final slots = d['slots'] as Map;
    // The kitchen light on two cards is one slot.
    expect(slots.length, 5);
    expect(slots['e1'], {
      'domain': 'light',
      'avoid': ['screen', 'display', 'backlight'],
      'unique': true,
    });
    expect(
      slots.values,
      contains(
        equals({
          'domain': 'sensor',
          'device_class': 'temperature',
          'numeric': true,
          'unique': true,
        }),
      ),
    );
    final cards =
        (((d['views'] as List).single as Map)['sections'] as List)
                .single['cards']
            as List;
    expect(cards[1]['entity'], '@e1.0');
    expect(cards[3]['tap_action']['target']['entity_id'], '@e1.0');
    // A script run as an action is a script entity, run by turn_on.
    final cozy = cards.firstWhere((c) => c['name'] == 'Cozy');
    expect(cozy['tap_action']['perform_action'], 'script.turn_on');
    expect(cozy['tap_action']['target']['entity_id'], startsWith('@e'));
    // The kiosk condition and the kiosk camera card stayed home.
    expect(cards.where((c) => c['type'] == 'picture-entity'), isEmpty);
    expect((cards[4]['visibility'] as List).single['condition'], 'state');
  });

  test('a file reads back, and an unknown or newer one is refused', () {
    final file = exportDashboard(
      homeDoc(),
      entityIds: true,
      appVersion: '2026.12.3',
    );
    final read = readDashboardFile(jsonDecode(jsonEncode(file)));
    expect(read.entityIds, isTrue);
    expect(read.plugins, ['wall-panels']);
    expect(
      () => readDashboardFile({'format': 'something'}),
      throwsFormatException,
    );
    expect(
      () => readDashboardFile({...file, 'version': dashboardFileVersion + 1}),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          'newer dashboard file',
        ),
      ),
    );
  });

  test('picked from another home, each slot takes an entity of its own', () {
    final file = readDashboardFile(
      jsonDecode(
        jsonEncode(
          exportDashboard(
            homeDoc(),
            entityIds: false,
            appVersion: '2026.12.3',
            kinds: kinds,
          ),
        ),
      ),
    );
    final doc = fillDashboardTemplate(
      templateOf(file),
      title: 'Shared',
      path: 'shared',
      entities: [
        e('light.balcony_kiosk_screen', 'on'),
        e('light.desk', 'on'),
        e('light.porch', 'off'),
        e('sensor.humidity', '40', a: {'device_class': 'humidity'}),
        e('sensor.office', '21.5', a: {'device_class': 'temperature'}),
      ],
      screen: const Size(1280, 800),
    );
    final d = NativeDashboard.fromJson(doc);
    final cards = d.views.single.sections.single.cards;
    final tiles = [
      for (final c in cards)
        if (c.type == 'tile') c.entity,
    ];
    // Two lights for two light cards, not the same one twice.
    expect(tiles.toSet(), {'light.desk', 'light.porch'});
    // The temperature card found the temperature sensor.
    expect(cards.firstWhere((c) => c.type == 'sensor').entity, 'sensor.office');
    // This home has no media player: the plugin card is left out.
    expect(cards.where((c) => c.type.startsWith('plugin:')), isEmpty);
  });

  test('a file with entity IDs can be picked from this home too', () {
    final file = readDashboardFile(
      jsonDecode(
        jsonEncode(
          exportDashboard(
            homeDoc(),
            entityIds: true,
            appVersion: '2026.12.3',
            kinds: kinds,
          ),
        ),
      ),
    );
    final template = templateOf(file);
    expect(jsonEncode(template), isNot(contains('light.kitchen')));
    expect(
      (template['slots'] as Map).values,
      contains(containsPair('device_class', 'temperature')),
    );
  });
}
