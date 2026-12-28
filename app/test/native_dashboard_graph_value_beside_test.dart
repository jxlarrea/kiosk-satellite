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
import 'package:kiosk_satellite/ui/mdi_icon.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/graph_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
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

const _skins = ['default', 'glass', 'notebook', 'wood', 'linen'];

/// The name and the value over a Mini graph: beside each other (#2117), the
/// name's size and alignment (#2152) and a compact header (#2203).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late NativeDashboardManager manager;
  late BuildContext context;

  setUpAll(() async {
    for (final font in ['Rubik', 'Inter', 'Montserrat', 'PatrickHand']) {
      final file = Directory('assets/fonts').listSync().whereType<File>().where(
        (f) => f.path.contains('/$font') && f.path.endsWith('.ttf'),
      );
      if (file.isEmpty) continue;
      await (FontLoader(font)..addFont(
            Future.value(ByteData.sublistView(file.first.readAsBytesSync())),
          ))
          .load();
    }
    dir = await Directory.systemTemp.createTemp('value-beside-test-');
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
    Map<String, Object?> sensor(String state, String name, String unit) => {
      's': state,
      'a': {'friendly_name': name, 'unit_of_measurement': unit},
    };
    manager.entities.applyCompressed({
      'a': {
        'sensor.out': sensor('11.1', 'Outdoor', '°C'),
        'sensor.in': sensor('22.4', 'Indoor', '°C'),
        'sensor.down': sensor('unavailable', 'Garden', '°C'),
        'sensor.new': sensor('unknown', 'Attic', '°C'),
        'sensor.power': sensor('4451', 'Power', 'W'),
        'sensor.pressure': sensor('1014', 'Pressure', 'hPa'),
        'sensor.words': sensor(
          'A state of many more words than any card has room for',
          'Forecast',
          '',
        ),
      },
    });
  });

  tearDownAll(() async {
    manager.dispose();
    await dir.delete(recursive: true);
  });

  Map<String, Object?> graph([Map<String, Object?> more = const {}]) => {
    'type': 'mini-graph',
    'entities': ['sensor.out'],
    'state_position': 'name',
    ...more,
  };

  Future<void> pump(
    WidgetTester tester,
    Map<String, Object?> config, {
    double width = 357,
    double? height,
    String skin = 'default',
    ScreenClass screen = ScreenClass.regular,
  }) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final card = DashboardCard.fromJson(config, 'a');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Builder(
          builder: (c) {
            context = c;
            final theme = DashboardTheme.of(c, id: skin);
            final m = DashboardMetrics.of(screen).forTheme(theme);
            return Material(
              child: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: width,
                  height: height ?? cardAutoHeight(card, width, m),
                  child: DashboardCardView(
                    key: UniqueKey(),
                    card: card,
                    scope: CardScope(manager, theme, m),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Rect card(WidgetTester tester) =>
      tester.getRect(find.byType(DashboardCardView));
  Size lines(WidgetTester tester) => tester.getSize(
    find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is GraphPainter,
    ),
  );

  RenderParagraph words(WidgetTester tester, String text) =>
      tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(text), matching: find.byType(RichText)),
      );

  /// Where the line [text] stands on is on screen.
  double baseline(WidgetTester tester, String text) {
    final box = words(tester, text);
    final painter = TextPainter(
      text: box.text,
      textDirection: TextDirection.ltr,
      textScaler: box.textScaler,
    )..layout();
    final at = painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    painter.dispose();
    return box.localToGlobal(Offset(0, at)).dy;
  }

  double sizeOf(WidgetTester tester, String text) =>
      words(tester, text).text.style!.fontSize!;

  Map<String, SettingRow> rows(Map<String, Object?> card) => {
    for (final g in cardSettings(context, card, h24: true, manager: manager))
      for (final r in g.rows) r.id: r,
  };

  testWidgets('a sensor with no reading has a dash and no unit', (
    tester,
  ) async {
    for (final place in ['row', 'name']) {
      await pump(tester, {
        'type': 'mini-graph',
        'entities': ['sensor.down'],
        'state_position': place,
      });
      expect(find.text('–'), findsOneWidget, reason: place);
      expect(find.text('°C'), findsNothing, reason: place);
      expect(find.text('unavailable'), findsNothing, reason: place);
    }
    // The other one keeps its own.
    await pump(tester, {
      'type': 'mini-graph',
      'entities': ['sensor.in', 'sensor.new'],
    });
    expect(find.text('22.4'), findsOneWidget);
    expect(find.text('–'), findsOneWidget);
    expect(find.text('°C'), findsOneWidget);
  });

  testWidgets('a Tile and a Sensor card name such a state with no unit', (
    tester,
  ) async {
    for (final type in ['tile', 'sensor']) {
      await pump(tester, {'type': type, 'entity': 'sensor.down'}, height: 124);
      expect(find.textContaining('navailable'), findsOneWidget, reason: type);
      expect(find.textContaining('°C'), findsNothing, reason: type);
      await pump(tester, {'type': type, 'entity': 'sensor.in'}, height: 124);
      expect(find.textContaining('°C'), findsOneWidget, reason: type);
    }
  });

  test('only a single value goes beside the name', () {
    expect(graphValueBeside(graph()), isTrue);
    expect(graphValueBeside(graph({'state_position': 'row'})), isFalse);
    expect(graphValueBeside(graph({'state_position': null})), isFalse);
    expect(
      graphValueBeside(
        graph({
          'entities': ['sensor.out', 'sensor.in'],
        }),
      ),
      isFalse,
    );
    // It is the values that count and not the lines.
    expect(
      graphValueBeside(
        graph({
          'entities': [
            'sensor.in',
            {'entity': 'sensor.out', 'show_state': false},
          ],
        }),
      ),
      isTrue,
    );
    for (final (show, beside) in [
      ({'state': false}, false),
      ({'name': false, 'icon': false}, false),
      ({'name': false}, true),
      ({'icon': false}, true),
    ]) {
      expect(graphValueBeside(graph({'show': show})), beside, reason: '$show');
    }
    expect(graphValueBeside(graph({'entities': []})), isFalse);
  });

  testWidgets('the name and the value share a line in every skin', (
    tester,
  ) async {
    for (final skin in _skins) {
      for (final screen in ScreenClass.values) {
        final reason = '$skin $screen';
        await pump(
          tester,
          graph({'state_position': 'row'}),
          skin: skin,
          screen: screen,
        );
        expect(tester.takeException(), isNull, reason: reason);
        final usual = card(tester), graphUsual = lines(tester);
        expect(
          baseline(tester, '11.1'),
          greaterThan(baseline(tester, 'Outdoor') + 15),
          reason: reason,
        );
        final value = sizeOf(tester, '11.1');

        await pump(tester, graph(), skin: skin, screen: screen);
        expect(tester.takeException(), isNull, reason: reason);
        expect(
          baseline(tester, '11.1'),
          closeTo(baseline(tester, 'Outdoor'), .6),
          reason: reason,
        );
        expect(sizeOf(tester, '11.1'), value, reason: reason);
        // The card is shorter by the row, and its graph as tall as before.
        expect(card(tester).height, lessThan(usual.height - 30));
        expect(lines(tester).height, closeTo(graphUsual.height, 1));
        // The icon first, then the name, and the unit at the right edge.
        final icon = tester.getRect(find.byType(MdiIcon));
        final name = tester.getRect(find.text('Outdoor'));
        final unit = tester.getRect(find.text('°C'));
        expect(icon.right, lessThan(name.left), reason: reason);
        expect(icon.center.dy, closeTo(name.center.dy, 1), reason: reason);
        expect(
          card(tester).right - unit.right,
          closeTo(icon.left - card(tester).left, 1),
          reason: reason,
        );

        // At a set height the graph takes the room of the row.
        await pump(
          tester,
          graph(),
          skin: skin,
          screen: screen,
          height: usual.height,
        );
        expect(tester.takeException(), isNull, reason: reason);
        expect(
          lines(tester).height,
          greaterThan(graphUsual.height + 30),
          reason: reason,
        );
      }
    }
  });

  testWidgets('a long name is cut and the value is not', (tester) async {
    const long = 'Temperature by the north wall of the greenhouse';
    await pump(tester, graph({'name': long}));
    expect(tester.takeException(), isNull);
    expect(words(tester, long).didExceedMaxLines, isTrue);
    expect(find.byType(MdiIcon), findsOneWidget);
    final full = sizeOf(tester, '11.1');
    await pump(tester, graph());
    expect(sizeOf(tester, '11.1'), full);
  });

  testWidgets('on a narrow card the icon goes, then the value shrinks', (
    tester,
  ) async {
    Future<double> at(Map<String, Object?> config, double width) async {
      await pump(tester, config, width: width, screen: ScreenClass.compact);
      expect(tester.takeException(), isNull, reason: '$width');
      return baseline(tester, config['name'] as String);
    }

    final wide = graph({'name': 'Outdoor'});
    final line = await at(wide, 357);
    final full = sizeOf(tester, '11.1');
    expect(find.byType(MdiIcon), findsOneWidget);

    await at(wide, 173);
    expect(find.byType(MdiIcon), findsNothing);
    expect(words(tester, 'Outdoor').didExceedMaxLines, isFalse);

    final pressure = graph({
      'name': 'Pressure',
      'entities': ['sensor.pressure'],
    });
    final narrow = await at(pressure, 173);
    final value = tester
        .widgetList<Text>(find.byType(Text))
        .map((w) => w.data ?? '')
        .firstWhere((s) => s.startsWith('1') && s.contains('014'));
    expect(sizeOf(tester, value), lessThan(full));
    expect(sizeOf(tester, value), greaterThanOrEqualTo(full * .65 - .01));
    expect(words(tester, 'Pressure').didExceedMaxLines, isFalse);
    // The names of cards side by side stay on one line, and so do a name
    // and its smaller value.
    expect(narrow, closeTo(line, .6));
    expect(baseline(tester, value), closeTo(narrow, .6));
  });

  testWidgets('a number shrinks and is never cut', (tester) async {
    for (final skin in _skins) {
      await pump(tester, graph(), skin: skin);
      final full = sizeOf(tester, '11.1');
      for (final (name, id, start) in [
        ('Power', 'sensor.power', '4'),
        ('Pressure', 'sensor.pressure', '1'),
        ('Outdoor', 'sensor.out', '11.1'),
      ]) {
        for (final show in [
          null,
          {'name': false},
        ]) {
          for (var width = 118.0; width < 210; width += 3.7) {
            await pump(
              tester,
              graph({
                'name': name,
                'entities': [id],
                'show': ?show,
              }),
              width: width,
              skin: skin,
            );
            final reason = '$skin $name $width $show';
            expect(tester.takeException(), isNull, reason: reason);
            final value = tester
                .widgetList<Text>(find.byType(Text))
                .map((w) => w.data ?? '')
                .firstWhere((s) => s.startsWith(start));
            expect(
              words(tester, value).didExceedMaxLines,
              isFalse,
              reason: reason,
            );
            // The name is whole until the value is as small as it goes for
            // it.
            if (show == null && sizeOf(tester, value) > full * .66) {
              expect(
                words(tester, name).didExceedMaxLines,
                isFalse,
                reason: reason,
              );
            }
          }
        }
      }
    }
  });

  testWidgets('nothing overflows with other options and sizes', (tester) async {
    for (final skin in _skins) {
      for (final width in [90.0, 130.0, 173.0, 240.0, 357.0]) {
        for (final more in <Map<String, Object?>>[
          {},
          {'font_size': 50},
          {'font_size': 200},
          {'name_size': 200},
          {'name_size': 200, 'align_name': 'top'},
          {'name_size': 200, 'font_size': 50, 'align_name': 'top'},
          {
            'show': {'name': false},
            'name_size': 200,
            'align_name': 'top',
          },
          {
            'show': {'name': false},
          },
          {
            'show': {'icon': false},
          },
          {
            'entities': ['sensor.words'],
          },
          {'show_background': false},
          {
            'show': {'extrema': true, 'average': true, 'time_labels': true},
          },
        ]) {
          await pump(tester, graph(more), width: width, skin: skin);
          expect(tester.takeException(), isNull, reason: '$skin $width $more');
        }
      }
    }
  });

  /// Where the top of a capital or a digit of [text] is on screen.
  double capTop(WidgetTester tester, String text) {
    final style = words(tester, text).text.style!;
    final cap = switch (style.fontFamily) {
      'Inter' => .727,
      'Montserrat' => .7,
      'PatrickHand' => .661,
      _ => .716,
    };
    return baseline(tester, text) - style.fontSize! * cap;
  }

  testWidgets('the name has a size of its own (#2152)', (tester) async {
    for (final skin in _skins) {
      for (final screen in ScreenClass.values) {
        for (final place in ['row', 'name']) {
          final config = graph({
            'state_position': place,
            'show': {'time_labels': true},
          });
          await pump(tester, config, skin: skin, screen: screen);
          final name = sizeOf(tester, 'Outdoor');
          final value = sizeOf(tester, '11.1');
          final tall = card(tester).height;
          for (final (size, times) in [(50, .5), (150, 1.5), (200, 2.0)]) {
            final reason = '$skin $screen $place $size';
            await pump(
              tester,
              {...config, 'name_size': size},
              skin: skin,
              screen: screen,
            );
            expect(tester.takeException(), isNull, reason: reason);
            expect(
              sizeOf(tester, 'Outdoor'),
              closeTo(name * times, .01),
              reason: reason,
            );
            expect(sizeOf(tester, '11.1'), value, reason: reason);
            // The whole of the name is in its row, which is only as much
            // taller as it needs.
            final box = tester.getRect(find.text('Outdoor'));
            expect(box.top, greaterThanOrEqualTo(card(tester).top));
            expect(
              box.height,
              greaterThanOrEqualTo(sizeOf(tester, 'Outdoor') * 1.2),
              reason: reason,
            );
            expect(card(tester).height, greaterThanOrEqualTo(tall));
            expect(card(tester).height, lessThan(tall + 12), reason: reason);
            if (place == 'name') {
              expect(
                baseline(tester, '11.1'),
                closeTo(baseline(tester, 'Outdoor'), .6),
                reason: reason,
              );
            }
          }
        }
      }
    }
  });

  testWidgets('the name can be level with the top of the value (#2152)', (
    tester,
  ) async {
    for (final skin in _skins) {
      for (final screen in ScreenClass.values) {
        for (final more in <Map<String, Object?>>[
          {},
          {'name_size': 200},
          {'name_size': 200, 'font_size': 50},
          {'name_size': 50, 'font_size': 200},
        ]) {
          final reason = '$skin $screen $more';
          await pump(tester, graph(more), skin: skin, screen: screen);
          final low = baseline(tester, 'Outdoor');
          final tall = card(tester).height;
          expect(baseline(tester, '11.1'), closeTo(low, .6), reason: reason);

          await pump(
            tester,
            graph({...more, 'align_name': 'top'}),
            skin: skin,
            screen: screen,
          );
          expect(tester.takeException(), isNull, reason: reason);
          expect(card(tester).height, tall, reason: reason);
          expect(
            capTop(tester, 'Outdoor'),
            closeTo(capTop(tester, '11.1'), .6),
            reason: reason,
          );
          // Both stay in the row over the graph.
          final graphTop = tester
              .getRect(
                find.byWidgetPredicate(
                  (w) => w is CustomPaint && w.painter is GraphPainter,
                ),
              )
              .top;
          for (final text in ['Outdoor', '11.1']) {
            final box = tester.getRect(find.text(text));
            expect(box.top, greaterThan(card(tester).top), reason: reason);
            expect(box.bottom, lessThanOrEqualTo(graphTop), reason: reason);
          }
          if (more.isEmpty) {
            expect(baseline(tester, 'Outdoor'), lessThan(low - 5));
          }
        }
      }
    }
  });

  testWidgets('a smaller value stays level with the top of its name', (
    tester,
  ) async {
    Future<void> at(double width) => pump(
      tester,
      graph({
        'name': 'Pressure',
        'entities': ['sensor.pressure'],
        'align_name': 'top',
      }),
      width: width,
      screen: ScreenClass.compact,
    );
    String value() => tester
        .widgetList<Text>(find.byType(Text))
        .map((w) => w.data ?? '')
        .firstWhere((s) => s.startsWith('1') && s.contains('014'));
    await at(357);
    final top = capTop(tester, 'Pressure'), full = sizeOf(tester, value());
    await at(173);
    expect(sizeOf(tester, value()), lessThan(full));
    expect(capTop(tester, 'Pressure'), closeTo(top, .6));
    expect(capTop(tester, value()), closeTo(top, .6));
  });

  testWidgets('the settings of the name', (tester) async {
    await pump(tester, graph());
    final one = graph()..remove('state_position');
    final size = rows(one)['name_size']!;
    expect((size.title, size.value, size.shown), ('Name size', 100, '100 %'));
    expect(size.apply!(130), {...one, 'name_size': 130});
    expect(rows(size.apply!(130))['name_size']!.apply!(100), one);
    // Level with the value only where that is beside it.
    expect(rows(one).keys, isNot(contains('align_name')));
    final level = rows(graph())['align_name']!;
    expect((level.title, level.value), ('Name alignment', 'bottom'));
    expect(level.apply!('top'), graph({'align_name': 'top'}));
    final top = rows(graph({'align_name': 'top'}))['align_name']!;
    expect(top.value, 'top');
    expect(top.apply!('bottom'), graph());
    // Neither without a name.
    final none = rows(
      graph({
        'show': {'name': false},
      }),
    ).keys;
    expect(none, isNot(contains('name_size')));
    expect(none, isNot(contains('align_name')));
  });

  Map<String, Object?> compact([Map<String, Object?> more = const {}]) =>
      graph({'state_position': null, 'compact_header': true, ...more});

  testWidgets('a compact header leaves more to the graph (#2203)', (
    tester,
  ) async {
    for (final skin in _skins) {
      for (final screen in ScreenClass.values) {
        for (final more in <Map<String, Object?>>[
          {},
          {
            'show': {'icon': false},
          },
          {'font_size': 50, 'name_size': 200},
          {'font_size': 200, 'name_size': 50},
          {
            'entities': ['sensor.in', 'sensor.out'],
            'name': 'Climate',
          },
        ]) {
          final reason = '$skin $screen $more';
          final title = more['name'] as String? ?? 'Outdoor';
          await pump(
            tester,
            compact({...more, 'compact_header': false}),
            skin: skin,
            screen: screen,
          );
          final usual = card(tester), graphUsual = lines(tester);
          final value = sizeOf(tester, '11.1'), name = sizeOf(tester, title);

          await pump(tester, compact(more), skin: skin, screen: screen);
          expect(tester.takeException(), isNull, reason: reason);
          // Fit to content, the card is shorter and its graph as tall.
          expect(
            card(tester).height,
            lessThan(usual.height - 12),
            reason: reason,
          );
          expect(lines(tester).height, closeTo(graphUsual.height, 1));
          expect(sizeOf(tester, '11.1'), value, reason: reason);
          expect(sizeOf(tester, title), name, reason: reason);
          // The name is as far from the top as from the side, with the
          // value right under it and over the graph.
          final side = tester.getRect(find.text(title)).left;
          expect(
            capTop(tester, title) - card(tester).top,
            closeTo(side - card(tester).left, 2.5),
            reason: reason,
          );
          final apart = capTop(tester, '11.1') - baseline(tester, title);
          expect(
            apart,
            inInclusiveRange(3, (name + value) * .35),
            reason: reason,
          );
          final graphTop = tester
              .getRect(
                find.byWidgetPredicate(
                  (w) => w is CustomPaint && w.painter is GraphPainter,
                ),
              )
              .top;
          expect(baseline(tester, '11.1'), lessThan(graphTop), reason: reason);

          // At a set height the graph takes the room.
          await pump(
            tester,
            compact(more),
            skin: skin,
            screen: screen,
            height: usual.height,
          );
          expect(tester.takeException(), isNull, reason: reason);
          expect(
            lines(tester).height,
            greaterThan(graphUsual.height + 12),
            reason: reason,
          );
        }
      }
    }
  });

  testWidgets('a compact header fits narrow cards and other options', (
    tester,
  ) async {
    for (final skin in _skins) {
      for (final width in [70.0, 107.0, 173.0, 357.0]) {
        for (final more in <Map<String, Object?>>[
          {},
          {'font_size': 200, 'name_size': 200},
          {'align_state': 'right'},
          {'legend_position': 'state'},
          {'show_background': false},
          {
            'entities': ['sensor.words'],
          },
          {
            'entities': [
              'sensor.in',
              {'entity': 'sensor.out', 'show_state': false},
            ],
          },
          for (final show in [
            {'name': false},
            {'icon': false},
            {'state': false},
            {'name': false, 'icon': false},
            {'name': false, 'state': false},
            {'name': false, 'icon': false, 'state': false},
            {'extrema': true, 'average': true, 'labels': true},
          ])
            {'show': show},
        ]) {
          await pump(tester, compact(more), width: width, skin: skin);
          expect(tester.takeException(), isNull, reason: '$skin $width $more');
        }
      }
    }
  });

  testWidgets('the setting of the compact header', (tester) async {
    await pump(tester, graph());
    final one = graph()..remove('state_position');
    final setting = rows(one)['compact_header']!;
    expect((setting.title, setting.value), ('Compact header', false));
    final on = setting.apply!(true);
    expect(on, {...one, 'compact_header': true});
    expect(rows(on)['compact_header']!.value, isTrue);
    expect(rows(on)['compact_header']!.apply!(false), one);
    // A value beside the name is one row already, and the card looks the
    // same with the key.
    expect(rows(graph()).keys, isNot(contains('compact_header')));
    final beside = card(tester).height;
    await pump(tester, graph({'compact_header': true}));
    expect(card(tester).height, beside);
    // Nothing is over the graph then.
    expect(
      rows({
        ...one,
        'show': {'name': false, 'icon': false, 'state': false},
      }).keys,
      isNot(contains('compact_header')),
    );
  });

  testWidgets('two lines with one value keep their legend', (tester) async {
    final config = graph({
      'name': 'Bedroom',
      'entities': [
        'sensor.in',
        {'entity': 'sensor.out', 'show_state': false},
      ],
      // Has no room to follow under a value in the name's row.
      'legend_position': 'state',
    });
    await pump(tester, config);
    expect(tester.takeException(), isNull);
    expect(baseline(tester, '22.4'), closeTo(baseline(tester, 'Bedroom'), .6));
    expect(find.text('11.1'), findsNothing);
    for (final name in ['Indoor', 'Outdoor']) {
      expect(
        tester.getRect(find.text(name)).top,
        greaterThan(tester.getRect(find.text('Bedroom')).bottom),
      );
    }
  });

  testWidgets('several values look as they did', (tester) async {
    final both = {
      'name': 'Temperature',
      'entities': ['sensor.in', 'sensor.out'],
    };
    await pump(tester, graph({...both, 'state_position': 'row'}));
    final tall = card(tester), value = tester.getRect(find.text('11.1'));
    await pump(tester, graph(both));
    expect(card(tester), tall);
    expect(tester.getRect(find.text('11.1')), value);
  });

  testWidgets('its setting shows for a single value', (tester) async {
    await pump(tester, graph());
    final one = graph()..remove('state_position');
    final setting = rows(one)['state_position']!;
    expect(setting.title, 'Value beside name');
    expect(setting.value, isFalse);
    expect(rows(one).keys, containsAll(['align_state', 'legend_position']));
    final on = setting.apply!(true);
    expect(on['state_position'], 'name');
    expect(rows(on)['state_position']!.value, isTrue);
    expect(rows(on)['state_position']!.apply!(false), one);
    // Neither has a value to place then.
    expect(rows(on).keys, isNot(contains('align_state')));
    expect(rows(on).keys, isNot(contains('legend_position')));

    // Several values have no such setting and their alignment is back.
    final several = {
      ...on,
      'entities': ['sensor.in', 'sensor.out'],
    };
    expect(rows(several).keys, isNot(contains('state_position')));
    expect(rows(several).keys, contains('align_state'));
    expect(
      rows({
        ...one,
        'show': {'state': false},
      }).keys,
      isNot(contains('state_position')),
    );
  });
}
