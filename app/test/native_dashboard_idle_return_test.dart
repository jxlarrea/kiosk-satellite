import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';

/// A dashboard goes back to the view its `idle_return` names once no one
/// has used it for the time it gives (issue #1821). The clock's second is
/// 4 ms here, so the least time, 10 seconds, is 40 ms.
const _unit = Duration(milliseconds: 4);

/// Long enough for a clock of 10 to run out, and short of one of 60.
Future<void> _idle() => Future<void>.delayed(const Duration(milliseconds: 110));

/// Well short of a clock of 10.
Future<void> _moment() =>
    Future<void>.delayed(const Duration(milliseconds: 12));

Map<String, Object?> _view(String path) => {
  'path': path,
  'title': path.toUpperCase(),
  'sections': [
    {
      'cards': [
        {'type': 'heading', 'heading': path},
      ],
    },
  ],
};

Map<String, Object?> _doc(
  String id, {
  String? back = 'home',
  int seconds = 10,
}) => {
  'schema': 1,
  'id': id,
  'path': id,
  'title': id,
  'views': [_view('home'), _view('lights'), _view('energy')],
  if (back != null) 'idle_return': {'view': back, 'seconds': seconds},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late EventBus bus;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('native-dashboards-idle');
  });
  tearDown(() => dir.delete(recursive: true));

  Future<NativeDashboardManager> start() async {
    final log = Logger();
    bus = EventBus();
    final manager = NativeDashboardManager(
      bus,
      CommandRegistry(log),
      log,
      baseUrl: () => '',
      token: () => '',
      language: () => 'en',
      directory: () async => dir,
      socket: _FakeSocket(log),
      idleReturnUnit: _unit,
    );
    await manager.init();
    addTearDown(manager.dispose);
    return manager;
  }

  test(
    'the start dashboard goes back to its view when no one uses it',
    () async {
      final manager = await start();
      await manager.put(_doc('wall'));
      manager.setHomeLink('ks://dashboard/wall');
      expect(manager.homeViewPath.value, 'home');
      manager.open('wall', view: 'energy');
      expect(manager.homeViewPath.value, 'energy');
      await _moment();
      expect(manager.homeViewPath.value, 'energy');
      await _idle();
      expect(manager.homeViewPath.value, 'home');
    },
  );

  test('a dashboard with no idle_return stays on the view and dashboard it '
      'is on across screensaver start and stop', () async {
    final manager = await start();
    await manager.put(_doc('wall', back: null));
    await manager.put(_doc('media', back: null));
    manager.setHomeLink('ks://dashboard/wall');
    manager.open('wall', view: 'energy');
    bus.publish(const ScreensaverStateChanged(active: true));
    await _idle();
    bus.publish(const ScreensaverStateChanged(active: false));
    await _moment();
    expect(manager.homeViewPath.value, 'energy');

    manager.open('media', view: 'lights');
    bus.publish(const ScreensaverStateChanged(active: true));
    await _idle();
    bus.publish(const ScreensaverStateChanged(active: false));
    await _moment();
    expect(manager.current.value?.path, 'media');
    expect(manager.viewPath.value, 'lights');
  });

  test(
    'each dashboard follows its own setting, the one on screen first',
    () async {
      final manager = await start();
      await manager.put(_doc('wall', back: 'lights'));
      await manager.put(_doc('media', back: null));
      manager.setHomeLink('ks://dashboard/wall');
      manager.open('wall', view: 'energy');
      // A dashboard opened over the start dashboard has no setting of its
      // own: nothing moves while it is up, the start dashboard under it
      // included.
      manager.open('media', view: 'energy');
      await _idle();
      expect(manager.viewPath.value, 'energy');
      expect(manager.homeViewPath.value, 'energy');
      // Closed, the start dashboard is on screen again and goes back to the
      // view it names, which need not be its first.
      manager.close();
      await _idle();
      expect(manager.homeViewPath.value, 'lights');
    },
  );

  test('a dashboard opened over the kiosk goes back and stays open', () async {
    final manager = await start();
    await manager.put(_doc('wall'));
    manager.open('wall', view: 'lights');
    manager.showMoreInfo('light.desk');
    await _idle();
    expect(manager.current.value?.path, 'wall');
    expect(manager.viewPath.value, 'home');
    // What was left open over it closes too.
    expect(manager.moreInfo.value, isNull);
  });

  test('a touch and a change of view start the clock again', () async {
    final manager = await start();
    await manager.put(_doc('wall', seconds: 40));
    manager.open('wall', view: 'lights');
    // 160 ms to go back. Every 50 ms something happens.
    for (var i = 0; i < 4; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (i.isEven) {
        bus.publish(const ActivityDetected(source: 'touch'));
        await Future<void>.delayed(Duration.zero);
      } else {
        manager.open('wall', view: i == 1 ? 'energy' : 'lights');
      }
      expect(manager.viewPath.value, isNot('home'));
    }
    await Future<void>.delayed(const Duration(milliseconds: 320));
    expect(manager.viewPath.value, 'home');
  });

  test('the clock waits for a voice turn, a camera view, a held view and '
      'the editor', () async {
    final manager = await start();
    await manager.put(_doc('wall'));
    Future<void> expectHeld(
      Future<void> Function() hold,
      Future<void> Function() release,
    ) async {
      manager.open('wall', view: 'energy');
      await hold();
      await _idle();
      expect(manager.viewPath.value, 'energy');
      await release();
      await _idle();
      expect(manager.viewPath.value, 'home');
      manager.close();
    }

    Future<void> say(AppEvent event) async {
      bus.publish(event);
      await Future<void>.delayed(Duration.zero);
    }

    await expectHeld(
      () => say(const VoiceInteractionChanged(active: true, reason: 'voice')),
      () => say(const VoiceInteractionChanged(active: false, reason: 'voice')),
    );
    await expectHeld(
      () => say(const CameraViewStateChanged(viewId: 'v', viewName: 'V')),
      () => say(const CameraViewStateChanged(viewId: null, viewName: null)),
    );
    var held = false;
    manager.viewHeld = () => held;
    await expectHeld(
      () async {
        held = true;
        manager.idleReturnMoved();
      },
      () async {
        held = false;
        manager.idleReturnMoved();
      },
    );
    // Music is no turn: the clock runs through it.
    manager.open('wall', view: 'energy');
    await say(const VoiceInteractionChanged(active: true, reason: 'media'));
    await _idle();
    expect(manager.viewPath.value, 'home');
    manager.close();
    // In edit mode the view stays, and the clock starts once it ends.
    manager.edit('wall', view: 'energy');
    await _idle();
    expect(manager.viewPath.value, 'energy');
    manager.discardEditing();
    await _idle();
    expect(manager.viewPath.value, 'home');
  });

  test('the screensaver honors the return timeout whether it stays up or is '
      'dismissed early and Now Playing Last view keeps the view', () async {
    final manager = await start();
    await manager.put(_doc('wall', seconds: 25));
    manager.open('wall', view: 'energy');
    await Future<void>.delayed(const Duration(milliseconds: 25));
    // Screensaver starts before the 100 ms timeout and is dismissed by
    // motion before it runs out: the view stays and the remaining time
    // runs out on schedule.
    bus.publish(const ScreensaverStateChanged(active: true));
    await Future<void>.delayed(const Duration(milliseconds: 25));
    expect(manager.viewPath.value, 'energy');
    bus.publish(const ScreensaverStateChanged(active: false));
    await pumpEventQueue();
    expect(manager.viewPath.value, 'energy');
    await Future<void>.delayed(const Duration(milliseconds: 70));
    expect(manager.viewPath.value, 'home');

    // When the timeout runs out while the screensaver is up, the dashboard
    // returns behind it.
    await manager.put(_doc('wall', seconds: 10));
    manager.open('wall', view: 'energy');
    bus.publish(const ScreensaverStateChanged(active: true));
    await _moment();
    expect(manager.viewPath.value, 'energy');
    await _idle();
    expect(manager.viewPath.value, 'home');
    bus.publish(const ScreensaverStateChanged(active: false));
    await _moment();

    // Now Playing with After dismissing set to Last view: it stays even
    // past the timeout and the clock starts over once Now Playing ends.
    manager.keepsViewUnderNowPlaying = () => true;
    manager.open('wall', view: 'energy');
    bus.publish(const ScreensaverStateChanged(active: true, nowPlaying: true));
    await _idle();
    expect(manager.viewPath.value, 'energy');
    bus.publish(const ScreensaverStateChanged(active: false, nowPlaying: true));
    await _moment();
    expect(manager.viewPath.value, 'energy');
    await _idle();
    expect(manager.viewPath.value, 'home');

    // Music ending mid-session (screensaver ends as a regular one) goes
    // back once the timeout has expired.
    manager.open('wall', view: 'energy');
    bus.publish(const ScreensaverStateChanged(active: true, nowPlaying: true));
    await _idle();
    expect(manager.viewPath.value, 'energy');
    bus.publish(const ScreensaverStateChanged(active: false));
    await _moment();
    expect(manager.viewPath.value, 'home');
  });

  test('a dashboard saved without the view it went back to stops going '
      'back', () async {
    final manager = await start();
    await manager.put(_doc('wall', back: 'energy'));
    expect(manager.byPath('wall')!.idleReturn?.view, 'energy');
    // Its views replaced, as from a file, with the setting left behind.
    final replaced = {
      ..._doc('wall', back: 'energy'),
      'views': [_view('home'), _view('lights')],
    };
    final saved = await manager.put(replaced);
    expect(saved.toJson(), isNot(contains('idle_return')));
    expect(saved.idleReturn, isNull);
    // On screen, nothing moves it.
    manager.open('wall', view: 'lights');
    await _idle();
    expect(manager.viewPath.value, 'lights');
    // A view with no path of its own is known by its place.
    final unnamed = {
      ..._doc('wall', back: '1'),
      'views': [_view('home'), _view('lights')..remove('path')],
    };
    expect((await manager.put(unnamed)).idleReturn?.view, '1');
  });

  test('a setting saved while the dashboard is on screen takes over', () async {
    final manager = await start();
    await manager.put(_doc('wall', back: null));
    manager.open('wall', view: 'energy');
    await _idle();
    expect(manager.viewPath.value, 'energy');
    await manager.put(_doc('wall', back: 'lights'));
    await _idle();
    expect(manager.viewPath.value, 'lights');
  });

  test('default view idle_return returns each kiosk to the view it opened on', () async {
    final manager = await start();
    final shared = {
      ..._doc('wall', back: null),
      'idle_return': {'seconds': 5},
    };
    await manager.put(shared);

    // Compass slot configured on the energy view returns to energy after
    // navigating elsewhere on the same shared dashboard.
    manager.compassPath.value = 'wall';
    manager.compassViewPath.value = 'energy';
    manager.open('wall', view: 'energy');
    expect(manager.viewPath.value, 'energy');
    manager.open('wall', view: 'lights');
    expect(manager.viewPath.value, 'lights');
    await _idle();
    expect(manager.viewPath.value, 'energy');

    // Another kiosk with Compass configured on lights returns to lights.
    manager.compassViewPath.value = 'lights';
    manager.open('wall', view: 'home');
    await _idle();
    expect(manager.viewPath.value, 'lights');
  });
}

class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}
}
