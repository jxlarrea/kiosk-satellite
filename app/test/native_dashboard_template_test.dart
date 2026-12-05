import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_template.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';

void main() {
  const words = (
    home: 'Home',
    devices: 'Devices',
    weather: 'Weather',
    climate: 'Climate',
    scenes: 'Scenes',
    lights: 'Lights',
    covers: 'Covers',
    entrances: 'Entrances',
    switches: 'Switches',
    media: 'Media',
    sensors: 'Sensors',
    temperature: 'Temperature',
  );

  TemplateEntity e(String id, String state, [Map<String, Object?>? a]) =>
      (id: id, state: state, attributes: a ?? {'friendly_name': id});

  final entities = [
    e('weather.home', 'cloudy'),
    e('climate.living', 'cool'),
    e('climate.dining', 'off'),
    e('sensor.bath', '26', {'device_class': 'temperature'}),
    e('sensor.inside', '24.5', {'device_class': 'temperature'}),
    e('sensor.outside', '28.1', {'device_class': 'temperature'}),
    for (var i = 0; i < 6; i++) e('scene.s$i', 'unknown'),
    for (var i = 0; i < 6; i++) e('scene.t$i', '2026-12-04T10:00:00'),
    for (var i = 0; i < 10; i++) e('light.l$i', 'off'),
    e('cover.curtains', 'closed'),
    e('cover.awning', 'open'),
    e('camera.door', 'idle'),
    e('lock.front', 'locked'),
    e('person.ana', 'home'),
    e('person.leo', 'not_home'),
    e('switch.fan', 'off'),
    e('media_player.kitchen', 'idle'),
    e('binary_sensor.door', 'off', {'device_class': 'door'}),
    e('light.gone', 'unavailable'),
  ];

  NativeDashboard build(Size screen) => NativeDashboard.fromJson(
    templateDashboard(
      title: 'Living room',
      path: 'living-room',
      entities: entities,
      screen: screen,
      words: words,
    ),
  );

  test('a small screen takes two columns and a tablet three', () {
    expect(build(const Size(961, 600)).views.first.maxColumns, 2);
    expect(build(const Size(787, 393)).views.first.maxColumns, 2);
    expect(build(const Size(1280, 800)).views.first.maxColumns, 3);
  });

  test('two views, a Navigation dock and badges in the header', () {
    final d = build(const Size(1280, 800));
    expect(d.views.map((v) => v.title), ['Home', 'Devices']);
    expect(d.docks.single.cards.single.type, 'navigation');
    final badges = d.views.first.header!.cards.single;
    expect(badges.type, 'badges');
    expect(badges.entityIds, {'person.ana', 'person.leo', 'sensor.inside'});
    final types = [
      for (final s in d.views.first.sections)
        for (final c in s.cards) c.type,
    ];
    expect(types, contains('clock-weather'));
    expect(types, contains('mini-graph'));
    // Scenes that were never run count: their state is "unknown".
    expect(types.where((t) => t == 'button'), isNotEmpty);
    // Nothing unavailable is used.
    expect(d.views.expand((v) => v.entityIds), isNot(contains('light.gone')));
  });

  test('each view fits on its screen', () {
    for (final screen in const [
      Size(787, 393),
      Size(961, 600),
      Size(1280, 800),
    ]) {
      final d = build(screen);
      final m = DashboardMetrics.of(screenClassOf(screen));
      final free = layoutDocks(d.docks, screen, screenClassOf(screen), m).free;
      for (final v in d.views) {
        expect(
          layoutView(v, free.width, m).height,
          lessThanOrEqualTo(free.height),
          reason: '${v.title} at $screen',
        );
        expect(v.sections, isNotEmpty, reason: '${v.title} at $screen');
      }
    }
  });
}
