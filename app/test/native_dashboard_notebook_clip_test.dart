import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/theme.dart';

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
}

/// What fills a Notebook card ends at its square ink outline (#2151).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late NativeDashboardManager manager;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('notebook-clip-test-');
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
        'light.desk': {
          's': 'on',
          'a': {
            'supported_color_modes': ['brightness'],
            'color_mode': 'brightness',
            'brightness': 255,
          },
        },
        'camera.door': {'s': 'idle', 'a': <String, Object?>{}},
      },
    });
  });

  tearDownAll(() async {
    manager.dispose();
    await dir.delete(recursive: true);
  });

  final inkClip = find.byWidgetPredicate(
    (w) => w is ClipPath && w.clipper is SketchBoxClipper,
  );

  Future<double> pump(
    WidgetTester tester,
    String skin,
    Widget Function(CardScope scope) card,
  ) async {
    late double radius;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Builder(
          builder: (context) {
            final metrics = DashboardMetrics.of(ScreenClass.regular);
            radius = metrics.radius;
            return Center(
              child: SizedBox(
                width: 300,
                height: 160,
                child: card(
                  CardScope(
                    manager,
                    DashboardTheme.of(context, id: skin),
                    metrics,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();
    return radius;
  }

  /// The clips around [of] that round corners by [radius].
  Finder rounded(double radius) => find.byWidgetPredicate(
    (w) => w is ClipRRect && w.borderRadius == BorderRadius.circular(radius),
  );

  test('the inside of the ink is square and ends at the ink', () {
    for (final size in const [
      Size(88, 85),
      Size(180, 56),
      Size(300, 160),
      Size(700, 420),
    ]) {
      final inside = SketchBoxPainter.inside(size);
      final w = size.width, h = size.height;
      for (final (x, y) in [(0.0, 0.0), (w, 0.0), (w, h), (0.0, h)]) {
        final dx = x == 0 ? 1.0 : -1.0, dy = y == 0 ? 1.0 : -1.0;
        // The ink strays from its line by .8 at the corners at most.
        expect(inside.contains(Offset(x + dx * 3, y + dy * 3)), isTrue);
        expect(inside.contains(Offset(x + dx, y + dy)), isFalse);
      }
      expect(inside.contains(size.center(Offset.zero)), isTrue);
    }
    expect(SketchBoxPainter.inside(const Size(3, 40)).getBounds(), Rect.zero);
  });

  testWidgets('a Notebook card clips to its ink, other skins round', (
    tester,
  ) async {
    Widget shell(CardScope scope) => CardShell(
      scope: scope,
      child: const ColoredBox(color: Colors.red),
    );
    final radius = await pump(tester, 'notebook', shell);
    expect(inkClip, findsOneWidget);
    expect(rounded(radius), findsNothing);
    await pump(tester, 'default', shell);
    expect(inkClip, findsNothing);
    expect(rounded(radius), findsOneWidget);
  });

  for (final (name, config) in <(String, Map<String, Object?>)>[
    ('camera', {'type': 'picture-entity', 'entity': 'camera.door'}),
    (
      'slider pill',
      {'type': 'pill', 'entity': 'light.desk', 'button_type': 'slider'},
    ),
  ]) {
    testWidgets('a $name fills its Notebook card to the ink', (tester) async {
      Widget card(CardScope scope) => DashboardCardView(
        card: DashboardCard.fromJson(config, 'card'),
        scope: scope,
      );
      await pump(tester, 'notebook', card);
      expect(inkClip, findsWidgets);
      expect(find.byType(ClipRRect), findsNothing);
      await pump(tester, 'default', card);
      expect(inkClip, findsNothing);
      expect(find.byType(ClipRRect), findsWidgets);
    });
  }

  testWidgets('a Notebook card with no background keeps rounded corners', (
    tester,
  ) async {
    final radius = await pump(
      tester,
      'notebook',
      (scope) => DashboardCardView(
        card: DashboardCard.fromJson(const {
          'type': 'picture-entity',
          'entity': 'camera.door',
          'show_background': false,
        }, 'card'),
        scope: scope,
      ),
    );
    expect(inkClip, findsNothing);
    expect(rounded(radius), findsWidgets);
  });
}
