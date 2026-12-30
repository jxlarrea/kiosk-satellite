import 'dart:io';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/entity_store.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/cover_more_info.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/more_info.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// A Home Assistant that answers the entity registry from [entries].
class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  final calls = <String>[];
  final entries = <String, Map<String, Object?>>{};
  Set<String> watched = const {};

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) => watched = ids;

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    switch (message['type']) {
      case 'config/entity_registry/get':
        final entry = entries[message['entity_id']];
        return {'success': entry != null, 'result': ?entry};
      case 'config/entity_registry/get_entries':
        return {
          'success': true,
          'result': {
            for (final id in message['entity_ids'] as List) '$id': entries[id],
          },
        };
    }
    return null;
  }

  @override
  int subscribe(
    Map<String, Object?> message,
    void Function(Map) onEvent, {
    void Function(String error)? onError,
  }) => 1;

  @override
  void unsubscribe(int handle) {}

  @override
  Future<bool> callService(
    String domain,
    String service, {
    Map<String, Object?> data = const {},
    Map<String, Object?>? target,
  }) async {
    calls.add(
      [
        '$domain.$service ${target?['entity_id'] ?? ''}'.trim(),
        if (data.isNotEmpty) '$data',
      ].join(' '),
    );
    return true;
  }
}

EntityState _cover(int? features, [Map<String, Object?> more = const {}]) =>
    EntityState(
      entityId: 'cover.one',
      state: 'open',
      attributes: {'supported_features': ?features, ...more},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('what a cover does goes by its supported features', () {
    expect(coverMoves(_cover(null)), isTrue);
    expect(coverTilts(_cover(null)), isFalse);
    expect(coverMoves(_cover(15)), isTrue);
    expect(coverTilts(_cover(15)), isFalse);
    expect(coverMoves(_cover(240)), isFalse);
    expect(coverTilts(_cover(240)), isTrue);
    expect(coverTilts(_cover(3 | 48)), isTrue);
    expect(coverHasTiltPosition(_cover(3 | 48)), isFalse);
    expect(coverTiltButtons(_cover(3 | 48)).map((b) => b.service), [
      'open_cover_tilt',
      'close_cover_tilt',
    ]);
    expect(coverTiltButtons(_cover(128)), isEmpty);
    expect(coverTilt(_cover(255)), isNull);
    expect(coverTilt(_cover(255, {'current_tilt_position': 66})), .66);
    expect(coverSetService(_cover(3 | 48), .7, tilt: true), (
      'cover.open_cover_tilt',
      null,
    ));
    expect(
      coverSetService(_cover(3 | 48), .2, tilt: true).$1,
      'cover.close_cover_tilt',
    );
    expect(
      coverSetService(_cover(3 | 48), .2, tilt: false).$1,
      'cover.close_cover',
    );
  });

  late Directory dir;
  late NativeDashboardManager manager;
  late _FakeSocket socket;

  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
  });

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cover-more-info');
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
        'cover.dining': {
          's': 'closed',
          'a': {
            'friendly_name': 'Dining room covers',
            'supported_features': 255,
            'current_position': 0,
            'current_tilt_position': 66,
            'entity_id': [
              'cover.roller',
              'cover.sheer',
              'cover.hatch',
              'cover.hidden',
            ],
          },
        },
        'cover.roller': {
          's': 'closed',
          'a': {
            'friendly_name': 'Roller',
            'supported_features': 15,
            'current_position': 0,
          },
        },
        'cover.sheer': {
          's': 'open',
          'a': {
            'friendly_name': 'Sheer',
            'supported_features': 255,
            'current_position': 40,
            'current_tilt_position': 66,
          },
        },
        // Opens and closes, with no position.
        'cover.hatch': {
          's': 'open',
          'a': {'friendly_name': 'Hatch', 'supported_features': 3},
        },
        'cover.hidden': {
          's': 'open',
          'a': {'friendly_name': 'Hidden', 'supported_features': 15},
        },
        'cover.slats': {
          's': 'open',
          'a': {'friendly_name': 'Slats', 'supported_features': 240},
        },
        'cover.steps': {
          's': 'open',
          'a': {'friendly_name': 'Steps', 'supported_features': 3 | 48},
        },
      },
    });
    socket.entries['cover.hidden'] = {
      'entity_id': 'cover.hidden',
      'hidden_by': 'integration',
    };
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  Future<void> pumpDialog(
    WidgetTester tester,
    String entity, {
    Size size = const Size(1280, 800),
    Brightness brightness = Brightness.light,
    String? opens,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(brightness),
        home: Stack(children: [NativeMoreInfoLayer(manager: manager)]),
      ),
    );
    manager.showMoreInfo(entity, opens: opens);
    await tester.pumpAndSettle();
  }

  // The big control, whose label is its button's too.
  Finder window(String label) => find.byWidgetPredicate(
    (w) =>
        w is Semantics &&
        w.properties.slider == true &&
        w.properties.label == label,
  );
  final rows = find.descendant(
    of: find.byType(CoverGroupMembers),
    matching: find.byType(FeatureSlider),
  );

  Future<void> pick(WidgetTester tester, String label) async {
    await tester.tap(find.byTooltip(label));
    await tester.pumpAndSettle();
  }

  testWidgets('two buttons pick the position or the tilt', (tester) async {
    await pumpDialog(tester, 'cover.sheer', opens: 'up');
    expect(window('Position'), findsOneWidget);
    expect(find.text('40%', findRichText: true), findsOneWidget);
    expect(
      tester
          .getSemantics(find.byTooltip('Position'))
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    await tester.tap(find.byTooltip('Open'));
    await pick(tester, 'Tilt position');
    expect(window('Position'), findsNothing);
    expect(find.text('66%', findRichText: true), findsOneWidget);
    // The buttons turn the slats now.
    expect(find.byTooltip('Open'), findsNothing);
    await tester.tap(find.byTooltip('Open tilt'));
    await tester.tap(find.byTooltip('Stop tilt'));
    await tester.tap(find.byTooltip('Close tilt'));
    // A touch at the middle opens them half way.
    await tester.tapAt(tester.getCenter(window('Tilt position')));
    await tester.pumpAndSettle();
    expect(find.text('50%', findRichText: true), findsOneWidget);
    expect(socket.calls, [
      'cover.open_cover cover.sheer',
      'cover.open_cover_tilt cover.sheer',
      'cover.stop_cover_tilt cover.sheer',
      'cover.close_cover_tilt cover.sheer',
      'cover.set_cover_tilt_position cover.sheer {tilt_position: 50}',
    ]);
    // The tilt just set is not taken for a position.
    await pick(tester, 'Position');
    expect(find.text('40%', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a cover that does only one of them has no switch', (
    tester,
  ) async {
    await pumpDialog(tester, 'cover.roller');
    expect(window('Position'), findsOneWidget);
    expect(find.byTooltip('Position'), findsNothing);
    expect(find.byTooltip('Tilt position'), findsNothing);
    // One that only tilts shows its tilt right away. It does not say how
    // far, so its state shows and no made up number.
    await pumpDialog(tester, 'cover.slats');
    expect(window('Tilt position'), findsOneWidget);
    expect(find.byTooltip('Tilt position'), findsNothing);
    expect(find.byTooltip('Open tilt'), findsOneWidget);
    expect(find.byTooltip('Open'), findsNothing);
    expect(find.text('50%', findRichText: true), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('slats with no position go to the nearer end', (tester) async {
    await pumpDialog(tester, 'cover.steps');
    await pick(tester, 'Tilt position');
    final box = tester.getRect(window('Tilt position'));
    await tester.tapAt(box.topCenter + const Offset(0, 30));
    await tester.pumpAndSettle();
    await tester.tapAt(box.bottomCenter - const Offset(0, 30));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Stop tilt'), findsNothing);
    expect(socket.calls, [
      'cover.open_cover_tilt cover.steps',
      'cover.close_cover_tilt cover.steps',
    ]);
  });

  testWidgets('a group lists its covers and their sliders follow the switch', (
    tester,
  ) async {
    await pumpDialog(tester, 'cover.dining', opens: 'up');
    expect(find.text('Roller'), findsOneWidget);
    expect(find.text('Sheer'), findsOneWidget);
    expect(find.text('Hatch'), findsOneWidget);
    expect(find.text('Hidden'), findsNothing);
    expect(socket.watched, containsAll(['cover.roller', 'cover.sheer']));
    expect(rows, findsNWidgets(3));
    Future<void> set(Finder row, double at) async {
      await tester.ensureVisible(row);
      final bar = tester.getRect(row);
      await tester.tapAt(bar.centerLeft + Offset(bar.width * at, 0));
      await tester.pumpAndSettle();
    }

    await set(rows.at(0), .25);
    await set(rows.at(2), .25);
    await tester.ensureVisible(find.byTooltip('Tilt position'));
    await pick(tester, 'Tilt position');
    // The covers that do not tilt keep their row, with no slider.
    expect(find.text('Roller'), findsOneWidget);
    expect(find.text('Hatch'), findsOneWidget);
    expect(rows, findsOneWidget);
    expect(tester.widget<FeatureSlider>(rows).value, .66);
    await set(rows, .75);
    expect(socket.calls, [
      'cover.set_cover_position cover.roller {position: 25}',
      'cover.close_cover cover.hatch',
      'cover.set_cover_tilt_position cover.sheer {tilt_position: 75}',
    ]);
    // A tap on a row or its icon opens the cover, and moves nothing.
    final icon = find.descendant(
      of: find.byType(CoverGroupMembers),
      matching: find.byType(CardDisc),
    );
    await tester.ensureVisible(icon.at(1));
    await tester.tap(icon.at(1));
    await tester.pumpAndSettle();
    expect(manager.moreInfo.value, 'cover.sheer');
    expect(socket.calls, hasLength(3));
    // It is drawn the way the card says its covers open, and so is the
    // group on the way back.
    expect(manager.moreInfoOpens, 'up');
    await tester.tap(find.byType(BackButtonIcon));
    await tester.pumpAndSettle();
    expect(manager.moreInfo.value, 'cover.dining');
    expect(manager.moreInfoOpens, 'up');
    expect(tester.takeException(), isNull);
  });

  for (final skin in ['default', 'glass', 'notebook', 'wood', 'linen']) {
    for (final size in const [
      Size(787, 393),
      Size(960, 600),
      Size(390, 844),
      Size(320, 568),
      Size(1280, 800),
    ]) {
      for (final brightness in Brightness.values) {
        testWidgets('fits on $skin ${brightness.name} at $size', (
          tester,
        ) async {
          manager.themeId.value = skin;
          await pumpDialog(
            tester,
            'cover.dining',
            size: size,
            brightness: brightness,
          );
          expect(tester.takeException(), isNull);
          await tester.ensureVisible(find.byTooltip('Tilt position'));
          await tester.pumpAndSettle();
          await pick(tester, 'Tilt position');
          expect(rows, findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
