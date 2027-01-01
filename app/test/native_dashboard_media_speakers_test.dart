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

/// The speakers of the group the kiosk's player plays in, from the Mini media
/// player card (issue #2269).
class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  final calls = <String>[];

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
    return true;
  }

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async => {'success': true, 'result': null};
}

/// The kiosk's player in the Kitchen, with the Family room in its group.
class _FakeMedia implements DashboardMedia {
  @override
  final ValueNotifier<Map<String, Object?>?> nowPlaying = ValueNotifier({
    'title': 'Teardrop',
    'playing': true,
    'groupOthers': 1,
  });
  final sent = <String>[];
  List<GroupSpeaker>? speakers = [
    speaker('kitchen', 'Kitchen', 22),
    speaker('family', 'Family room', 40),
  ];

  static GroupSpeaker speaker(
    String id,
    String name,
    int? volume, {
    bool available = true,
    bool thisDevice = false,
  }) => (
    id: id,
    name: name,
    volume: volume,
    available: available,
    thisDevice: thisDevice,
  );

  @override
  String playerName = 'Kitchen';
  @override
  bool get volumeAvailable => true;
  @override
  int? volumeLevel = 40;
  @override
  bool muted = false;
  @override
  bool grouped = true;
  @override
  bool get libraryAvailable => true;
  @override
  Future<List<GroupSpeaker>?> readSpeakers() async => speakers;
  @override
  Future<void> setSpeakerVolume(String id, int percent) async =>
      sent.add('$id $percent');
  @override
  Future<void> setVolume(int percent) async => sent.add('group $percent');
  @override
  Future<void> toggleMute() async {
    muted = !muted;
    sent.add('mute $muted');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _skins = ['default', 'glass', 'notebook', 'wood', 'linen'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late NativeDashboardManager manager;
  late _FakeMedia media;

  setUpAll(() async {
    for (final font in ['Rubik', 'Montserrat', 'PatrickHand']) {
      await (FontLoader(
        font,
      )..addFont(rootBundle.load('assets/fonts/$font.ttf'))).load();
    }
    dir = await Directory.systemTemp.createTemp('native-dashboards-speakers');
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

  tearDownAll(() async {
    manager.dispose();
    await dir.delete(recursive: true);
  });

  setUp(() {
    manager.media = media = _FakeMedia();
  });

  Future<void> pump(
    WidgetTester tester,
    Map<String, Object?> config, {
    Size size = const Size(380, 184),
    String skin = 'default',
    Brightness brightness = Brightness.dark,
    double text = 1,
    ScreenClass screen = ScreenClass.regular,
    Size view = const Size(1280, 800),
  }) async {
    tester.view.physicalSize = view;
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

  Finder button() => find.bySemanticsLabel('Speakers');
  Finder slider(String name) => find.descendant(
    of: find
        .ancestor(of: find.text(name).last, matching: find.byType(Material))
        .first,
    matching: find.byType(FeatureSlider),
  );

  Future<void> open(WidgetTester tester) async {
    await tester.tap(button());
    await tester.pumpAndSettle();
  }

  testWidgets('opens the speakers, each with its volume, in every skin', (
    tester,
  ) async {
    for (final skin in _skins) {
      for (final brightness in Brightness.values) {
        for (final view in const [
          Size(1280, 800),
          Size(960, 480),
          Size(390, 844),
        ]) {
          manager.media = media = _FakeMedia();
          await pump(
            tester,
            const {},
            skin: skin,
            brightness: brightness,
            view: view,
          );
          // How many more play with it, and no mute on the card.
          expect(find.text(' + 1'), findsOneWidget);
          expect(find.bySemanticsLabel('Mute'), findsNothing);
          await open(tester);
          expect(tester.takeException(), isNull, reason: '$skin $view');
          expect(find.text('Group'), findsOneWidget);
          expect(find.text('40%'), findsNWidgets(2));
          expect(find.text('22%'), findsOneWidget);
          // On a phone the slider is under the name.
          final name = tester.getRect(find.text('Kitchen').last);
          final bar = tester.getRect(slider('Kitchen'));
          expect(bar.height, greaterThanOrEqualTo(40));
          view.width < 400
              ? expect(bar.top, greaterThan(name.bottom))
              : expect(bar.left, greaterThan(name.right));
          await tester.tap(slider('Kitchen'));
          await tester.pump();
          expect(media.sent, ['kitchen 50']);
          await tester.tap(slider('Group'));
          await tester.pump();
          expect(media.sent.last, 'group 50');
          await tester.tap(find.bySemanticsLabel('Mute'));
          await tester.pump();
          expect(media.sent.last, 'mute true');
          expect(find.bySemanticsLabel('Unmute'), findsOneWidget);
          await tester.tap(find.byIcon(Icons.close));
          await tester.pumpAndSettle();
          expect(find.text('Group'), findsNothing);
          expect(manager.optionListOpen, isFalse);
        }
      }
    }
  });

  testWidgets('a player alone keeps its mute button', (tester) async {
    media
      ..grouped = false
      ..nowPlaying.value = {'title': 'Teardrop', 'playing': true};
    await pump(tester, const {});
    expect(button(), findsNothing);
    expect(find.text('Kitchen'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Mute'));
    await tester.pump();
    expect(media.sent, ['mute true']);
    // It comes and goes with the group.
    media
      ..grouped = true
      ..nowPlaying.value = {...?media.nowPlaying.value, 'groupOthers': 2};
    await tester.pump();
    expect(button(), findsOneWidget);
    expect(find.text(' + 2'), findsOneWidget);
  });

  testWidgets('a long name leaves the count whole', (tester) async {
    media.playerName = 'Upstairs Hallway Display';
    await pump(tester, const {}, size: const Size(240, 184));
    expect(tester.takeException(), isNull);
    final card = tester.getRect(find.byType(DashboardCardView));
    final name = tester.getRect(find.text('Upstairs Hallway Display'));
    final count = tester.getRect(find.text(' + 1'));
    expect(count.left, moreOrLessEquals(name.right, epsilon: .5));
    expect(count.right, lessThanOrEqualTo(card.right));
  });

  testWidgets('goes with the volume and the controls', (tester) async {
    for (final config in const [
      {'show_volume': false},
      {'show_controls': false},
      {'layout': 'cover'},
      {'layout': 'poster'},
    ]) {
      await pump(tester, config, size: const Size(380, 312));
      expect(button(), findsNothing, reason: '$config');
      expect(tester.takeException(), isNull);
    }
    // A card with no room for a slider still has the way to the volumes.
    await pump(tester, const {}, size: const Size(240, 184));
    expect(tester.takeException(), isNull);
    expect(button(), findsOneWidget);
  });

  testWidgets('follows what moves the volumes from elsewhere', (tester) async {
    await pump(tester, const {});
    await open(tester);
    media
      ..volumeLevel = 60
      ..speakers = [
        _FakeMedia.speaker('kitchen', 'Kitchen', 33),
        _FakeMedia.speaker('family', 'Family room', 60),
        _FakeMedia.speaker('patio', 'Patio', null),
        _FakeMedia.speaker('hall', 'Hall', 20, available: false),
      ]
      ..nowPlaying.value = {...?media.nowPlaying.value, 'groupOthers': 3};
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('33%'), findsOneWidget);
    expect(find.text('60%'), findsNWidgets(2));
    // One that takes no volume has no slider, and one that is away does
    // not take a touch.
    expect(slider('Patio'), findsNothing);
    await tester.tap(slider('Hall'), warnIfMissed: false);
    expect(media.sent, isEmpty);
  });

  testWidgets('closes once the group is gone or the dashboard is covered', (
    tester,
  ) async {
    await pump(tester, const {});
    await open(tester);
    final track = media.nowPlaying.value;
    // Between two tracks the group can be missing for a moment.
    media.grouped = false;
    media.nowPlaying.value = {'title': 'Next', 'playing': true};
    await tester.pump(const Duration(seconds: 1));
    media.grouped = true;
    media.nowPlaying.value = track;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Group'), findsOneWidget);
    media.grouped = false;
    media.nowPlaying.value = {'title': 'Next', 'playing': true};
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Group'), findsNothing);

    media.grouped = true;
    media.nowPlaying.value = track;
    await tester.pump();
    await open(tester);
    manager.closeOptionList();
    await tester.pumpAndSettle();
    expect(find.text('Group'), findsNothing);
  });

  testWidgets('says so when the speakers cannot be read', (tester) async {
    media.speakers = null;
    await pump(tester, const {});
    await open(tester);
    expect(find.text('The group could not be read.'), findsOneWidget);
    expect(slider('Group'), findsOneWidget);
  });
}
