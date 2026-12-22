import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/glance/glance_manager.dart';
import 'package:kiosk_satellite/managers/screensaver/screensaver_widgets.dart';
import 'package:kiosk_satellite/ui/resized_image.dart';
import 'package:kiosk_satellite/ui/screensaver_view.dart';
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Entity widget over an image entity (issue #2073).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Uint8List> png(int width, int height) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.white, BlendMode.src);
    final image = await recorder.endRecording().toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  Future<AppContainer> container([
    Map<String, Object> values = const {},
  ]) async {
    SharedPreferences.setMockInitialValues({
      'ks.ha.url': 'http://ha.test:8123',
      'ks.ha.token': 'secret',
      ...values,
    });
    final c = AppContainer();
    await c.settings.init();
    return c;
  }

  /// Lets real decoding finish, then draws what came of it.
  Future<void> load(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
  }

  const id = 'image.guest_wifi';
  final requests = <(String, Map<String, String>)>[];
  late Future<Uint8List> Function() answer;
  final fetch = SizedImage.fetch;

  setUp(() {
    requests.clear();
    PaintingBinding.instance.imageCache.clear();
    GpuResize.risky = false;
    SizedImage.fetch = (url, headers) {
      requests.add((url, headers));
      return answer();
    };
  });
  tearDown(() => SizedImage.fetch = fetch);

  Future<void> show(
    WidgetTester tester,
    AppContainer c, {
    String? state = '2026-12-20T22:37:46+00:00',
    Map<String, Object?> config = const {},
    String position = 'bottom_right',
    Color? night,
  }) => tester.pumpWidget(
    MaterialApp(
      home: EntityWidgetPicture(
        container: c,
        spec: ScreensaverWidget(
          position: position,
          type: 'entity',
          config: {
            ...screensaverWidgetDefaults('entity'),
            'entity': id,
            ...config,
          },
        ),
        entity: GlanceEntity(
          entityId: id,
          name: 'Guest Wi-Fi',
          customName: config['label'] as String?,
          state: state,
        ),
        nightColor: night,
        offset: Offset.zero,
      ),
    ),
  );

  void screen(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('draws the picture with the entered name under it', (
    tester,
  ) async {
    screen(tester, const Size(1000, 600));
    final bytes = (await tester.runAsync(() => png(400, 400)))!;
    answer = () async => bytes;
    final c = await container();
    await show(tester, c, config: {'label': 'Scan me'});
    // Nothing, the name included, until the picture is in.
    expect(find.text('Scan me'), findsNothing);
    await load(tester);
    final (url, headers) = requests.single;
    expect(
      url,
      'http://ha.test:8123/api/image_proxy/$id'
      '?state=2026-12-20T22%3A37%3A46%2B00%3A00',
    );
    expect(headers['Authorization'], 'Bearer secret');
    final picture = tester.getRect(find.byType(RawImage));
    expect(picture.size, const Size(150, 150));
    final name = tester.getRect(find.text('Scan me'));
    expect(name.top, greaterThanOrEqualTo(picture.bottom));
    expect(picture.right, 1000 - 28);
    expect(name.center.dx, closeTo(picture.center.dx, 0.01));

    await show(tester, c, config: {'label': 'Scan me', 'show_name': false});
    expect(find.text('Scan me'), findsNothing);
    expect(find.byType(RawImage), findsOneWidget);
    expect(requests, hasLength(1));
  });

  testWidgets('never takes over 20% of the screen, name included', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(() => png(1200, 800)))!;
    answer = () async => bytes;
    for (final size in const [
      Size(1280, 800),
      Size(800, 1280),
      Size(360, 740),
      Size(480, 480),
    ]) {
      screen(tester, size);
      final c = await container({'ks.screensaver.widget_scale': 200});
      await show(
        tester,
        c,
        config: {'scale': 50, 'label': 'A long name for the guest network'},
      );
      await load(tester);
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(RawImage)).width,
        closeTo(size.width * 0.2, 0.01),
      );
      expect(
        tester.getSize(find.textContaining('A long name')).width,
        lessThanOrEqualTo(size.width * 0.2 + 0.01),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('a small picture grows and a tall one stays short', (
    tester,
  ) async {
    screen(tester, const Size(1000, 600));
    var bytes = (await tester.runAsync(() => png(30, 30)))!;
    answer = () async => bytes;
    final c = await container();
    await show(tester, c);
    await load(tester);
    expect(tester.getSize(find.byType(RawImage)), const Size(150, 150));

    bytes = (await tester.runAsync(() => png(100, 1000)))!;
    await show(tester, c, state: 'later');
    await load(tester);
    final tall = tester.getRect(find.byType(RawImage));
    expect(tall.height, closeTo(600 * 0.4, 0.01));
    expect(tall.width, closeTo(24, 0.3));
    // The name centers under the picture itself, wider than it or not.
    expect(
      tester.getCenter(find.text('Guest Wi-Fi')).dx,
      closeTo(tall.center.dx, 0.01),
    );
  });

  testWidgets('a new picture replaces the last, which outlives an outage', (
    tester,
  ) async {
    screen(tester, const Size(1000, 600));
    final bytes = (await tester.runAsync(() => png(40, 40)))!;
    answer = () async => bytes;
    final c = await container();
    await show(tester, c, state: 'one');
    await load(tester);
    expect(requests, hasLength(1));

    await show(tester, c, state: 'unavailable');
    await load(tester);
    expect(requests, hasLength(1));
    expect(find.byType(RawImage), findsOneWidget);

    answer = () async => throw StateError('away');
    await show(tester, c, state: 'two');
    await load(tester);
    expect(requests, hasLength(2));
    expect(find.byType(RawImage), findsOneWidget);
    expect(tester.takeException(), isNull);

    // It tries again by itself.
    answer = () async => bytes;
    await tester.pump(const Duration(seconds: 21));
    await load(tester);
    expect(requests, hasLength(3));
    expect(requests.last.$1, endsWith('state=two'));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shows nothing while the picture never loaded', (tester) async {
    answer = () async => throw StateError('no picture');
    final c = await container();
    await show(tester, c);
    await load(tester);
    expect(find.byType(RawImage), findsNothing);
    expect(find.text('Guest Wi-Fi'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('takes the night color', (tester) async {
    final bytes = (await tester.runAsync(() => png(40, 40)))!;
    answer = () async => bytes;
    final c = await container();
    await show(tester, c);
    await load(tester);
    expect(find.byType(ColorFiltered), findsNothing);
    await show(tester, c, night: Colors.red);
    expect(find.byType(ColorFiltered), findsOneWidget);
  });

  for (final (entity, picture) in [(id, true), ('sensor.outside', false)]) {
    testWidgets('the editor fits $entity', (tester) async {
      final c = await container({
        'ks.screensaver.enabled': true,
        'ks.screensaver.mode': 'clock',
        'ks.screensaver.widgets':
            '[{"position":"top_left","type":"entity",'
            '"config":{"entity":"$entity","name":"Mine"}}]',
      });
      screen(tester, const Size(500, 6000));
      await tester.pumpWidget(MaterialApp(home: SettingsScreen(container: c)));
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 120));
        }
      }

      await settle();
      await tester.tap(find.text('Screensaver').first);
      await settle();
      await tester.tap(find.widgetWithText(ListTile, 'Widgets'));
      await settle();
      await tester.tap(find.widgetWithText(ListTile, 'Entity'));
      await settle();
      Finder row(String text) => find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(text),
      );
      expect(row('Name'), findsOneWidget);
      expect(row('Show name'), findsOneWidget);
      final other = picture ? findsNothing : findsOneWidget;
      expect(row('Displayed value'), other);
      expect(row('Visible states'), other);
      expect(row('Show icon'), other);
    });
  }
}
