import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/launcher/app_launcher_manager.dart';
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/managers/users/user_manager.dart';
import 'package:kiosk_satellite/managers/wake_word/background_listening.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The app launcher (issue #114): whitelist decoding, the overlay's
/// show/hide commands and their choreography, and the ways the overlay
/// closes on its own (an app opening over it, the screensaver starting).
/// The auto-return timer rides real lifecycle pauses and is exercised on
/// hardware; here the stubbed commands prove what the paths call.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late EventBus bus;
  late SettingsManager settings;
  late UserManager users;
  late AppLauncherManager launcher;
  late List<String> executed;

  const twoApps =
      '[{"package":"com.a","label":"Alpha"},{"package":"com.b","label":"Beta"}]';

  Future<void> build(Map<String, Object> initial) async {
    SharedPreferences.setMockInitialValues(initial);
    bus = EventBus();
    final log = Logger();
    final commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    users = UserManager(bus, commands, log, settings);
    await users.init();
    executed = [];
    for (final name in ['screenOn', 'bringToFront', 'stopScreensaver']) {
      commands.register(
        Command(
          name: name,
          description: 'stub',
          handler: (_) async {
            executed.add(name);
            return const CommandResult.ok();
          },
        ),
      );
    }
    launcher = AppLauncherManager(bus, commands, log, settings)
      ..resolveRoleAccess = () {
        if (!users.rolePermissionsEnforced) {
          return (restricted: false, appsAllowed: true, allowedPackages: null);
        }
        final perms = users.activeRole.permissions;
        if (perms.admin) {
          return (restricted: false, appsAllowed: true, allowedPackages: null);
        }
        return (
          restricted: true,
          appsAllowed: perms.apps,
          allowedPackages: perms.allowedApps?.toSet(),
        );
      };
    await launcher.init();
  }

  group('decodeLauncherApps', () {
    test('decodes packages and labels', () {
      final apps = decodeLauncherApps(twoApps);
      expect(apps, hasLength(2));
      expect(apps.first.package, 'com.a');
      expect(apps.first.label, 'Alpha');
    });

    test('falls back to the package when the label is missing', () {
      final apps = decodeLauncherApps('[{"package":"com.a"}]');
      expect(apps.single.label, 'com.a');
    });

    test('drops entries without a package', () {
      final apps = decodeLauncherApps('[{"label":"x"}, {"package":"com.a"}]');
      expect(apps.single.package, 'com.a');
    });

    test('tolerates garbage', () {
      expect(decodeLauncherApps('not json'), isEmpty);
      expect(decodeLauncherApps('{"package":"com.a"}'), isEmpty);
      expect(decodeLauncherApps(''), isEmpty);
    });
  });

  group('showAppLauncher', () {
    test('refuses while the launcher is disabled, whitelist or not', () async {
      await build({'ks.launcher.apps': twoApps});
      final result = await launcher.commands.execute(
        'showAppLauncher',
        const {},
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('disabled'));
      expect(launcher.visible.value, isFalse);
      expect(executed, isEmpty);
    });

    test('refuses with an empty whitelist', () async {
      await build({'ks.launcher.enabled': true});
      final result = await launcher.commands.execute(
        'showAppLauncher',
        const {},
      );
      expect(result.ok, isFalse);
      expect(launcher.visible.value, isFalse);
      expect(executed, isEmpty);
    });

    test('wakes, fronts, stops the screensaver, then shows', () async {
      await build({'ks.launcher.enabled': true, 'ks.launcher.apps': twoApps});
      final result = await launcher.commands.execute(
        'showAppLauncher',
        const {},
      );
      expect(result.ok, isTrue);
      expect(launcher.visible.value, isTrue);
      expect(executed, ['screenOn', 'bringToFront', 'stopScreensaver']);
    });

    test('hideAppLauncher closes it', () async {
      await build({'ks.launcher.enabled': true, 'ks.launcher.apps': twoApps});
      await launcher.commands.execute('showAppLauncher', const {});
      await launcher.commands.execute('hideAppLauncher', const {});
      expect(launcher.visible.value, isFalse);
    });

    test('turning the launcher off closes an open overlay', () async {
      await build({'ks.launcher.enabled': true, 'ks.launcher.apps': twoApps});
      await launcher.commands.execute('showAppLauncher', const {});
      await settings.setFromJson('launcher.enabled', false);
      await pumpEventQueue();
      expect(launcher.visible.value, isFalse);
    });
  });

  group('the overlay closes on its own', () {
    test('when another app opens over it', () async {
      await build({'ks.launcher.enabled': true, 'ks.launcher.apps': twoApps});
      await launcher.commands.execute('showAppLauncher', const {});
      bus.publish(const AppLaunched(package: 'com.a'));
      await pumpEventQueue();
      expect(launcher.visible.value, isFalse);
    });

    test('when the screensaver starts', () async {
      await build({'ks.launcher.enabled': true, 'ks.launcher.apps': twoApps});
      await launcher.commands.execute('showAppLauncher', const {});
      bus.publish(const ScreensaverStateChanged(active: true));
      await pumpEventQueue();
      expect(launcher.visible.value, isFalse);
    });
  });

  group('the locked kiosk\'s apps (issue #1067)', () {
    test('default Admin user keeps all launcher apps available while Kiosk Mode is on', () async {
      await build({
        'ks.launcher.enabled': true,
        'ks.launcher.apps': twoApps,
        'ks.kiosk.enabled': true,
      });
      expect(users.activeUser.value.id, 'u_admin');
      expect(launcher.kioskApps.map((a) => a.package), ['com.a', 'com.b']);
    });

    test('a new install defaults Guest role to apps disabled until enabled', () async {
      await build({'ks.kiosk.enabled': false});
      await settings.setFromJson('launcher.apps', twoApps);
      await settings.setFromJson('kiosk.enabled', true);
      users.switchActiveUser('guest');
      expect(launcher.kioskApps, isEmpty);
    });

    test('keep the launcher\'s order and drop packages it lacks', () async {
      await build({
        'ks.launcher.apps': twoApps,
        'ks.kiosk.allowed_apps': '["com.gone","com.b","com.a"]',
      });
      await settings.setFromJson('kiosk.enabled', true);
      users.switchActiveUser('guest');
      expect(launcher.kioskApps.map((a) => a.package), ['com.a', 'com.b']);
    });

    test(
      'show while kiosk mode is on under Guest, unless the full menu opened it',
      () async {
        await build({
          'ks.launcher.enabled': true,
          'ks.launcher.apps': twoApps,
          'ks.kiosk.allowed_apps': '["com.b"]',
        });
        expect(launcher.shown, hasLength(2));
        await settings.setFromJson('kiosk.enabled', true);
        users.switchActiveUser('guest');
        launcher.open();
        expect(launcher.shown.map((a) => a.package), ['com.b']);
        launcher.open(unlocked: true);
        expect(launcher.shown, hasLength(2));
        await launcher.commands.execute('showAppLauncher', const {});
        expect(launcher.shown.map((a) => a.package), ['com.b']);
      },
    );

    test('showAppLauncher refuses a locked Guest kiosk with none allowed', () async {
      await build({
        'ks.launcher.enabled': true,
        'ks.launcher.apps': twoApps,
        'ks.kiosk.allowed_apps': '[]',
        'ks.kiosk.enabled': true,
      });
      users.switchActiveUser('guest');
      final result = await launcher.commands.execute(
        'showAppLauncher',
        const {},
      );
      expect(result.ok, isFalse);
      expect(result.error, contains('kiosk mode'));
      expect(launcher.visible.value, isFalse);
      expect(executed, isEmpty);
    });

    test('decodeKioskAllowedApps tolerates garbage', () {
      expect(decodeKioskAllowedApps('["com.a", 3, ""]'), {'com.a'});
      expect(decodeKioskAllowedApps('not json'), isEmpty);
      expect(decodeKioskAllowedApps('{"a":1}'), isEmpty);
    });
  });

  group('apps a plugin may open (issue #1122)', () {
    final launched = <String>[];

    Future<CommandResult> run(String name, [Map<String, Object?>? p]) =>
        launcher.commands.execute(name, p ?? const {});

    Future<List<Object?>> listed() async => [
      for (final app in (await run('pluginLauncherApps')).data as List)
        (app as Map)['package'],
    ];

    Future<void> plugin(Map<String, Object> initial) async {
      await build({
        'ks.launcher.enabled': true,
        'ks.launcher.apps': twoApps,
        'ks.kiosk.allowed_apps': '["com.b"]',
        ...initial,
      });
      launched.clear();
      launcher.commands.register(
        Command(
          name: 'launchApp',
          description: 'stub',
          handler: (p) async {
            launched.add('${p['package']}');
            return const CommandResult.ok();
          },
        ),
      );
    }

    test('are the launcher\'s apps', () async {
      await plugin({});
      expect(await listed(), ['com.a', 'com.b']);
      expect((await run('pluginLaunchApp', {'package': 'com.a'})).ok, isTrue);
      expect(launched, ['com.a']);
    });

    test('never include an app the launcher lacks', () async {
      await plugin({});
      final result = await run('pluginLaunchApp', {'package': 'com.other'});
      expect(result.ok, isFalse);
      expect(launched, isEmpty);
    });

    test('are the kiosk\'s apps while kiosk mode is on under Guest', () async {
      await plugin({'ks.kiosk.enabled': true});
      users.switchActiveUser('guest');
      expect(await listed(), ['com.b']);
      expect((await run('pluginLaunchApp', {'package': 'com.a'})).ok, isFalse);
      expect((await run('pluginLaunchApp', {'package': 'com.b'})).ok, isTrue);
      expect(launched, ['com.b']);
    });

    test('are none while kiosk mode under Guest does not allow apps', () async {
      await plugin({'ks.kiosk.enabled': true, 'ks.kiosk.allow_apps': false});
      users.switchActiveUser('guest');
      expect(await listed(), isEmpty);
      expect((await run('pluginLaunchApp', {'package': 'com.b'})).ok, isFalse);
    });

    test('are none while the launcher is off or Lockdown Mode holds', () async {
      await plugin({'ks.launcher.enabled': false});
      expect(await listed(), isEmpty);
      await settings.setFromJson('launcher.enabled', true);
      await settings.setFromJson('lockdown.enabled', true);
      expect(await listed(), isEmpty);
      expect((await run('pluginLaunchApp', {'package': 'com.a'})).ok, isFalse);
      expect(launched, isEmpty);
    });
  });

  test('the whitelist reads live from settings', () async {
    await build({});
    expect(launcher.apps, isEmpty);
    await settings.setFromJson('launcher.apps', twoApps);
    expect(launcher.apps, hasLength(2));
  });

  group('auto-return (issue #317)', () {
    const channel = MethodChannel('kiosk_satellite/background');
    // Nothing plays: the clock runs on touches alone.
    const sessions = MethodChannel('kiosk_satellite/media_sessions');
    late List<Map<String, Object?>> watchCalls;

    setUp(() {
      watchCalls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(sessions, (call) async => false);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'watchTouches') {
              watchCalls.add((call.arguments as Map).cast<String, Object?>());
              return true;
            }
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        ..setMockMethodCallHandler(channel, null)
        ..setMockMethodCallHandler(sessions, null);
    });

    Future<void> armed() async {
      await build({
        'ks.launcher.enabled': true,
        'ks.launcher.apps': twoApps,
        'ks.launcher.auto_return': true,
        'ks.launcher.auto_return_seconds': 30,
      });
      // The other app is up: the binding says so, as the clock rechecks
      // it before pulling the kiosk forward. (A binding that has reported
      // nothing yet counts as on screen, see Lifecycle.)
      final binding = TestWidgetsFlutterBinding.instance;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      addTearDown(
        () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
    }

    test('returns after the idle time, watching touches meanwhile', () async {
      await armed();
      fakeAsync((async) {
        bus.publish(const AppLaunched(package: 'com.a'));
        async.flushMicrotasks();
        launcher.didChangeAppLifecycleState(AppLifecycleState.paused);
        async.flushMicrotasks();
        expect(watchCalls, [
          {'on': true},
        ]);
        expect(launcher.watchingTouches, isTrue);
        async.elapse(const Duration(seconds: 29));
        expect(executed, isEmpty);
        async.elapse(const Duration(seconds: 2));
        async.flushMicrotasks();
        expect(executed, ['bringToFront']);
        // The watch comes down with the clock.
        expect(watchCalls.last, {'on': false});
        expect(launcher.watchingTouches, isFalse);
      });
    });

    test('a touch in the other app starts the clock over', () async {
      await armed();
      fakeAsync((async) {
        bus.publish(const AppLaunched(package: 'com.a'));
        async.flushMicrotasks();
        launcher.didChangeAppLifecycleState(AppLifecycleState.paused);
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 25));
        launcher.touchSeen();
        async.elapse(const Duration(seconds: 25));
        // 50s in, but only 25s since the last touch: still away.
        expect(executed, isEmpty);
        launcher.touchSeen();
        async.elapse(const Duration(seconds: 29));
        expect(executed, isEmpty);
        async.elapse(const Duration(seconds: 2));
        async.flushMicrotasks();
        expect(executed, ['bringToFront']);
      });
    });

    test('a return without the input focus disarms too', () async {
      await armed();
      fakeAsync((async) {
        bus.publish(const AppLaunched(package: 'com.a'));
        async.flushMicrotasks();
        launcher.didChangeAppLifecycleState(AppLifecycleState.paused);
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 10));
        // Android reports an Activity resumed under a focus-holding window
        // as inactive, never resumed (issue #560): back all the same.
        launcher.didChangeAppLifecycleState(AppLifecycleState.inactive);
        async.flushMicrotasks();
        expect(watchCalls.last, {'on': false});
        expect(launcher.watchingTouches, isFalse);
        async.elapse(const Duration(seconds: 60));
        expect(executed, isEmpty);
      });
    });

    test('coming back on its own disarms the clock and the watch', () async {
      await armed();
      fakeAsync((async) {
        bus.publish(const AppLaunched(package: 'com.a'));
        async.flushMicrotasks();
        launcher.didChangeAppLifecycleState(AppLifecycleState.paused);
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 10));
        launcher.didChangeAppLifecycleState(AppLifecycleState.resumed);
        async.flushMicrotasks();
        expect(watchCalls.last, {'on': false});
        async.elapse(const Duration(seconds: 60));
        expect(executed, isEmpty);
        // A touch report after disarm is noise, not a re-arm.
        launcher.touchSeen();
        async.elapse(const Duration(seconds: 60));
        expect(executed, isEmpty);
      });
    });

    test('a pause with no launch behind it arms nothing', () async {
      await armed();
      fakeAsync((async) {
        launcher.didChangeAppLifecycleState(AppLifecycleState.paused);
        async.flushMicrotasks();
        expect(watchCalls, isEmpty);
        async.elapse(const Duration(seconds: 60));
        expect(executed, isEmpty);
      });
    });

    test('runs the plain clock when the watch cannot go up', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => false);
      await armed();
      fakeAsync((async) {
        bus.publish(const AppLaunched(package: 'com.a'));
        async.flushMicrotasks();
        launcher.didChangeAppLifecycleState(AppLifecycleState.paused);
        async.flushMicrotasks();
        expect(launcher.watchingTouches, isFalse);
        async.elapse(const Duration(seconds: 31));
        async.flushMicrotasks();
        expect(executed, ['bringToFront']);
      });
    });
  });

  group('the return button (issue #2076)', () {
    const channel = MethodChannel('kiosk_satellite/background');
    const admin = MethodChannel('kiosk_satellite/admin');
    late List<Object?> buttonCalls;
    late List<Object?> watchCalls;
    var granted = true;

    setUp(() {
      buttonCalls = [];
      watchCalls = [];
      granted = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        ..setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'returnButton':
              final show = (call.arguments as Map)['show'];
              buttonCalls.add(show);
              return show == true && granted;
            case 'watchTouches':
              watchCalls.add((call.arguments as Map)['on']);
              return true;
          }
          return null;
        })
        ..setMockMethodCallHandler(admin, (call) async => true);
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        ..setMockMethodCallHandler(channel, null)
        ..setMockMethodCallHandler(admin, null);
    });

    Future<void> start({
      bool launcherOn = true,
      bool button = true,
      bool autoReturn = false,
    }) async {
      await build({
        'ks.launcher.enabled': launcherOn,
        'ks.launcher.apps': twoApps,
        'ks.launcher.return_button': button,
        'ks.launcher.auto_return': autoReturn,
        'ks.launcher.auto_return_media': false,
      });
      addTearDown(launcher.dispose);
    }

    Future<void> away() async {
      launcher.didChangeAppLifecycleState(AppLifecycleState.paused);
      await pumpEventQueue();
    }

    Future<void> back() async {
      launcher.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpEventQueue();
    }

    Future<void> openApp() async {
      bus.publish(const AppLaunched(package: 'com.a'));
      await pumpEventQueue();
      await away();
    }

    test('is off by default', () async {
      await build({'ks.launcher.enabled': true, 'ks.launcher.apps': twoApps});
      await openApp();
      expect(buttonCalls, isEmpty);
    });

    test('shows over a launched app without Return automatically', () async {
      await start();
      await openApp();
      expect(buttonCalls, [true]);
      expect(launcher.returnButtonUp, isTrue);
      expect(watchCalls, isEmpty);
    });

    test('shows along with Return automatically', () async {
      await start(autoReturn: true);
      await openApp();
      expect(buttonCalls, [true]);
      expect(watchCalls, [true]);
    });

    test('a tap brings the kiosk forward, which hides it', () async {
      await start();
      await openApp();
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channel.name,
            channel.codec.encodeMethodCall(const MethodCall('returnTapped')),
            null,
          );
      await pumpEventQueue();
      expect(executed, ['bringToFront']);
      await back();
      expect(buttonCalls, [true, false]);
      expect(launcher.returnButtonUp, isFalse);
    });

    test('stays away when no app was launched', () async {
      await start();
      await away();
      expect(buttonCalls, isEmpty);
    });

    test('stays away while the App Launcher is off', () async {
      await start(launcherOn: false);
      await openApp();
      expect(buttonCalls, isEmpty);
    });

    test('goes when its switch or the App Launcher goes off', () async {
      for (final key in ['launcher.return_button', 'launcher.enabled']) {
        buttonCalls.clear();
        await start();
        await openApp();
        await settings.setFromJson(key, false);
        await pumpEventQueue();
        expect(buttonCalls, [true, false], reason: key);
      }
    });

    test('is not up without the grant', () async {
      granted = false;
      await start();
      await openApp();
      expect(launcher.returnButtonUp, isFalse);
    });

    test('comes back when a voice interaction ends behind the app', () async {
      await start(autoReturn: true);
      await openApp();
      await back();
      expect(await BackgroundListening.returnToBackground(), isTrue);
      await away();
      expect(buttonCalls, [true, false, true]);
      expect(watchCalls, [true, false, true]);
    });

    test('is not put over an app the kiosk did not open', () async {
      await start();
      await openApp();
      await back();
      // Home, then an app of the person's own choosing.
      await away();
      await back();
      await BackgroundListening.returnToBackground();
      await away();
      expect(buttonCalls, [true, false]);
    });
  });

  group('auto-return waits for media and calls (issues #1055, #1155)', () {
    const background = MethodChannel('kiosk_satellite/background');
    const sessions = MethodChannel('kiosk_satellite/media_sessions');
    late bool playing;
    late bool calling;
    late int asked;

    setUp(() {
      playing = false;
      calling = false;
      asked = 0;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(background, (call) async {
        if (call.method == 'inCall') return calling;
        return call.method == 'watchTouches' ? true : null;
      });
      messenger.setMockMethodCallHandler(sessions, (call) async {
        if (call.method == 'hasAccess') return true;
        if (call.method == 'anyPlaying') {
          asked++;
          return playing;
        }
        return null;
      });
    });

    tearDown(() {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(background, null);
      messenger.setMockMethodCallHandler(sessions, null);
    });

    Future<void> armed({bool wait = true}) async {
      await build({
        'ks.launcher.enabled': true,
        'ks.launcher.apps': twoApps,
        'ks.launcher.auto_return': true,
        'ks.launcher.auto_return_seconds': 30,
        'ks.launcher.auto_return_media': wait,
      });
      final binding = TestWidgetsFlutterBinding.instance;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      addTearDown(
        () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
    }

    void launch(FakeAsync async) {
      bus.publish(const AppLaunched(package: 'com.a'));
      async.flushMicrotasks();
      launcher.didChangeAppLifecycleState(AppLifecycleState.paused);
      async.flushMicrotasks();
    }

    test('holds the return while media plays', () async {
      await armed();
      fakeAsync((async) {
        playing = true;
        launch(async);
        async.elapse(const Duration(seconds: 31));
        async.flushMicrotasks();
        expect(executed, isEmpty);
        async.elapse(const Duration(minutes: 10));
        async.flushMicrotasks();
        expect(executed, isEmpty);
        expect(launcher.watchingTouches, isTrue);
      });
    });

    test('runs the full idle time again once media stops', () async {
      await armed();
      fakeAsync((async) {
        playing = true;
        launch(async);
        async.elapse(const Duration(seconds: 120));
        async.flushMicrotasks();
        playing = false;
        // The next look sees it stopped and starts the clock over.
        async.elapse(const Duration(seconds: 5));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 28));
        async.flushMicrotasks();
        expect(executed, isEmpty);
        async.elapse(const Duration(seconds: 3));
        async.flushMicrotasks();
        expect(executed, ['bringToFront']);
      });
    });

    test('returns on time when nothing plays', () async {
      await armed();
      fakeAsync((async) {
        launch(async);
        async.elapse(const Duration(seconds: 31));
        async.flushMicrotasks();
        expect(executed, ['bringToFront']);
        expect(asked, 1);
      });
    });

    test('ignores media with the switch off', () async {
      await armed(wait: false);
      fakeAsync((async) {
        playing = true;
        launch(async);
        async.elapse(const Duration(seconds: 31));
        async.flushMicrotasks();
        expect(executed, ['bringToFront']);
        expect(asked, 0);
      });
    });

    test('holds the return during a call (issue #1155)', () async {
      await armed();
      fakeAsync((async) {
        calling = true;
        launch(async);
        async.elapse(const Duration(minutes: 10));
        async.flushMicrotasks();
        expect(executed, isEmpty);
        // A call needs no media session to hold.
        expect(asked, 0);
        calling = false;
        async.elapse(const Duration(seconds: 5));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 28));
        async.flushMicrotasks();
        expect(executed, isEmpty);
        async.elapse(const Duration(seconds: 3));
        async.flushMicrotasks();
        expect(executed, ['bringToFront']);
      });
    });

    test('ignores a call with the switch off', () async {
      await armed(wait: false);
      fakeAsync((async) {
        calling = true;
        launch(async);
        async.elapse(const Duration(seconds: 31));
        async.flushMicrotasks();
        expect(executed, ['bringToFront']);
      });
    });

    test('coming back while held disarms the hold', () async {
      await armed();
      fakeAsync((async) {
        playing = true;
        launch(async);
        async.elapse(const Duration(seconds: 60));
        async.flushMicrotasks();
        launcher.didChangeAppLifecycleState(AppLifecycleState.resumed);
        async.flushMicrotasks();
        final before = asked;
        playing = false;
        async.elapse(const Duration(minutes: 5));
        async.flushMicrotasks();
        expect(executed, isEmpty);
        expect(asked, before);
        expect(launcher.watchingTouches, isFalse);
      });
    });
  });

  group('foregroundApp', () {
    final binding = TestWidgetsFlutterBinding.instance;
    const channel = MethodChannel('kiosk_satellite/background');

    void mockNative(Map<Object?, Object?>? answer) {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'foregroundApp' ? answer : null,
      );
      addTearDown(
        () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
    }

    test('relays the native answer when usage access names one', () async {
      await build({});
      mockNative(const {'package': 'com.wall', 'label': 'WallPanel'});
      final result = await launcher.commands.execute('foregroundApp', const {});
      expect(result.ok, isTrue);
      expect((result.data as Map)['package'], 'com.wall');
      expect((result.data as Map)['label'], 'WallPanel');
    });

    test(
      'vouches for this app while resumed when native knows nothing',
      () async {
        await build({});
        mockNative(null);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        final result = await launcher.commands.execute(
          'foregroundApp',
          const {},
        );
        expect((result.data as Map)['package'], 'me.jxl.kiosk_satellite');
        expect((result.data as Map)['label'], 'Kiosk Satellite');
      },
    );

    test(
      'answers an honest null while another app is up without the grant',
      () async {
        await build({});
        mockNative(null);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        // Leave the binding as other tests expect it.
        addTearDown(
          () =>
              binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
        );
        final result = await launcher.commands.execute(
          'foregroundApp',
          const {},
        );
        expect(result.ok, isTrue);
        expect((result.data as Map)['package'], isNull);
      },
    );
  });
}
