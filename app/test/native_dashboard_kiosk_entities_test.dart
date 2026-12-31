import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_kiosks.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';

Map<String, Object?> tile(Map<String, Object?> picks, {String? entity}) => {
  'type': 'tile',
  'entity': entity ?? 'sensor.kitchen',
  'kiosk_entities': {'entity': picks},
};

bool hidden(Map<String, Object?> card) =>
    '${card['visibility']}'.contains('this_kiosk');

void main() {
  tearDown(() => dashboardKioskId = '');

  test('a card shows its kiosk\'s entity and the others\' elsewhere', () {
    final card = tile({'a': 'sensor.bedroom'});
    expect(cardForKiosk(card, 'a')['entity'], 'sensor.bedroom');
    expect(cardForKiosk(card, 'b')['entity'], 'sensor.kitchen');
    expect(cardForKiosk(card, 'a').containsKey('kiosk_entities'), isFalse);
    expect(hidden(cardForKiosk(card, 'b')), isFalse);
  });

  test('a card with nothing for a kiosk is hidden there', () {
    final card = {
      ...tile({'a': 'sensor.bedroom', 'others': false}),
      'visibility': [
        {'condition': 'state', 'entity': 'light.a', 'state': 'on'},
      ],
    };
    final b = cardForKiosk(card, 'b');
    expect(hidden(b), isTrue);
    expect((b['visibility'] as List).length, 2);
    expect(b['entity'], 'sensor.kitchen');
    expect(hidden(cardForKiosk(card, 'a')), isFalse);
  });

  test('a card with no entity at all keeps the same map', () {
    final card = <String, Object?>{'type': 'tile', 'entity': 'sensor.a'};
    expect(identical(cardForKiosk(card, 'a'), card), isTrue);
  });

  test('a picture without its entity stays', () {
    final card = {
      ...tile({'a': 'person.x', 'others': false}),
      'type': 'picture',
    };
    final b = cardForKiosk(card, 'b');
    expect(hidden(b), isFalse);
    expect(b.containsKey('entity'), isFalse);
  });

  test('this kiosk\'s player is a pick of its own', () {
    final card = {
      'type': 'mini-media-player',
      'entity': 'media_player.x',
      'kiosk_entities': {
        'entity': {'a': ''},
      },
    };
    expect(cardForKiosk(card, 'a').containsKey('entity'), isFalse);
    expect(hidden(cardForKiosk(card, 'a')), isFalse);
    expect(cardForKiosk(card, 'b')['entity'], 'media_player.x');
  });

  group('lists', () {
    Map<String, Object?> glance(String type, List<Object?> rows) => {
      'type': type,
      'entities': rows,
    };
    final own = {
      'entity': 'sensor.a_battery',
      'name': 'Battery',
      'kiosk_entities': {
        'entity': {
          'a': 'sensor.a_battery',
          'b': 'sensor.b_battery',
          'others': false,
        },
      },
    };

    test('an entry shows the kiosk\'s own or is left out', () {
      final card = glance('glance', ['sensor.x', own]);
      expect(cardForKiosk(card, 'b')['entities'], [
        'sensor.x',
        {'entity': 'sensor.b_battery', 'name': 'Battery'},
      ]);
      expect(cardForKiosk(card, 'c')['entities'], ['sensor.x']);
      expect(hidden(cardForKiosk(card, 'c')), isFalse);
    });

    test('a card with every entry left out is hidden', () {
      expect(hidden(cardForKiosk(glance('glance', [own]), 'c')), isTrue);
      // The list of a card with an entity of its own is an extra.
      final vacuum = {
        ...glance('vacuum', [own]),
        'entity': 'vacuum.x',
      };
      expect(hidden(cardForKiosk(vacuum, 'c')), isFalse);
      // So is the list of a heading, which has its text.
      final heading = cardForKiosk({
        ...glance('heading', [own]),
        'heading': 'Kitchen',
      }, 'c');
      expect(hidden(heading), isFalse);
      expect(heading['entities'], isEmpty);
    });

    test('a badge keeps its place and is hidden', () {
      final c = cardForKiosk(glance('badges', [own, 'sensor.x']), 'c');
      final rows = c['entities'] as List;
      expect(rows.length, 2);
      expect(hidden((rows.first as Map).cast()), isTrue);
    });
  });

  test('cards inside a card and parts of a card are resolved', () {
    final card = {
      'type': 'vertical-stack',
      'cards': [
        tile({'a': 'sensor.bedroom', 'others': false}),
      ],
    };
    final a = DashboardCard.fromJson(card, 'x', kiosk: 'a');
    expect(a.stackCards.single.entity, 'sensor.bedroom');
    final b = DashboardCard.fromJson(card, 'x', kiosk: 'b');
    expect(hidden(b.stackCards.single.config), isTrue);
    final energy = {
      'type': 'energy-flow',
      'solar': {
        'entity': 'sensor.s',
        'name': 'Roof',
        'kiosk_entities': {
          'entity': {'a': 'sensor.t', 'others': false},
        },
      },
    };
    expect(cardForKiosk(energy, 'a')['solar'], {
      'entity': 'sensor.t',
      'name': 'Roof',
    });
    expect(cardForKiosk(energy, 'b')['solar'], {'name': 'Roof'});
  });

  test('the document keeps every pick', () {
    final doc = <String, Object?>{
      'schema': 1,
      'id': 'd',
      'path': 'd',
      'views': [
        {
          'path': 'v',
          'sections': [
            {
              'cards': [
                tile({'a': 'sensor.bedroom'}),
              ],
            },
          ],
        },
      ],
    };
    dashboardKioskId = 'a';
    final d = NativeDashboard.fromJson(doc);
    expect(d.views.first.sections.first.cards.first.entity, 'sensor.bedroom');
    expect(d.view('v').entityIds, {'sensor.bedroom'});
    expect(d.toJson(), doc);
    expect(
      d.views.first.sections.first.raw,
      (doc['views'] as List).first['sections'].first,
    );
    // Nothing the app cleans up on load or on a save drops them.
    expect(withoutRetiredFields(doc), isNull);
    final b = NativeDashboard.fromJson(doc, kiosk: 'b');
    expect(b.views.first.sections.first.cards.first.entity, 'sensor.kitchen');
  });

  test('turning it on and off keeps an entity in the setting', () {
    expect(standingEntity({'a': 'x.1'}, 'x.2', 'x.3'), 'x.2');
    expect(standingEntity({'a': 'x.1', 'b': 'x.3'}, null, 'x.3'), 'x.3');
    expect(standingEntity({'a': 'x.1'}, null, 'x.3'), 'x.1');
    expect(standingEntity({}, null, 'x.3'), isNull);
    expect(sharedEntity({'a': 'x.1', 'b': 'x.2'}, null, 'b'), 'x.2');
    expect(sharedEntity({'a': 'x.1'}, 'x.9', 'a'), 'x.9');
    final on = withKioskEntities(
      {'entity': 'x.1'},
      'entity',
      {'a': 'x.1'},
      others: false,
    );
    expect(kioskEntitiesOf(on, 'entity')?.others, isNull);
    expect(withKioskEntities(on, 'entity', null), {'entity': 'x.1'});
  });

  group('the same entity of every kiosk', () {
    Map<String, Object?> device(String id, String host, String name) => {
      'id': id,
      'name': name,
      'manufacturer': 'kiosk_satellite',
      'configuration_url': 'http://$host:2324',
    };
    Map<String, Object?> entity(
      String id,
      String device,
      String unique, {
      String? off,
    }) => {
      'entity_id': id,
      'device_id': device,
      'platform': 'esphome',
      'unique_id': unique,
      'disabled_by': off,
    };
    const a = 'AA:BB:CC:DD:EE:01', b = 'AA:BB:CC:DD:EE:02';
    const c = 'AA:BB:CC:DD:EE:03';
    final devices = [
      device('da', '10.0.0.1', 'Kitchen'),
      device('db', '10.0.0.2', 'Bedroom'),
      // Moved to another address since: found by its name.
      device('dc', '10.0.0.9', 'Hallway'),
    ];
    final entities = [
      entity('sensor.kitchen_battery', 'da', '$a/0/sensor/Battery'),
      entity('sensor.kitchen_volume', 'da', '$a/0/number/Volume'),
      entity('sensor.bed_batt', 'db', '$b/0/sensor/Battery'),
      entity('sensor.hall_battery', 'dc', '$c/0/sensor/Battery'),
      entity('number.hall_volume', 'dc', '$c/0/number/Volume', off: 'user'),
      {
        'entity_id': 'sensor.outside',
        'device_id': 'dz',
        'platform': 'mqtt',
        'unique_id': 'abc',
      },
    ];
    final kiosks = [
      (id: 'ka', name: 'Kitchen', addresses: ['10.0.0.1'], port: 2324),
      (id: 'kb', name: 'Other', addresses: ['10.0.0.2'], port: 2324),
      (id: 'kc', name: 'Hallway', addresses: ['10.0.0.3'], port: 2324),
    ];
    Map<String, String> find(String id) => kioskOwnEntities(
      id,
      devices: devices,
      entities: entities,
      kiosks: kiosks,
    );

    test('is found by the address or the name of its device', () {
      expect(find('sensor.bed_batt'), {
        'ka': 'sensor.kitchen_battery',
        'kb': 'sensor.bed_batt',
        'kc': 'sensor.hall_battery',
      });
    });

    test('is left out where it is disabled and empty for any other', () {
      expect(find('sensor.kitchen_volume'), {'ka': 'sensor.kitchen_volume'});
      expect(find('sensor.outside'), isEmpty);
      expect(find('sensor.unknown'), isEmpty);
    });
  });
}
