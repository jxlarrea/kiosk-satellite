import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_editing.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/glass_material.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/resized_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A dashboard and each of its views can have a background of their own
/// (issue #1851): the view's, else the dashboard's, else the one under
/// Settings > Native Dashboards.
void main() {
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

  SettingRow row(List<SettingGroup> groups, String id) =>
      groups.expand((g) => g.rows).firstWhere((r) => r.id == id);

  Map<String, Object?> doc({
    Object? background,
    Map<String, Object?> views = const {},
  }) => {
    'schema': 1,
    'id': 'd',
    'path': 'd',
    'background': ?background,
    'views': [
      for (final p in ['home', 'lights', 'energy', 'plain'])
        {
          'path': p,
          'title': p,
          'sections': <Object?>[],
          'background': ?views[p],
        },
    ],
  };

  test('a background names its kind and what the kind needs', () {
    expect(ownBackground(null), isNull);
    expect(ownBackground('blue'), isNull);
    expect(ownBackground({'type': 'skin'}), (kind: 'skin', value: ''));
    expect(ownBackground({'type': 'color', 'color': ' #112233 '}), (
      kind: 'color',
      value: '#112233',
    ));
    expect(ownBackground({'type': 'image', 'image': '/local/a.jpg'}), (
      kind: 'image',
      value: '/local/a.jpg',
    ));
    // A kind with nothing to draw, and anything else, is no background of
    // its own.
    expect(ownBackground({'type': 'color'}), isNull);
    expect(ownBackground({'type': 'image', 'image': '  '}), isNull);
    expect(ownBackground({'type': 'image', 'image': 4}), isNull);
    expect(ownBackground({'type': 'video', 'image': '/local/a.jpg'}), isNull);
    expect(ownBackground({'color': '#112233'}), isNull);

    final d = NativeDashboard.fromJson(
      doc(
        background: {'type': 'color', 'color': 'red'},
        views: {
          'lights': {'type': 'skin'},
        },
      ),
    );
    expect(d.background, (kind: 'color', value: 'red'));
    expect(d.view('home').background, isNull);
    expect(d.view('lights').background, (kind: 'skin', value: ''));
  });

  testWidgets('Dashboard settings and View settings set the background', (
    tester,
  ) async {
    final context = await contextOf(tester);
    List<SettingGroup> of(Map<String, Object?> d) =>
        dashboardSettings(context, NativeDashboard.fromJson(d));

    // None of its own until asked: the list alone, on Default.
    final group = of(doc()).singleWhere((g) => g.key == 'background');
    expect(group.title, 'Background');
    expect([for (final r in group.rows) r.id], ['background']);
    final kind = group.rows.single;
    expect(kind.kind, 'select');
    expect(kind.value, '');
    expect(kind.options, [
      ('', 'Default'),
      ('skin', 'Skin'),
      ('color', 'Color'),
      ('gradient', 'Gradient'),
      ('image', 'Image URL'),
    ]);

    // Color starts with a color and offers its row.
    final color = kind.applyDoc!(doc(), 'color');
    expect(color['background'], {'type': 'color', 'color': ownBackgroundColor});
    expect(
      [for (final r in of(color).last.rows) r.id],
      ['background', 'background_color'],
    );
    final picked = row(of(color), 'background_color');
    expect(picked.kind, 'color');
    expect(picked.parent, 'background');
    expect(picked.value, ownBackgroundColor);
    final teal = picked.applyDoc!(color, 'teal');
    expect(teal['background'], {'type': 'color', 'color': 'teal'});
    expect(NativeDashboard.fromJson(teal).background, (
      kind: 'color',
      value: 'teal',
    ));
    // Default in the color row leaves a kind with no color, which draws
    // what it would without it.
    final cleared = picked.applyDoc!(color, null);
    expect(cleared['background'], {'type': 'color'});
    expect(NativeDashboard.fromJson(cleared).background, isNull);

    // Image URL offers the address, which is kept from one kind to the
    // next only while it is that kind.
    final image = row(of(teal), 'background').applyDoc!(teal, 'image');
    expect(image['background'], {'type': 'image'});
    expect(
      [for (final r in of(image).last.rows) r.id],
      ['background', 'background_image'],
    );
    final address = row(of(image), 'background_image');
    expect(address.kind, 'text');
    expect(address.title, 'Image URL');
    expect(address.value, '');
    final typed = address.applyDoc!(image, ' /local/wall.jpg ');
    expect(typed['background'], {'type': 'image', 'image': '/local/wall.jpg'});
    expect(row(of(typed), 'background_image').value, '/local/wall.jpg');
    expect(row(of(typed), 'background_image').applyDoc!(typed, ''), image);

    // Skin has nothing more to set, and Default takes the key away.
    final skin = row(of(typed), 'background').applyDoc!(typed, 'skin');
    expect(skin['background'], {'type': 'skin'});
    expect([for (final r in of(skin).last.rows) r.id], ['background']);
    expect(row(of(skin), 'background').applyDoc!(skin, ''), doc());
    // Picking Default with none set writes nothing.
    expect(kind.applyDoc!(doc(), ''), doc());

    // A view has the same rows, and its first choice is the dashboard's.
    List<SettingGroup> ofView(Map<String, Object?> raw) =>
        viewSettings(context, DashboardView.fromJson(raw, 0), edges: (_) => 16);
    const view = <String, Object?>{'path': 'home', 'sections': <Object?>[]};
    expect(ofView(view).map((g) => g.key), [
      'general',
      'layout',
      'margins',
      'sizing',
      'background',
      'visibility',
    ]);
    final viewKind = row(ofView(view), 'background');
    expect(viewKind.options.first, ('', 'Dashboard default'));
    expect(viewKind.value, '');
    final viewImage = viewKind.apply!('image');
    expect(viewImage['background'], {'type': 'image'});
    final viewTyped = row(ofView(viewImage), 'background_image').apply!(
      'https://example.com/a.jpg',
    );
    expect(viewTyped['background'], {
      'type': 'image',
      'image': 'https://example.com/a.jpg',
    });
    expect(row(ofView(viewTyped), 'background').apply!(''), view);
  });

  testWidgets('a view draws its own background, else its dashboard\'s, else '
      'the one of Settings', (tester) async {
    final asked = <(String, Map<String, String>)>[];
    final fetch = SizedImage.fetch;
    SizedImage.fetch = (url, headers) async {
      asked.add((url, headers));
      throw StateError('no network in a test');
    };
    addTearDown(() => SizedImage.fetch = fetch);

    late DashboardTheme theme;
    Future<void> pump(
      Map<String, Object?> d,
      String view, {
      ({String kind, String value})? settings,
      bool reachable = true,
    }) async {
      final dashboard = NativeDashboard.fromJson(d);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              theme = DashboardTheme.of(context);
              return DashboardBackdrop.of(
                theme: theme,
                dashboard: dashboard,
                view: dashboard.view(view),
                settings: settings,
                image: (src) => !reachable || src == null
                    ? null
                    : (
                        uri: Uri.parse(
                          src.startsWith('http') ? src : 'http://ha.local$src',
                        ),
                        headers: src.startsWith('http')
                            ? const <String, String>{}
                            : const {'Authorization': 'Bearer t'},
                      ),
              );
            },
          ),
        ),
      );
      await tester.pump();
    }

    // The boxes of color the backdrop itself draws.
    final drawn = find.descendant(
      of: find.byType(DashboardBackdrop),
      matching: find.byType(ColoredBox),
    );
    Color fill() => tester.widget<ColoredBox>(drawn).color;
    const settings = (kind: 'color', value: '10,20,30');
    final own = doc(
      background: {'type': 'color', 'color': '#112233'},
      views: {
        'lights': {'type': 'color', 'color': '#445566'},
        'energy': {'type': 'image', 'image': '/local/wall.jpg'},
        'plain': {'type': 'skin'},
      },
    );

    // Nothing of their own: the one of Settings, or the skin's.
    await pump(doc(), 'home', settings: settings);
    expect(fill(), const Color.fromARGB(255, 10, 20, 30));
    await pump(doc(), 'home');
    expect(fill(), theme.background);

    // The dashboard's own goes over the one of Settings.
    await pump(own, 'home', settings: settings);
    expect(fill(), const Color(0xFF112233));
    // A view's own goes over its dashboard's: a color, the skin's own
    // background and an image.
    await pump(own, 'lights', settings: settings);
    expect(fill(), const Color(0xFF445566));
    await pump(own, 'plain', settings: settings);
    expect(fill(), theme.background);
    expect(find.byType(Image), findsNothing);
    await pump(own, 'energy', settings: settings);
    final picture = tester.widget<Image>(find.byType(Image)).image;
    expect(picture, isA<SizedImage>());
    expect((picture as SizedImage).source, 'http://ha.local/local/wall.jpg');
    expect(picture.file, isFalse);
    // A path on Home Assistant is asked for with its token.
    expect(asked.last.$1, 'http://ha.local/local/wall.jpg');
    expect(asked.last.$2, {'Authorization': 'Bearer t'});
    // The skin's own background lies under the image, and stays when the
    // image cannot be found.
    expect(fill(), theme.background);
    await pump(own, 'energy', settings: settings, reachable: false);
    expect(find.byType(Image), findsNothing);
    expect(fill(), theme.background);

    // A color one can see through lies over the skin's own background.
    await pump(
      doc(background: {'type': 'color', 'color': '#11223380'}),
      'home',
    );
    final boxes = tester.widgetList<ColoredBox>(drawn).toList();
    expect(boxes, hasLength(2));
    expect(boxes.first.color, theme.background);
    expect(boxes.last.color.a, closeTo(128 / 255, .01));

    // A view with a kind and nothing to draw takes its dashboard's.
    await pump(
      doc(
        background: {'type': 'color', 'color': '#112233'},
        views: {
          'home': {'type': 'image'},
        },
      ),
      'home',
    );
    expect(fill(), const Color(0xFF112233));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Image URL background refreshes on a start dashboard and '
      'respects screensaver coverage (issue #1987)', (tester) async {
    SharedPreferences.setMockInitialValues({
      'ks.dashboards.background': 'image_url',
      'ks.dashboards.background_url': 'https://picsum.photos/1024/768',
      'ks.dashboards.background_refresh': 5,
    });
    final c = AppContainer();
    await c.settings.init();
    c.watchDashboardBackground();
    addTearDown(() async {
      c.screensaver.activeView.removeListener(
        c.nativeDashboards.backgroundShown,
      );
      c.screensaver.nowPlayingCovers.removeListener(
        c.nativeDashboards.backgroundShown,
      );
      await c.nativeDashboards.dispose();
      await c.bus.dispose();
    });

    // NativeDashboardManager.init wires home, current and screensaver to
    // backgroundShown. Wire them here since init is skipped without disk.
    for (final n in [
      c.nativeDashboards.home,
      c.nativeDashboards.current,
      c.nativeDashboards.screensaver,
    ]) {
      n.addListener(c.nativeDashboards.backgroundShown);
    }
    final hall = NativeDashboard.fromJson(doc());
    c.nativeDashboards.dashboards.value = {'d': hall};

    // Start dashboard loaded in home with current left null: refreshes run.
    c.nativeDashboards.setHomeLink('ks://dashboard/d');
    expect(c.nativeDashboards.current.value, isNull);
    expect(c.nativeDashboards.home.value, same(hall));
    expect(c.nativeDashboards.backgroundFetch.value, 0);

    await tester.pump(const Duration(minutes: 5));
    expect(c.nativeDashboards.backgroundFetch.value, 1);

    // Dim leaves the start dashboard visible on screen, so refreshes keep
    // running.
    c.screensaver.activeView.value = 'dim';
    await tester.pump(const Duration(minutes: 5));
    expect(c.nativeDashboards.backgroundFetch.value, 2);

    // A covering screensaver preloads once behind it, then pauses further
    // fetches and gives a full interval once woken with no wake refetch.
    c.screensaver.activeView.value = 'clock';
    await tester.pump(const Duration(minutes: 5));
    expect(c.nativeDashboards.backgroundFetch.value, 3);
    await tester.pump(const Duration(minutes: 19));
    expect(c.nativeDashboards.backgroundFetch.value, 3);
    c.screensaver.activeView.value = null;
    expect(c.nativeDashboards.backgroundFetch.value, 3);
    await tester.pump(const Duration(minutes: 4));
    expect(c.nativeDashboards.backgroundFetch.value, 3);
    await tester.pump(const Duration(minutes: 1));
    expect(c.nativeDashboards.backgroundFetch.value, 4);

    // With no start or opened dashboard, the Native Dashboard screensaver
    // refreshes while visible and preloads at most once under Now Playing.
    c.nativeDashboards.setHomeLink('http://ha.local:8123/lovelace/0');
    expect(c.nativeDashboards.home.value, isNull);
    c.screensaver.activeView.value = 'native_dashboard';
    c.nativeDashboards.screensaver.value = hall;
    await tester.pump(const Duration(minutes: 5));
    expect(c.nativeDashboards.backgroundFetch.value, 5);

    c.screensaver.nowPlayingCovers.value = true;
    await tester.pump(const Duration(minutes: 5));
    expect(c.nativeDashboards.backgroundFetch.value, 6);
    await tester.pump(const Duration(minutes: 15));
    expect(c.nativeDashboards.backgroundFetch.value, 6);
    c.screensaver.nowPlayingCovers.value = false;
    expect(c.nativeDashboards.backgroundFetch.value, 6);
    await tester.pump(const Duration(minutes: 5));
    expect(c.nativeDashboards.backgroundFetch.value, 7);

    // Changing the setting to 0 disarms the timer.
    await c.settings.set(defs.nativeDashboardsBackgroundRefresh, 0);
    await tester.pump();
    await tester.pump(const Duration(minutes: 10));
    expect(c.nativeDashboards.backgroundFetch.value, 7);
  });

  testWidgets('DashboardBackdrop crossfades live refreshes and swaps without '
      'animating while offstage behind a screensaver', (tester) async {
    Future<Uint8List> solidPng(Color color) async {
      final recorder = ui.PictureRecorder();
      Canvas(
        recorder,
      ).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint()..color = color);
      final picture = recorder.endRecording();
      final image = await picture.toImage(4, 4);
      picture.dispose();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return bytes!.buffer.asUint8List();
    }

    final red = (await tester.runAsync(
      () => solidPng(const Color(0xFFFF0000)),
    ))!;
    final blue = (await tester.runAsync(
      () => solidPng(const Color(0xFF0000FF)),
    ))!;
    final green = (await tester.runAsync(
      () => solidPng(const Color(0xFF00FF00)),
    ))!;

    // Pictures decode for real, in their own time.
    Future<void> until(bool Function() ready) async {
      for (var i = 0; i < 500 && !ready(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    }

    int loaded() => tester
        .widgetList<RawImage>(find.byType(RawImage))
        .where((w) => w.image != null)
        .length;

    // Without the pictures other tests loaded from the same address.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    var body = red;
    final prevFetch = SizedImage.fetch;
    SizedImage.fetch = (_, _) async => body;
    addTearDown(() => SizedImage.fetch = prevFetch);

    final fetch = ValueNotifier<int>(0);
    final off = ValueNotifier<bool>(false);
    addTearDown(fetch.dispose);
    addTearDown(off.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ListenableBuilder(
          listenable: Listenable.merge([fetch, off]),
          builder: (context, _) => Offstage(
            offstage: off.value,
            child: TickerMode(
              enabled: !off.value,
              child: DashboardBackdrop(
                theme: DashboardTheme.of(context),
                own: const (
                  kind: 'image',
                  value: 'https://picsum.photos/1024/768',
                ),
                fetch: fetch.value,
              ),
            ),
          ),
        ),
      ),
    );
    await until(() => loaded() == 1);
    expect(find.byType(Image, skipOffstage: false), findsOneWidget);

    // Live refresh: keeps the previous Image underneath while fading the new
    // one in, then drops the previous Image once the fade completes.
    body = blue;
    fetch.value = 1;
    await tester.pump();
    await until(() => loaded() == 2);
    // The fade starts with the frame after.
    await tester.pump();
    final backdropFade = find.descendant(
      of: find.byType(DashboardBackdrop, skipOffstage: false),
      matching: find.byType(FadeTransition, skipOffstage: false),
      skipOffstage: false,
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(Image), findsNWidgets(2));
    final fade = tester.widget<FadeTransition>(backdropFade);
    expect(fade.opacity.value, greaterThan(0));
    expect(fade.opacity.value, lessThan(1));

    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(Image), findsOneWidget);
    expect(backdropFade, findsNothing);

    // Offstage behind a screensaver: swaps immediately with no fade so the
    // new picture is already settled on frame 1 when woken.
    off.value = true;
    await tester.pump();
    body = green;
    fetch.value = 2;
    await tester.pump();
    await until(
      () => tester
          .widgetList<Image>(find.byType(Image, skipOffstage: false))
          .every((w) => (w.image as SizedImage).fetchCount == 2),
    );
    expect(find.byType(Image, skipOffstage: false), findsOneWidget);
    expect(backdropFade, findsNothing);

    off.value = false;
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(
      (tester.widget<Image>(find.byType(Image)).image as SizedImage).fetchCount,
      2,
    );
  });

  testWidgets('DashboardBackdrop avoids a nested RepaintBoundary inside '
      'GlassScene so async image loads repaint GlassSource', (tester) async {
    Future<Uint8List> solidPng(Color color) async {
      final recorder = ui.PictureRecorder();
      Canvas(
        recorder,
      ).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint()..color = color);
      final picture = recorder.endRecording();
      final image = await picture.toImage(4, 4);
      picture.dispose();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return bytes!.buffer.asUint8List();
    }

    var reply = Completer<Uint8List>();
    final prevFetch = SizedImage.fetch;
    SizedImage.fetch = (_, _) => reply.future;
    addTearDown(() => SizedImage.fetch = prevFetch);

    GlassPlate? plate;
    Widget buildBackdrop({required bool glass, int count = 0}) => MaterialApp(
      home: GlassScene(
        enabled: glass,
        child: Builder(
          builder: (context) {
            plate = GlassScene.maybeOf(context);
            return GlassSource(
              child: DashboardBackdrop(
                theme: DashboardTheme.of(
                  context,
                  id: glass ? 'glass' : 'default',
                ),
                own: const (
                  kind: 'image',
                  value: 'https://picsum.photos/1024/768',
                ),
                fetch: count,
              ),
            );
          },
        ),
      ),
    );

    await tester.pumpWidget(buildBackdrop(glass: false));
    await tester.pump();
    expect(
      find.ancestor(
        of: find.byType(Image),
        matching: find.byType(RepaintBoundary),
      ),
      findsAtLeastNWidgets(1),
    );

    reply = Completer<Uint8List>();
    await tester.pumpWidget(buildBackdrop(glass: true));
    await tester.pump();
    // Only MaterialApp's root boundary lies above Image, none inside
    // DashboardBackdrop between GlassSource and Image.
    expect(
      find.descendant(
        of: find.byType(GlassSource),
        matching: find.ancestor(
          of: find.byType(Image),
          matching: find.byType(RepaintBoundary),
        ),
      ),
      findsNothing,
    );

    var notifications = 0;
    plate!.addListener(() => notifications++);
    final red = await tester.runAsync(() => solidPng(const Color(0xFFFF0000)));
    reply.complete(red!);
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(notifications, greaterThan(0));
    expect(tester.takeException(), isNull);
  });
}
