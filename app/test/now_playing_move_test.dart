import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/managers/sendspin/music_assistant_api.dart';
import 'package:kiosk_satellite/managers/sendspin/remote_player.dart';
import 'package:kiosk_satellite/ui/screensaver_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Move music to in Now Playing's speaker menu (issue #1857): the row
/// under the group, the list of speakers it opens, a move that works and
/// one that does not.

class _Api extends MusicAssistantApi {
  _Api(this.server) : super(baseUrl: 'http://ma.local', token: 'test');

  final _Server server;

  @override
  Future<RemoteGroup?> fetchGroup(
    String playerId, {
    String ownName = '',
  }) async => RemoteGroup(
    selfId: playerId,
    leaderId: playerId,
    leaderName: ownName,
    members: const [
      GroupMember(id: 'kitchen', name: 'Kitchen', inGroup: true, volume: 30),
      GroupMember(id: 'patio', name: 'Patio', inGroup: false),
      GroupMember(
        id: 'garage',
        name: 'Garage',
        inGroup: false,
        available: false,
      ),
    ],
  );

  @override
  Future<MusicAssistantResult> call(
    String command, {
    Map<String, Object?> args = const {},
    Duration timeout = const Duration(seconds: 15),
  }) async {
    switch (command) {
      case 'player_queues/get_active_queue':
        return const MusicAssistantResult.success({'queue_id': 'uptablet'}, {});
      case 'player_queues/transfer':
        server.sent.add(Map<String, Object?>.from(args));
        return server.refuse == null
            ? const MusicAssistantResult.success(null, {})
            : MusicAssistantResult.failure(server.refuse);
    }
    return const MusicAssistantResult.success(null, {});
  }
}

class _Server {
  final sent = <Map<String, Object?>>[];
  String? refuse;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppContainer c;
  late _Server server;
  final menu = find.byKey(const ValueKey('speaker-group-menu'));
  final moveRow = find.byKey(const ValueKey('speaker-move-row'));

  /// Now Playing over the screensaver with this device's own player
  /// playing, and the speaker menu open.
  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    bool playing = true,
    bool volume = true,
  }) async {
    SharedPreferences.setMockInitialValues({
      'ks.sendspin.fullscreen_volume': volume,
      'ks.screensaver.mode': 'clock',
      'ks.sendspin.fullscreen': true,
      'ks.sendspin.fullscreen_split': true,
      'ks.sendspin.fullscreen_controls': true,
      'ks.sendspin.local_player_name': 'Wall Tablet',
      'ks.sendspin.ma_url': 'http://ma.local',
      'ks.sendspin.ma_token': 'test',
      'ks.sendspin.client_id': 'tablet',
    });
    c = AppContainer();
    await c.settings.init();
    for (final name in ['getBrightness', 'setBrightness']) {
      c.commands.register(
        Command(
          name: name,
          description: 'test brightness',
          handler: (_) async => const CommandResult.ok(0.8),
        ),
      );
    }
    c.screensaver.clock = tester.binding.clock.now;
    await c.screensaver.init();
    server = _Server();
    c.sendspin.apiFactory = ({required baseUrl, required token}) =>
        _Api(server);
    c.sendspin.artworkFetcher = (_) async => base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4AWMAAQAABQABDQottAAAAABJRU5ErkJggg==',
    );
    c.sendspin.nowPlaying.value = {
      'title': 'After Midnight',
      'artist': 'Phoenix',
      'album': 'Album',
      'artworkUrl': 'cover',
      'playing': true,
      'durationMs': 200000,
      'positionMs': 30000,
      'volume': 50,
    };
    c.sendspin.fullscreenActive.value = true;
    c.bus.publish(const SendspinNowPlayingChanged(active: true, playing: true));
    await tester.pump();
    await c.screensaver.start();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Listener(
            onPointerDown: (_) =>
                c.bus.publish(const ActivityDetected(source: 'touch')),
            child: Stack(children: [ScreensaverOverlay(container: c)]),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final pane = tester.getRect(find.byKey(const ValueKey('now-playing-pane')));
    await tester.tapAt(pane.topLeft + const Offset(8, 80));
    await tester.pump();
    if (!playing) c.sendspin.nowPlaying.value = null;
    await tester.tap(
      find.ancestor(
        of: find.byIcon(Icons.expand_more_rounded),
        matching: find.byType(InkWell),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpWidget(const SizedBox());
    await c.screensaver.dispose();
  }

  for (final size in [
    const Size(1280, 800),
    const Size(960, 480),
    const Size(390, 844),
  ]) {
    testWidgets('the row opens the speakers the music can move to at $size', (
      tester,
    ) async {
      await open(tester, size: size);
      expect(tester.takeException(), isNull);
      expect(moveRow, findsOneWidget);
      // Under the group's own rows, inside the menu.
      final kitchen = find.descendant(of: menu, matching: find.text('Kitchen'));
      expect(
        tester.getRect(moveRow).top,
        greaterThan(tester.getRect(kitchen).top),
      );
      expect(
        tester.getRect(moveRow).bottom,
        lessThanOrEqualTo(tester.getRect(menu).bottom),
      );
      await tester.tap(moveRow);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      Finder row(String text) =>
          find.descendant(of: menu, matching: find.text(text));
      expect(row('Move music to'), findsOneWidget);
      expect(
        row('The queue continues on the speaker you pick.'),
        findsOneWidget,
      );
      // Patio and the one that is off. Kitchen plays the music already.
      expect(row('Patio'), findsOneWidget);
      expect(row('Garage (offline)'), findsOneWidget);
      expect(row('Kitchen'), findsNothing);
      // Back shows the group again.
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pump();
      expect(row('Kitchen'), findsOneWidget);
      expect(moveRow, findsOneWidget);
      await close(tester);
    });
  }

  for (final volume in [true, false]) {
    testWidgets('Show volume control $volume in the speaker menu', (
      tester,
    ) async {
      await open(tester, volume: volume);
      expect(
        find.descendant(of: menu, matching: find.byType(Slider)),
        volume ? findsOneWidget : findsNothing,
      );
      // The speakers stay, to group and to move to.
      expect(
        find.descendant(of: menu, matching: find.text('Kitchen')),
        findsOneWidget,
      );
      expect(moveRow, findsOneWidget);
      await close(tester);
    });
  }

  testWidgets('a move sends one transfer, closes the menu and says so', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(moveRow);
    await tester.pump();
    await tester.tap(find.descendant(of: menu, matching: find.text('Patio')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(server.sent, [
      {'source_queue_id': 'uptablet', 'target_queue_id': 'patio'},
    ]);
    expect(menu, findsNothing);
    expect(find.text('Music moved'), findsOneWidget);
    expect(find.text('Playing on Patio'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a move that fails says why and keeps the list', (tester) async {
    await open(tester);
    server.refuse = 'Patio is not available';
    await tester.tap(moveRow);
    await tester.pump();
    await tester.tap(find.descendant(of: menu, matching: find.text('Patio')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.text('The music was not moved. Patio is not available'),
      findsOneWidget,
    );
    expect(menu, findsOneWidget);
    // A speaker that is off takes no tap.
    await tester.tap(
      find.descendant(of: menu, matching: find.text('Garage (offline)')),
      warnIfMissed: false,
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(server.sent, hasLength(1));
    await close(tester);
  });

  testWidgets('with nothing to move the menu has no such row', (tester) async {
    await open(tester, playing: false);
    expect(menu, findsOneWidget);
    expect(
      find.descendant(of: menu, matching: find.text('Kitchen')),
      findsOneWidget,
    );
    expect(moveRow, findsNothing);
    await close(tester);
  });
}
