import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_editing.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_preview.dart';
import 'package:kiosk_satellite/ui/native_dashboard/native_dashboard_overlay.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// A view can have a UI scale and a Text scale of its own (issue #1858),
/// in place of the two under Settings > Native Dashboards while the view is
/// on screen. A view with none follows Settings.
Map<String, Object?> _view(String path, {int? ui, int? text}) => {
  'path': path,
  'title': path,
  'ui_scale': ?ui,
  'text_scale': ?text,
  'sections': [
    {
      'cards': [
        {'type': 'heading', 'heading': 'Rooms'},
        {'type': 'heading', 'heading': 'mark-$path'},
      ],
    },
  ],
};

Map<String, Object?> _doc() => {
  'schema': 1,
  'id': 'scales',
  'path': 'scales',
  'title': 'Scales',
  'views': [
    _view('home'),
    _view('big', ui: 150),
    _view('small', text: 80),
    _view('plain'),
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

  // One manager and one registry for every test: the preview host
  // registers its commands once for the life of the app.
  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
    dir = await Directory.systemTemp.createTemp('native-dashboards-scale');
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
      ..textScale.value = 1
      ..viewsToKeep = 4;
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

  test('a view reads its own scales in percent', () {
    DashboardView view(Map<String, Object?> more) => DashboardView.fromJson({
      'path': 'v',
      'sections': <Object?>[],
      ...more,
    }, 0);
    expect(view({}).uiScale, isNull);
    expect(view({}).textScale, isNull);
    expect(view({'ui_scale': 125}).uiScale, 1.25);
    expect(view({'ui_scale': 125}).textScale, isNull);
    expect(view({'text_scale': 80}).textScale, .8);
    expect(view({'ui_scale': 100}).uiScale, 1);
    // Held to the range of the two settings, and nothing but a number is
    // a scale.
    expect(view({'ui_scale': 10}).uiScale, .5);
    expect(view({'text_scale': 900}).textScale, 2);
    expect(view({'ui_scale': '125'}).uiScale, isNull);
    expect(view({'ui_scale': double.nan}).uiScale, isNull);
    expect(view({'text_scale': true}).textScale, isNull);
  });

  test('a view with no scale of its own takes the one of Settings', () {
    final d = NativeDashboard.fromJson(_doc());
    manager
      ..uiScale.value = 1.25
      ..textScale.value = 1.1;
    expect(manager.uiScaleOf(d.view('home')), 1.25);
    expect(manager.textScaleOf(d.view('home')), 1.1);
    expect(manager.uiScaleOf(d.view('big')), 1.5);
    expect(manager.textScaleOf(d.view('big')), 1.1);
    expect(manager.uiScaleOf(d.view('small')), 1.25);
    expect(manager.textScaleOf(d.view('small')), .8);
    expect(manager.uiScaleOf(null), 1.25);
  });

  testWidgets('View settings has a Sizing group that writes both scales', (
    tester,
  ) async {
    final context = await contextOf(tester);
    final plain = DashboardView.fromJson({
      'path': 'v',
      'title': 'V',
      'sections': <Object?>[],
    }, 0);
    var groups = viewSettings(
      context,
      plain,
      edges: (_) => 16,
      uiScale: 115,
      textScale: 90,
    );
    expect(
      [for (final g in groups) g.key],
      ['general', 'layout', 'margins', 'sizing', 'background', 'visibility'],
    );
    final sizing = groups.firstWhere((g) => g.key == 'sizing');
    expect(sizing.title, 'Sizing');
    // Default to begin with, with no number to set.
    expect([for (final r in sizing.rows) r.id], ['ui_scale', 'text_scale']);
    final ui = row(groups, 'ui_scale')!;
    expect(ui.kind, 'select');
    expect(ui.title, 'UI scale');
    expect(ui.value, '');
    expect(ui.options, [('', 'Default'), ('own', 'Custom')]);
    expect(row(groups, 'text_scale')!.title, 'Text scale');
    // Custom starts at the one of Settings, so nothing moves yet.
    final own = ui.apply!('own');
    expect(own['ui_scale'], 115);
    expect(own.containsKey('text_scale'), isFalse);
    expect(row(groups, 'text_scale')!.apply!('own')['text_scale'], 90);

    groups = viewSettings(
      context,
      DashboardView.fromJson({...own, 'text_scale': 80}, 0),
      edges: (_) => 16,
      uiScale: 115,
      textScale: 90,
    );
    expect(
      [for (final r in groups.firstWhere((g) => g.key == 'sizing').rows) r.id],
      ['ui_scale', 'ui_scale_value', 'text_scale', 'text_scale_value'],
    );
    expect(row(groups, 'ui_scale')!.value, 'own');
    final step = row(groups, 'ui_scale_value')!;
    expect(step.kind, 'step');
    expect(step.parent, 'ui_scale');
    expect(step.value, 115);
    expect(step.shown, '115 %');
    expect((step.least, step.most, step.step), (50, 200, 5));
    expect(step.apply!(130)['ui_scale'], 130);
    expect(step.cleaned(900), 200);
    expect(row(groups, 'text_scale_value')!.value, 80);
    // Custom again keeps the number, and Default takes the key away and
    // leaves the other scale.
    expect(row(groups, 'ui_scale')!.apply!('own')['ui_scale'], 115);
    final back = row(groups, 'ui_scale')!.apply!('');
    expect(back.containsKey('ui_scale'), isFalse);
    expect(back['text_scale'], 80);
    expect(back['title'], 'V');
  });

  /// The dashboard as the kiosk draws one opened over it, with a layer
  /// over it as a popup or a more info dialog has.
  Future<void> pumpOpened(WidgetTester tester) async {
    // Large enough to stay one screen class at every scale here, so only
    // the scale changes what a card measures.
    tester.view.physicalSize = const Size(2400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Stack(
          fit: StackFit.expand,
          children: [
            ListenableBuilder(
              listenable: Listenable.merge([manager.current, manager.editor]),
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
                    editor: manager.editor.value,
                  ),
                );
              },
            ),
            IgnorePointer(
              child: DashboardUiScale(
                manager: manager,
                child: const SizedBox.expand(key: ValueKey('layer')),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Size screenSize(WidgetTester tester) =>
      MediaQuery.sizeOf(tester.element(find.byType(NativeDashboardScreen)));
  Size layerSize(WidgetTester tester) =>
      tester.getSize(find.byKey(const ValueKey('layer')));
  // The heading on screen: how tall it is drawn, and its font size.
  double drawn(WidgetTester tester) =>
      tester.getRect(find.text('Rooms')).height;
  double font(WidgetTester tester) => tester
      .renderObject<RenderParagraph>(find.text('Rooms'))
      .text
      .style!
      .fontSize!;
  Future<void> show(WidgetTester tester, String view) async {
    manager.viewPath.value = view;
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  testWidgets('each view is drawn at its own scales', (tester) async {
    expect(manager.open('scales', view: 'home'), isTrue);
    await pumpOpened(tester);
    expect(screenSize(tester), const Size(2400, 1600));
    expect(layerSize(tester), const Size(2400, 1600));
    final height = drawn(tester), size = font(tester);
    final state = tester.state(find.byType(NativeDashboardScreen));

    // A UI scale of 150%: laid out on a screen that much smaller and
    // drawn that much larger, as is what lies over it.
    await show(tester, 'big');
    expect(screenSize(tester), const Size(1600, 1600 / 1.5));
    expect(layerSize(tester), const Size(1600, 1600 / 1.5));
    expect(drawn(tester), closeTo(height * 1.5, .01));
    expect(font(tester), size);
    expect(find.text('mark-big'), findsOneWidget);

    // A Text scale of 80%: the screen's own size, smaller text.
    await show(tester, 'small');
    expect(screenSize(tester), const Size(2400, 1600));
    expect(font(tester), closeTo(size * .8, .001));

    await show(tester, 'plain');
    expect(screenSize(tester), const Size(2400, 1600));
    expect(font(tester), size);
    expect(drawn(tester), closeTo(height, .01));

    // The dashboard is the one built at first all along.
    expect(tester.state(find.byType(NativeDashboardScreen)), same(state));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a view with no scale of its own follows Settings', (
    tester,
  ) async {
    expect(manager.open('scales', view: 'home'), isTrue);
    await pumpOpened(tester);
    final size = font(tester);
    manager
      ..uiScale.value = 1.25
      ..textScale.value = 1.2;
    await tester.pump();
    await tester.pump();
    expect(screenSize(tester), const Size(1920, 1280));
    expect(layerSize(tester), const Size(1920, 1280));
    expect(font(tester), closeTo(size * 1.2, .001));
    // Its own UI scale with the Text scale of Settings, and the other
    // way around.
    await show(tester, 'big');
    expect(screenSize(tester), const Size(1600, 1600 / 1.5));
    expect(font(tester), closeTo(size * 1.2, .001));
    await show(tester, 'small');
    expect(screenSize(tester), const Size(1920, 1280));
    expect(font(tester), closeTo(size * .8, .001));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a view at other scales keeps its cards built while another '
      'view shows', (tester) async {
    expect(manager.open('scales', view: 'home'), isTrue);
    await pumpOpened(tester);
    Finder mark(String view) => find.text('mark-$view', skipOffstage: false);
    final home = tester.element(mark('home'));
    // The view kept built at the same scales is built, and the ones at
    // other scales wait until they show.
    expect(mark('plain'), findsOneWidget);
    expect(mark('big'), findsNothing);
    expect(mark('small'), findsNothing);

    await show(tester, 'big');
    final big = tester.element(mark('big'));
    // Home stays as built, off stage, at the size it had.
    expect(tester.element(mark('home')), same(home));
    expect(find.text('mark-home'), findsNothing);

    await show(tester, 'home');
    expect(tester.element(mark('home')), same(home));
    expect(tester.element(mark('big')), same(big));
    expect(find.text('mark-home'), findsOneWidget);
    expect(find.text('mark-big'), findsNothing);

    // And back: the cards it was shown with, not built again.
    await show(tester, 'big');
    expect(tester.element(mark('big')), same(big));
    expect(screenSize(tester), const Size(1600, 1600 / 1.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a scale changed in edit mode shows at once and keeps the '
      'editor as it is', (tester) async {
    expect(manager.edit('scales', view: 'home'), isTrue);
    await pumpOpened(tester);
    expect(screenSize(tester), const Size(2400, 1600));
    final state = tester.state(find.byType(NativeDashboardScreen));
    final editor = manager.editor.value!;
    Map<String, Object?> home() =>
        ((editor.doc['views'] as List).first as Map).cast<String, Object?>();

    editor.apply(replaceView(editor.doc, 0, {...home(), 'ui_scale': 80}));
    await tester.pump();
    await tester.pump();
    expect(screenSize(tester), const Size(3000, 2000));
    expect(layerSize(tester), const Size(3000, 2000));
    expect(tester.state(find.byType(NativeDashboardScreen)), same(state));
    // Nothing is stored until the edit is saved.
    expect(manager.dashboards.value['scales']!.view('home').uiScale, isNull);

    // Back to Default.
    editor.apply(replaceView(editor.doc, 0, home()..remove('ui_scale')));
    await tester.pump();
    await tester.pump();
    expect(screenSize(tester), const Size(2400, 1600));
    expect(tester.state(find.byType(NativeDashboardScreen)), same(state));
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
        () => commands.execute(name, {'id': 'scales', ...params}),
      ))!;
      expect(r.ok, isTrue, reason: '${r.error}');
      return (r.data as Map).cast<String, Object?>();
    }

    testWidgets("the editor's picture is at the view's own UI scale", (
      tester,
    ) async {
      await host(tester);
      manager.uiScale.value = 1.25;
      final home = await run(tester, 'dashboardPreview', {'view': 'home'});
      expect(home['uiScale'], 1.25);
      expect(home['width'], 960);
      final big = await run(tester, 'dashboardPreview', {'view': 'big'});
      expect(big['uiScale'], 1.5);
      expect(big['width'], 800);
      expect(big['failures'], isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('View settings lists the scales and saves one', (tester) async {
      await host(tester);
      manager.uiScale.value = 1.1;
      Future<List<Map>> rows() async {
        final d = await run(tester, 'dashboardSettings', {
          'target': 'view',
          'view': 0,
        });
        final sizing = (d['groups'] as List).cast<Map>().firstWhere(
          (g) => g['key'] == 'sizing',
        );
        return (sizing['rows'] as List).cast<Map>();
      }

      expect(
        [for (final r in await rows()) r['id']],
        ['ui_scale', 'text_scale'],
      );
      final rev = NativeDashboardManager.dashboardRev(
        manager.dashboards.value['scales']!,
      );
      await run(tester, 'dashboardSetting', {
        'target': 'view',
        'view': 0,
        'rev': rev,
        'row': 'ui_scale',
        'value': 'own',
      });
      // Its own starts at the one of Settings.
      expect(
        manager.dashboards.value['scales']!.view('home').raw['ui_scale'],
        110,
      );
      final step = (await rows()).firstWhere(
        (r) => r['id'] == 'ui_scale_value',
      );
      expect(step['value'], 110);
      expect(step['parent'], 'ui_scale');
      await run(tester, 'dashboardSetting', {
        'target': 'view',
        'view': 0,
        'rev': NativeDashboardManager.dashboardRev(
          manager.dashboards.value['scales']!,
        ),
        'row': 'ui_scale_value',
        'value': 140,
      });
      expect(manager.dashboards.value['scales']!.view('home').uiScale, 1.4);
      expect(tester.takeException(), isNull);
    });
  });
}
