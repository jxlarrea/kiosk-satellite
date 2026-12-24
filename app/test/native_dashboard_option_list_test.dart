import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dial_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/more_info.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// The list of a select's options is a page over the whole kiosk. It goes
/// when the dashboard under it changes or is covered, and picks nothing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late EventBus bus;
  late NativeDashboardManager manager;
  late _Socket socket;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dashboard-option-list');
    final log = Logger();
    bus = EventBus();
    socket = _Socket(log);
    manager = NativeDashboardManager(
      bus,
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
        'select.preset': {
          's': 'Reading',
          'a': {
            'friendly_name': 'Preset',
            'options': ['Rainbow', 'Movie night', 'Reading'],
          },
        },
        'light.strip': {
          's': 'on',
          'a': {
            'friendly_name': 'Strip',
            'brightness': 128,
            'supported_color_modes': ['brightness'],
          },
        },
      },
    });
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  const tile = <String, Object?>{
    'type': 'tile',
    'entity': 'select.preset',
    'features': [
      {'type': 'select-options'},
    ],
  };
  const light = <String, Object?>{
    'type': 'light',
    'entity': 'light.strip',
    'scenes': ['select.preset'],
  };
  const rows = <String, Object?>{
    'type': 'entities',
    'entities': ['select.preset'],
  };

  // One app for the whole test, so the list's page outlives the card.
  Future<void> pump(WidgetTester tester, Map<String, Object?>? config) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => Stack(
              children: [
                if (config != null)
                  Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 420,
                      height: 240,
                      child: DashboardCardView(
                        key: ValueKey(config['type']),
                        card: DashboardCard.fromJson(config, 'card'),
                        scope: CardScope(
                          manager,
                          DashboardTheme.of(context, id: 'default'),
                          DashboardMetrics.of(ScreenClass.regular),
                        ),
                      ),
                    ),
                  ),
                NativeMoreInfoLayer(manager: manager),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  // The manager hears the kiosk's events outside the test's own clock.
  Future<void> happen(WidgetTester tester, void Function() change) async {
    await tester.runAsync(() async {
      change();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await settle(tester);
  }

  Future<void> openList(WidgetTester tester) async {
    await tester.tap(find.byType(ModeDropdown));
    await settle(tester);
    expect(find.text('Rainbow'), findsOneWidget);
    expect(manager.optionListOpen, isTrue);
  }

  void expectGone(String reason) {
    expect(find.text('Rainbow'), findsNothing, reason: reason);
    expect(manager.optionListOpen, isFalse, reason: reason);
    expect(socket.calls, isEmpty, reason: reason);
  }

  test('one list is kept at a time and each is closed once', () {
    final closed = <String>[];
    void a() => closed.add('a');
    void b() => closed.add('b');
    expect(manager.optionListOpen, isFalse);
    manager.closeOptionList();
    manager.optionListOpened(a);
    // Another list closes the one before it.
    manager.optionListOpened(b);
    expect(closed, ['a']);
    // The first, off the screen by now, does not make the manager forget
    // the second.
    manager.optionListClosed(a);
    expect(manager.optionListOpen, isTrue);
    manager.closeOptionList();
    manager.closeOptionList();
    expect(closed, ['a', 'b']);
    manager.optionListOpened(a);
    manager.optionListClosed(a);
    manager.closeOptionList();
    expect(closed, ['a', 'b']);
  });

  final changes = <String, void Function()>{
    'the dashboard closes': () => manager.close(),
    'the view changes': () => manager.viewPath.value = 'other',
    'the start view changes': () => manager.homeViewPath.value = 'other',
    'more info opens': () => manager.showMoreInfo('light.strip'),
    'the screensaver starts': () =>
        bus.publish(const ScreensaverStateChanged(active: true)),
    'a full screen view opens': () => bus.publish(
      const FullscreenViewChanged(view: 'nowPlaying', shown: true),
    ),
    'a voice turn starts': () =>
        bus.publish(const VoiceInteractionChanged(active: true)),
    'a camera view opens': () => bus.publish(
      const CameraViewStateChanged(viewId: 'door', viewName: 'Door'),
    ),
    'the manager is asked': () => manager.closeOptionList(),
  };

  for (final MapEntry(key: name, value: change) in changes.entries) {
    testWidgets('the list goes when $name', (tester) async {
      await tester.runAsync(
        () => manager.put({
          'schema': 1,
          'id': 'lists',
          'path': 'lists',
          'title': 'Lists',
          'views': [
            {
              'path': 'a',
              'sections': [
                {
                  'cards': [tile],
                },
              ],
            },
            {'path': 'other', 'sections': <Object?>[]},
          ],
        }),
      );
      manager.open('lists');
      await pump(tester, tile);
      await openList(tester);
      await happen(tester, change);
      expectGone(name);
      manager.closeMoreInfo();
      // Another one opens and picks as before.
      await settle(tester);
      await openList(tester);
      await tester.tap(find.text('Rainbow'));
      await settle(tester);
      expect(socket.calls, [
        'select.select_option select.preset {option: Rainbow}',
      ]);
      expect(manager.optionListOpen, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the list stays through what leaves the dashboard as it is', (
    tester,
  ) async {
    await pump(tester, tile);
    await openList(tester);
    await happen(tester, () {
      bus
        ..publish(const ScreensaverStateChanged(active: false))
        ..publish(const VoiceInteractionChanged(active: false))
        ..publish(const VoiceInteractionChanged(active: true, reason: 'media'))
        ..publish(const FullscreenViewChanged(view: 'nowPlaying', shown: false))
        ..publish(const CameraViewStateChanged(viewId: null, viewName: null));
      // Home Assistant says another option: the card draws again under
      // the list.
      manager.entities.applyCompressed({
        'c': {
          'select.preset': {
            '+': {'s': 'Movie night'},
          },
        },
      });
    });
    expect(find.text('Rainbow'), findsOneWidget);
    expect(manager.optionListOpen, isTrue);
    // A tap beside it closes it and picks nothing.
    await tester.tapAt(const Offset(700, 500));
    await settle(tester);
    expectGone('a tap beside it');
  });

  for (final (name, config, opener) in [
    ('a tile', tile, find.byType(ModeDropdown)),
    ('a light card', light, find.text('Reading')),
    ('a row', rows, find.text('Reading')),
  ]) {
    testWidgets('the list of $name stays while its card draws again', (
      tester,
    ) async {
      await pump(tester, config);
      await tester.tap(opener);
      await settle(tester);
      // Home Assistant says another option and then that the light is off.
      await happen(tester, () {
        manager.entities.applyCompressed({
          'c': {
            'select.preset': {
              '+': {'s': 'Movie night'},
            },
            'light.strip': {
              '+': {'s': 'off'},
            },
          },
        });
      });
      expect(find.text('Rainbow'), findsOneWidget);
      expect(manager.optionListOpen, isTrue);
      await tester.tap(find.text('Rainbow'));
      await settle(tester);
      expect(socket.calls, [
        'select.select_option select.preset {option: Rainbow}',
      ]);
      expect(manager.optionListOpen, isFalse);
    });

    testWidgets('the list of $name goes with its card', (tester) async {
      await pump(tester, config);
      await tester.tap(opener);
      await settle(tester);
      expect(find.text('Rainbow'), findsOneWidget);
      expect(manager.optionListOpen, isTrue);
      // The card is gone, as when a condition hides it.
      await pump(tester, null);
      await settle(tester);
      expectGone(name);
      expect(tester.takeException(), isNull);
    });
  }
}

class _Socket extends DashboardHaSocket {
  _Socket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  final calls = <String>[];

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async => null;

  @override
  Future<bool> callService(
    String domain,
    String service, {
    Map<String, Object?> data = const {},
    Map<String, Object?>? target,
  }) async {
    calls.add('$domain.$service ${target?['entity_id']} $data');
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
