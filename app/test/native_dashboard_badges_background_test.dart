import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_fields.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_yaml.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/mdi_icon.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/extra_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// A Badges card with `show_background` off draws each badge as its icon
/// and its text with no chip, on one line as tall as a Heading card, so
/// the two sit side by side in a horizontal stack.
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
  late Directory dir;
  late NativeDashboardManager manager;
  final m = DashboardMetrics.of(ScreenClass.regular);

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('native-dashboards-badges');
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
        'sensor.temp': {
          's': '21',
          'a': {
            'friendly_name': 'Living room',
            'unit_of_measurement': '°C',
            'icon': 'mdi:thermometer',
          },
        },
      },
    });
  });

  tearDownAll(() async {
    manager.dispose();
    await dir.delete(recursive: true);
  });

  DashboardCard card(Map<String, Object?> config) =>
      DashboardCard.fromJson({'type': 'badges', ...config}, 'card');

  Future<void> pumpBadges(
    WidgetTester tester,
    Map<String, Object?> config,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Builder(
          builder: (c) => Center(
            child: SizedBox(
              width: 400,
              height: 120,
              child: DashboardCardView(
                key: UniqueKey(),
                card: card(config),
                scope: CardScope(manager, DashboardTheme.of(c), m),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('with no background a badge is its icon and one line of '
      'text, with no chip', (tester) async {
    await pumpBadges(tester, {
      'show_name': true,
      'entities': ['sensor.temp'],
    });
    // The chip: the name over the state on a card.
    expect(find.text('Living room'), findsOneWidget);
    expect(find.byType(DecoratedBox), findsWidgets);

    await pumpBadges(tester, {
      'show_name': true,
      'show_background': false,
      'background_color': 'red',
      'entities': [
        {'entity': 'sensor.temp', 'background_color': 'blue'},
      ],
    });
    final text = find.text('Living room');
    expect(text, findsOneWidget);
    expect(find.textContaining(' · 21'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BadgesCard),
        matching: find.byType(DecoratedBox),
      ),
      findsNothing,
    );
    // The muted color of a Heading card's subtitle, whatever background
    // color the card or the badge names.
    final context = tester.element(find.byType(BadgesCard));
    expect(
      tester.widget<Text>(text).style!.color,
      DashboardTheme.of(context).headingColor(subtitle: true),
    );
    // The icon before the text, on the same line.
    expect(
      tester.getCenter(find.byType(MdiIcon)).dx,
      lessThan(tester.getTopLeft(text).dx),
    );
    expect(
      tester.getCenter(find.byType(MdiIcon)).dy,
      closeTo(tester.getCenter(text).dy, 1),
    );
    expect(tester.takeException(), isNull);

    // A long name is cut short and the state after it stays whole.
    await pumpBadges(tester, {
      'show_name': true,
      'show_background': false,
      'entities': [
        {'entity': 'sensor.temp', 'name': 'A name far too long ' * 6},
      ],
    });
    expect(tester.takeException(), isNull);
    final state = find.textContaining(' · 21');
    expect(tester.getSize(state).width, greaterThan(20));
    expect(
      tester.getRect(state).right,
      lessThanOrEqualTo(tester.getRect(find.byType(BadgesCard)).right),
    );
  });

  testWidgets('the state alone, the name alone and the icon alone', (
    tester,
  ) async {
    await pumpBadges(tester, {
      'show_background': false,
      'entities': ['sensor.temp'],
    });
    expect(find.textContaining('21'), findsOneWidget);
    expect(find.textContaining('Living room'), findsNothing);

    await pumpBadges(tester, {
      'show_background': false,
      'show_state': false,
      'entities': ['sensor.temp'],
    });
    expect(find.text('Living room'), findsOneWidget);

    await pumpBadges(tester, {
      'show_background': false,
      'show_state': false,
      'show_name': false,
      'entities': ['sensor.temp'],
    });
    expect(find.byType(Text), findsNothing);
    expect(find.byType(MdiIcon), findsOneWidget);
  });

  test('one line of badges with no background is as tall as a heading', () {
    // At a width no card above was drawn at, so none has a measured height.
    final plain = card({
      'show_background': false,
      'entities': ['sensor.temp'],
    });
    expect(badgesHeight(plain, 404, m), m.headingHeight);
    final compact = DashboardMetrics.of(ScreenClass.compact);
    expect(badgesHeight(plain, 404, compact), compact.headingHeight);
    // The chips stay as they were.
    final chips = card({
      'entities': ['sensor.temp'],
    });
    expect(badgesHeight(chips, 404, m), badgeHeight(m) + 4);
    // Badges that do not fit wrap onto more lines.
    final many = card({
      'show_background': false,
      'show_name': true,
      'entities': List.filled(6, 'sensor.temp'),
    });
    expect(badgesHeight(many, 404, m), greaterThan(2 * plainBadgeHeight(m)));
  });

  testWidgets('the switch is on by default and hides the background colors', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    List<SettingRow> rows(Map<String, Object?> config) => cardSettings(
      context,
      config,
      h24: false,
    ).expand((g) => g.rows).toList();
    final config = <String, Object?>{
      'type': 'badges',
      'entities': ['sensor.temp'],
    };
    final on = rows(config);
    final row = on.firstWhere((r) => r.id == 'show_background');
    expect(row.kind, 'switch');
    expect(row.value, true);
    expect(on.any((r) => r.id == 'background_color'), isTrue);
    final off = row.apply!(false);
    expect(off['show_background'], false);
    expect(rows(off).any((r) => r.id == 'background_color'), isFalse);
    expect(
      rows(off).firstWhere((r) => r.id == 'show_background').apply!(true),
      isNot(contains('show_background')),
    );

    // A badge's own background color goes with it.
    List<SettingRow> badge(Map<String, Object?> config) =>
        badgeSettings(context, config, 0).expand((g) => g.rows).toList();
    expect(badge(config).any((r) => r.id == 'background_color'), isTrue);
    expect(badge(off).any((r) => r.id == 'background_color'), isFalse);
  });

  test('the code editor takes show_background on a Badges card', () {
    expect(fieldsOfCard('badges')!.containsKey('show_background'), isTrue);
    List<String> codes(String yaml) => [
      for (final i in checkDashboardCode(
        CodeScope.card,
        readDashboardYaml(yaml).value,
      ))
        i.code,
    ];
    expect(
      codes('type: badges\nshow_background: false\nentities:\n  - sensor.a\n'),
      isEmpty,
    );
  });
}
