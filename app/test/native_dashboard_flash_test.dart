import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_editing.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/kit.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_editor.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late NativeDashboardManager manager;
  final metrics = DashboardMetrics.of(ScreenClass.regular);

  setUpAll(() async {
    final base = Directory('/mnt/dev/scratchpad-gemini/kiosk-satellite');
    await base.create(recursive: true);
    dir = await base.createTemp('flash-test-');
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
  });

  setUp(() {
    DashboardFlashClock.instance.resetForTest();
    manager.entities.applyCompressed({
      'a': {
        'vacuum.robovac': {
          's': 'error',
          'a': {'friendly_name': 'Robovac', 'icon': 'mdi:robot-vacuum'},
        },
        'binary_sensor.front_door': {
          's': 'on',
          'a': {
            'friendly_name': 'Front door',
            'device_class': 'door',
            'icon': 'mdi:door-open',
          },
        },
        'binary_sensor.back_door': {
          's': 'off',
          'a': {
            'friendly_name': 'Back door',
            'device_class': 'door',
            'icon': 'mdi:door-closed',
          },
        },
      },
    });
  });

  tearDown(() {
    DashboardFlashClock.instance.resetForTest();
  });

  tearDownAll(() async {
    manager.dispose();
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  });

  Widget wrap(
    Widget Function(BuildContext context, CardScope scope) build, {
    bool dark = true,
    String skin = 'default',
    bool preview = false,
  }) => MaterialApp(
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    home: Scaffold(
      body: Builder(
        builder: (context) {
          final theme = DashboardTheme.of(context, id: skin);
          final scope = CardScope(manager, theme, metrics, preview: preview);
          return Center(
            child: SizedBox(
              width: 360,
              height: 280,
              child: build(context, scope),
            ),
          );
        },
      ),
    ),
  );

  Finder cardFades() => find.descendant(
    of: find.byType(DashboardCardView),
    matching: find.byType(FadeTransition),
  );

  testWidgets('pulse modulates composited opacity with zero subtree rebuilds '
      'and stays phase-locked across cards', (tester) async {
    final bgCard = DashboardCard.fromJson({
      'type': 'vacuum',
      'entity': 'vacuum.robovac',
      'color_rules': [
        {
          'conditions': [
            {'condition': 'state', 'state': 'error'},
          ],
          'background_color': 'red',
          'flash': 'pulse',
        },
      ],
    }, 'vac');
    final iconCard = DashboardCard.fromJson({
      'type': 'tile',
      'entity': 'binary_sensor.front_door',
      'color_rules': [
        {
          'conditions': [
            {'condition': 'state', 'state': 'on'},
          ],
          'color': 'amber',
          'flash': 'pulse',
        },
      ],
    }, 'door');

    await tester.pumpWidget(
      wrap(
        (context, scope) => Column(
          children: [
            Expanded(
              child: DashboardCardView(card: bgCard, scope: scope),
            ),
            Expanded(
              child: DashboardCardView(card: iconCard, scope: scope),
            ),
          ],
        ),
      ),
    );
    await tester.pump();

    final fades = cardFades();
    expect(fades, findsNWidgets(2));
    final initialBuilds = DashboardCardView.debugSubtreeBuilds;

    double bgAlpha() =>
        tester.widgetList<FadeTransition>(fades).first.opacity.value;
    double iconAlpha() =>
        tester.widgetList<FadeTransition>(fades).last.opacity.value;

    expect(bgAlpha(), closeTo(1.0, 0.02));
    expect(iconAlpha(), closeTo(1.0, 0.02));

    // Halfway through the 1000 ms default cycle: background hits floor 0.0 and
    // icon hits iconPulseFloor (0.2), with zero widget subtree rebuilds.
    await tester.pump(const Duration(milliseconds: 250));
    expect(bgAlpha(), closeTo(0.5, 0.05));
    await tester.pump(const Duration(milliseconds: 250));
    expect(bgAlpha(), closeTo(0.0, 0.02));
    expect(iconAlpha(), closeTo(iconPulseFloor, 0.02));

    // Full cycle returns both to 1.0 in lockstep.
    await tester.pump(const Duration(milliseconds: 500));
    expect(bgAlpha(), closeTo(1.0, 0.02));
    expect(iconAlpha(), closeTo(1.0, 0.02));
    expect(DashboardCardView.debugSubtreeBuilds, initialBuilds);

    // Unmounting releases the shared ticker cleanly.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('opposite-polarity blink on light skin steps cleanly between '
      'alert ink and base ink without a continuous ticker', (tester) async {
    final card = DashboardCard.fromJson({
      'type': 'tile',
      'entity': 'vacuum.robovac',
      'name': 'Robovac',
      'color_rules': [
        {
          'conditions': [
            {'condition': 'state', 'state': 'error'},
          ],
          'background_color': 'red',
          'flash': 'blink',
          'flash_speed': 'normal',
        },
      ],
    }, 'vac');

    await tester.pumpWidget(
      wrap(
        (context, scope) => DashboardCardView(card: card, scope: scope),
        dark: false,
      ),
    );
    await tester.pump();

    Color titleColor() => tester.widget<Text>(find.text('Robovac')).style!.color!;

    // First 500 ms beat: red card with white ink.
    final onInk = titleColor();
    expect(onInk.computeLuminance(), greaterThan(0.8));

    // At 500 ms: flips to base light card with dark ink.
    await tester.pump(const Duration(milliseconds: 500));
    final offInk = titleColor();
    expect(offInk.computeLuminance(), lessThan(0.2));

    // At 1000 ms: flips back to red card with white ink.
    await tester.pump(const Duration(milliseconds: 500));
    expect(titleColor(), onInk);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('preview mode pins alert appearance with no FadeTransition and '
      'TickerMode pauses active flashes', (tester) async {
    final card = DashboardCard.fromJson({
      'type': 'tile',
      'entity': 'binary_sensor.front_door',
      'color_rules': [
        {
          'conditions': [
            {'condition': 'state', 'state': 'on'},
          ],
          'color': 'red',
          'background_color': 'red',
          'flash': 'pulse',
        },
      ],
    }, 'door');

    await tester.pumpWidget(
      wrap(
        (context, scope) => DashboardCardView(card: card, scope: scope),
        preview: true,
      ),
    );
    await tester.pump();
    expect(cardFades(), findsNothing);

    // Live mode under disabled TickerMode pins opacity at 1.0 and releases
    // shared channels.
    await tester.pumpWidget(
      wrap(
        (context, scope) => TickerMode(
          enabled: false,
          child: DashboardCardView(card: card, scope: scope),
        ),
      ),
    );
    await tester.pump();
    for (final fade in tester.widgetList<FadeTransition>(cardFades())) {
      expect(fade.opacity.value, 1.0);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('renders flashing cards across all built-in skins and flashes '
      'matching rows and badges only', (tester) async {
    final card = DashboardCard.fromJson({
      'type': 'tile',
      'entity': 'vacuum.robovac',
      'color_rules': [
        {
          'conditions': [
            {'condition': 'state', 'state': 'error'},
          ],
          'color': 'amber',
          'background_color': 'red',
          'flash': 'pulse',
          'flash_speed': 'fast',
        },
      ],
    }, 'vac');

    for (final skin in ['default', 'glass', 'wood', 'notebook', 'linen']) {
      await tester.pumpWidget(
        wrap(
          (context, scope) => DashboardCardView(card: card, scope: scope),
          skin: skin,
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(cardFades(), findsNWidgets(2), reason: skin);
    }

    // Badges card: card rule flashes open doors, while second badge is closed
    // (no FadeTransition) and a third badge overrides with a steady rule.
    final badges = DashboardCard.fromJson({
      'type': 'badges',
      'entities': [
        'binary_sensor.front_door',
        'binary_sensor.back_door',
        {
          'entity': 'vacuum.robovac',
          'color_rules': [
            {
              'conditions': [
                {'condition': 'state', 'state': 'error'},
              ],
              'background_color': 'green',
            },
          ],
        },
      ],
      'color_rules': [
        {
          'conditions': [
            {'condition': 'state', 'state': 'on'},
          ],
          'color': 'red',
          'flash': 'blink',
        },
        {
          'conditions': [
            {'condition': 'state', 'state': 'error'},
          ],
          'background_color': 'red',
          'flash': 'pulse',
        },
      ],
    }, 'badges');

    await tester.pumpWidget(
      wrap((context, scope) => DashboardCardView(card: badges, scope: scope)),
    );
    await tester.pump();
    // Only front_door's icon flashes. back_door does not match and robovac's
    // own steady background rule overrides the card's pulsing red rule.
    expect(cardFades(), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      tester.widget<FadeTransition>(cardFades()).opacity.value,
      closeTo(iconBlinkOffOpacity, 0.02),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('on-device CardSettingsPanel edits Flash and Flash speed', (
    tester,
  ) async {
    await tester.runAsync(
      () => manager.put({
        'schema': 1,
        'id': 'flash_edit',
        'title': 'Flash Edit',
        'path': 'flash-edit',
        'views': [
          {
            'path': 'home',
            'title': 'Home',
            'sections': [
              {
                'type': 'grid',
                'cards': [
                  {
                    'id': 'c1',
                    'type': 'tile',
                    'entity': 'vacuum.robovac',
                    'color_rules': [
                      {
                        'conditions': [
                          {'condition': 'state', 'state': 'error'},
                        ],
                        'background_color': 'red',
                      },
                    ],
                  },
                ],
              },
            ],
          },
        ],
      }),
    );
    manager.edit('flash-edit');
    addTearDown(manager.discardEditing);

    const CardAt at = (view: 0, section: 0, card: 0);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: SizedBox(
            width: 467,
            height: 393,
            child: Builder(
              builder: (context) => ValueListenableBuilder<DashboardEditor?>(
                valueListenable: manager.editor,
                builder: (context, editor, _) => CardSettingsPanel(
                  editor: editor!,
                  at: at,
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(context),
                    metrics,
                  ),
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Colors and icons by state'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Colors and icons by state'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Colors and icons by state'));
    await tester.pumpAndSettle();

    // Flash row is present and Flash speed is hidden while Off.
    await tester.scrollUntilVisible(
      find.text('Flash'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Flash'));
    await tester.pumpAndSettle();
    expect(find.text('Flash'), findsOneWidget);
    expect(find.text('Flash speed'), findsNothing);

    Map<String, Object?> rule() =>
        (manager
                    .editor
                    .value!
                    .dashboard
                    .views
                    .single
                    .sections
                    .single
                    .cards
                    .single
                    .config['color_rules']
                as List)
            .single
            as Map<String, Object?>;

    // Pick Pulse: reveals Flash speed (defaulting to Normal, omitted in JSON).
    final flashDropdown = find.byType(KsDropdown<String>).first;
    await tester.ensureVisible(flashDropdown);
    await tester.pumpAndSettle();
    await tester.tap(flashDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pulse').last);
    await tester.pumpAndSettle();
    expect(rule()['flash'], 'pulse');
    expect(rule().containsKey('flash_speed'), isFalse);
    expect(find.text('Flash speed'), findsOneWidget);

    // Pick Fast: stores flash_speed: fast.
    final speedDropdown = find.byType(KsDropdown<String>).at(1);
    await tester.ensureVisible(speedDropdown);
    await tester.pumpAndSettle();
    await tester.tap(speedDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fast').last);
    await tester.pumpAndSettle();
    expect(rule()['flash_speed'], 'fast');

    // Pick Off: drops both flash and flash_speed and hides Flash speed.
    await tester.ensureVisible(flashDropdown);
    await tester.pumpAndSettle();
    await tester.tap(flashDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Off').last);
    await tester.pumpAndSettle();
    expect(rule().containsKey('flash'), isFalse);
    expect(rule().containsKey('flash_speed'), isFalse);
    expect(find.text('Flash speed'), findsNothing);
  });
}
