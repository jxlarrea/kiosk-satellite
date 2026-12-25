import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/managers/native_dashboards/plugin_cards.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart'
    show fontFamilyOptions;
import 'package:kiosk_satellite/ui/clock_faces.dart';
import 'package:kiosk_satellite/ui/native_dashboard/clock_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/template_expr.dart';
import 'package:kiosk_satellite/ui/native_dashboard/vector_view.dart';
import 'package:kiosk_satellite/ui/theme.dart';

class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}
}

class _Names implements TemplateScope {
  const _Names(this.names);
  final Map<String, Object?> names;

  @override
  Object? name(String name) => names[name];

  @override
  Object? call(String fn, List<Object?> args) => null;
}

/// The font of a template's text (#2147).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late NativeDashboardManager manager;

  setUpAll(() async {
    for (final (family, file) in [('Rubik', 'Rubik'), ('Oswald', 'Oswald')]) {
      await (FontLoader(
        family,
      )..addFont(rootBundle.load('assets/fonts/$file.ttf'))).load();
    }
    dir = await Directory.systemTemp.createTemp('template-font-test-');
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

  tearDown(() => dashboardPluginCards.replaceAll(const {}));

  test('a font is one of the Clock card\'s, anything else the skin\'s', () {
    for (final font in fontFamilyOptions) {
      expect(
        cardFontFamily(font),
        font == 'system' ? 'sans-serif' : clockFontFamily(font),
        reason: font,
      );
    }
    for (final font in [null, '', 'default', 'comic-sans', 'Oswald', 3]) {
      expect(cardFontFamily(font), isNull, reason: '$font');
    }
  });

  testWidgets('a text block draws in its font', (tester) async {
    Future<String?> family(Map<String, Object?> block, String words) async {
      const type = 'plugin:test-font/card';
      dashboardPluginCards.replaceAll({
        type: PluginCard(
          type: type,
          name: 'Test Font',
          settings: const [],
          template: {'type': 'text', ...block},
          asset: (name) => name,
        ),
      });
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (context) => Center(
              child: SizedBox(
                width: 400,
                height: 160,
                child: DashboardCardView(
                  card: DashboardCard.fromJson({
                    'type': type,
                    'hand': 'casual',
                  }, 'card'),
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(context, id: 'linen'),
                    DashboardMetrics.of(ScreenClass.regular),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return tester.widget<Text>(find.text(words)).style!.fontFamily;
    }

    expect(await family({'text': 'Mix'}, 'Mix'), 'Montserrat');
    expect(await family({'text': 'Mix', 'font': 'nope'}, 'Mix'), 'Montserrat');
    expect(await family({'text': 'Mix', 'font': 'oswald'}, 'Mix'), 'Oswald');
    // An expression picks it, as with any other value.
    expect(
      await family({'text': 'Mix', 'font': '=config.hand'}, 'Mix'),
      'casual',
    );
    expect(
      await family({
        'items': ['A', 'B'],
        'font': 'cursive',
      }, 'A, B'),
      'cursive',
    );
  });

  testWidgets('a drawing\'s text draws in its font', (tester) async {
    Future<Uint8List> pixels(
      List<Map<String, Object?>> ops, {
      String fontFamily = 'Rubik',
    }) async {
      final key = GlobalKey();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 200,
                height: 80,
                child: VectorView(
                  block: {'type': 'vector', 'ops': ops},
                  scope: const _Names({'hand': 'oswald'}),
                  fontFamily: fontFamily,
                  run: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return (await tester.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage();
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List();
      }))!;
    }

    Map<String, Object?> op(double y, [String? font]) => {
      'type': 'text',
      'x': 4,
      'y': y,
      'size': 24,
      'text': 'Mixtape',
      'font': ?font,
    };

    final rubik = await pixels([op(0)]);
    final oswald = await pixels([op(0)], fontFamily: 'Oswald');
    expect(rubik, isNot(oswald));
    expect(await pixels([op(0, 'oswald')]), oswald);
    expect(await pixels([op(0, '=hand')]), oswald);
    expect(await pixels([op(0, 'nope')]), rubik);
    // The same words in two fonts in one drawing.
    final both = await pixels([op(0), op(40, 'oswald')]);
    expect(both, isNot(await pixels([op(0), op(40)])));
    expect(both, await pixels([op(0, 'rubik'), op(40)], fontFamily: 'Oswald'));
  });
}
