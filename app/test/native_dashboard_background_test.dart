import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_editing.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/resized_image.dart';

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
}
