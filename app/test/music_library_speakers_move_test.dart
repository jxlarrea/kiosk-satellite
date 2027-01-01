import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/sendspin/ma_remote_player.dart';
import 'package:kiosk_satellite/managers/sendspin/music_assistant_api.dart';
import 'package:kiosk_satellite/managers/sendspin/remote_player.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/music_library_speakers.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Speakers sheet's Playing on card and its Move music to dialog
/// (issue #1857) on a tablet, an Echo Show 5 and a phone: the name on a
/// line of its own, Group and Move under the volumes, the speakers the
/// music can move to, a move that works and one that does not. A move
/// leaves the followed player alone.

const _players = [
  {
    'player_id': 'upstairs',
    'display_name': 'Upstairs Hallway Display',
    'available': true,
  },
  {'player_id': 'kitchen', 'display_name': 'Kitchen', 'available': true},
  {'player_id': 'patio', 'display_name': 'Patio', 'available': true},
  {'player_id': 'garage', 'display_name': 'Garage', 'available': false},
  {'player_id': 'upabc123', 'display_name': 'Wall Tablet', 'available': true},
];

class _Api extends MusicAssistantApi {
  _Api(this.server) : super(baseUrl: 'ma.local', token: 't');

  final _Server server;

  @override
  Future<MusicAssistantResult> call(
    String command, {
    Map<String, Object?> args = const {},
    Duration timeout = const Duration(seconds: 15),
  }) async {
    switch (command) {
      case 'players/all':
        return MusicAssistantResult.success([
          for (final p in _players)
            {...p, ...?server.marks['${p['player_id']}']},
        ], const {});
      case 'player_queues/get_active_queue':
        return const MusicAssistantResult.success({'queue_id': 'upstairs'}, {});
      case 'players/cmd/volume_set':
        server.volumes['${args['player_id']}'] = args['volume_level'];
      case 'player_queues/transfer':
        server.sent.add(Map<String, Object?>.from(args));
        return server.refuse == null
            ? const MusicAssistantResult.success(null, {})
            : MusicAssistantResult.failure(server.refuse);
    }
    return const MusicAssistantResult.success(null, {});
  }

  @override
  Future<String?> fetchLyrics({
    required String title,
    required String artist,
    String album = '',
  }) async => null;

  @override
  Future<Map<String, Object?>?> fetchActiveQueueTrack({
    required String playerId,
  }) async => null;

  @override
  Future<bool?> groupHolds(
    String groupId,
    String clientId, {
    String ownName = '',
  }) async => false;
}

class _Server {
  final sent = <Map<String, Object?>>[];

  /// The volumes set, by player.
  final volumes = <String, Object?>{};

  /// The group the followed player is in, as the source tells it.
  RemoteGroup group = const RemoteGroup(
    selfId: 'upstairs',
    leaderId: 'upstairs',
    leaderName: 'Upstairs Hallway Display',
    leaderVolume: 45,
    members: [
      GroupMember(id: 'kitchen', name: 'Kitchen', inGroup: true, volume: 30),
      GroupMember(id: 'patio', name: 'Patio', inGroup: false),
    ],
  );

  /// More fields for a player, by its id.
  final marks = <String, Map<String, Object?>>{};
  String? refuse;
}

late _Server _server;

class _Remote extends MaRemotePlayer {
  _Remote({
    required super.baseUrl,
    required super.token,
    required super.playerId,
    required super.onSnapshot,
    required super.log,
    super.label,
    super.showInputs,
    super.showBluetooth,
  });

