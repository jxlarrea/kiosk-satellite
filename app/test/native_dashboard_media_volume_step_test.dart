import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_media.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// The volume buttons of the Mini media player card, for a player that takes
/// its volume only up and down.
class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  final calls = <String>[];

  /// What Home Assistant answers, and when with [answer] set.
  bool takes = true;
  Completer<void>? answer;

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}

  @override
  Future<bool> callService(
    String domain,
    String service, {
    Map<String, Object?> data = const {},
    Map<String, Object?>? target,
  }) async {
    calls.add('$domain.$service ${target?['entity_id']} $data');
    await answer?.future;
    return takes;
  }

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async => {'success': true, 'result': null};
}

/// The kiosk's own player, with nothing playing.
class _FakeMedia implements DashboardMedia {
  @override
  bool get grouped => false;
  @override
  final ValueNotifier<Map<String, Object?>?> nowPlaying = ValueNotifier({
    'title': 'Teardrop',
    'playing': true,
  });
  @override
  String get playerName => 'Living room';
  @override
  bool get volumeAvailable => true;
  @override
  int? get volumeLevel => 40;
  @override
  bool get muted => false;
  @override
  bool get libraryAvailable => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _skins = ['default', 'glass', 'notebook', 'wood', 'linen'];
const _den = 'media_player.den';
const _tv = {'entity': _den};
const _up = 'media_player.volume_up $_den {}';
const _down = 'media_player.volume_down $_den {}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late NativeDashboardManager manager;
  late _FakeSocket socket;

  setUpAll(() async {
    for (final font in ['Rubik', 'Montserrat', 'PatrickHand']) {
      await (FontLoader(
        font,
      )..addFont(rootBundle.load('assets/fonts/$font.ttf'))).load();
    }
    dir = await Directory.systemTemp.createTemp(
      'native-dashboards-volume-steps',
    );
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
  });

  tearDownAll(() async {
    manager.dispose();
    await dir.delete(recursive: true);
  });

  setUp(() {
    socket.calls.clear();
    socket.takes = true;
    socket.answer = null;
    manager.media = _FakeMedia();
  });

  // Pause, mute, tracks, turn on and off, volume step, select source and play.
  const takes = 1 | 8 | 16 | 32 | 128 | 256 | 1024 | 2048 | 16384;

  void tv({
    String state = 'on',
    int features = takes,
    double? level,
    bool? muted,
  }) => manager.entities.applyCompressed({
    'a': {
      _den: {
        's': state,
        'a': {
          'friendly_name': 'Den TV',
          'supported_features': features,
          'volume_level': ?level,
          'is_volume_muted': ?muted,
          'source_list': ['HDMI 1', 'HDMI 2'],
        },
      },
    },
  });

