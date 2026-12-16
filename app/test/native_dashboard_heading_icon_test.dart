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
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// A Heading card takes Home Assistant's `icon` (issue #1973): the icon
/// stands before the heading, in its color and a little larger than its
/// text, and the card's settings pick it with the icon picker.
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

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('native-dashboards-heading');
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
  });

  tearDownAll(() async {
    manager.dispose();
    await dir.delete(recursive: true);
  });

  Future<void> pumpHeading(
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
              height: 60,
              child: DashboardCardView(
                key: UniqueKey(),
                card: DashboardCard.fromJson({
                  'type': 'heading',
                  ...config,
                }, 'card'),
                scope: CardScope(
                  manager,
                  DashboardTheme.of(c),
                  DashboardMetrics.of(ScreenClass.regular),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the icon stands before the heading, in its color', (
    tester,
  ) async {
    await pumpHeading(tester, {
      'heading': 'Lights',
      'icon': 'mdi:lightbulb',
      'heading_style': 'subtitle',
    });
    final icon = tester.widget<MdiIcon>(find.byType(MdiIcon));
    expect(icon.name, 'mdi:lightbulb');
    final text = tester.widget<Text>(find.text('Lights'));
    expect(icon.color, text.style!.color);
    expect(icon.size, greaterThan(text.style!.fontSize!));
    expect(
      tester.getCenter(find.byType(MdiIcon)).dx,
      lessThan(tester.getTopLeft(find.text('Lights')).dx),
    );
    // A long heading is cut short beside the icon, not pushed past it.
    await pumpHeading(tester, {
      'heading': 'A heading far too long for the room it has ' * 3,
      'icon': 'mdi:lightbulb',
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('no icon, or an empty one, draws the heading alone', (
    tester,
  ) async {
    for (final icon in [null, '', '  ']) {
      await pumpHeading(tester, {'heading': 'Lights', 'icon': ?icon});
      expect(find.byType(MdiIcon), findsNothing, reason: '$icon');
      expect(find.text('Lights'), findsOneWidget);
    }
    // An icon with no heading draws on its own.
    await pumpHeading(tester, {'icon': 'mdi:lightbulb'});
    expect(find.byType(MdiIcon), findsOneWidget);
  });

  testWidgets('the settings pick the icon after the heading', (tester) async {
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
    final card = <String, Object?>{'type': 'heading', 'heading': 'Lights'};
    final rows = cardSettings(
      context,
      card,
      h24: false,
    ).expand((g) => g.rows).toList();
    final ids = [for (final r in rows) r.id];
    expect(ids.indexOf('icon'), ids.indexOf('heading') + 1);
    final icon = rows.firstWhere((r) => r.id == 'icon');
    expect(icon.kind, 'icon');
    expect(icon.value, isNull);
    final set = icon.apply!('mdi:sofa');
    expect(set['icon'], 'mdi:sofa');
    final again = cardSettings(
      context,
      set,
      h24: false,
    ).expand((g) => g.rows).firstWhere((r) => r.id == 'icon');
    expect(again.value, 'mdi:sofa');
    expect(again.apply!(null), isNot(contains('icon')));
  });

  test('the code editor takes icon on a heading', () {
    List<String> codes(String yaml) => [
      for (final i in checkDashboardCode(
        CodeScope.card,
        readDashboardYaml(yaml).value,
      ))
        i.code,
    ];
    expect(
      codes('type: heading\nheading: Lights\nicon: mdi:lightbulb\n'),
      isEmpty,
    );
    // What is no icon name is a warning, as on any other card.
    expect(codes('type: heading\nheading: Lights\nicon: My Icon\n'), [
      'badIcon',
    ]);
  });
}
