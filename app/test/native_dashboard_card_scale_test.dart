import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_editing.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_fields.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_preview.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/native_dashboard_overlay.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// A card can have a Text scale of its own (issue #1876), in place of its
/// view's and of the one under Settings > Native Dashboards: a reading to
/// see from across the room next to cards at their usual size. A card with
/// none follows its view, and the cards a stack holds follow the stack.
Map<String, Object?> _heading(String text, {int? scale}) => {
  'type': 'heading',
  'heading': text,
  'text_scale': ?scale,
};

Map<String, Object?> _view(
  String path,
  List<Map<String, Object?>> cards, {
  int? text,
}) => {
  'path': path,
  'title': path,
  'text_scale': ?text,
  'sections': [
    {'cards': cards},
  ],
};

Map<String, Object?> _doc() => {
  'schema': 1,
  'id': 'cards',
  'path': 'cards',
  'title': 'Cards',
  'views': [
    _view('home', [
      _heading('Plain'),
      _heading('Large', scale: 150),
      {
        'type': 'vertical-stack',
        'text_scale': 200,
        'cards': [_heading('Held'), _heading('Own', scale: 120)],
      },
    ]),
    // A view at 80% whose card keeps its own 150%.
    _view('small', [
      _heading('Plain'),
      _heading('Large', scale: 150),
    ], text: 80),
  ],
};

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
  late CommandRegistry commands;

  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
    dir = await Directory.systemTemp.createTemp('native-dashboards-card-scale');
    final log = Logger();
    commands = CommandRegistry(log);
    manager = NativeDashboardManager(
      EventBus(),
      commands,
      log,
      baseUrl: () => '',
      token: () => '',
      language: () => 'en',
      directory: () async => dir,
      socket: _FakeSocket(log),
    );
    await manager.init();
  });

  setUp(() async {
    manager
      ..uiScale.value = 1
      ..textScale.value = 1;
    await manager.put(_doc());
  });

  tearDown(() {
    manager
      ..discardEditing()
      ..close();
  });

  tearDownAll(() async {
    manager.dispose();
    await dir.delete(recursive: true);
  });

  DashboardCard card(Map<String, Object?> config) =>
      DashboardCard.fromJson(config, 'c');

  SettingRow? row(List<SettingGroup> groups, String id) =>
      groups.expand((g) => g.rows).where((r) => r.id == id).firstOrNull;

  Future<BuildContext> contextOf(WidgetTester tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox();
          },
        ),
      ),
    );
    return captured;
  }

  test('a card reads its own Text scale in percent', () {
    expect(card({'type': 'tile'}).textScale, isNull);
    expect(card({'type': 'tile', 'text_scale': 150}).textScale, 1.5);
    expect(card({'type': 'tile', 'text_scale': 100}).textScale, 1);
    // Held to the range of the setting, and nothing but a number is a
    // scale.
    expect(card({'type': 'tile', 'text_scale': 10}).textScale, .5);
    expect(card({'type': 'tile', 'text_scale': 900}).textScale, 2);
    expect(card({'type': 'tile', 'text_scale': '150'}).textScale, isNull);
    expect(card({'type': 'tile', 'text_scale': true}).textScale, isNull);
  });

  test('every card takes text_scale, in the range of the setting', () {
    for (final type in ['tile', 'button', 'entities', 'vertical-stack']) {
      final field = fieldsOfCard(type)!['text_scale']!;
      expect((field.min, field.max), (50, 200), reason: type);
    }
  });

  test('a Text scale takes the place of the one before it', () {
    final base = DashboardMetrics.of(ScreenClass.regular);
    expect(base.textScale, 1);
    expect(base.withTextScale(1), same(base));
    final view = base.withTextScale(.8);
    expect(view.textScale, .8);
    expect(view.name, closeTo(base.name * .8, 1e-9));
    // The card's 150% is of the text's own size, not of the view's 80%.
    final own = view.forCard(card({'type': 'tile', 'text_scale': 150}));
    expect(own.textScale, 1.5);
    for (final (was, now) in [
      (base.title, own.title),
      (base.name, own.name),
      (base.state, own.state),
      (base.big, own.big),
    ]) {
      expect(now, closeTo(was * 1.5, 1e-9));
    }
    // Nothing but the text moves.
    expect(
      (own.rowHeight, own.gap, own.disc, own.ring, own.radius),
      (base.rowHeight, base.gap, base.disc, base.ring, base.radius),
    );
    // A card with none keeps what it was given, and a corner radius or
    // edit mode keeps the scale.
    expect(view.forCard(card({'type': 'tile'})), same(view));
    expect(own.withRadius(4).textScale, 1.5);
    expect(own.withRadius(4).name, own.name);
    expect(own.editing.textScale, 1.5);
  });

  test('a card sized to its content is measured at its own Text scale', () {
    final m = DashboardMetrics.of(ScreenClass.regular);
    Map<String, Object?> button({int? scale}) => {
      'type': 'button',
      'entity': 'light.desk',
      'show_state': true,
      'text_scale': ?scale,
    };
    final plain = cardAutoHeight(card(button()), 300, m);
    final large = cardAutoHeight(card(button(scale: 200)), 300, m);
    expect(large, greaterThan(plain));
    expect(large, cardAutoHeight(card(button()), 300, m.withTextScale(2)));
    // A stack's cards are measured at the stack's scale, and one with a
    // scale of its own at its own.
    Map<String, Object?> stack(List<Map<String, Object?>> cards) => {
      'type': 'vertical-stack',
      'text_scale': 200,
      'cards': cards,
    };
    expect(cardAutoHeight(card(stack([button()])), 300, m), large);
    expect(cardAutoHeight(card(stack([button(scale: 100)])), 300, m), plain);
  });

  test('a held card starts from the scale of the nearest card that holds '
      'it', () {
    final tabs = <String, Object?>{
      'type': 'tabs',
      'text_scale': 130,
      'cards': [
        {
          'type': 'vertical-stack',
          'text_scale': 170,
          'cards': [
            {'type': 'tile', 'text_scale': 60},
          ],
        },
        {
          'type': 'vertical-stack',
          'cards': [
            {'type': 'tile'},
          ],
        },
      ],
    };
    // The card itself has no holder, and its own scale does not count.
    expect(heldTextScale(tabs, const []), isNull);
    expect(heldTextScale(tabs, const [0]), 130);
    expect(heldTextScale(tabs, const [0, 0]), 170);
    expect(heldTextScale(tabs, const [1, 0]), 130);
    expect(heldTextScale({'type': 'vertical-stack'}, const [0]), isNull);
  });

  testWidgets('Size has a Text scale that writes the card', (tester) async {
    final context = await contextOf(tester);
    final tile = <String, Object?>{'type': 'tile', 'entity': 'light.desk'};
    List<SettingGroup> of(Map<String, Object?> card) =>
        cardSettings(context, card, h24: true, textScale: 90);
    var groups = of(tile);
    List<String> size() => [
      for (final r in groups.firstWhere((g) => g.key == 'size').rows) r.id,
    ];
    // Default to begin with, with no number to set.
    expect(size(), ['columns', 'rows', 'text_scale', 'icon_scale']);
    final scale = row(groups, 'text_scale')!;
    expect(scale.kind, 'select');
    expect(scale.title, 'Text scale');
    expect(scale.value, '');
    expect(scale.options, [('', 'Default'), ('own', 'Custom')]);
    // Custom starts at the view's scale, so nothing moves yet.
    final own = scale.apply!('own');
    expect(own['text_scale'], 90);

    groups = of(own);
    expect(size(), [
      'columns',
      'rows',
      'text_scale',
      'text_scale_value',
      'icon_scale',
    ]);
    expect(row(groups, 'text_scale')!.value, 'own');
    final step = row(groups, 'text_scale_value')!;
    expect(step.kind, 'step');
    expect(step.parent, 'text_scale');
    expect(step.value, 90);
    expect(step.shown, '90 %');
    expect((step.least, step.most, step.step), (50, 200, 5));
    expect(step.apply!(150)['text_scale'], 150);
    expect(step.cleaned(900), 200);
    // Custom again keeps the number, and Default takes the key away and
    // leaves the rest of the card.
    expect(row(groups, 'text_scale')!.apply!('own')['text_scale'], 90);
    final back = row(groups, 'text_scale')!.apply!('');
    expect(back.containsKey('text_scale'), isFalse);
    expect(back['entity'], 'light.desk');

    // A stack has it for the cards it holds. A Picture card has no words
    // and a popup has no Size.
    groups = of({'type': 'vertical-stack', 'cards': <Object?>[]});
    expect(row(groups, 'text_scale'), isNotNull);
    groups = of({'type': 'picture', 'image': 'https://example.com/a.png'});
    expect(row(groups, 'text_scale'), isNull);
    groups = of({'type': 'popup', 'name': 'More', 'cards': <Object?>[]});
    expect(row(groups, 'text_scale'), isNull);
  });

  Future<void> pumpOpened(WidgetTester tester) async {
    tester.view.physicalSize = const Size(2400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: ListenableBuilder(
          listenable: manager.current,
          builder: (context, _) {
            final d = manager.current.value;
            if (d == null) return const SizedBox.shrink();
            return DashboardUiScale(
              manager: manager,
              dashboard: d,
              viewPath: manager.viewPath,
              child: NativeDashboardScreen(
                manager: manager,
                dashboard: d,
                viewPath: manager.viewPath,
                onClose: manager.close,
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  double font(WidgetTester tester, String heading) => tester
      .renderObject<RenderParagraph>(find.text(heading))
      .text
      .style!
      .fontSize!;

  testWidgets('a card is drawn at its own Text scale and the others at '
      "their view's", (tester) async {
    expect(manager.open('cards', view: 'home'), isTrue);
    await pumpOpened(tester);
    final size = font(tester, 'Plain');
    expect(size, DashboardMetrics.of(ScreenClass.regular).title);
    expect(font(tester, 'Large'), closeTo(size * 1.5, .001));
    // The stack's cards take its scale, and one keeps its own.
    expect(font(tester, 'Held'), closeTo(size * 2, .001));
    expect(font(tester, 'Own'), closeTo(size * 1.2, .001));

    // The Text scale of Settings moves the cards with none of their own.
    manager.textScale.value = 1.2;
    await tester.pump();
    await tester.pump();
    expect(font(tester, 'Plain'), closeTo(size * 1.2, .001));
    expect(font(tester, 'Large'), closeTo(size * 1.5, .001));
    expect(font(tester, 'Held'), closeTo(size * 2, .001));

    // On a view at 80% the card still reads at 150%.
    manager.viewPath.value = 'small';
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(font(tester, 'Plain'), closeTo(size * .8, .001));
    expect(font(tester, 'Large'), closeTo(size * 1.5, .001));
    expect(tester.takeException(), isNull);
  });

  group('the remote admin', () {
    Future<void> host(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Stack(
            children: [
              DashboardPreviewHost(manager: manager, commands: commands),
            ],
          ),
        ),
      );
    }

    Future<Map<String, Object?>> run(
      WidgetTester tester,
      String name,
      Map<String, Object?> params,
    ) async {
      final r = (await tester.runAsync(
        () => commands.execute(name, {'id': 'cards', ...params}),
      ))!;
      expect(r.ok, isTrue, reason: '${r.error}');
      return (r.data as Map).cast<String, Object?>();
    }

    testWidgets("a card's Size lists the Text scale and saves one", (
      tester,
    ) async {
      await host(tester);
      manager.textScale.value = 1.1;
      Map<String, Object?> at(int view) => {
        'target': 'card',
        'at': {'view': view, 'section': 0, 'card': 0},
      };
      Future<List<Map>> rows(int view) async {
        final d = await run(tester, 'dashboardSettings', at(view));
        final size = (d['groups'] as List).cast<Map>().firstWhere(
          (g) => g['key'] == 'size',
        );
        return (size['rows'] as List).cast<Map>();
      }

      String rev() => NativeDashboardManager.dashboardRev(
        manager.dashboards.value['cards']!,
      );
      Map<String, Object?> stored(int view) => manager
          .dashboards
          .value['cards']!
          .views[view]
          .sections
          .first
          .cards
          .first
          .config;

      expect((await rows(0)).last['id'], 'text_scale');
      // Its own starts at the one of Settings, and on a view with a Text
      // scale of its own at the view's.
      await run(tester, 'dashboardSetting', {
        ...at(0),
        'rev': rev(),
        'row': 'text_scale',
        'value': 'own',
      });
      expect(stored(0)['text_scale'], 110);
      await run(tester, 'dashboardSetting', {
        ...at(1),
        'rev': rev(),
        'row': 'text_scale',
        'value': 'own',
      });
      expect(stored(1)['text_scale'], 80);

      // A card in a stack starts at the stack's.
      final held = {
        'target': 'card',
        'at': {'view': 0, 'section': 0, 'card': 2},
        'child': 0,
      };
      await run(tester, 'dashboardSetting', {
        ...held,
        'rev': rev(),
        'row': 'text_scale',
        'value': 'own',
      });
      expect(
        manager
            .dashboards
            .value['cards']!
            .views[0]
            .sections
            .first
            .cards[2]
            .stackCards
            .first
            .config['text_scale'],
        200,
      );

      final step = (await rows(0)).last;
      expect(step['id'], 'text_scale_value');
      expect(step['value'], 110);
      expect(step['parent'], 'text_scale');
      await run(tester, 'dashboardSetting', {
        ...at(0),
        'rev': rev(),
        'row': 'text_scale_value',
        'value': 175,
      });
      expect(stored(0)['text_scale'], 175);
      expect(tester.takeException(), isNull);
    });
  });
}
