import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/l10n/messages.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_fields.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_gradient.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_yaml.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/glass_material.dart';
import 'package:kiosk_satellite/ui/native_dashboard/gradient_background.dart';
import 'package:kiosk_satellite/ui/native_dashboard/gradient_field.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';

/// A gradient as a dashboard's background (issue #2093): the ready-made
/// ones by name and CSS linear and radial gradients.
void main() {
  /// The colors [css] has at [at] in a box [size], as drawn.
  Future<List<Color>> drawn(String css, Size size, List<Offset> at) async {
    final recorder = ui.PictureRecorder();
    paintGradient(Canvas(recorder), size, DashboardGradient.parse(css)!);
    final picture = recorder.endRecording();
    final w = size.width.round();
    final image = await picture.toImage(w, size.height.round());
    final bytes = (await image.toByteData())!;
    image.dispose();
    picture.dispose();
    return [
      for (final p in at)
        () {
          final i = (p.dy.floor() * w + p.dx.floor()) * 4;
          return Color.fromARGB(
            bytes.getUint8(i + 3),
            bytes.getUint8(i),
            bytes.getUint8(i + 1),
            bytes.getUint8(i + 2),
          );
        }(),
    ];
  }

  void near(Color got, int want, [int by = 4]) {
    final w = Color(want);
    int off(double a, double b) => ((a - b) * 255).round().abs();
    expect(
      [
        off(got.a, w.a),
        off(got.r, w.r),
        off(got.g, w.g),
        off(got.b, w.b),
      ].every((d) => d <= by),
      isTrue,
      reason: '$got is not $w',
    );
  }

  test('colors are read as CSS writes them', () {
    for (final (text, argb) in [
      ('#f80', 0xFFFF8800),
      ('#f808', 0x88FF8800),
      ('#ff8800', 0xFFFF8800),
      ('#FF880080', 0x80FF8800),
      ('rgb(255, 136, 0)', 0xFFFF8800),
      ('rgba(255,136,0,.5)', 0x80FF8800),
      ('rgb(100% 0% 0% / 50%)', 0x80FF0000),
      ('hsl(120, 100%, 25%)', 0xFF008000),
      ('hsla(240deg 100% 50% / 1)', 0xFF0000FF),
      ('RebeccaPurple', 0xFF663399),
      ('transparent', 0x00000000),
    ]) {
      expect(cssColor(text), argb, reason: text);
    }
    for (final text in ['', '#12', '#12345', 'nocolor', 'rgb(1,2)', 'url(a)']) {
      expect(cssColor(text), isNull, reason: text);
    }
  });

  test('gradients are read and anything else is not', () {
    for (final css in [
      'linear-gradient(#000, #fff)',
      'linear-gradient(160deg, #26364f, #0c121d)',
      'linear-gradient(to top right, red 10%, blue 90%)',
      'linear-gradient(.25turn, red, 30px blue 50%)'.replaceAll('30px ', ''),
      'linear-gradient(0, red, blue)',
      'LINEAR-GRADIENT(45DEG, RED, BLUE)',
      'radial-gradient(red, blue)',
      'radial-gradient(circle, red, blue)',
      'radial-gradient(circle at top left, red 0 20%, blue)',
      'radial-gradient(ellipse 80% 60% at 20% 10px, red, transparent 70%)',
      'radial-gradient(closest-side at right 20px bottom 10%, red, blue)',
      'radial-gradient(120px, red, blue)',
      'radial-gradient(at top, red, blue), linear-gradient(red, blue), #123',
      'background: linear-gradient(red, blue) fixed;',
      'lovelace-background: "radial-gradient(red, blue) no-repeat"',
      'linear-gradient(\n  160deg,\n  red,\n  blue\n)',
    ]) {
      expect(DashboardGradient.parse(css), isNotNull, reason: css);
    }
    for (final css in [
      '',
      'aurora',
      '#123456',
      'red, blue',
      'conic-gradient(red, blue)',
      'repeating-linear-gradient(red, blue 20px)',
      'url(/local/a.jpg)',
      'linear-gradient(red)',
      'linear-gradient(red, blue',
      'linear-gradient(red, blue))',
      'linear-gradient(red,, blue)',
      'linear-gradient(in oklch, red, blue)',
      'linear-gradient(red, 40%, blue)',
      'linear-gradient(90, red, blue)',
      'linear-gradient(to top top, red, blue)',
      'radial-gradient(circle 20%, red, blue)',
      'radial-gradient(circle at top nowhere, red, blue)',
      '#123, linear-gradient(red, blue)',
      'linear-gradient(red, blue) and more',
      'linear-gradient(${List.filled(9000, 'red').join(',')})',
    ]) {
      expect(DashboardGradient.parse(css), isNull, reason: css);
    }
  });

  test('every ready-made gradient can be drawn and covers the screen', () {
    expect(gradientPresets, hasLength(11));
    expect(gradientPresets, contains(defaultGradient));
    for (final MapEntry(:key, :value) in gradientPresets.entries) {
      for (final css in [value.dark, value.light]) {
        expect(DashboardGradient.parse(css)?.covers, isTrue, reason: key);
      }
      expect(gradientCss(key, dark: true), value.dark);
      expect(gradientCss(key, dark: false), value.light);
      expect(isGradient(key), isTrue);
    }
    expect(isGradient('nothing'), isFalse);
  });

  test('the controls read one layer of evenly spaced colors and write the '
      'same CSS', () {
    for (final css in [
      'linear-gradient(160deg, #26364f, #1a2436, #0c121d)',
      'radial-gradient(circle at bottom left, #5f4034, #20151280)',
    ]) {
      expect(DashboardGradient.parse(css)!.simple!.css, css);
    }
    String? simple(String css) => DashboardGradient.parse(css)!.simple?.css;
    expect(
      simple('linear-gradient(to right, red 0%, lime 50%, blue 100%)'),
      'linear-gradient(90deg, #ff0000, #00ff00, #0000ff)',
    );
    expect(
      simple('radial-gradient(circle, red, blue)'),
      'radial-gradient(circle at center, #ff0000, #0000ff)',
    );
    for (final css in [
      'linear-gradient(to top right, red, blue)',
      'linear-gradient(red 20%, blue)',
      'linear-gradient(1.5deg, red, blue)',
      'linear-gradient(red, blue, red, blue, red, blue, red)',
      'radial-gradient(red, blue)',
      'radial-gradient(circle at 20% 30%, red, blue)',
      'radial-gradient(circle closest-side, red, blue)',
      'linear-gradient(red, blue), linear-gradient(red, blue)',
    ]) {
      expect(simple(css), isNull, reason: css);
    }
  });

  test('stops with no place go between their neighbors', () {
    List<double> at(String stops, [double length = 200]) => [
      for (final p in DashboardGradient.parse(
        'linear-gradient($stops)',
      )!.layers.single.places(length))
        double.parse(p.$1.toStringAsFixed(3)),
    ];
    expect(at('red, lime, blue'), [0, .5, 1]);
    expect(at('red 20%, lime, blue 60%'), [.2, .4, .6]);
    expect(at('red, lime 50px, blue'), [0, .25, 1]);
    // One before the stop ahead of it moves up to it.
    expect(at('red 60%, lime 20%, blue'), [.6, .6, 1]);
    expect(at('red -50%, blue 150%'), [-.5, 1.5]);
  });

  testWidgets('gradients are drawn where CSS puts them', (tester) async {
    await tester.runAsync(() async {
      const wide = Size(200, 100);
      // To the right, and the corners of a direction to a corner: the two
      // beside the line have the color halfway.
      var c = await drawn('linear-gradient(90deg, #000, #fff)', wide, const [
        Offset(0, 50),
        Offset(100, 10),
        Offset(199, 90),
      ]);
      near(c[0], 0xFF000000);
      near(c[1], 0xFF808080);
      near(c[2], 0xFFFFFFFF);
      c = await drawn('linear-gradient(to top right, #000, #fff)', wide, const [
        Offset(0, 99),
        Offset(0, 0),
        Offset(199, 99),
        Offset(199, 0),
      ]);
      near(c[0], 0xFF000000, 5);
      near(c[1], 0xFF808080);
      near(c[2], 0xFF808080);
      near(c[3], 0xFFFFFFFF, 5);
      // Angles go through a line long enough to reach the corners.
      c = await drawn('linear-gradient(45deg, #000, #fff)', wide, const [
        Offset(0, 99),
        Offset(199, 0),
        Offset(100, 50),
      ]);
      near(c[0], 0xFF000000, 5);
      near(c[1], 0xFFFFFFFF, 5);
      near(c[2], 0xFF808080);
      // Stops before the start and past the end.
      c = await drawn('linear-gradient(90deg, #000 -50%, #fff 150%)', wide, [
        const Offset(0, 50),
        const Offset(199, 50),
      ]);
      near(c[0], 0xFF404040);
      near(c[1], 0xFFBFBFBF);

      // An ellipse reaches its two radii, a circle the farthest corner.
      c = await drawn(
        'radial-gradient(ellipse 50% 50% at 50% 50%, #000, #fff)',
        wide,
        const [Offset(100, 50), Offset(150, 50), Offset(100, 75), Offset(0, 0)],
      );
      near(c[0], 0xFF000000, 6);
      near(c[1], 0xFF808080, 5);
      near(c[2], 0xFF808080, 5);
      near(c[3], 0xFFFFFFFF);
      c = await drawn('radial-gradient(circle at top left, #000, #fff)', wide, [
        const Offset(0, 0),
        const Offset(199, 99),
      ]);
      near(c[0], 0xFF000000);
      near(c[1], 0xFFFFFFFF);
      // Starting before the center, and all of it before the center.
      c = await drawn(
        'radial-gradient(100px at 100px 50px, #000 -100%, #fff)',
        wide,
        const [Offset(100, 50)],
      );
      near(c[0], 0xFF808080);
      c = await drawn('radial-gradient(#000 -20%, #f00 -10%)', wide, const [
        Offset(100, 50),
      ]);
      near(c[0], 0xFFFF0000);

      // The first layer is on top, and a fade to transparent keeps its
      // color instead of going through gray.
      c = await drawn(
        'linear-gradient(90deg, #f00, transparent), #fff',
        wide,
        const [Offset(0, 50), Offset(100, 50), Offset(199, 50)],
      );
      near(c[0], 0xFFFF0000);
      near(c[1], 0xFFFF8080, 6);
      near(c[2], 0xFFFFFFFF);
    });
  });

  test('a background takes a gradient by name or as CSS', () {
    expect(ownBackground({'type': 'gradient', 'gradient': ' tide '}), (
      kind: 'gradient',
      value: 'tide',
    ));
    expect(ownBackground({'type': 'gradient'}), isNull);
    expect(defs.validateGradient('aurora'), isNull);
    expect(defs.validateGradient('linear-gradient(red, blue)'), isNull);
    expect(defs.validateGradient('conic-gradient(red, blue)'), isNotNull);
    expect(defs.validateGradient(''), isNotNull);

    List<String> codes(String gradient) => [
      for (final i in checkDashboardCode(
        CodeScope.view,
        readDashboardYaml(
          'path: home\nsections: []\nbackground:\n  type: gradient\n'
          '  gradient: "$gradient"\n',
        ).value,
      ))
        if (!i.warning) i.code,
    ];

    expect(codes('ember'), isEmpty);
    expect(codes('radial-gradient(red, blue)'), isEmpty);
    expect(codes('sunrise'), ['badGradient']);
    expect(codes('conic-gradient(red, blue)'), ['badGradient']);
  });

  Future<void> backdrop(
    WidgetTester tester,
    String gradient, {
    String skin = 'default',
    Brightness brightness = Brightness.light,
    bool scene = false,
  }) => tester.pumpWidget(
    MaterialApp(
      // A new app each time, since a theme changes over a few frames.
      key: ValueKey((gradient, skin, brightness, scene)),
      theme: ThemeData(brightness: brightness),
      home: GlassScene(
        enabled: scene,
        child: Builder(
          builder: (context) => DashboardBackdrop(
            theme: DashboardTheme.of(context, id: skin),
            own: (kind: 'gradient', value: gradient),
          ),
        ),
      ),
    ),
  );

  testWidgets('the backdrop draws the look of its theme, the dark one on '
      'Glass', (tester) async {
    DashboardGradient shown() => tester
        .widget<GradientBackground>(find.byType(GradientBackground))
        .gradient;
    final tide = gradientPresets['tide']!;
    for (final skin in ['default', 'glass', 'notebook', 'wood', 'linen']) {
      for (final brightness in Brightness.values) {
        await backdrop(tester, 'tide', skin: skin, brightness: brightness);
        final dark = skin == 'glass' || brightness == Brightness.dark;
        expect(
          shown(),
          same(readGradient(dark ? tide.dark : tide.light)),
          reason: '$skin $brightness',
        );
        expect(tester.takeException(), isNull);
      }
    }

    // One that cannot be read leaves the skin's own background, and one to
    // see through lies over it.
    await backdrop(tester, 'conic-gradient(red, blue)');
    expect(find.byType(GradientBackground), findsNothing);
    expect(find.byType(ColoredBox), findsWidgets);
    await backdrop(tester, 'linear-gradient(red, transparent)', skin: 'wood');
    expect(find.byType(GradientBackground), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(DashboardBackdrop),
        matching: find.byType(Stack),
      ),
      findsWidgets,
    );

    // No boundary of its own under Glass, whose plate would miss a change.
    await backdrop(tester, 'tide', skin: 'glass', scene: true);
    expect(
      find.descendant(
        of: find.byType(GradientBackground),
        matching: find.byType(RepaintBoundary),
      ),
      findsNothing,
    );
  });

  testWidgets('the settings write a preset, CSS and nothing else', (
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
    List<SettingRow> of(Object? raw, {bool dark = false}) => backgroundRows(
      context,
      raw,
      inherit: 'Default',
      gradientDark: dark,
      part: (b) => {'background': ?b},
    );
    final start = of(null).single.apply!('gradient');
    expect(start['background'], {'type': 'gradient', 'gradient': 'aurora'});
    final row = of(start['background'], dark: true).last;
    expect(row.id, 'background_gradient');
    expect(row.kind, 'gradient');
    expect(row.parent, 'background');
    expect(row.apply!('sand')['background'], {
      'type': 'gradient',
      'gradient': 'sand',
    });
    expect(
      row.apply!('background: linear-gradient(red, blue);')['background'],
      {'type': 'gradient', 'gradient': 'linear-gradient(red, blue)'},
    );
    expect(row.apply!('nothing'), start);
    expect(row.apply!(null), start);

    // What the browser draws comes with the row.
    final sent = row.toJson()['gradient'] as Map;
    expect(sent['value'], 'aurora');
    expect(sent['custom'], isFalse);
    expect(sent['presets'], hasLength(11));
    expect((sent['presets'] as List).first, [
      'aurora',
      'Aurora',
      gradientPresets['aurora']!.dark,
    ]);
    final own = gradientInfo(
      gradientChoices(l10n(context)),
      'radial-gradient(circle at top, red, blue)',
      dark: false,
    );
    expect(own['custom'], isTrue);
    expect(own['simple'], {
      'shape': 'radial',
      'angle': 160,
      'center': 'top',
      'colors': ['#ff0000', '#0000ff'],
    });
    final bad = gradientInfo(const [], 'conic-gradient(red)', dark: false);
    expect(bad['valid'], isFalse);
  });

  testWidgets('the field picks a gradient, builds one and takes CSS', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final value = ValueNotifier('aurora');
    addTearDown(value.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ValueListenableBuilder(
              valueListenable: value,
              builder: (_, v, _) => GradientField(
                value: v,
                dark: true,
                onChanged: (next, {merge = false}) => value.value = next,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Midnight'));
    await tester.pump();
    expect(value.value, 'midnight');

    // Custom starts from the ready-made one the controls can draw.
    await tester.tap(find.text('Custom'));
    await tester.pump();
    expect(value.value, gradientPresets['midnight']!.dark);
    expect(find.text('#26364F'), findsOneWidget);
    expect(find.text('160°'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pump();
    expect(value.value, 'linear-gradient(175deg, #26364f, #0c121d)');
    await tester.tap(find.text('Add color'));
    await tester.pump();
    expect(value.value, 'linear-gradient(175deg, #26364f, #0c121d, #0c121d)');
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pump();
    expect(value.value, 'linear-gradient(175deg, #0c121d, #0c121d)');
    // Two colors are the least.
    final remove = find.ancestor(
      of: find.byIcon(Icons.close).first,
      matching: find.byType(IconButton),
    );
    expect(tester.widget<IconButton>(remove).onPressed, isNull);
    await tester.tap(find.text('Radial'));
    await tester.pump();
    expect(
      value.value,
      'radial-gradient(circle at top right, #0c121d, #0c121d)',
    );
    expect(find.text('Angle'), findsNothing);
    expect(find.text('Top right'), findsOneWidget);

    // Text that is no gradient is not handed on and hides the controls.
    final kept = value.value;
    await tester.enterText(find.byType(TextField), 'conic-gradient(red, blue)');
    await tester.pump();
    expect(value.value, kept);
    expect(
      find.text('Not a linear-gradient or radial-gradient.'),
      findsOneWidget,
    );
    expect(find.text('Shape'), findsNothing);
    const layered =
        'radial-gradient(red, transparent), linear-gradient(red, blue)';
    await tester.enterText(find.byType(TextField), layered);
    await tester.pump();
    expect(value.value, layered);
    expect(find.textContaining('more than one layer'), findsOneWidget);
    expect(find.text('Shape'), findsNothing);
    await tester.enterText(
      find.byType(TextField),
      'linear-gradient(red 20%, blue)',
    );
    await tester.pump();
    expect(find.textContaining('has settings that can only'), findsOneWidget);

    // Changed from outside, such as by Undo, the text follows.
    value.value = 'linear-gradient(90deg, #111111, #222222)';
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      value.value,
    );
    // Back from a ready-made one, Custom has the gradient it had.
    await tester.tap(find.text('Tide'));
    await tester.pump();
    expect(value.value, 'tide');
    await tester.tap(find.text('Custom'));
    await tester.pump();
    expect(value.value, 'linear-gradient(90deg, #111111, #222222)');
    expect(tester.takeException(), isNull);
  });
}
