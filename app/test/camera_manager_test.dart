import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/camera/camera_manager.dart';
import 'package:kiosk_satellite/managers/camera/models.dart';
import 'package:kiosk_satellite/managers/home_assistant/home_assistant_manager.dart';
import 'package:kiosk_satellite/managers/screensaver/screensaver_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('camera configuration round trips credentials and ordered views', () {
    const config = CameraConfiguration(
      servers: [
        CameraServer(
          id: 'server',
          name: 'Local',
          baseUrl: 'https://go2rtc.example',
          username: 'user',
          password: 'secret',
        ),
      ],
      cameras: [
        CameraSource(
          id: 'camera',
          name: 'Front door',
          kind: 'go2rtc',
          serverId: 'server',
          streamName: 'front_sub',
          fullscreenStreamName: 'front_main',
        ),
      ],
      views: [
        CameraViewConfig(
          id: 'view',
          name: 'Outside',
          cameraIds: ['camera'],
          showCameraNames: false,
          grid: 6,
        ),
      ],
    );

    final decoded = CameraConfiguration.decode(config.encode());
    expect(decoded.servers.single.password, 'secret');
    expect(decoded.cameras.single.fullscreenStreamName, 'front_main');
    expect(decoded.views.single.cameraIds, ['camera']);
    expect(decoded.views.single.showCameraNames, isFalse);
    expect(decoded.views.single.grid, 6);
    expect(decoded.views.single.effectiveGrid, 6);
    expect(
      decoded.toJson(includePasswords: false)['servers'],
      contains(containsPair('passwordSet', true)),
    );
  });

  test(
    'ha camera sources round trip and validate their entity (#124)',
    () async {
      const source = CameraSource(
        id: 'x',
        name: 'Front door',
        kind: 'ha',
        entityId: 'camera.front_door',
        imported: true,
      );
      final decoded = CameraSource.fromJson(
        jsonDecode(jsonEncode(source.toJson())) as Map,
      );
      expect(decoded.kind, 'ha');
      expect(decoded.entityId, 'camera.front_door');
      expect(decoded.imported, isTrue);

      SharedPreferences.setMockInitialValues({});
      final bus = EventBus();
      final logger = Logger();
      final commands = CommandRegistry(logger);
      final settings = SettingsManager(bus, commands, logger);
      await settings.init();
      final cameras = CameraManager(
        bus,
        commands,
        logger,
        settings,
        HomeAssistantManager(bus, commands, logger, settings),
      );
      await cameras.init();

      // No entity, or one that is not a camera: refused with a clear error.
      final missing = await commands.execute('cameraPutSource', {
        'name': 'Doorbell',
        'kind': 'ha',
      });
      expect(missing.ok, isFalse);
      final wrong = await commands.execute('cameraPutSource', {
        'name': 'Doorbell',
        'kind': 'ha',
        'entityId': 'light.porch',
      });
      expect(wrong.ok, isFalse);

      final put = await commands.execute('cameraPutSource', {
        'name': 'Doorbell',
        'kind': 'ha',
        'entityId': 'camera.doorbell',
      });
      expect(put.ok, isTrue);
      expect((put.data as Map)['entityId'], 'camera.doorbell');
      expect(cameras.config.cameras.single.kind, 'ha');
    },
  );

  test('a view is found by id, by name or as the default (#1058)', () {
    final config = const CameraConfiguration(
      views: [
        CameraViewConfig(id: 'a1b2', name: 'RUE', cameraIds: ['c']),
        CameraViewConfig(id: 'f00d', name: 'Front Door', cameraIds: ['c']),
        CameraViewConfig(id: 'beef', name: 'front-door', cameraIds: ['c']),
        CameraViewConfig(id: 'cafe', name: 'Back_Yard', cameraIds: ['c']),
      ],
    ).withDefaultView();
    expect(config.findView('')?.id, CameraViewConfig.defaultId);
    expect(config.findView('default')?.id, CameraViewConfig.defaultId);
    expect(config.findView('a1b2')?.id, 'a1b2');
    expect(config.findView('RUE')?.id, 'a1b2');
    expect(config.findView('rue')?.id, 'a1b2');
    // An exact name beats a looser match on another view.
    expect(config.findView('Front Door')?.id, 'f00d');
    expect(config.findView('front-door')?.id, 'beef');
    expect(config.findView('back yard')?.id, 'cafe');
    expect(config.findView('back-yard')?.id, 'cafe');
    expect(config.findView('garage'), isNull);
  });

  test('auto-dismiss stops keep every earlier value and reach an hour', () {
    final stops = defs.cameraAutoDismissStops;
    // Every value the old 30 s slider could save is still a stop.
    for (var seconds = 0; seconds <= 300; seconds += 30) {
      expect(stops, contains(seconds));
    }
    expect(stops.first, defs.cameraAutoDismissSeconds.min);
    expect(stops.last, defs.cameraAutoDismissSeconds.max);
    expect(stops, orderedEquals([...stops]..sort()));
    expect(stops.length, 22);
  });

  test('a view holds up to 12 cameras and no more', () async {
    SharedPreferences.setMockInitialValues({});
    final bus = EventBus();
    final logger = Logger();
    final commands = CommandRegistry(logger);
    final settings = SettingsManager(bus, commands, logger);
    await settings.init();
    final cameras = CameraManager(
      bus,
      commands,
      logger,
      settings,
      HomeAssistantManager(bus, commands, logger, settings),
    );
    await cameras.init();

    final ids = <String>[];
    for (var index = 0; index < 13; index++) {
      final source = await commands.execute('cameraPutSource', {
        'name': 'Camera $index',
        'kind': 'whep',
        'whepUrl': 'https://cams.example/whep/$index',
      });
      expect(source.ok, isTrue);
      ids.add('${(source.data as Map)['id']}');
    }

    final full = await commands.execute('cameraPutView', {
      'name': 'Wall',
      'cameraIds': ids.sublist(0, 12),
    });
    expect(full.ok, isTrue);

    final overflow = await commands.execute('cameraPutView', {
      'name': 'Too many',
      'cameraIds': ids,
    });
    expect(overflow.ok, isFalse);
    expect(overflow.error, contains('1 to 12'));

    // A grid may leave slots empty but never squeeze the cameras.
    final roomy = await commands.execute('cameraPutView', {
      'name': 'Roomy',
      'cameraIds': ids.sublist(0, 3),
      'grid': 8,
    });
    expect(roomy.ok, isTrue);
    expect((roomy.data as Map)['grid'], 8);

    final tight = await commands.execute('cameraPutView', {
      'name': 'Tight',
      'cameraIds': ids.sublist(0, 5),
      'grid': 4,
    });
    expect(tight.ok, isFalse);

    final oversized = await commands.execute('cameraPutView', {
      'name': 'Oversized',
      'cameraIds': ids.sublist(0, 3),
      'grid': 13,
    });
    expect(oversized.ok, isFalse);
  });

  test(
    'commands create a view, mask passwords, and validate membership',
    () async {
      SharedPreferences.setMockInitialValues({});
      final bus = EventBus();
      final logger = Logger();
      final commands = CommandRegistry(logger);
      final settings = SettingsManager(bus, commands, logger);
      await settings.init();
      final cameras = CameraManager(
        bus,
        commands,
        logger,
        settings,
        HomeAssistantManager(bus, commands, logger, settings),
      );
      await cameras.init();

      final server = await commands.execute('cameraPutServer', {
        'name': 'Local',
        'baseUrl': 'https://go2rtc.example/',
        'username': 'user',
        'password': 'secret',
      });
      expect(server.ok, isTrue);
      final serverId = (server.data as Map)['id'];

      final source = await commands.execute('cameraPutSource', {
        'name': 'Front door',
        'kind': 'go2rtc',
        'serverId': serverId,
        'streamName': 'front',
      });
      expect(source.ok, isTrue);
      final cameraId = (source.data as Map)['id'];

      final view = await commands.execute('cameraPutView', {
        'name': 'Outside',
        'cameraIds': [cameraId],
        'showCameraNames': false,
      });
      expect(view.ok, isTrue);
      final viewId = (view.data as Map)['id'];

      final duplicate = await commands.execute('cameraPutView', {
        'name': 'outside',
        'cameraIds': [cameraId],
      });
      expect(duplicate.ok, isFalse);

      final shown = await commands.execute('showCameraView', {
        'viewId': viewId,
      });
      expect(shown.ok, isTrue);
      expect(cameras.activeViewId.value, viewId);
      expect(cameras.activeView?.showCameraNames, isFalse);

      // toggle (the gesture path): showing the already-active view closes
      // it, showing it again reopens it, and a plain show never closes.
      final toggled = await commands.execute('showCameraView', {
        'viewId': viewId,
        'toggle': true,
      });
      expect(toggled.ok, isTrue);
      expect(cameras.activeViewId.value, isNull);
      await commands.execute('showCameraView', {
        'viewId': viewId,
        'toggle': true,
      });
      expect(cameras.activeViewId.value, viewId);
      await commands.execute('showCameraView', {'viewId': viewId});
      expect(cameras.activeViewId.value, viewId);

      // Auto-dismiss: an open view closes on its own after the configured
      // time; 0 (the default) leaves it up. 1 s here to keep the test quick.
      await settings.set(defs.cameraAutoDismissSeconds, 1);
      await commands.execute('showCameraView', {'viewId': viewId});
      expect(cameras.activeViewId.value, viewId);
      await Future<void>.delayed(const Duration(milliseconds: 1400));
      expect(
        cameras.activeViewId.value,
        isNull,
        reason: 'the view should have auto-dismissed',
      );
      await settings.set(defs.cameraAutoDismissSeconds, 0);
      await commands.execute('showCameraView', {'viewId': viewId});
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(
        cameras.activeViewId.value,
        viewId,
        reason: 'off means a view stays up',
      );
      expect(cameras.focusCamera('$cameraId').ok, isTrue);
      expect(cameras.focusCamera('unknown').ok, isFalse);

      final public = await commands.execute('cameraGetConfig', const {});
      final publicServer =
          ((public.data as Map)['servers'] as List).single as Map;
      expect(publicServer['password'], isNull);
      expect(publicServer['passwordSet'], isTrue);

      bus.publish(const VoiceInteractionChanged(active: true));
      await Future<void>.delayed(Duration.zero);
      expect(cameras.activeViewId.value, isNull);

      bus.publish(const VoiceInteractionChanged(active: false));
      await pumpEventQueue();
      expect(cameras.activeViewId.value, viewId);
      expect(cameras.focusedCameraId.value, cameraId);

      bus.publish(
        const VoiceInteractionChanged(
          active: true,
          reason: 'voice',
          source: InteractionSource.command,
        ),
      );
      bus.publish(
        const VoiceInteractionChanged(
          active: true,
          reason: 'voice',
          source: InteractionSource.page,
        ),
      );
      await pumpEventQueue();
      bus.publish(
        const VoiceInteractionChanged(
          active: false,
          reason: 'voice',
          source: InteractionSource.page,
        ),
      );
      await pumpEventQueue();
      expect(
        cameras.activeViewId.value,
        isNull,
        reason: 'discarding the page must preserve the native turn',
      );
      bus.publish(
        const VoiceInteractionChanged(
          active: false,
          reason: 'voice',
          source: InteractionSource.command,
        ),
      );
      await pumpEventQueue();
      expect(cameras.activeViewId.value, viewId);
      expect(cameras.focusedCameraId.value, cameraId);

      // Music and an announcement from Home Assistant play over the view
      // (#1530), and a voice turn during music brings it back once the
      // turn ends, with the music still playing.
      const sendspinPlaying = VoiceInteractionChanged(
        active: true,
        reason: 'media',
        source: InteractionSource.sendspin,
      );
      const announcement = VoiceInteractionChanged(
        active: true,
        reason: VoiceInteractionChanged.announcementReason,
      );
      bus.publish(sendspinPlaying);
      await pumpEventQueue();
      expect(cameras.activeViewId.value, viewId, reason: 'music keeps it');
      bus.publish(announcement);
      await pumpEventQueue();
      expect(cameras.activeViewId.value, viewId, reason: 'announcement too');
      bus.publish(
        const VoiceInteractionChanged(
          active: false,
          reason: VoiceInteractionChanged.announcementReason,
        ),
      );
      await pumpEventQueue();
      expect(cameras.activeViewId.value, viewId);
      bus.publish(const VoiceInteractionChanged(active: true));
      await Future<void>.delayed(Duration.zero);
      expect(cameras.activeViewId.value, isNull);
      bus.publish(const VoiceInteractionChanged(active: false));
      await pumpEventQueue();
      expect(
        cameras.activeViewId.value,
        viewId,
        reason: 'the music still playing must not keep the view closed',
      );
      bus.publish(
        const VoiceInteractionChanged(
          active: false,
          reason: 'media',
          source: InteractionSource.sendspin,
        ),
      );
      await pumpEventQueue();
      expect(cameras.activeViewId.value, viewId);
      expect(cameras.focusedCameraId.value, cameraId);

      bus.publish(const VoiceInteractionChanged(active: true));
      await Future<void>.delayed(Duration.zero);
      cameras.hideView();
      bus.publish(const VoiceInteractionChanged(active: false));
      await pumpEventQueue();
      expect(cameras.activeViewId.value, isNull);

      await commands.execute('showCameraView', {'viewId': viewId});
      expect(cameras.focusCamera('$cameraId').ok, isTrue);
      cameras.interruptForVoice();
      expect(cameras.activeViewId.value, isNull);
      bus.publish(const VoiceInteractionChanged(active: false));
      await pumpEventQueue();
      expect(cameras.activeViewId.value, viewId);
      expect(cameras.focusedCameraId.value, cameraId);

      await cameras.dispose();
      await logger.dispose();
      await bus.dispose();
    },
  );

  test('a view opened over another app hands the screen back (#814)', () async {
    SharedPreferences.setMockInitialValues({});
    final bus = EventBus();
    final logger = Logger();
    final commands = CommandRegistry(logger);
    final settings = SettingsManager(bus, commands, logger);
    await settings.init();
    final cameras = CameraManager(
      bus,
      commands,
      logger,
      settings,
      HomeAssistantManager(bus, commands, logger, settings),
    );
    var behind = true;
    var returns = 0;
    cameras
      ..behindAnotherApp = (() async => behind)
      ..moveToBack = (() async {
        returns++;
        return true;
      });
    await cameras.init();
    final source = await commands.execute('cameraPutSource', {
      'name': 'Front door',
      'kind': 'whep',
      'whepUrl': 'https://camera.example/whep',
    });
    final view = await commands.execute('cameraPutView', {
      'name': 'Outside',
      'cameraIds': [(source.data as Map)['id']],
    });
    final viewId = (view.data as Map)['id'];
    const settle = Duration(milliseconds: 400);

    await cameras.showView(viewId);
    cameras.hideView();
    await Future<void>.delayed(settle);
    expect(returns, 1, reason: 'closing returns to the app it covered');

    behind = false;
    await cameras.showView(viewId);
    cameras.hideView();
    await Future<void>.delayed(settle);
    expect(returns, 1, reason: 'a view opened in the kiosk stays there');

    behind = true;
    await cameras.showView(viewId);
    cameras.hideView(returnToPreviousApp: false);
    await Future<void>.delayed(settle);
    expect(returns, 1, reason: 'the Home key is the user leaving');

    await cameras.showView(viewId);
    cameras.hideView();
    await cameras.showView(viewId);
    await Future<void>.delayed(settle);
    expect(returns, 1, reason: 'a view reopening keeps the screen');
    expect(cameras.activeViewId.value, viewId);

    behind = false;
    bus.publish(const VoiceInteractionChanged(active: true));
    await pumpEventQueue();
    bus.publish(const VoiceInteractionChanged(active: false));
    await pumpEventQueue();
    expect(cameras.activeViewId.value, viewId);
    cameras.hideView();
    await Future<void>.delayed(settle);
    expect(returns, 2, reason: 'a voice turn keeps what the first open found');

    await cameras.dispose();
    await logger.dispose();
    await bus.dispose();
  });

  test('a Camera card opens one camera alone in the camera view', () async {
    SharedPreferences.setMockInitialValues({});
    final bus = EventBus();
    final logger = Logger();
    final commands = CommandRegistry(logger);
    final settings = SettingsManager(bus, commands, logger);
    await settings.init();
    final cameras = CameraManager(
      bus,
      commands,
      logger,
      settings,
      HomeAssistantManager(bus, commands, logger, settings),
    )..behindAnotherApp = (() async => false);
    await cameras.init();
    final source = await commands.execute('cameraPutSource', {
      'name': 'Front door',
      'kind': 'whep',
      'whepUrl': 'https://Camera.example/whep/',
    });
    final id = '${(source.data as Map)['id']}';
    expect(cameras.config.sourceKey(id), 'whep:https://camera.example/whep');

    // A kiosk camera, in a view of its own that no list shows.
    await cameras.showCamera(cameraId: id);
    expect(cameras.activeView?.cameraIds, [id]);
    expect(cameras.activeView?.name, 'Front door');
    expect(
      cameras.config.views.any((v) => v.id == cameras.activeViewId.value),
      isFalse,
    );
    // A voice turn hides it and brings it back, as any view.
    bus.publish(const VoiceInteractionChanged(active: true));
    await pumpEventQueue();
    expect(cameras.activeViewId.value, isNull);
    bus.publish(const VoiceInteractionChanged(active: false));
    await pumpEventQueue();
    expect(cameras.activeView?.cameraIds, [id]);

    // A Home Assistant camera that Settings > Cameras lacks plays as Home
    // Assistant serves it, for as long as its view is open.
    await cameras.showCamera(entityId: 'camera.porch', name: 'Porch');
    final passing = cameras.activeView!.cameraIds.single;
    expect(cameras.cameraById(passing)?.entityId, 'camera.porch');
    expect(cameras.cameraById(passing)?.name, 'Porch');
    expect(cameras.config.cameras.any((c) => c.id == passing), isFalse);
    expect(cameras.viewTransports(passing), ['webrtc', 'hls', 'mjpeg']);
    cameras.hideView();
    expect(cameras.activeViewId.value, isNull);

    // Nothing to show.
    expect((await cameras.showCamera(cameraId: 'gone')).ok, isFalse);

    await cameras.dispose();
    await logger.dispose();
    await bus.dispose();
  });

  test('camera views dismiss and suppress the screensaver', () async {
    SharedPreferences.setMockInitialValues({});
    final bus = EventBus();
    final logger = Logger();
    final commands = CommandRegistry(logger);
    final settings = SettingsManager(bus, commands, logger);
    await settings.init();
    final cameras = CameraManager(
      bus,
      commands,
      logger,
      settings,
      HomeAssistantManager(bus, commands, logger, settings),
    );
    await cameras.init();
    final screensaver = ScreensaverManager(bus, commands, logger, settings);
    await screensaver.init();

    final source = await commands.execute('cameraPutSource', {
      'name': 'Front door',
      'kind': 'whep',
      'whepUrl': 'https://camera.example/whep',
    });
    final cameraId = (source.data as Map)['id'];
    final view = await commands.execute('cameraPutView', {
      'name': 'Outside',
      'cameraIds': [cameraId],
    });
    final viewId = (view.data as Map)['id'];

    await screensaver.start();
    expect(screensaver.isActive, isTrue);

    final shown = await commands.execute('showCameraView', {'viewId': viewId});
    expect(shown.ok, isTrue);
    expect(cameras.activeViewId.value, viewId);
    expect(screensaver.isActive, isFalse);

    await pumpEventQueue();
    await screensaver.start();
    expect(screensaver.isActive, isFalse);

    cameras.hideView();
    await pumpEventQueue();
    await screensaver.start();
    expect(screensaver.isActive, isTrue);

    await screensaver.stop();
    await screensaver.dispose();
    await cameras.dispose();
    await logger.dispose();
    await bus.dispose();
  });

  test('Go2RTC import merges streams and marks missing imports', () async {
    var streams = ['front', 'garage'];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      expect(request.uri.path, '/api/streams');
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({for (final stream in streams) stream: {}}))
        ..close();
    });

    SharedPreferences.setMockInitialValues({});
    final bus = EventBus();
    final logger = Logger();
    final commands = CommandRegistry(logger);
    final settings = SettingsManager(bus, commands, logger);
    await settings.init();
    final cameras = CameraManager(
      bus,
      commands,
      logger,
      settings,
      HomeAssistantManager(bus, commands, logger, settings),
    );
    await cameras.init();

    final addedServer = await commands.execute('cameraPutServer', {
      'name': 'Local',
      'baseUrl': 'http://127.0.0.1:${server.port}',
    });
    final serverId = (addedServer.data as Map)['id'];
    final realHttp = _RealHttpOverrides();
    final first = await HttpOverrides.runZoned(
      () => commands.execute('cameraImportGo2Rtc', {'serverId': serverId}),
      createHttpClient: realHttp.createHttpClient,
    );
    expect(first.ok, isTrue);
    expect(first.data, containsPair('added', 2));
    expect(cameras.config.cameras.map((camera) => camera.streamName), {
      'front',
      'garage',
    });

    streams = ['front', 'side'];
    final second = await HttpOverrides.runZoned(
      () => commands.execute('cameraImportGo2Rtc', {'serverId': serverId}),
      createHttpClient: realHttp.createHttpClient,
    );
    expect(second.ok, isTrue);
    expect(second.data, containsPair('added', 1));
    expect(second.data, containsPair('missing', 1));
    expect(
      cameras.config.cameras
          .singleWhere((camera) => camera.streamName == 'garage')
          .missing,
      isTrue,
    );

    await cameras.dispose();
    await logger.dispose();
    await bus.dispose();
  });

  test('the default view always exists and survives every delete', () async {
    SharedPreferences.setMockInitialValues({});
    final bus = EventBus();
    final logger = Logger();
    final commands = CommandRegistry(logger);
    final settings = SettingsManager(bus, commands, logger);
    await settings.init();
    final cameras = CameraManager(
      bus,
      commands,
      logger,
      settings,
      HomeAssistantManager(bus, commands, logger, settings),
    );
    await cameras.init();

    // Present on a configuration that has never been touched.
    expect(cameras.config.defaultView, isNotNull);
    expect(cameras.config.defaultView!.cameraIds, isEmpty);
    expect(cameras.config.views.first.isDefault, isTrue);

    final source = await commands.execute('cameraPutSource', {
      'name': 'Front door',
      'kind': 'whep',
      'whepUrl': 'https://camera.example/whep',
    });
    final cameraId = (source.data as Map)['id'];

    // Empty is a valid state for the default, and only for the default.
    final emptied = await commands.execute('cameraPutView', {
      'id': CameraViewConfig.defaultId,
      'name': 'Default',
      'cameraIds': <String>[],
    });
    expect(emptied.ok, isTrue);
    final other = await commands.execute('cameraPutView', {
      'name': 'Outside',
      'cameraIds': <String>[],
    });
    expect(other.ok, isFalse);

    // An empty view has nothing to show.
    expect(
      (await commands.execute('showCameraView', {
        'viewId': CameraViewConfig.defaultId,
      })).ok,
      isFalse,
    );

    final filled = await commands.execute('cameraPutView', {
      'id': CameraViewConfig.defaultId,
      'name': 'Default',
      'cameraIds': [cameraId],
    });
    expect(filled.ok, isTrue);

    expect(
      (await commands.execute('cameraDeleteView', {
        'id': CameraViewConfig.defaultId,
      })).ok,
      isFalse,
    );

    // Deleting its last camera empties it rather than taking it with them.
    expect(
      (await commands.execute('cameraDeleteSource', {'id': cameraId})).ok,
      isTrue,
    );
    expect(cameras.config.defaultView, isNotNull);
    expect(cameras.config.defaultView!.cameraIds, isEmpty);

    await cameras.dispose();
    await logger.dispose();
    await bus.dispose();
  });

  test('Delete unused cameras keeps every camera a view holds (issue '
      '#1467)', () async {
    SharedPreferences.setMockInitialValues({});
    final bus = EventBus();
    final logger = Logger();
    final commands = CommandRegistry(logger);
    final settings = SettingsManager(bus, commands, logger);
    await settings.init();
    final cameras = CameraManager(
      bus,
      commands,
      logger,
      settings,
      HomeAssistantManager(bus, commands, logger, settings),
    );
    await cameras.init();

    Future<String> add(String name) async {
      final source = await commands.execute('cameraPutSource', {
        'name': name,
        'kind': 'whep',
        'whepUrl': 'https://camera.example/$name',
      });
      return '${(source.data as Map)['id']}';
    }

    final front = await add('front');
    final garage = await add('garage');
    await add('old_doorbell');
    await add('test_pattern');
    expect(
      (await commands.execute('cameraPutView', {
        'id': CameraViewConfig.defaultId,
        'name': 'Default',
        'cameraIds': [front],
      })).ok,
      isTrue,
    );
    expect(
      (await commands.execute('cameraPutView', {
        'name': 'Outside',
        'cameraIds': [garage, front],
      })).ok,
      isTrue,
    );
    expect(cameras.config.unusedCameras.map((camera) => camera.name), [
      'old_doorbell',
      'test_pattern',
    ]);

    // Count writes of the stored configuration, once the earlier ones have
    // landed: the whole clear is one write.
    await pumpEventQueue();
    var saves = 0;
    final sub = bus
        .on<SettingChanged>()
        .where((event) => event.key == defs.cameraConfig.key)
        .listen((_) => saves++);
    final result = await commands.execute('cameraDeleteUnused', const {});
    await pumpEventQueue();
    expect(result.ok, isTrue);
    expect((result.data as Map)['deleted'], 2);
    expect(saves, 1);
    expect(cameras.config.cameras.map((camera) => camera.id), [front, garage]);
    expect(cameras.config.unusedCameras, isEmpty);
    expect(cameras.config.findView('Outside')!.cameraIds, [garage, front]);
    expect(cameras.config.defaultView!.cameraIds, [front]);

    // Nothing left to clear is not an error and writes nothing.
    final again = await commands.execute('cameraDeleteUnused', const {});
    await pumpEventQueue();
    expect((again.data as Map)['deleted'], 0);
    expect(saves, 1);

    await sub.cancel();
    await cameras.dispose();
    await logger.dispose();
    await bus.dispose();
  });

  test('ha camera stream types round trip', () {
    const source = CameraSource(
      id: 'x',
      name: 'Door',
      kind: 'ha',
      entityId: 'camera.door',
      streamTypes: ['web_rtc', 'hls'],
    );
    final decoded = CameraSource.fromJson(
      jsonDecode(jsonEncode(source.toJson())) as Map,
    );
    expect(decoded.streamTypes, ['web_rtc', 'hls']);
    // Absent stays null (unknown), which is not the same as empty.
    const bare = CameraSource(id: 'y', name: 'Y', kind: 'ha');
    expect(
      CameraSource.fromJson(
        jsonDecode(jsonEncode(bare.toJson())) as Map,
      ).streamTypes,
      isNull,
    );
  });

  test('HLS playlist rewriting proxies every URI, relative and absolute', () {
    final upstream = Uri.parse('https://ha.example/api/hls/tok/playlist.m3u8');
    const body =
        '#EXTM3U\n'
        '#EXT-X-MAP:URI="init.mp4"\n'
        '#EXTINF:2.000,\n'
        'segment/1.m4s\n'
        '#EXTINF:2.000,\n'
        '/api/hls/tok/segment/2.m4s\n';
    final out = CameraManager.rewriteHlsPlaylist(body, upstream);
    expect(
      out,
      contains(
        'URI="r?u=https%3A%2F%2Fha.example%2Fapi%2Fhls%2Ftok%2Finit.mp4"',
      ),
    );
    expect(
      out,
      contains(
        'r?u=https%3A%2F%2Fha.example%2Fapi%2Fhls%2Ftok'
        '%2Fsegment%2F1.m4s',
      ),
    );
    expect(
      out,
      contains(
        'r?u=https%3A%2F%2Fha.example%2Fapi%2Fhls%2Ftok'
        '%2Fsegment%2F2.m4s',
      ),
    );
    // Every URI line goes through the relay; none reaches upstream direct.
    for (final line in out.split('\n')) {
      if (line.isEmpty || line.startsWith('#')) continue;
      expect(line, startsWith('r?u='));
    }
    expect(out, endsWith('\n'));
  });

  test('the HA import records and refreshes stream types', () async {
    SharedPreferences.setMockInitialValues({});
    final bus = EventBus();
    final logger = Logger();
    final commands = CommandRegistry(logger);
    final settings = SettingsManager(bus, commands, logger);
    await settings.init();
    final ha = _FakeHaManager(bus, commands, logger, settings);
    final cameras = CameraManager(bus, commands, logger, settings, ha);
    await cameras.init();
    addTearDown(cameras.dispose);

    ha.streamable = [
      (entityId: 'camera.door', name: 'Door', streamTypes: ['hls']),
    ];
    var result = await commands.execute('cameraImportHomeAssistant', {});
    expect(result.ok, isTrue);
    expect(cameras.config.cameras.single.streamTypes, ['hls']);

    // The entity grew a WebRTC provider: a re-import refreshes the types.
    ha.streamable = [
      (entityId: 'camera.door', name: 'Door', streamTypes: ['web_rtc', 'hls']),
    ];
    result = await commands.execute('cameraImportHomeAssistant', {});
    expect(result.ok, isTrue);
    expect(cameras.config.cameras.single.streamTypes, ['web_rtc', 'hls']);

    // Gone entirely: marked missing, last known types retained.
    ha.streamable = [];
    result = await commands.execute('cameraImportHomeAssistant', {});
    expect(result.ok, isTrue);
    expect(cameras.config.cameras.single.missing, isTrue);
    expect(cameras.config.cameras.single.streamTypes, ['web_rtc', 'hls']);

    // A stills-only entity (no stream types at all) is still imported:
    // MJPEG over the camera proxy is its transport.
    ha.streamable = [
      (entityId: 'camera.door', name: 'Door', streamTypes: ['web_rtc']),
      (entityId: 'camera.package', name: 'Package', streamTypes: <String>[]),
    ];
    result = await commands.execute('cameraImportHomeAssistant', {});
    expect(result.ok, isTrue);
    final package = cameras.config.cameras.firstWhere(
      (camera) => camera.entityId == 'camera.package',
    );
    expect(package.streamTypes, isEmpty);
  });

  test(
    'a hand-added ha camera asks Home Assistant for its stream types',
    () async {
      SharedPreferences.setMockInitialValues({});
      final bus = EventBus();
      final logger = Logger();
      final commands = CommandRegistry(logger);
      final settings = SettingsManager(bus, commands, logger);
      await settings.init();
      final ha = _FakeHaManager(bus, commands, logger, settings)
        ..capabilities = <String>[];
      final cameras = CameraManager(bus, commands, logger, settings, ha);
      await cameras.init();
      addTearDown(cameras.dispose);

      // A stills-only entity records its (empty) types at save time, so the
      // player goes straight to MJPEG instead of laddering through
      // transports the entity does not have.
      final put = await commands.execute('cameraPutSource', {
        'name': 'Package',
        'kind': 'ha',
        'entityId': 'camera.package',
      });
      expect(put.ok, isTrue);
      expect(cameras.config.cameras.single.streamTypes, isEmpty);

      // A rename keeps the known types rather than asking again.
      ha.capabilities = ['web_rtc'];
      final rename = await commands.execute('cameraPutSource', {
        'id': cameras.config.cameras.single.id,
        'name': 'Package Camera',
        'kind': 'ha',
        'entityId': 'camera.package',
      });
      expect(rename.ok, isTrue);
      expect(cameras.config.cameras.single.name, 'Package Camera');
      expect(cameras.config.cameras.single.streamTypes, isEmpty);

      // Home Assistant unreachable at save time: unknown, not incapable.
      ha.capabilities = null;
      final blind = await commands.execute('cameraPutSource', {
        'name': 'Blind',
        'kind': 'ha',
        'entityId': 'camera.blind',
      });
      expect(blind.ok, isTrue);
      expect(
        cameras.config.cameras
            .firstWhere((camera) => camera.entityId == 'camera.blind')
            .streamTypes,
        isNull,
      );
    },
  );

  test('the Go2RTC HLS relay proxies playlists and segments with the server '
      'login, pinned to the server', () async {
    HttpOverrides.global = _RealHttpOverrides();
    addTearDown(() => HttpOverrides.global = null);
    // A fake Go2RTC: the master playlist references its variant relatively,
    // the variant its init section, and every request needs the login.
    final go2rtc = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => go2rtc.close(force: true));
    final logins = <String?>[];
    final queries = <Map<String, String>>[];
    final mpegUrl = ContentType.parse('application/vnd.apple.mpegurl');
    go2rtc.listen((request) async {
      final response = request.response;
      logins.add(request.headers.value(HttpHeaders.authorizationHeader));
      switch (request.uri.path) {
        case '/api/stream.m3u8':
          queries.add(request.uri.queryParameters);
          response.headers.contentType = mpegUrl;
          response.write(
            '#EXTM3U\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=192000\n'
            'hls/playlist.m3u8?id=abc\n',
          );
        case '/api/hls/playlist.m3u8':
          response.headers.contentType = mpegUrl;
          response.write(
            '#EXTM3U\n'
            '#EXT-X-MAP:URI="init.mp4?id=abc"\n'
            '#EXTINF:0.500,\n'
            'segment.m4s?id=abc&n=0\n',
          );
        case '/api/hls/init.mp4':
          response.add(const [1, 2, 3, 4]);
        default:
          response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    });

    final config = CameraConfiguration(
      servers: [
        CameraServer(
          id: 'srv',
          name: 'Go2RTC',
          baseUrl: 'http://127.0.0.1:${go2rtc.port}',
          username: 'viewer',
          password: 'secret',
        ),
      ],
      cameras: const [
        CameraSource(
          id: 'door',
          name: 'Door',
          kind: 'go2rtc',
          serverId: 'srv',
          streamName: 'door_main',
          fullscreenStreamName: 'door_4k',
        ),
        CameraSource(
          id: 'street',
          name: 'Street',
          kind: 'whep',
          whepUrl: 'https://example.net/whep',
        ),
      ],
    );
    SharedPreferences.setMockInitialValues({
      'ks.camera.config': config.encode(),
    });
    final bus = EventBus();
    final logger = Logger();
    final commands = CommandRegistry(logger);
    final settings = SettingsManager(bus, commands, logger);
    await settings.init();
    final ha = _FakeHaManager(bus, commands, logger, settings);
    final cameras = CameraManager(bus, commands, logger, settings, ha);
    await cameras.init();
    addTearDown(cameras.dispose);

    // Only Go2RTC cameras have one.
    expect(await cameras.nativeGo2RtcHls('street'), isNull);

    final url = await cameras.nativeGo2RtcHls('door');
    expect(url, isNotNull);
    final entry = Uri.parse(url!);
    expect('$entry', startsWith('http://127.0.0.1:'));

    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    Future<(int, String)> fetch(Uri uri) async {
      final response = await (await client.getUrl(uri)).close();
      return (response.statusCode, await utf8.decoder.bind(response).join());
    }

    final (masterStatus, master) = await fetch(entry);
    expect(masterStatus, HttpStatus.ok);
    // Fragmented MP4 segments, which carry H.265 as well.
    expect(queries.single, {'src': 'door_main', 'mp4': ''});
    final variantRef = master
        .split('\n')
        .firstWhere((line) => line.isNotEmpty && !line.startsWith('#'));
    expect(variantRef, startsWith('r?u='));
    final (_, variant) = await fetch(entry.resolve(variantRef));
    final initRef = RegExp(r'URI="([^"]+)"').firstMatch(variant)![1]!;
    expect(initRef, startsWith('r?u='));
    final init = await (await client.getUrl(entry.resolve(initRef))).close();
    expect(
      await init.fold<List<int>>([], (all, chunk) => all..addAll(chunk)),
      const [1, 2, 3, 4],
    );
    // Every fetch carried the server's login, which the player cannot send.
    final login = 'Basic ${base64Encode(utf8.encode('viewer:secret'))}';
    expect(logins, everyElement(login));

    // The relay is not an open proxy: another origin is refused.
    final (foreignStatus, _) = await fetch(
      entry.replace(queryParameters: {'u': 'http://127.0.0.1:1/etc/passwd'}),
    );
    expect(foreignStatus, HttpStatus.notFound);

    // The full screen stream for an expanded camera.
    final full = Uri.parse(
      (await cameras.nativeGo2RtcHls('door', fullscreen: true))!,
    );
    await fetch(full);
    expect(queries.last['src'], 'door_4k');

    // Released, the stream is gone.
    cameras.releaseNativeHls(url);
    final (releasedStatus, _) = await fetch(entry);
    expect(releasedStatus, HttpStatus.notFound);
  });

  test(
    'MJPEG comes from Go2RTC or Home Assistant, each with its login',
    () async {
      final config = CameraConfiguration(
        servers: const [
          CameraServer(
            id: 'srv',
            name: 'Go2RTC',
            baseUrl: 'https://nvr.example:1984/go2rtc/',
            username: 'viewer',
            password: 'secret',
            allowInvalidCertificate: true,
          ),
          CameraServer(
            id: 'open',
            name: 'Open',
            baseUrl: 'http://10.0.0.9:1984',
          ),
        ],
        cameras: const [
          CameraSource(
            id: 'door',
            name: 'Door',
            kind: 'go2rtc',
            serverId: 'srv',
            streamName: 'door main',
            fullscreenStreamName: 'door_4k',
          ),
          CameraSource(
            id: 'yard',
            name: 'Yard',
            kind: 'go2rtc',
            serverId: 'open',
            streamName: 'yard',
          ),
          CameraSource(
            id: 'gone',
            name: 'Gone',
            kind: 'go2rtc',
            serverId: 'deleted',
            streamName: 'gone',
          ),
          CameraSource(
            id: 'package',
            name: 'Package',
            kind: 'ha',
            entityId: 'camera.package',
          ),
          CameraSource(
            id: 'street',
            name: 'Street',
            kind: 'whep',
            whepUrl: 'https://example.net/whep',
          ),
        ],
      );
      SharedPreferences.setMockInitialValues({
        'ks.camera.config': config.encode(),
      });
      final bus = EventBus();
      final logger = Logger();
      final commands = CommandRegistry(logger);
      final settings = SettingsManager(bus, commands, logger);
      await settings.init();
      final ha = _FakeHaManager(bus, commands, logger, settings)
        ..mjpegTarget = (
          uri: Uri.parse(
            'http://ha:8123/api/camera_proxy_stream/camera.package',
          ),
          token: 'llat',
        );
      final cameras = CameraManager(bus, commands, logger, settings, ha);
      await cameras.init();
      addTearDown(cameras.dispose);

      // Go2RTC's own MJPEG stream (issue #1864), under the server's path,
      // with its login and its certificate setting.
      final door = cameras.nativeMjpegTarget('door')!;
      expect(door.uri.origin, 'https://nvr.example:1984');
      expect(door.uri.path, '/go2rtc/api/stream.mjpeg');
      expect(door.uri.queryParameters, {'src': 'door main'});
      expect(
        door.authorization,
        'Basic ${base64Encode(utf8.encode('viewer:secret'))}',
      );
      expect(door.allowInvalidCertificate, isTrue);
      // The full screen stream for an expanded camera.
      expect(
        cameras
            .nativeMjpegTarget('door', fullscreen: true)!
            .uri
            .queryParameters,
        {'src': 'door_4k'},
      );
      // A server with no login sends none, and a camera with no full screen
      // stream plays its own.
      final yard = cameras.nativeMjpegTarget('yard', fullscreen: true)!;
      expect(yard.uri.origin, 'http://10.0.0.9:1984');
      expect(yard.uri.path, '/api/stream.mjpeg');
      expect(yard.uri.queryParameters, {'src': 'yard'});
      expect(yard.authorization, isNull);
      expect(yard.allowInvalidCertificate, isFalse);
      expect(cameras.nativeMjpegTarget('gone'), isNull);

      // Home Assistant's camera proxy stream, opened with its token.
      final package = cameras.nativeMjpegTarget('package')!;
      expect(package.uri.path, '/api/camera_proxy_stream/camera.package');
      expect(package.authorization, 'Bearer llat');
      expect(package.allowInvalidCertificate, isFalse);

      // A WHEP endpoint has none.
      expect(cameras.nativeMjpegTarget('street'), isNull);
      expect(cameras.nativeMjpegTarget('nothing'), isNull);

      expect(cameras.viewTransports('door'), ['webrtc', 'go2rtc-hls', 'mjpeg']);
    },
  );
}

class _RealHttpOverrides extends HttpOverrides {}

class _FakeHaManager extends HomeAssistantManager {
  _FakeHaManager(super.bus, super.commands, super.log, super.settings);

  String? streamUrl;
  List<({String entityId, String name, List<String> streamTypes})>? streamable;
  List<String>? capabilities;
  ({Uri uri, String token})? mjpegTarget;

  @override
  Future<String?> cameraStreamUrl(String entityId) async => streamUrl;

  @override
  Future<List<({String entityId, String name, List<String> streamTypes})>?>
  listStreamableCameras() async => streamable;

  @override
  Future<List<String>?> cameraCapabilities(String entityId) async =>
      capabilities;

  @override
  ({Uri uri, String token})? cameraMjpegTarget(String entityId) => mjpegTarget;
}