  @override
  void start() {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> refresh() async {}

  @override
  Future<RemoteGroup?> fetchGroup() async => _server.group;
}

Map<String, Object?> _queue() => {
  'queue_id': 'upstairs',
  'state': 'playing',
  'elapsed_time': 12.5,
  'current_item': {
    'name': 'Phoenix - After Midnight',
    'duration': 188,
    'media_item': {'name': 'After Midnight', 'duration': 188},
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('kiosk_satellite/sendspin');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late _Server server;

  Future<AppContainer> container(
    WidgetTester tester, {
    bool playing = true,
    int textScale = 100,
  }) async {
    SharedPreferences.setMockInitialValues({
      'ks.ha.url': '',
      'ks.ha.token': '',
      'ks.device.name': 'Wall Tablet',
      'ks.${defs.sendspinEnabled.key}': true,
      'ks.${defs.sendspinClientId.key}': 'abc123',
      'ks.${defs.sendspinMaUrl.key}': 'ma.local',
      'ks.${defs.sendspinMaToken.key}': 'token',
      'ks.${defs.sendspinPlayerSource.key}': 'ma',
      'ks.${defs.sendspinPlayer.key}': 'ma:upstairs',
      'ks.${defs.sendspinPlayerName.key}': 'Upstairs Hallway Display',
      'ks.${defs.libraryTextScale.key}': textScale,
    });
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    server = _server = _Server();
    final c = AppContainer();
    _Remote? remote;
    await tester.runAsync(() async {
      await c.settings.init();
      c.sendspin.apiFactory = ({required baseUrl, required token}) =>
          _Api(server);
      c.sendspin.remoteFactory =
          ({
            required baseUrl,
            required token,
            required playerId,
            required onSnapshot,
            required log,
            String label = 'remote player',
            bool showInputs = false,
            bool showBluetooth = true,
          }) => remote = _Remote(
            baseUrl: baseUrl,
            token: token,
            playerId: playerId,
            onSnapshot: onSnapshot,
            log: log,
            label: label,
            showInputs: showInputs,
            showBluetooth: showBluetooth,
          );
      await c.sendspin.init();
      await c.musicLibrary.init();
      await Future<void>.delayed(Duration.zero);
      if (playing) remote!.publishQueue(_queue());
      await Future<void>.delayed(Duration.zero);
    });
    addTearDown(() => tester.runAsync(c.sendspin.dispose));
    return c;
  }

  /// Lets the fake server answer and the routes finish moving. Never
  /// pumpAndSettle: a row that spins would keep it waiting.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> open(WidgetTester tester, AppContainer c, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSpeakersSheet(context, c, source: 'ma'),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
  }

  for (final (name, size) in [
    ('a tablet', const Size(1280, 800)),
    ('an Echo Show 5', const Size(960, 480)),
    ('a phone', const Size(390, 844)),
  ]) {
    testWidgets('the card has Group and Move under the name on $name', (
      tester,
    ) async {
      final c = await container(tester);
      await open(tester, c, size);
      expect(tester.takeException(), isNull);
      expect(find.text('Upstairs Hallway Display + 1'), findsOneWidget);
      final group = find.widgetWithText(FilledButton, 'Group');
      final move = find.widgetWithText(FilledButton, 'Move');
      expect(group, findsOneWidget);
      expect(move, findsOneWidget);
      // Side by side, the same size, below the name.
      final nameBox = tester.getRect(find.text('Upstairs Hallway Display + 1'));
      expect(tester.getRect(group).top, greaterThan(nameBox.bottom));
      expect(tester.getRect(group).top, tester.getRect(move).top);
      expect(
        tester.getSize(group).width,
        moreOrLessEquals(tester.getSize(move).width, epsilon: 1),
      );
      // No button shares the name's line any more.
      expect(find.byType(OutlinedButton), findsNothing);
    });

    testWidgets('the card holds at a Text scale of 200% on $name', (
      tester,
    ) async {
      final c = await container(tester, textScale: 200);
      await open(tester, c, size);
      expect(tester.takeException(), isNull);
      expect(find.widgetWithText(FilledButton, 'Move'), findsOneWidget);
    });

    testWidgets('a move sends one transfer and closes the sheet on $name', (
      tester,
    ) async {
      final c = await container(tester);
      await open(tester, c, size);
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Move'));
      await tester.tap(find.widgetWithText(FilledButton, 'Move'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      final dialog = find.byType(AlertDialog);
      expect(
        find.descendant(of: dialog, matching: find.text('Move music to')),
        findsOneWidget,
      );
      Finder row(String text) =>
          find.descendant(of: dialog, matching: find.text(text));
      // The speakers outside the group. Kitchen plays the music already,
      // the followed player is where it is and this device's own player
      // is offline while it follows another.
      expect(row('Wall Tablet'), findsNothing);
      expect(row('Patio'), findsOneWidget);
      expect(row('Garage'), findsOneWidget);
      expect(row('Kitchen'), findsNothing);
      expect(row('Upstairs Hallway Display'), findsNothing);
      await tester.tap(row('Patio'));
      await settle(tester);
      expect(server.sent, [
        {'source_queue_id': 'upstairs', 'target_queue_id': 'patio'},
      ]);
      // The music moved. Who is followed did not.
      expect(c.settings.get(defs.sendspinPlayer), 'ma:upstairs');
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Speakers'), findsNothing);
      expect(find.text('Music moved'), findsOneWidget);
      expect(find.text('Playing on Patio'), findsOneWidget);
      // Let the message leave.
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
    });
  }

  group('a slider for every speaker of the group (issue #2269)', () {
    Finder slider(String label) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(Row)).first,
      matching: find.byType(Slider),
    );
    double level(WidgetTester tester, String label) =>
        tester.widget<Slider>(slider(label)).value;

    testWidgets('the followed speaker that leads it has one', (tester) async {
      final c = await container(tester);
      await open(tester, c, const Size(1280, 800));
      expect(level(tester, 'Upstairs Hallway Display'), 45);
      expect(level(tester, 'Kitchen'), 30);
      await tester.tap(slider('Upstairs Hallway Display'));
      expect(server.volumes, {'upstairs': 50});
      // The levels are read again once Music Assistant has them.
      server.group = const RemoteGroup(
        selfId: 'upstairs',
        leaderId: 'upstairs',
        leaderName: 'Upstairs Hallway Display',
        leaderVolume: 52,
        members: [
          GroupMember(
            id: 'kitchen',
            name: 'Kitchen',
            inGroup: true,
            volume: 33,
          ),
        ],
      );
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(level(tester, 'Upstairs Hallway Display'), 52);
      expect(level(tester, 'Kitchen'), 33);
    });

    testWidgets('so does the leader of a followed speaker', (tester) async {
      final c = await container(tester);
      server.group = const RemoteGroup(
        selfId: 'upstairs',
        leaderId: 'kitchen',
        leaderName: 'Kitchen',
        leaderVolume: 22,
        members: [
          GroupMember(
            id: 'upstairs',
            name: 'Upstairs Hallway Display',
            inGroup: true,
            volume: 40,
          ),
        ],
      );
      await open(tester, c, const Size(1280, 800));
      // Two speakers play, so one besides the leader.
      expect(find.text('Kitchen + 1'), findsOneWidget);
      expect(level(tester, 'Upstairs Hallway Display'), 40);
      expect(find.byType(Slider), findsNWidgets(2));
    });

    testWidgets('a speaker alone has only its own', (tester) async {
      final c = await container(tester);
      server.group = const RemoteGroup(
        selfId: 'upstairs',
        leaderId: 'upstairs',
        leaderName: 'Upstairs Hallway Display',
        leaderVolume: 45,
        members: [GroupMember(id: 'patio', name: 'Patio', inGroup: false)],
      );
      await open(tester, c, const Size(1280, 800));
      expect(find.text('Upstairs Hallway Display'), findsOneWidget);
      expect(find.byType(Slider), findsNothing);
    });
  });

  for (final (name, size) in [
    ('a tablet', const Size(1280, 800)),
    ('an Echo Show 5', const Size(960, 480)),
    ('a phone', const Size(390, 844)),
  ]) {
    testWidgets('Show volume control off takes the sliders out on $name', (
      tester,
    ) async {
      final c = await container(tester);
      await tester.runAsync(() => c.settings.set(defs.libraryVolume, false));
      await open(tester, c, size);
      expect(tester.takeException(), isNull);
      expect(find.byType(Slider), findsNothing);
      // The speakers stay, to group and to move to.
      expect(find.text('Upstairs Hallway Display + 1'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Group'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Move'), findsOneWidget);
    });
  }

  group('players hidden in Music Assistant (issue #2184)', () {
    void hide() => server.marks.addAll({
      'patio': {'hide_in_ui': true},
      'garage': {'hidden': true},
      'upstairs': {'hide_in_ui': true},
    });

    testWidgets('are listed while Show hidden speakers is on', (tester) async {
      final c = await container(tester);
      hide();
      await open(tester, c, const Size(1280, 800));
      expect(c.settings.get(defs.libraryHiddenSpeakers), isTrue);
      expect(find.text('Patio'), findsOneWidget);
      expect(find.text('Garage'), findsOneWidget);
    });

    testWidgets('stay out of Other speakers and Move with it off', (
      tester,
    ) async {
      final c = await container(tester);
      hide();
      server.marks.remove('garage');
      server.marks['kitchen'] = {'hide_in_ui': true};
      await tester.runAsync(
        () => c.settings.set(defs.libraryHiddenSpeakers, false),
      );
      await open(tester, c, const Size(1280, 800));
      expect(find.text('Patio'), findsNothing);
      expect(find.text('Garage'), findsOneWidget);
      // The followed player keeps its card, hidden or not.
      expect(find.text('Upstairs Hallway Display + 1'), findsOneWidget);
      // Garage is the only speaker left and cannot play, so there is
      // nowhere to move to.
      expect(find.widgetWithText(FilledButton, 'Move'), findsNothing);
    });

    testWidgets('leave a note when nothing else is left', (tester) async {
      final c = await container(tester);
      hide();
      server.marks['kitchen'] = {'hide_in_ui': true};
      server.marks['upabc123'] = {'hide_in_ui': true};
      await tester.runAsync(() async {
        await c.settings.set(defs.libraryHiddenSpeakers, false);
        await c.settings.set(defs.sendspinEnabled, false);
      });
      await open(tester, c, const Size(1280, 800));
      expect(tester.takeException(), isNull);
      expect(find.text('No other speakers.'), findsOneWidget);
    });

    testWidgets('can still be named by a command', (tester) async {
      final c = await container(tester);
      hide();
      await tester.runAsync(() async {
        await c.settings.set(defs.libraryHiddenSpeakers, false);
        final listed = await c.commands.execute('mediaPlayers', const {
          'source': 'ma',
        });
        final rows = ((listed.data as Map)['players'] as List).cast<Map>();
        expect(
          {
            for (final r in rows)
              if (r['hidden'] == true) r['id'],
          },
          {'ma:patio', 'ma:garage', 'ma:upstairs'},
        );
        expect(
          rows.firstWhere((r) => r['id'] == 'ma:kitchen').containsKey('hidden'),
          isFalse,
        );
        final moved = await c.commands.execute('mediaPlayerMove', const {
          'player': 'Patio',
        });
        expect(moved.ok, isTrue, reason: moved.error);
      });
      expect(server.sent.single['target_queue_id'], 'patio');
    });
  });

  testWidgets('a move that fails says why and leaves the list up', (
    tester,
  ) async {
    final c = await container(tester);
    await open(tester, c, const Size(1280, 800));
    server.refuse = 'Patio is not available';
    await tester.tap(find.widgetWithText(FilledButton, 'Move'));
    await settle(tester);
    final dialog = find.byType(AlertDialog);
    await tester.tap(find.descendant(of: dialog, matching: find.text('Patio')));
    await settle(tester);
    expect(
      find.text('The music was not moved. Patio is not available'),
      findsOneWidget,
    );
    expect(dialog, findsOneWidget);
    expect(server.sent, hasLength(1));
    expect(c.settings.get(defs.sendspinPlayer), 'ma:upstairs');
    // An unavailable speaker takes no tap.
    await tester.tap(
      find.descendant(of: dialog, matching: find.text('Garage')),
      warnIfMissed: false,
    );
    await settle(tester);
    expect(server.sent, hasLength(1));
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(find.text('Speakers'), findsOneWidget);
  });

  testWidgets('nothing playing leaves Group alone on the card', (tester) async {
    final c = await container(tester, playing: false);
    await open(tester, c, const Size(1280, 800));
    expect(tester.takeException(), isNull);
    expect(find.widgetWithText(FilledButton, 'Group'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Move'), findsNothing);
  });
}
