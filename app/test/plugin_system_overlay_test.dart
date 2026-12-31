import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/headless.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/plugins/plugin_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/ui/plugin_overlay.dart';
import 'package:kiosk_satellite/ui/plugin_settings.dart';
import 'package:kiosk_satellite/ui/settings_search.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Plugin overlays over other apps (overlay.system). Android draws them
/// with no Activity up, so what they look like and whether Lockdown Mode
/// hides them has to reach it before the first plugin starts.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const permissions = MethodChannel(
    'flutter.baseflow.com/permissions/methods',
  );
  late EventBus bus;
  late CommandRegistry commands;
  late Logger log;
  late SettingsManager settings;
  late PluginManager plugins;
  late List<MethodCall> calls;
  late bool granted;

  final plugin = <String, Object?>{
    'id': 'clock',
    'name': 'Clock',
    'version': '1.0.0',
    'description': 'A clock',
    'enabled': true,
    'running': true,
    'capabilities': ['overlay.system'],
    'settings': const [],
    'commands': const [],
    'triggers': const [],
    'values': const {},
  };

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'ks.ui.theme': 'system',
      'ks.lockdown.enabled': true,
    });
    log = Logger();
    bus = EventBus();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    calls = [];
    granted = false;
    messenger.setMockMethodCallHandler(PluginManager.channel, (call) async {
      calls.add(call);
      if (call.method == 'storage') {
        return {'exists': false, 'bytes': 0, 'files': 0};
      }
      if (call.method == 'initialize' || call.method == 'list') {
        return {
          'enabled': true,
          'plugins': [plugin],
        };
      }
      return null;
    });
    messenger.setMockMethodCallHandler(permissions, (call) async {
      if (call.method == 'checkPermissionStatus') return granted ? 1 : 0;
      if (call.method == 'requestPermissions') {
        granted = true;
        return {for (final id in call.arguments as List) id: 1};
      }
      return null;
    });
    plugins = PluginManager(bus, commands, log)
      ..systemOverlayLook = (() => pluginSystemOverlayLook(settings));
    await plugins.init();
    await pumpEventQueue();
  });

  tearDown(() async {
    Headless.debugActive = false;
    await plugins.dispose();
    await settings.dispose();
    await bus.dispose();
    await log.dispose();
    messenger.setMockMethodCallHandler(PluginManager.channel, null);
    messenger.setMockMethodCallHandler(permissions, null);
  });

  List<Map> looks() => [
    for (final call in calls)
      if (call.method == 'systemOverlayLook') call.arguments as Map,
  ];

  test('the look goes out before plugins start and after a change', () async {
    final names = [for (final call in calls) call.method];
    expect(
      names.indexOf('systemOverlayLook'),
      lessThan(names.indexOf('initialize')),
    );
    expect(names.indexOf('systemOverlayLook'), isNot(-1));
    var look = looks().single;
    expect(look['mode'], 'system');
    expect(look['locked'], isTrue);
    expect(look['scale'], 1.0);
    expect((look['light'] as Map)['dark'], isFalse);
    expect((look['dark'] as Map)['dark'], isTrue);
    expect(((look['dark'] as Map)['colors'] as Map)['onSurface'], isA<int>());

    await settings.set(defs.lockdownEnabled, false);
    await settings.set(defs.uiTheme, 'dark');
    await settings.set(defs.uiScale, 120);
    await pumpEventQueue();
    look = looks().last;
    expect(looks(), hasLength(4));
    expect(look['mode'], 'dark');
    expect(look['locked'], isFalse);
    expect(look['scale'], closeTo(1.2, 0.001));
  });

  test('a device without a screen is sent no look', () async {
    Headless.debugActive = true;
    calls.clear();
    final headless = PluginManager(bus, CommandRegistry(log), log)
      ..systemOverlayLook = (() => pluginSystemOverlayLook(settings));
    await headless.init();
    await pumpEventQueue();
    expect([for (final call in calls) call.method], contains('initialize'));
    expect(looks(), isEmpty);
    await headless.dispose();
  });

  Future<void> page(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PluginDetailPanel(plugins: plugins, id: 'clock'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the plugin page asks for the overlay grant', (tester) async {
    plugins.enabled.value = true;
    plugins.installed.value = [plugin];
    await page(tester);
    expect(find.text('Required system permissions'), findsOneWidget);
    expect(find.text('Display over other apps'), findsOneWidget);
    expect(
      find.text(
        'Without this the plugin cannot show its overlays over other apps.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Grant'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Grant'), findsNothing);
    expect(
      find.text('The plugin can show its overlays over other apps.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a plugin without the capability shows no permission', (
    tester,
  ) async {
    plugins.enabled.value = true;
    plugins.installed.value = [
      {
        ...plugin,
        'capabilities': ['overlay'],
      },
    ];
    await page(tester);
    expect(find.text('Required system permissions'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the install review names overlays over other apps', (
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
    for (final (capability, count) in [('overlay.system', 1), ('overlay', 0)]) {
      unawaited(
        showPluginPreview(context, {
          'manifest': {
            'name': 'Clock',
            'author': 'Example',
            'version': '1.0.0',
            'license': 'MIT',
            'capabilities': [capability],
          },
          'readme': 'The README text.',
          'compatible': true,
        }),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('plugin-system-overlay-notice')),
        findsNWidgets(count),
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
  });

  test('settings search finds the grant on the plugin page', () {
    final entry = pluginSettingsSearchEntries([
      plugin,
    ]).singleWhere((e) => e.title == 'Display over other apps');
    expect(entry.subpage, 'clock');
    expect(entry.anchorId, 'plugin:clock:permissions');
  });
}