  Future<void> pump(
    WidgetTester tester,
    Map<String, Object?> config, {
    Size size = const Size(380, 184),
    String skin = 'default',
    Brightness brightness = Brightness.dark,
    double text = 1,
    ScreenClass screen = ScreenClass.regular,
  }) async {
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final card = DashboardCard.fromJson({
      'type': 'mini-media-player',
      ...config,
    }, 'a');
    // One for each call, and the same while a list opens over the card.
    final key = UniqueKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(brightness),
        home: Builder(
          builder: (c) {
            final theme = DashboardTheme.of(c, id: skin);
            return MediaQuery(
              data: MediaQuery.of(
                c,
              ).copyWith(textScaler: TextScaler.linear(text)),
              child: Material(
                type: MaterialType.transparency,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox.fromSize(
                    size: size,
                    child: DashboardCardView(
                      key: key,
                      card: card,
                      scope: CardScope(
                        manager,
                        theme,
                        DashboardMetrics.of(screen).forTheme(theme),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();
  }

  Finder up() => find.bySemanticsLabel('Turn up volume');
  Finder down() => find.bySemanticsLabel('Turn down volume');
  Finder slider() => find.bySemanticsLabel('Volume');
  Finder mute() => find.bySemanticsLabel('Mute');

  testWidgets('steps the volume of a player with no title and no level', (
    tester,
  ) async {
    for (final skin in _skins) {
      for (final brightness in Brightness.values) {
        for (final config in [
          _tv,
          {..._tv, 'artwork': 'cover'},
        ]) {
          tv();
          await pump(tester, config, skin: skin, brightness: brightness);
          expect(find.text('Nothing playing'), findsOneWidget);
          expect(slider(), findsNothing);
          await tester.tap(up());
          await tester.pump();
          await tester.tap(down());
          await tester.pump();
          expect(socket.calls, [_up, _down], reason: skin);
          await tester.tap(mute());
          await tester.pump();
          expect(
            socket.calls.last,
            'media_player.volume_mute $_den {is_volume_muted: true}',
          );
          // The taps are not the card's.
          expect(manager.moreInfo.value, isNull);
          expect(tester.takeException(), isNull);
          socket.calls.clear();
        }
      }
    }
  });

  testWidgets('shows for a player that is on and has no volume to set', (
    tester,
  ) async {
    Future<bool> shown([Map<String, Object?> config = const {}]) async {
      await pump(tester, {..._tv, ...config}, size: const Size(380, 312));
      expect(tester.takeException(), isNull);
      expect(up().evaluate().length, down().evaluate().length);
      return up().evaluate().isNotEmpty;
    }

    for (final state in ['on', 'idle', 'playing', 'paused', 'buffering']) {
      for (final level in [null, .4]) {
        tv(state: state, level: level);
        expect(await shown(), isTrue, reason: '$state $level');
        expect(slider(), findsNothing);
      }
    }
    for (final state in ['off', 'standby', 'unavailable', 'unknown']) {
      tv(state: state, level: .4);
      expect(await shown(), isFalse, reason: state);
      expect(mute(), findsNothing, reason: state);
    }
    // One that takes a level keeps the slider, one that takes neither has
    // nothing.
    for (final state in ['on', 'playing']) {
      tv(state: state, features: takes | 4, level: .4);
      expect(await shown(), isFalse);
      expect(slider(), findsOneWidget);
      tv(state: state, features: takes & ~1024, level: .4);
      expect(await shown(), isFalse);
      expect(slider(), findsNothing);
      expect(mute(), findsNothing);
    }
    tv();
    expect(await shown({'show_volume': false}), isFalse);
    expect(mute(), findsNothing);
    expect(await shown({'show_controls': false}), isFalse);
    expect(await shown({'layout': 'cover'}), isFalse);
    expect(await shown({'layout': 'poster'}), isFalse);
    // They come and go with the player.
    expect(await shown(), isTrue);
    tv(state: 'off');
    await tester.pump();
    expect(up(), findsNothing);
  });

  testWidgets('the speaker between them mutes only where the player can', (
    tester,
  ) async {
    tv(muted: true);
    await pump(tester, _tv);
    await tester.tap(find.bySemanticsLabel('Unmute'));
    await tester.pump();
    expect(socket.calls, [
      'media_player.volume_mute $_den {is_volume_muted: false}',
    ]);
    socket.calls.clear();
    tv(features: takes & ~8);
    await pump(tester, _tv);
    expect(mute(), findsNothing);
    final speaker = find.byIcon(Icons.volume_up_rounded);
    final x = tester.getCenter(speaker).dx;
    expect(x, greaterThan(tester.getRect(down()).right));
    expect(x, lessThan(tester.getRect(up()).left));
    await tester.tap(speaker, warnIfMissed: false);
    await tester.pump();
    expect(socket.calls, isEmpty);
  });

  testWidgets('a hold repeats until the finger lifts', (tester) async {
    // A hold of the card's own stays out of it.
    tv();
    await pump(tester, {
      ..._tv,
      'hold_action': {'action': 'more-info'},
    });
    for (final (button, call) in [(up(), _up), (down(), _down)]) {
      final finger = await tester.startGesture(tester.getCenter(button));
      await tester.pump(const Duration(milliseconds: 400));
      expect(socket.calls, isEmpty);
      await tester.pump(const Duration(milliseconds: 150));
      expect(socket.calls, [call]);
      for (var i = 0; i < 4; i++) {
        // A level reported meanwhile does not stop it.
        tv(level: .4 + i / 100);
        await tester.pump(const Duration(milliseconds: 210));
      }
      expect(socket.calls, List.filled(5, call));
      await finger.up();
      await tester.pump(const Duration(seconds: 1));
      expect(socket.calls, List.filled(5, call));
      expect(manager.moreInfo.value, isNull);
      socket.calls.clear();
    }
  });

  testWidgets('a hold waits for each step and ends with a refused one', (
    tester,
  ) async {
    tv();
    await pump(tester, _tv);
    Future<TestGesture> hold() async {
      final finger = await tester.startGesture(tester.getCenter(up()));
      await tester.pump(const Duration(milliseconds: 550));
      return finger;
    }

    // Home Assistant is slow: nothing piles up.
    var answer = socket.answer = Completer<void>();
    var finger = await hold();
    await tester.pump(const Duration(seconds: 3));
    expect(socket.calls, [_up]);
    socket.answer = null;
    answer.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 210));
    expect(socket.calls, [_up, _up]);
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
    socket.calls.clear();

    // An answer after the finger lifts starts nothing.
    answer = socket.answer = Completer<void>();
    finger = await hold();
    await finger.up();
    answer.complete();
    await tester.pump(const Duration(seconds: 1));
    expect(socket.calls, [_up]);
    socket.calls.clear();
    socket.answer = null;

    // Nor does a touch the system takes away.
    finger = await hold();
    await finger.cancel();
    await tester.pump(const Duration(seconds: 1));
    expect(socket.calls, [_up]);
    socket.calls.clear();

    socket.takes = false;
    finger = await hold();
    await tester.pump(const Duration(seconds: 1));
    expect(socket.calls, [_up]);
    await finger.up();
    socket.calls.clear();
    socket.takes = true;

    // The TV goes off under the finger.
    finger = await hold();
    tv(state: 'off');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(socket.calls, [_up]);
    await finger.up();
    expect(tester.takeException(), isNull);
  });

  testWidgets('they make way on a narrow card', (tester) async {
    tv();
    for (final skin in _skins) {
      for (final (screen, width, source, muted, stepped) in [
        (ScreenClass.compact, 160.0, false, true, false),
        (ScreenClass.compact, 160.0, true, false, false),
        (ScreenClass.regular, 186.0, false, true, false),
        (ScreenClass.regular, 186.0, true, false, false),
        (ScreenClass.regular, 220.0, true, true, false),
        (ScreenClass.regular, 260.0, false, true, true),
        (ScreenClass.regular, 380.0, true, true, true),
      ]) {
        await pump(
          tester,
          {..._tv, if (source) 'show_source': true},
          size: Size(width, 184),
          screen: screen,
          skin: skin,
          text: 1.3,
        );
        final reason = '$skin $width source: $source';
        expect(tester.takeException(), isNull, reason: reason);
        expect(mute(), muted ? findsOneWidget : findsNothing, reason: reason);
        expect(up(), stepped ? findsOneWidget : findsNothing, reason: reason);
        expect(down(), stepped ? findsOneWidget : findsNothing, reason: reason);
        final list = find.bySemanticsLabel('Source');
        expect(list, source ? findsOneWidget : findsNothing, reason: reason);
        if (!stepped) continue;
        // At the end of the card or before the sources, and clear of next.
        final next = tester.getRect(find.bySemanticsLabel('Next track'));
        final low = tester.getRect(down()), high = tester.getRect(up());
        expect(low.left - next.right, greaterThanOrEqualTo(next.width / 2));
        if (source) {
          final left = tester.getRect(list).left;
          expect(high.right, lessThan(left));
          expect(left - high.right, lessThan(next.width / 2));
        } else {
          // As far from the card's edge as the first button is.
          final card = tester.getRect(find.byType(DashboardCardView));
          final first = tester.getRect(find.bySemanticsLabel('Previous track'));
          expect(
            card.right - high.right,
            closeTo(first.left - card.left, 1),
            reason: reason,
          );
        }
      }
    }
  });
}
