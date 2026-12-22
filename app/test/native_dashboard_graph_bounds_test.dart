import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_fields.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_yaml.dart';
import 'package:kiosk_satellite/managers/native_dashboards/entity_store.dart';
import 'package:kiosk_satellite/ui/native_dashboard/graph_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';

/// A Mini graph takes mini-graph-card's `lower_bound` and `upper_bound`
/// (issue #1969): a number fixes that end of the value scale, so a battery
/// at 15% fills 15% of the graph and not all of it, and `~` before the
/// number makes that end soft, so a reading past it widens the scale.
void main() {
  test('a bound reads as mini-graph-card writes it', () {
    expect(graphBound(0), (value: 0.0, soft: false));
    expect(graphBound(12.5), (value: 12.5, soft: false));
    expect(graphBound('100'), (value: 100.0, soft: false));
    expect(graphBound('~0'), (value: 0.0, soft: true));
    expect(graphBound(' ~ -5.5 '), (value: -5.5, soft: true));
    for (final wrong in [null, '', '~', 'abc', 'NaN', true, double.nan]) {
      expect(graphBound(wrong), isNull, reason: '$wrong');
    }
    expect(graphBoundValue(0, soft: false), 0);
    expect(graphBoundValue(2.5, soft: false), 2.5);
    expect(graphBoundValue(100, soft: true), '~100');
  });

  // A day of readings from about 17 to 23.
  final now = DateTime(2026, 12, 16, 9);
  final day = [
    for (var h = 0; h <= 24; h += 2)
      (
        at: now.subtract(Duration(hours: 24 - h)),
        value: 20 + math.sin(h / 4) * 3,
      ),
  ];

  /// The values a graph labels up its edge, drawn at [size].
  List<double> ticks(
    List<HistoryPoint> points, {
    ({double value, bool soft})? lower,
    ({double value, bool soft})? upper,
    Size size = const Size(400, 200),
  }) {
    final out = <double>[];
    final recorder = ui.PictureRecorder();
    GraphPainter(
      lines: [
        (
          color: const Color(0xFF03A9F4),
          points: points,
          thresholds: const [],
          dashed: false,
        ),
      ],
      width: 5,
      smooth: true,
      fill: true,
      valueLabel: (v, step) {
        out.add(v);
        return '$v';
      },
      lowerBound: lower,
      upperBound: upper,
    ).paint(Canvas(recorder), size);
    recorder.endRecording().dispose();
    return out;
  }

  test('fixed bounds set the scale whatever the readings', () {
    // Without bounds the scale follows the readings.
    expect(ticks(day), [18, 20, 22]);
    final scale = ticks(
      day,
      lower: (value: 0, soft: false),
      upper: (value: 100, soft: false),
    );
    expect(scale.first, 0);
    expect(scale.last, 100);
    // A fixed end holds when the readings go past it.
    final capped = ticks(day, upper: (value: 20, soft: false));
    expect(capped.last, lessThanOrEqualTo(20));
    // Bounds with no room between them are left out.
    expect(
      ticks(
        day,
        lower: (value: 50, soft: false),
        upper: (value: 10, soft: false),
      ),
      [18, 20, 22],
    );
  });

  test('a bound as large as a double still labels the scale', () {
    // An int power of ten overflows past 1e18, so the steps are doubles.
    expect(GraphPainter.niceStep(1e300 / 3), 5e299);
    expect(GraphPainter.niceStep(4e20), 5e20);
    expect(
      ticks(
        day,
        lower: (value: 0, soft: false),
        upper: (value: 1e300, soft: false),
      ).last,
      1e300,
    );
    // A range past the largest double follows the readings.
    expect(
      ticks(
        day,
        lower: (value: -1e308, soft: false),
        upper: (value: 1e308, soft: false),
      ),
      [18, 20, 22],
    );
  });

  test('a soft bound gives way to readings past it', () {
    // ~0 and ~10 under readings that reach 23: the bottom holds at 0 and
    // the top widens past 10 to the readings, labeled at 0, 10 and 20.
    final scale = ticks(
      day,
      lower: (value: 0, soft: true),
      upper: (value: 10, soft: true),
    );
    expect(scale.first, 0);
    expect(scale.last, greaterThan(10));
    // ~30 over the same readings: the top stands at 30.
    expect(ticks(day, upper: (value: 30, soft: true)).last, 30);
  });

  testWidgets('a reading of 15 on a scale of 0 to 100 stands at 15%', (
    tester,
  ) async {
    const size = Size(400, 200);
    final flat = [
      (at: now.subtract(const Duration(hours: 24)), value: 15.0),
      (at: now, value: 15.0),
    ];
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawRect(Offset.zero & size, Paint()..color = Colors.black);
    GraphPainter(
      lines: [
        (
          color: const Color(0xFFFFFFFF),
          points: flat,
          thresholds: const [],
          dashed: false,
        ),
      ],
      width: 5,
      smooth: false,
      fill: false,
      lowerBound: (value: 0, soft: false),
      upperBound: (value: 100, soft: false),
    ).paint(canvas, size);
    final image = recorder.endRecording().toImageSync(400, 200);
    final bytes = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    image.dispose();
    // The rows the line lights in the middle column.
    final lit = [
      for (var y = 0; y < 200; y++)
        if (bytes.getUint8((y * 400 + 200) * 4) > 128) y,
    ];
    expect(lit, isNotEmpty);
    final middle = (lit.first + lit.last) / 2;
    // From the bottom, 15% of the room the line has under the stroke at
    // the top.
    final fromBottom = (size.height - middle) / size.height;
    expect(fromBottom, closeTo(.15, .03));
  });

  group('the code editor', () {
    List<(String, String)> errors(String yaml) => [
      for (final i in checkDashboardCode(
        CodeScope.card,
        readDashboardYaml(yaml).value,
      ))
        if (!i.warning) (i.code, i.args.values.firstOrNull ?? ''),
    ];

    test('takes a number, or ~ and a number, for each bound', () {
      const card = 'type: mini-graph\nentities: [sensor.battery]\n';
      expect(errors('${card}lower_bound: 0\nupper_bound: 100\n'), isEmpty);
      expect(errors('${card}lower_bound: "~0"\nupper_bound: ~100\n'), isEmpty);
      expect(errors('${card}lower_bound: -12.5\n'), isEmpty);
      expect(errors('${card}upper_bound: full\n'), [
        ('badBound', 'upper_bound'),
      ]);
      expect(errors('${card}lower_bound: "~"\n'), [
        ('badBound', 'lower_bound'),
      ]);
    });
  });

  group('the editor', () {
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

    SettingRow? row(
      BuildContext context,
      Map<String, Object?> card,
      String id,
    ) => cardSettings(
      context,
      card,
      h24: false,
    ).expand((g) => g.rows).where((r) => r.id == id).firstOrNull;

    testWidgets('sets Min and Max, empty for Auto', (tester) async {
      final context = await contextOf(tester);
      final card = <String, Object?>{
        'type': 'mini-graph',
        'entities': ['sensor.battery'],
      };
      final min = row(context, card, 'lower_bound')!;
      expect(min.value, '');
      // The switch shows once a bound is set.
      expect(row(context, card, 'soft_bounds'), isNull);
      final fixed = min.apply!('0');
      expect(fixed['lower_bound'], 0);
      final both = row(context, fixed, 'upper_bound')!.apply!('100');
      expect(both['upper_bound'], 100);
      expect(row(context, both, 'upper_bound')!.value, '100');
      // A number typed with ~ is soft, and the field shows the number.
      final soft = row(context, both, 'upper_bound')!.apply!('~12.5');
      expect(soft['upper_bound'], '~12.5');
      expect(row(context, soft, 'upper_bound')!.value, '12.5');
      // What is no number clears the bound back to Auto.
      expect(
        row(context, both, 'lower_bound')!.apply!(''),
        isNot(contains('lower_bound')),
      );
      expect(
        row(context, both, 'lower_bound')!.apply!('x'),
        isNot(contains('lower_bound')),
      );
    });

    testWidgets('Stretch to fit readings makes both bounds soft', (
      tester,
    ) async {
      final context = await contextOf(tester);
      final card = <String, Object?>{
        'type': 'mini-graph',
        'entities': ['sensor.battery'],
        'lower_bound': 0,
        'upper_bound': 100,
      };
      final stretch = row(context, card, 'soft_bounds')!;
      expect(stretch.value, isFalse);
      final soft = stretch.apply!(true);
      expect(soft['lower_bound'], '~0');
      expect(soft['upper_bound'], '~100');
      expect(row(context, soft, 'soft_bounds')!.value, isTrue);
      // A bound retyped keeps its softness.
      final retyped = row(context, soft, 'upper_bound')!.apply!('80');
      expect(retyped['upper_bound'], '~80');
      final fixed = row(context, soft, 'soft_bounds')!.apply!(false);
      expect(fixed['lower_bound'], 0);
      expect(fixed['upper_bound'], 100);
      // A new bound takes the softness of the other.
      final lowOnly = <String, Object?>{...card, 'lower_bound': '~0'}
        ..remove('upper_bound');
      final added = row(context, lowOnly, 'upper_bound')!.apply!('100');
      expect(added['upper_bound'], '~100');
    });
  });
}
