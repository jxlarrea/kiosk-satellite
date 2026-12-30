import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/core/permissions.dart';
import 'package:kiosk_satellite/managers/sendspin/visualizer_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/ui/visualizer/demo_song.dart';
import 'package:kiosk_satellite/ui/visualizer/halo.dart';
import 'package:kiosk_satellite/ui/visualizer/now_playing_visualizer.dart';
import 'package:kiosk_satellite/ui/visualizer/palette.dart';
import 'package:kiosk_satellite/ui/visualizer/plugin_visualizer.dart';
import 'package:kiosk_satellite/ui/visualizer/ridge.dart';
import 'package:kiosk_satellite/ui/visualizer/scene.dart';
import 'package:kiosk_satellite/ui/visualizer/visualizer_picture.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late EventBus bus;
  late SettingsManager settings;
  late CommandRegistry commands;
  late VisualizerManager manager;
  late List<MethodCall> sent;
  late MusicOrigin origin;
  late int captures;
  late int asked;
  late StreamController<Uint8List> mic;
  final now = ValueNotifier<Map<String, Object?>?>(null);
  final browser = ValueNotifier(false);
  final plugins = ValueNotifier<Map<String, Map<String, Object?>>>({});

  Future<void> native(String method, Object? args) =>
      messenger.handlePlatformMessage(
        VisualizerManager.channel.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
        (_) {},
      );

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  setUp(() async {
    SharedPreferences.setMockInitialValues({'ks.sendspin.visualizer': true});
    sent = [];
    captures = 0;
    asked = 0;
    origin = MusicOrigin.kiosk;
    now.value = {'title': 'Song', 'playing': true};
    browser.value = false;
    plugins.value = {};
    messenger.setMockMethodCallHandler(VisualizerManager.channel, (call) async {
      sent.add(call);
      return call.method == 'playing' ? false : null;
    });
    bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    settings.pluginVisualizers = () => {
      for (final e in plugins.value.entries) e.key: '${e.value['title']}',
    };
    mic = StreamController<Uint8List>.broadcast(
      onListen: () => captures++,
      onCancel: () => captures--,
    );
    manager = VisualizerManager(
      bus,
      commands,
      log,
      settings,
      nowPlaying: now,
      origin: () => origin,
      micStream: () => mic.stream,
      micPermission: () async {
        asked++;
        return PermissionOutcome.granted;
      },
      browserCapturing: browser,
    )..plugins = plugins;
    await manager.init();
  });

  tearDown(() async {
    await manager.dispose();
    messenger.setMockMethodCallHandler(VisualizerManager.channel, null);
  });

  test('shows while it is on and the music plays here', () async {
    expect(manager.showing.value, isTrue);
    await manager.toggle();
    await settle();
    expect(manager.showing.value, isFalse);
    expect(settings.get(defs.sendspinVisualizer), isFalse);
  });

  test('music elsewhere needs the microphone option', () async {
    origin = MusicOrigin.elsewhere;
    now.value = {'title': 'Other', 'playing': true};
    expect(manager.showing.value, isFalse);
    manager.attach();
    expect(captures, 0);

    await settings.set(defs.sendspinVisualizerMicrophone, true);
    await settle();
    expect(asked, 1);
    expect(manager.showing.value, isTrue);
    expect(captures, 1);
    expect(sent.last.arguments, {'on': true});

    // Nothing to hear while it is paused.
    now.value = {'title': 'Other', 'playing': false};
    await settle();
    expect(manager.showing.value, isTrue);
    expect(captures, 0);

    now.value = {'title': 'Other', 'playing': true};
    await settle();
    expect(captures, 1);
    manager.detach();
    await settle();
    expect(captures, 0);
  });

  test('the microphone rests while music plays here', () async {
    await settings.set(defs.sendspinVisualizerMicrophone, true);
    manager.attach();
    await settle();
    expect(captures, 0);
    // Another app on this kiosk plays through its own output.
    origin = MusicOrigin.elsewhere;
    await native('playing', true);
    expect(manager.showing.value, isTrue);
    expect(captures, 0);
    await native('playing', false);
    await settle();
    expect(captures, 1);
  });

  test('a muted microphone or a page using it ends the listening', () async {
    origin = MusicOrigin.elsewhere;
    await settings.set(defs.sendspinVisualizerMicrophone, true);
    manager.attach();
    await settle();
    expect(captures, 1);
    browser.value = true;
    await settle();
    expect(captures, 0);
    expect(manager.showing.value, isFalse);
    browser.value = false;
    await settle();
    expect(captures, 1);
  });

  test('a microphone that fails is tried again at the next opening', () async {
    origin = MusicOrigin.elsewhere;
    await settings.set(defs.sendspinVisualizerMicrophone, true);
    manager.attach();
    await settle();
    mic.addError('busy');
    await settle();
    expect(manager.showing.value, isFalse);
    manager.detach();
    manager.opened();
    expect(manager.showing.value, isTrue);
  });

  test("Halo stands in for a plugin's that is gone", () async {
    const style = 'plugin:bars:bars';
    plugins.value = {
      style: {'pluginId': 'bars', 'title': 'Bars'},
    };
    await settings.set(defs.sendspinVisualizerStyle, style);
    await settle();
    expect(manager.style, style);
    expect(manager.drawsCover, isFalse);
    final before = manager.revision.value;
    plugins.value = {};
    expect(manager.revision.value, before + 1);
    expect(manager.style, 'halo');
    expect(manager.drawsCover, isTrue);
  });

  test('frames reach their listener until it closes', () async {
    final heard = <SoundFrame>[];
    final sound = manager.listen((f) => heard.add(f as SoundFrame), fps: 30);
    final call = sent.lastWhere((m) => m.method == 'listen');
    final id = (call.arguments as Map)['id'];
    expect((call.arguments as Map)['fps'], 30);
    await native('frame', [id, demoSong(3).values]);
    expect(heard.single.bands, 64);
    expect(heard.single.loudness, closeTo(.7, 1e-6));
    sound.setRate(20);
    expect(sent.last.method, 'rate');
    sound.close();
    expect(sent.last.method, 'unlisten');
    await native('frame', [id, demoSong(3).values]);
    expect(heard, hasLength(1));
  });

  test('Remote Admin gets the pictures', () async {
    manager.picture = visualizerPicturePng;
    final result = await commands.execute('getVisualizerPicture', {
      'id': 'ridge',
    });
    expect((result.data as Map)['mime'], 'image/png');
    manager.picture = (_) async => null;
    final none = await commands.execute('getVisualizerPicture', {'id': 'x'});
    expect(none.ok, isTrue);
    expect(none.data, isNull);
  });

  test('both drawings come to rest without sound', () {
    for (final model in [HaloModel(), RidgeModel()]) {
      for (var i = 0; i < 120; i++) {
        model.advance(1 / 60, demoSong(i / 60));
      }
      expect(model.atRest, isFalse, reason: '$model');
      var frames = 0;
      while (!model.atRest && frames < 600) {
        model.advance(1 / 30, SoundFrame.silent());
        frames++;
      }
      expect(model.atRest, isTrue, reason: '$model');
      expect(model.pulse, closeTo(1, .002));
    }
  });

  test('a slow device draws fewer frames and climbs back when it can', () {
    final pace = FramePace();
    // Whether the rate changed within so many frames of so many ms.
    bool frames(int count, int ms) {
      var changed = false;
      for (var i = 0; i < count; i++) {
        changed |= pace.add(
          const Duration(milliseconds: 2),
          Duration(milliseconds: ms),
        );
      }
      return changed;
    }

    // A slow start, a cover that loads.
    expect(frames(45, 60), isFalse);
    expect(frames(45, 6), isFalse);
    for (var i = 0; i < 20; i++) {
      expect(frames(35, 6) || frames(10, 80), isFalse);
    }
    expect(pace.fps, 60);
    frames(90, 14);
    expect(pace.fps, 30);
    frames(90, 30);
    expect(pace.fps, 20);
    // Now it waits 20 seconds for the first step up.
    expect(frames(20 * 20 - 45, 6), isFalse);
    expect(frames(90, 6), isTrue);
    expect(pace.fps, 30);
    // A frame that needs this rate stays at it.
    expect(frames(30 * 120, 14), isFalse);
    expect(pace.fps, 30);
  });

  test('the colors follow a picked one from light to dark', () {
    final colors = visualizerColorsFrom(const Color(0xFF3060E0));
    expect(colors, hasLength(4));
    for (var i = 1; i < 4; i++) {
      expect(
        colors[i].computeLuminance(),
        lessThan(colors[i - 1].computeLuminance()),
      );
    }
  });

  test('a page gets boxes and CSS colors', () {
    final stage = visualizerPageStage(
      visualizerStage(
        VisualizerScene(
          bounds: const Rect.fromLTWH(0, 0, 1280, 800),
          focus: const Rect.fromLTRB(10, 20, 110, 220),
          cover: const Rect.fromLTRB(20, 30, 60, 70),
          colors: const [
            Color(0xFFFF8000),
            Color(0xFF00FF00),
            Color(0xFF0000FF),
            Color(0xFF000010),
          ],
        ),
        drawsCover: true,
        layout: 'vertical',
        panel: 'lyrics',
      ),
    );
    expect(stage['focus'], {'x': 10, 'y': 20, 'width': 100, 'height': 200});
    expect(stage['cover'], {'x': 20, 'y': 30, 'width': 40, 'height': 40});
    expect(stage['colors'], ['#ff8000', '#00ff00', '#0000ff', '#000010']);
    expect(stage['panel'], 'lyrics');
  });

  test('a fade starts only beside words', () {
    VisualizerScene scene(double right) => VisualizerScene(
      bounds: const Rect.fromLTWH(0, 0, 1000, 500),
      focus: Rect.fromLTRB(0, 0, right, 500),
      colors: defaultVisualizerColors,
    );
    expect(scene(1000).visible(990), 1);
    expect(scene(500).visible(100), 1);
    expect(scene(500).visible(530), 0);
  });
}
