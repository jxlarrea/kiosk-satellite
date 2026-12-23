import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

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
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/graph_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';

/// A Mini graph drawn as bars, mini-graph-card's `show: graph: bar`.
class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  final calls = <Map<String, Object?>>[];
  Object? history;

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    calls.add(message);
    if (message['type'] == 'history/history_during_period') {
      return history == null ? null : {'result': history};
    }
    return {'success': true, 'result': null};
  }

  @override
  Future<bool> callService(
    String domain,
    String service, {
    Map<String, Object?> data = const {},
    Map<String, Object?>? target,
  }) async {
    calls.add({'action': '$domain.$service', ...?target});
    return true;
  }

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
  group('bars start on the clock', () {
    final now = DateTime(2026, 12, 16, 9, 40);

    test('at whole steps of the day, the last with now in it', () {
      final hours = graphBarEdges(
        now,
        const Duration(hours: 24),
        const Duration(hours: 1),
      );
      expect(hours.length, 25);
      expect(hours.first, DateTime(2026, 12, 15, 10));
      expect(hours.last, DateTime(2026, 12, 16, 10));
      final twos = graphBarEdges(
        now,
        const Duration(hours: 24),
        const Duration(hours: 2),
      );
      expect(twos.length, 13);
      expect(twos.last, DateTime(2026, 12, 16, 10));
      expect(
        graphBarEdges(
          now,
          const Duration(hours: 1),
          const Duration(minutes: 15),
        ).last,
        DateTime(2026, 12, 16, 9, 45),
      );
    });

    test('at midnight for a day each', () {
      final days = graphBarEdges(
        now,
        const Duration(hours: 168),
        const Duration(days: 1),
      );
      expect(days.length, 8);
      expect(days.first, DateTime(2026, 12, 10));
      expect(days.last, DateTime(2026, 12, 17));
      // Less than a day of history is still today's bar.
      expect(
        graphBarEdges(now, const Duration(hours: 6), const Duration(days: 1)),
        [DateTime(2026, 12, 16), DateTime(2026, 12, 17)],
      );
    });
  });

  // Four bars of an hour in a box of 400 by 200.
  final edges = [for (var h = 0; h <= 4; h++) DateTime(2026, 12, 16, h)];
  const color = Color(0xFFFF0000), other = Color(0xFF0000FF);

  Future<ByteData> draw(
    WidgetTester tester,
    List<List<double?>> values, {
    ({double value, bool soft})? lower,
    ({double value, bool soft})? upper,
    List<(double, Color)> thresholds = const [],
    double inset = 0,
    bool stacked = false,
  }) async {
    final recorder = ui.PictureRecorder();
    GraphPainter(
      lines: [
        for (final (n, line) in values.indexed)
          (
            color: n == 0 ? color : other,
            points: [
              for (final (i, v) in line.indexed)
                if (v != null) (at: edges[i], value: v),
            ],
            thresholds: thresholds,
            dashed: false,
          ),
      ],
      width: 5,
      smooth: true,
      fill: true,
      barEdges: edges,
      inset: inset,
      stacked: stacked,
      lowerBound: lower,
      upperBound: upper,
    ).paint(Canvas(recorder), const Size(400, 200));
    final image = recorder.endRecording().toImageSync(400, 200);
    final bytes = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    image.dispose();
    return bytes;
  }

  /// The rows of column [x] that are drawn on.
  List<int> rows(ByteData bytes, int x) => [
    for (var y = 0; y < 200; y++)
      if (bytes.getUint8((y * 400 + x) * 4 + 3) > 128) y,
  ];

  testWidgets('a bar is as tall as its value, from zero', (tester) async {
    final drawn = await draw(tester, [
      [1, 2, 4, 0],
    ]);
    final tall = [
      for (final x in [50, 150, 250, 350]) rows(drawn, x).length,
    ];
    expect(tall[2], closeTo(198, 2));
    expect(tall[1], closeTo(tall[2] / 2, 2));
    expect(tall[0], closeTo(tall[2] / 4, 2));
    expect(tall[3], 0);
    expect(rows(drawn, 50).last, 199);
    // With room between the bars.
    expect(rows(drawn, 100), isEmpty);
  });

  testWidgets('readings far from zero have a scale of their own', (
    tester,
  ) async {
    final drawn = await draw(tester, [
      [20, 21, 24, 22],
    ]);
    final low = rows(drawn, 50).length, high = rows(drawn, 250).length;
    expect(low, inInclusiveRange(10, 40));
    expect(high, greaterThan(low * 4));
    // Min at 0 puts zero at the foot again.
    final fixed = await draw(
      tester,
      [
        [20, 21, 24, 22],
      ],
      lower: (value: 0, soft: false),
    );
    expect(
      rows(fixed, 50).length / rows(fixed, 250).length,
      closeTo(20 / 24, .02),
    );
  });

  testWidgets('readings under zero hang below it', (tester) async {
    final drawn = await draw(tester, [
      [2, -2, 1, null],
    ]);
    final up = rows(drawn, 50), down = rows(drawn, 150);
    expect(up.last, lessThan(down.first + 1));
    expect(up.length, closeTo(down.length, 2));
    expect(rows(drawn, 350), isEmpty);
    // All of them the same is a full bar and not half of one.
    final flat = await draw(tester, [
      [5, 5, 5, 5],
    ]);
    expect(rows(flat, 50).length, greaterThan(190));
  });

  testWidgets('several sensors stand side by side', (tester) async {
    final drawn = await draw(tester, [
      [4, 4, 4, 4],
      [2, 2, null, 2],
    ]);
    int red(int x) => drawn.getUint8((190 * 400 + x) * 4);
    int blue(int x) => drawn.getUint8((190 * 400 + x) * 4 + 2);
    expect((red(30), blue(30)), (255, 0));
    expect((red(70), blue(70)), (0, 255));
    // One with no reading leaves its place empty.
    expect(red(230), 255);
    expect(rows(drawn, 270), isEmpty);
  });

  testWidgets('or on each other, as tall as their sum', (tester) async {
    final drawn = await draw(tester, [
      [3, 1, 3, -2],
      [1, 1, null, -2],
    ], stacked: true);
    // From -4 to 4: a quarter of the box for each 2.
    int count(int x, int channel) => [
      for (var y = 0; y < 200; y++)
        if (drawn.getUint8((y * 400 + x) * 4 + channel) > 128) y,
    ].length;
    expect(count(50, 0), closeTo(75, 2));
    expect(count(50, 2), closeTo(24, 2));
    // The first at the foot of the stack, and under zero at its top.
    expect(drawn.getUint8((95 * 400 + 50) * 4), 255);
    expect(drawn.getUint8((5 * 400 + 50) * 4 + 2), 255);
    expect(drawn.getUint8((110 * 400 + 350) * 4), 255);
    expect(drawn.getUint8((190 * 400 + 350) * 4 + 2), 255);
    expect(rows(drawn, 150).length, closeTo(49, 2));
    expect(count(250, 2), 0);

    // Readings far from zero still stand on it.
    final far = await draw(tester, [
      [20, 21, 20, 21],
      [20, 21, 20, 21],
    ], stacked: true);
    expect(rows(far, 50).length, greaterThan(180));
    // One line has nothing to stack.
    final one = await draw(tester, [
      [1, 2, 4, 0],
    ], stacked: true);
    expect(rows(one, 50).length, closeTo(rows(one, 250).length / 4, 2));
  });

  testWidgets('a bar has the color of its value and keeps off the corners', (
    tester,
  ) async {
    final drawn = await draw(
      tester,
      [
        [1, 4, 1, 4],
      ],
      thresholds: const [(1, color), (4, other)],
      inset: 16,
    );
    int at(int x, int channel) => drawn.getUint8((180 * 400 + x) * 4 + channel);
    expect((at(60, 0), at(60, 2)), (255, 0));
    expect((at(154, 0), at(154, 2)), (0, 255));
    expect(rows(drawn, 60).last, 183);
    expect(rows(drawn, 10), isEmpty);
  });

  test('the next bar is never close to the color of the first', () {
    const blue = Color(0xFF3498DB), red = Color(0xFFE74C3C);
    expect(barColors(const Color(0xFF4285F4)).first, red);
    expect(barColors(const Color(0xFFFFFFFF)).first, blue);
    expect(barColors(const Color(0xFFF44336)), isNot(contains(red)));
    expect(barColors(const Color(0xFFF44336)).first, blue);
  });

  group('the card', () {
    late Directory dir;
    late NativeDashboardManager manager;
    late _FakeSocket socket;

    setUpAll(() async {
      dir = await Directory.systemTemp.createTemp('native-dashboards-bars');
      final log = Logger();
      socket = _FakeSocket(log);
      manager = NativeDashboardManager(
        EventBus(),
        CommandRegistry(log),
        log,
        baseUrl: () => '',
        token: () => '',
        language: () => 'en',
        directory: () async => dir,
        socket: socket,
      );
      await manager.init();
      manager.entities.applyCompressed({
        'a': {
          'sensor.energy': {
            's': '9',
            'a': {'friendly_name': 'Energy', 'unit_of_measurement': 'kWh'},
          },
        },
      });
    });
    tearDownAll(() => dir.delete(recursive: true));

    testWidgets('draws a bar for each hour in every skin', (tester) async {
      final now = DateTime.now();
      final hour = DateTime(now.year, now.month, now.day, now.hour);
      Map<String, Object> read(Duration ago, num value) => {
        's': '$value',
        'lu': hour.subtract(ago).millisecondsSinceEpoch / 1000,
      };
      socket.history = {
        'sensor.energy': [
          read(const Duration(minutes: 170), 2),
          read(const Duration(minutes: 130), 4),
          // None in the hour after it.
          read(const Duration(minutes: 20), 6),
        ],
      };
      addTearDown(() => socket.history = null);
      for (final skin in const [
        'default',
        'glass',
        'notebook',
        'wood',
        'linen',
      ]) {
        final card = DashboardCard.fromJson({
          'type': 'mini-graph',
          'entities': ['sensor.energy'],
          'hours_to_show': 4,
          'points_per_hour': 1,
          'aggregate_func': 'max',
          'show': {
            'graph': 'bar',
            'labels': true,
            'time_labels': true,
            'latest': true,
          },
        }, 'c');
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(skin),
            home: Builder(
              builder: (context) {
                final theme = DashboardTheme.of(context, id: skin);
                final metrics = DashboardMetrics.of(
                  ScreenClass.regular,
                ).forTheme(theme);
                return Align(
                  child: SizedBox(
                    width: 420,
                    height: cardAutoHeight(card, 420, metrics),
                    child: DashboardCardView(
                      card: card,
                      scope: CardScope(manager, theme, metrics),
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull, reason: skin);
        final p = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<GraphPainter>()
            .single;
        expect(p.barEdges!.length, 5);
        expect(p.latest, isFalse);
        // The highest of each hour, held through one without a reading,
        // and the state now in the last.
        expect(
          [for (final v in p.lines.single.points) v.value],
          [4, 4, 6, 9],
          reason: skin,
        );
        expect(p.lines.single.points.last.at, hour);
      }
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('the editor sets them and leaves out what only lines have', (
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
    List<SettingRow> all(Map<String, Object?> card) =>
        cardSettings(context, card, h24: false).expand((g) => g.rows).toList();
    SettingRow row(Map<String, Object?> card, String id) =>
        all(card).firstWhere((r) => r.id == id);
    var card = <String, Object?>{
      'type': 'mini-graph',
      'entities': ['sensor.energy'],
      'show': {'fill': false, 'latest': true},
    };
    expect(row(card, 'graph_type').value, 'line');
    expect(all(card).any((r) => r.id == 'bar_time'), isFalse);

    card = row(card, 'graph_type').apply!('bar');
    expect(card['show'], {'fill': false, 'latest': true, 'graph': 'bar'});
    final ids = {for (final r in all(card)) r.id};
    expect(
      ids.intersection({
        'line_width',
        'smoothing',
        'dashed',
        'points_per_hour',
      }),
      isEmpty,
    );
    expect(row(card, 'bar_time').value, '0.5');
    // What only lines have stays as it was for when they are back.
    expect(row(card, 'show').value, isNot(contains('graph')));
    final shown = row(card, 'show').apply!(['name', 'state', 'labels']);
    expect((shown['show'] as Map)['latest'], isTrue);
    expect((shown['show'] as Map)['fill'], isFalse);
    expect((shown['show'] as Map)['graph'], 'bar');

    // Stacking is for more than one.
    expect(ids.contains('stacked'), isFalse);
    final two = row({
      ...card,
      'entities': ['sensor.energy', 'sensor.solar'],
    }, 'stacked');
    expect(two.value, isFalse);
    expect(two.apply!(true)['stacked'], isTrue);
    expect(two.apply!(false).containsKey('stacked'), isFalse);

    card = row(card, 'bar_time').apply!('1');
    expect(card['points_per_hour'], 1);
    card = row(card, 'bar_time').apply!('date');
    expect(card['group_by'], 'date');
    expect(card['points_per_hour'], isNull);
    // A day of history would be one bar.
    expect(card['hours_to_show'], 168);
    expect(row(card, 'bar_time').value, 'date');
    expect(row(card, 'hours_to_show').step, 24);

    card = row(card, 'graph_type').apply!('line');
    expect(card['group_by'], isNull);
    expect(card['show'], {'fill': false, 'latest': true});
  });

  test('the code editor takes them', () {
    List<String> errors(String yaml) => [
      for (final i in checkDashboardCode(
        CodeScope.card,
        readDashboardYaml(yaml).value,
      ))
        i.code,
    ];
    const card = 'type: mini-graph\nentities: [sensor.energy]\n';
    expect(
      errors('${card}group_by: date\nstacked: true\nshow:\n  graph: bar\n'),
      isEmpty,
    );
    expect(errors('${card}group_by: month\n'), isNotEmpty);
  });
}
