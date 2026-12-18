import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/l10n/messages.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/managers/native_dashboards/plugin_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/more_info.dart';
import 'package:kiosk_satellite/ui/native_dashboard/native_dashboard_overlay.dart';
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

  @override
  int subscribe(
    Map<String, Object?> message,
    void Function(Map) onEvent, {
    void Function(String error)? onError,
  }) => 1;

  @override
  void unsubscribe(int handle) {}
}

double _epochSeconds(DateTime t) => t.millisecondsSinceEpoch / 1000;

Map<String, Object?> _doc() => {
  'schema': 1,
  'id': 'home',
  'path': 'home',
  'title': 'Home',
  'views': [
    {
      'path': 'main',
      'title': 'Main',
      'sections': [
        {
          'cards': [
            {
              'type': 'tile',
              'entity': 'binary_sensor.front_door',
              'name': 'Front Door',
              'state_content': 'last_changed',
            },
            {
              'type': 'cover',
              'entity': 'cover.garage',
              'name': 'Garage',
              'secondary_info': 'last-changed',
            },
            {
              'type': 'vacuum',
              'entity': 'vacuum.rover',
              'name': 'Rover',
              'secondary_info': 'last-changed',
            },
            {
              'type': 'pill',
              'entity': 'light.hall',
              'name': 'Hall',
              'show_state': false,
              'show_last_changed': true,
            },
            {
              'type': 'plugin:test-ago/card',
              'entity': 'switch.kettle',
              'name': 'Kettle',
            },
            {'type': 'tile', 'entity': 'light.plain', 'name': 'Plain Light'},
          ],
        },
      ],
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory scratchRoot;
  late Directory dir;
  late EventBus bus;
  late NativeDashboardManager manager;
  late CommandRegistry commands;
  late DateTime fakeNow;

  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
    scratchRoot = Directory('/mnt/dev/scratchpad-gemini/kiosk-satellite');
    await scratchRoot.create(recursive: true);
    dir = await scratchRoot.createTemp('last-changed-test-');
    final log = Logger();
    bus = EventBus();
    commands = CommandRegistry(log);
    manager = NativeDashboardManager(
      bus,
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

  setUp(() {
    fakeNow = DateTime(2026, 12, 17, 12, 0, 0);
    changedAgoClock = () => fakeNow;
    dashboardPluginCards.replaceAll({
      'plugin:test-ago/card': PluginCard(
        type: 'plugin:test-ago/card',
        name: 'Test Ago',
        settings: const [
          PluginCardSetting(key: 'entity', type: 'entity', name: 'Entity'),
        ],
        template: const {'type': 'text', 'text': '=ago(entity.last_changed)'},
        asset: (name) => name,
      ),
    });
  });

  tearDown(() {
    changedAgoClock = DateTime.now;
    dashboardPluginCards.replaceAll(const {});
  });

  tearDownAll(() async {
    manager.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test(
    'changedAgoNextDelay steps through 10s, seconds, minutes, hours and days',
    () {
      final since = DateTime(2026, 12, 17, 12, 0, 0);

      // Negative skew and <10s wait until 10s after since.
      expect(
        changedAgoNextDelay(since, since.subtract(const Duration(seconds: 2))),
        const Duration(seconds: 12, milliseconds: 5),
      );
      expect(
        changedAgoNextDelay(since, since.add(const Duration(seconds: 3))),
        const Duration(seconds: 7, milliseconds: 5),
      );

      // 10s..59s ticks each second.
      expect(
        changedAgoNextDelay(
          since,
          since.add(const Duration(seconds: 10, milliseconds: 200)),
        ),
        const Duration(milliseconds: 805),
      );

      // 1m..59m ticks each minute.
      expect(
        changedAgoNextDelay(
          since,
          since.add(const Duration(minutes: 4, seconds: 15)),
        ),
        const Duration(seconds: 45, milliseconds: 5),
      );

      // 1h..23h ticks each hour.
      expect(
        changedAgoNextDelay(
          since,
          since.add(const Duration(hours: 2, minutes: 20)),
        ),
        const Duration(minutes: 40, milliseconds: 5),
      );

      // >=24h ticks each day.
      expect(
        changedAgoNextDelay(
          since,
          since.add(const Duration(days: 1, hours: 6)),
        ),
        const Duration(hours: 18, milliseconds: 5),
      );
    },
  );

  testWidgets(
    'entities changing state under the screensaver show elapsed time on wake with zero hidden timers',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.runAsync(() => manager.put(_doc()));
      manager.home.value = manager.byPath('home');
      manager.homeViewPath.value = 'main';

      final initialChanged = fakeNow.subtract(const Duration(minutes: 30));
      manager.applyEntities({
        'a': {
          'binary_sensor.front_door': {
            's': 'off',
            'lc': _epochSeconds(initialChanged),
            'a': {'friendly_name': 'Front Door'},
          },
          'cover.garage': {
            's': 'closed',
            'lc': _epochSeconds(initialChanged),
            'a': {'friendly_name': 'Garage'},
          },
          'vacuum.rover': {
            's': 'docked',
            'lc': _epochSeconds(initialChanged),
            'a': {'friendly_name': 'Rover'},
          },
          'light.hall': {
            's': 'off',
            'lc': _epochSeconds(initialChanged),
            'a': {'friendly_name': 'Hall'},
          },
          'switch.kettle': {
            's': 'off',
            'lc': _epochSeconds(initialChanged),
            'a': {'friendly_name': 'Kettle'},
          },
          'light.plain': {
            's': 'on',
            'lc': _epochSeconds(initialChanged),
            'a': {'friendly_name': 'Plain Light'},
          },
        },
      });

      final screensaverUp = ValueNotifier<bool>(false);
      addTearDown(screensaverUp.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          localizationsDelegates: const [MessageDelegate()],
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: screensaverUp,
              child: NativeDashboardHome(manager: manager),
              builder: (context, hidden, child) => Offstage(
                offstage: hidden,
                child: TickerMode(enabled: !hidden, child: child!),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // 4 built-in cards use ChangedAgoBuilder; light.plain does not.
      expect(ChangedAgoBuilder.debugActiveTimers, 4);
      expect(find.text('30 minutes ago'), findsNWidgets(5));

      // Start the screensaver: all relative-time timers must pause.
      screensaverUp.value = true;
      await tester.pump();
      expect(ChangedAgoBuilder.debugActiveTimers, 0);

      // Change every entity state while the screensaver is running.
      fakeNow = fakeNow.add(const Duration(minutes: 1));
      final changedDuringScreensaver = fakeNow;
      manager.applyEntities({
        'c': {
          'binary_sensor.front_door': {
            '+': {'s': 'on', 'lc': _epochSeconds(changedDuringScreensaver)},
          },
          'cover.garage': {
            '+': {'s': 'open', 'lc': _epochSeconds(changedDuringScreensaver)},
          },
          'vacuum.rover': {
            '+': {
              's': 'cleaning',
              'lc': _epochSeconds(changedDuringScreensaver),
            },
          },
          'light.hall': {
            '+': {'s': 'on', 'lc': _epochSeconds(changedDuringScreensaver)},
          },
          'switch.kettle': {
            '+': {'s': 'on', 'lc': _epochSeconds(changedDuringScreensaver)},
          },
        },
      });
      await tester.pump();
      expect(ChangedAgoBuilder.debugActiveTimers, 0);

      // Wait 5 minutes while the screensaver keeps covering the dashboard.
      fakeNow = fakeNow.add(const Duration(minutes: 5));
      await tester.pump(const Duration(minutes: 5));
      expect(ChangedAgoBuilder.debugActiveTimers, 0);

      // Dismiss the screensaver: the very first frame shows "5 minutes ago"
      // without rebuilding the card subtrees.
      DashboardCardView.debugSubtreeBuilds = 0;
      screensaverUp.value = false;
      await tester.pump();

      expect(find.text('just now'), findsNothing);
      expect(find.text('5 minutes ago'), findsNWidgets(5));
      expect(DashboardCardView.debugSubtreeBuilds, 0);
      expect(ChangedAgoBuilder.debugActiveTimers, 4);
    },
  );

  testWidgets(
    'onstage card advances from just now to seconds and minutes and catches up after app resume',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final card = DashboardCard.fromJson(const {
        'type': 'tile',
        'entity': 'binary_sensor.motion',
        'name': 'Motion',
        'state_content': 'last_changed',
      }, 'motion-card');
      manager.applyEntities({
        'a': {
          'binary_sensor.motion': {
            's': 'on',
            'lc': _epochSeconds(fakeNow),
            'a': {'friendly_name': 'Motion'},
          },
        },
      });

      Widget buildHost({required bool preview}) => MaterialApp(
        theme: buildTheme(Brightness.dark),
        localizationsDelegates: const [MessageDelegate()],
        home: Scaffold(
          body: Builder(
            builder: (context) {
              final scope = CardScope(
                manager,
                DashboardTheme.of(context, id: 'ha'),
                DashboardMetrics.of(ScreenClass.regular),
                preview: preview,
              );
              return SizedBox(
                width: 300,
                height: 72,
                child: DashboardCardView(card: card, scope: scope),
              );
            },
          ),
        ),
      );

      await tester.pumpWidget(buildHost(preview: false));
      await tester.pump();

      expect(find.text('just now'), findsOneWidget);
      expect(ChangedAgoBuilder.debugActiveTimers, 1);

      DashboardCardView.debugSubtreeBuilds = 0;

      // Still "just now" at 9 seconds.
      fakeNow = fakeNow.add(const Duration(seconds: 9));
      await tester.pump(const Duration(seconds: 9));
      expect(find.text('just now'), findsOneWidget);

      // Crosses 10 seconds: updates leaf text without rebuilding the card.
      fakeNow = fakeNow.add(const Duration(seconds: 1, milliseconds: 10));
      await tester.pump(const Duration(seconds: 1, milliseconds: 10));
      expect(find.text('10 seconds ago'), findsOneWidget);
      expect(DashboardCardView.debugSubtreeBuilds, 0);

      // Crosses 1 minute.
      fakeNow = fakeNow.add(const Duration(seconds: 50));
      await tester.pump(const Duration(seconds: 50));
      expect(find.text('1 minute ago'), findsOneWidget);
      expect(DashboardCardView.debugSubtreeBuilds, 0);

      // Simulate hardware sleep where wall clock jumps 24 minutes while
      // monotonic timers stood still, followed by AppLifecycleState.resumed.
      fakeNow = fakeNow.add(const Duration(minutes: 24));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text('25 minutes ago'), findsOneWidget);
      expect(DashboardCardView.debugSubtreeBuilds, 0);

      // Preview mode never arms timers.
      await tester.pumpWidget(buildHost(preview: true));
      await tester.pump();
      expect(ChangedAgoBuilder.debugActiveTimers, 0);
    },
  );
}
