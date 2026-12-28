import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_builder.dart';
import 'package:kiosk_satellite/managers/camera/kiosk_cameras.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/navigation/compass_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/camera_peer.dart';
import 'package:kiosk_satellite/ui/native_dashboard/cover_card.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/l10n/messages.dart';
import 'package:kiosk_satellite/ui/native_dashboard/confirm_dialog.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// A card's Kiosk Satellite action, set in its settings and run as a
/// gesture runs it, and the states a visibility condition offers.
void main() {
  late Directory dir;
  late NativeDashboardManager manager;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dashboard-actions');
    final log = Logger();
    manager = NativeDashboardManager(
      EventBus(),
      CommandRegistry(log),
      log,
      baseUrl: () => '',
      token: () => '',
      language: () => 'en',
      directory: () async => dir,
      socket: _QuietSocket(log),
    );
    await manager.init();
  });

  tearDown(() => dir.delete(recursive: true));

  testWidgets('a Kiosk Satellite action is set in the card settings', (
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
    SettingRow row(Map<String, Object?> card, String id) => cardSettings(
      context,
      card,
      h24: false,
    ).expand((g) => g.rows).firstWhere((r) => r.id == id);
    var card = <String, Object?>{'type': 'button', 'entity': 'light.desk'};
    card = row(card, 'tap_action').apply!('kiosk-action');
    expect(card['tap_action'], {'action': 'kiosk-action'});
    final kiosk = row(card, 'tap_action:kiosk');
    expect(kiosk.kind, 'kioskAction');
    expect(kiosk.parent, 'tap_action');
    card = kiosk.apply!({'type': 'calendar'});
    expect(card['tap_action'], {
      'action': 'kiosk-action',
      'kiosk_action': {'type': 'calendar'},
    });
    expect(row(card, 'tap_action').value, 'kiosk-action');
    expect(row(card, 'tap_action:kiosk').value, {'type': 'calendar'});
  });

  testWidgets('Default says what the card does by default', (tester) async {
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
    String label(Map<String, Object?> card, String key) {
      final row = cardSettings(
        context,
        card,
        h24: false,
      ).expand((g) => g.rows).firstWhere((r) => r.id == key);
      return row.options.firstWhere((o) => o.$1 == 'default').$2;
    }

    Map<String, Object?> button(String entity) => {
      'type': 'button',
      'entity': entity,
    };
    expect(label(button('light.desk'), 'tap_action'), 'Default (Toggle)');
    expect(label(button('script.movie'), 'tap_action'), 'Default (Run)');
    expect(label(button('scene.cozy'), 'tap_action'), 'Default (Run)');
    expect(label(button('button.restart'), 'tap_action'), 'Default (Press)');
    expect(
      label(button('sensor.temperature'), 'tap_action'),
      'Default (More info)',
    );
    expect(label(button('input_text.a'), 'tap_action'), 'Default (Edit value)');
    expect(label(button('number.a'), 'tap_action'), 'Default (Edit value)');
    expect(label(button('number.a'), 'hold_action'), 'Default (More info)');
    expect(label(button('light.desk'), 'hold_action'), 'Default (More info)');
    // A Mini media player opens the kiosk's player, or its own's more info.
    expect(
      label({'type': 'mini-media-player'}, 'tap_action'),
      'Default (Open Now Playing)',
    );
    expect(
      label({'type': 'mini-media-player'}, 'hold_action'),
      'Default (Nothing)',
    );
    expect(
      label({
        'type': 'mini-media-player',
        'entity': 'media_player.den',
      }, 'tap_action'),
      'Default (More info)',
    );
    // A Light card's controls are on it: a tap opens more info.
    expect(
      label({'type': 'light', 'entity': 'light.desk'}, 'tap_action'),
      'Default (More info)',
    );
    expect(label({'type': 'picture'}, 'tap_action'), 'Default (Nothing)');
    expect(label({'type': 'picture'}, 'hold_action'), 'Default (Nothing)');
  });

  testWidgets('a card takes a background color of its own', (tester) async {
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
    // Every card but a Heading offers it.
    SettingRow? row(String type) =>
        cardSettings(context, {'type': type}, h24: false)
            .expand((g) => g.rows)
            .where((r) => r.id == 'background_color')
            .firstOrNull;
    for (final type in ['tile', 'entities', 'clock', 'mini-media-player']) {
      expect(row(type)?.kind, 'color', reason: type);
    }
    expect(row('heading'), isNull);
    expect(row('tile')!.apply!('#ff0000')['background_color'], '#ff0000');
    // The card takes the color, and text that reads on it.
    const amber = Color(0xFFFFC107);
    const navy = Color(0xFF1E3A8A);
    final plain = DashboardTheme.of(context);
    final onAmber = plain.onCard(amber);
    expect(onAmber.card, amber);
    expect(onAmber.cardDecoration(12).color, amber);
    expect(onAmber.text.computeLuminance(), lessThan(.1));
    expect(plain.onCard(navy).text, const Color(0xFFFFFFFF));
    expect(onAmber.controls.fill, isNot(plain.controls.fill));
    // Glass stays glass, and Notebook fills inside its ink.
    final glass = DashboardTheme.of(context, id: 'glass').onCard(amber);
    final tint = glass.cardDecoration(12).gradient as LinearGradient;
    expect(tint.colors.last.r, amber.r);
    expect(tint.colors.last.a, lessThan(1));
    // Wood is stained: the card has no box of its own, and its lettering
    // is the ink that reads on the stain.
    final wood = DashboardTheme.of(context, id: 'wood');
    expect(wood.onCard(amber).cardDecoration(12).color, isNull);
    expect(wood.onCard(amber).ownFill, amber);
    expect(wood.onCard(amber).text.computeLuminance(), lessThan(.1));
    expect(wood.onCard(navy).text.computeLuminance(), greaterThan(.7));
    expect(wood.onCard(navy).daylight, wood.daylight);
    // Notebook colors it in with marker inside the ink, which stays the
    // notebook's where it reads and takes the paper's where it does not.
    final notebook = DashboardTheme.of(context, id: 'notebook');
    expect(notebook.onCard(amber).card, amber);
    expect(notebook.onCard(amber).cardDecoration(12).color, isNull);
    expect(notebook.onCard(amber).text, notebook.text);
    expect(notebook.onCard(navy).text, notebook.background);
    // The same on the dark page, where the ink is the light one: it stays
    // on red and navy, and yellow and amber take the page's dark color.
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    // The app's theme fades from light to dark.
    await tester.pumpAndSettle();
    final night = DashboardTheme.of(context, id: 'notebook');
    expect(night.text.computeLuminance(), greaterThan(.5));
    expect(night.onCard(const Color(0xFFE53935)).text, night.text);
    expect(night.onCard(navy).text, night.text);
    expect(night.onCard(const Color(0xFFFFEB3B)).text, night.background);
    expect(night.onCard(amber).text, night.background);
  });

  test(
    'a Cover card opens its more info, the way it says the cover opens',
    () async {
      expect(defaultTapKind('cover', 'cover.blinds'), 'more-info');
      // A Vacuum card too, and a tile of a vacuum, which a stray tap must
      // not start.
      expect(defaultTapKind('vacuum', 'vacuum.robo'), 'more-info');
      expect(defaultTapKind('tile', 'vacuum.robo'), 'more-info');
      // A tile of a cover still toggles it.
      expect(defaultTapKind('tile', 'cover.blinds'), 'toggle');
      expect(coverOpens(null), 'left');
      expect(coverOpens('up'), 'up');
      expect(coverOpens('sideways'), 'left');
      expect(coverOpenIcon(null, 'right'), 'mdi:arrow-expand-horizontal');
      expect(coverCloseIcon(null, 'left'), 'mdi:arrow-collapse-horizontal');
      expect(coverCloseIcon(null, 'up'), 'mdi:arrow-down');
      // Unset, the buttons keep Home Assistant's by device class.
      expect(coverOpenIcon(null), 'mdi:arrow-up');
      expect(withCoverOpens({'action': 'more-info'}, 'both'), {
        'action': 'more-info',
        'cover_opens': 'both',
      });
      expect(withCoverOpens({'action': 'toggle'}, 'both'), {
        'action': 'toggle',
      });
      await manager.runAction({
        'action': 'more-info',
        'cover_opens': 'down',
      }, entity: 'cover.blinds');
      expect(manager.moreInfo.value, 'cover.blinds');
      expect(manager.moreInfoOpens, 'down');
      manager.showMoreInfo('cover.other');
      expect(manager.moreInfoOpens, isNull);
    },
  );

  test('Compass holds as many native dashboards as it has room for', () {
    final a = CompassView.fromJson({
      'kind': 'native_dashboard',
      'path': 'home',
    });
    final b = CompassView.fromJson({'kind': 'native_dashboard', 'path': 'den'});
    expect(a?.isNative, isTrue);
    expect(a?.toJson(), {'kind': 'native_dashboard', 'path': 'home'});
    // One without a dashboard is no view.
    expect(CompassView.fromJson({'kind': 'native_dashboard'}), isNull);
    final layout = CompassLayout.decode(
      '{"center": {"kind": "dashboard", "path": ""}, '
      '"right": [{"kind": "native_dashboard", "path": "home"}, '
      '{"kind": "native_dashboard", "path": "den"}], '
      '"left": [{"kind": "native_dashboard", "path": "home"}]}',
    );
    expect(layout.right, [a, b]);
    // The same dashboard goes in once.
    expect(layout.left.where((v) => v.isNative), isEmpty);
    expect(layout.holds(a!), isTrue);
    expect(
      layout.holds(const CompassView('native_dashboard', path: 'x')),
      isFalse,
    );
  });

  test('a dashboard records the screen it was made on', () {
    final doc = createdOn(
      blankDashboard(title: 'Hall', path: 'hall'),
      const Size(787.4, 393),
    );
    expect(doc['created_size'], {'width': 787, 'height': 393});
    expect(
      createdOn(
        blankDashboard(title: 'Hall', path: 'hall'),
        null,
      ).containsKey('created_size'),
      isFalse,
    );
  });

  test('a Kiosk Satellite action runs as a gesture does', () async {
    final ran = <Map<String, Object?>>[];
    manager.runKioskAction = (a) async {
      ran.add(a);
      return const CommandResult.ok();
    };
    await manager.runAction({
      'action': 'kiosk-action',
      'kiosk_action': {'type': 'screensaver'},
    });
    // One with no action chosen yet does nothing.
    await manager.runAction({'action': 'kiosk-action'});
    expect(ran, [
      {'type': 'screensaver'},
    ]);
  });

  testWidgets('an action is set to ask before it runs', (tester) async {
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
    List<SettingRow> rows(Map<String, Object?> card) =>
        cardSettings(context, card, h24: false).expand((g) => g.rows).toList();
    SettingRow row(Map<String, Object?> card, String id) =>
        rows(card).firstWhere((r) => r.id == id);
    bool has(Map<String, Object?> card, String id) =>
        rows(card).any((r) => r.id == id);
    var card = <String, Object?>{'type': 'button', 'entity': 'lock.front'};
    // Default and Nothing have no action to carry the question.
    expect(has(card, 'tap_action:confirm'), isFalse);
    expect(
      has(row(card, 'tap_action').apply!('none'), 'tap_action:confirm'),
      isFalse,
    );
    card = row(card, 'tap_action').apply!('toggle');
    final ask = row(card, 'tap_action:confirm');
    expect(ask.kind, 'switch');
    expect(ask.parent, 'tap_action');
    expect(ask.title, 'Ask to confirm');
    expect(ask.value, isFalse);
    expect(has(card, 'tap_action:question'), isFalse);
    // On is Home Assistant's `confirmation: true`, with the app's question.
    card = ask.apply!(true);
    expect(card['tap_action'], {'action': 'toggle', 'confirmation': true});
    final question = row(card, 'tap_action:question');
    expect(question.kind, 'text');
    expect(question.value, '');
    expect(question.placeholder, 'Are you sure?');
    card = question.apply!(' Unlock the front door? ');
    expect(card['tap_action'], {
      'action': 'toggle',
      'confirmation': {'text': 'Unlock the front door?'},
    });
    expect(row(card, 'tap_action:question').value, 'Unlock the front door?');
    // An emptied question goes back to the app's, and off takes it away.
    expect(row(card, 'tap_action:question').apply!('')['tap_action'], {
      'action': 'toggle',
      'confirmation': true,
    });
    expect(row(card, 'tap_action:confirm').apply!(false)['tap_action'], {
      'action': 'toggle',
    });
    // More info on the entity's history is an action too.
    final hold = row(card, 'hold_action');
    expect(hold.options, contains(('history', 'History')));
    expect(hold.apply!('history')['hold_action'], {'action': 'history'});
    // Hold has its own.
    card = row(card, 'hold_action').apply!('more-info');
    expect(row(card, 'hold_action:confirm').value, isFalse);
    expect(row(card, 'tap_action:confirm').value, isTrue);
  });

  test('an action with a confirmation runs once it is confirmed', () async {
    final ran = <Map<String, Object?>>[];
    manager.runKioskAction = (a) async {
      ran.add(a);
      return const CommandResult.ok();
    };
    Future<bool> run(Object? confirmation) => manager.runAction({
      'action': 'kiosk-action',
      'kiosk_action': {'type': 'calendar'},
      'confirmation': ?confirmation,
    });
    // Nothing to ask, or `confirmation: false`: it runs at once.
    expect(await run(null), isTrue);
    expect(await run(false), isTrue);
    expect(manager.confirmation.value, isNull);
    expect(ran, hasLength(2));
    // `true` asks the app's question and waits for the answer.
    var done = run(true);
    expect(manager.confirmation.value!.text, isNull);
    await Future<void>.delayed(Duration.zero);
    expect(ran, hasLength(2));
    manager.answerConfirmation(true);
    expect(await done, isTrue);
    expect(manager.confirmation.value, isNull);
    expect(ran, hasLength(3));
    // Its own question, refused: nothing runs.
    done = run({'text': ' Lock all doors? '});
    expect(manager.confirmation.value!.text, 'Lock all doors?');
    manager.answerConfirmation(false);
    expect(await done, isFalse);
    expect(ran, hasLength(3));
    // A second question takes the place of one still up, which is refused.
    final first = run(true);
    final second = run({'text': 'Again?'});
    expect(await first, isFalse);
    expect(manager.confirmation.value!.text, 'Again?');
    // An answer meant for a question that is gone is ignored.
    final stale = manager.confirmation.value!;
    manager.answerConfirmation(true);
    expect(await second, isTrue);
    expect(ran, hasLength(4));
    final third = run(true);
    manager.answerConfirmation(true, stale);
    expect(manager.confirmation.value, isNotNull);
    // Another view takes the question down unanswered.
    manager.viewPath.value = 'elsewhere';
    expect(await third, isFalse);
    expect(manager.confirmation.value, isNull);
    expect(ran, hasLength(4));
  });

  test('a video call link on a card calls the kiosk', () async {
    // The gesture path refuses a video call (issue #1350), so a card's
    // tap must reach the command itself (issue #1926).
    final ran = <Map<String, Object?>>[];
    manager.runKioskAction = (a) async {
      ran.add(a);
      return const CommandResult.fail('needs a tap on the kiosk');
    };
    final called = <String>[];
    manager.commands.register(
      Command(
        name: 'intercomVideoCall',
        description: '',
        handler: (p) async {
          called.add('${p['id']}');
          return const CommandResult.ok();
        },
      ),
    );
    await manager.runAction({
      'action': 'navigate',
      'navigation_path': 'ks://intercom/kitchen/video',
    });
    await manager.runAction({
      'action': 'kiosk-action',
      'kiosk_action': {'type': 'intercom_video_call', 'kioskId': 'hall'},
    });
    expect(called, ['kitchen', 'hall']);
    expect(ran, isEmpty);
    // An audio call still runs as a gesture does.
    await manager.runAction({
      'action': 'navigate',
      'navigation_path': 'ks://intercom/kitchen',
    });
    expect(ran.single, {'type': 'intercom_call', 'kioskId': 'kitchen'});
    expect(called, hasLength(2));
  });

  test('a plugin link on a card runs the command with its arguments', () async {
    // The gesture path carries no arguments and tells of every run, so a
    // card's link goes to the command itself, as a page's link does.
    final gestures = <Map<String, Object?>>[];
    manager.runKioskAction = (a) async {
      gestures.add(a);
      return const CommandResult.ok();
    };
    final ran = <Map<String, Object?>>[];
    var fails = false;
    manager.commands.register(
      Command(
        name: 'runPluginCommand',
        description: '',
        handler: (p) async {
          ran.add(Map.of(p));
          return fails
              ? const CommandResult.fail('Enable the plugin first')
              : const CommandResult.ok();
        },
      ),
    );
    final told = <GestureActionCompleted>[];
    final sub = manager.bus.on<GestureActionCompleted>().listen(told.add);
    addTearDown(sub.cancel);
    await manager.runAction({
      'action': 'navigate',
      'navigation_path': 'ks://plugin/chores/rename/a1/Hooks%2F2%20for%20it',
    });
    await manager.runAction({
      'action': 'navigate',
      'navigation_path': 'ks://plugin/chores/refresh',
    });
    expect(ran, [
      {
        'id': 'chores',
        'command': 'rename',
        'args': ['a1', 'Hooks/2 for it'],
      },
      {'id': 'chores', 'command': 'refresh'},
    ]);
    await Future<void>.delayed(Duration.zero);
    // It ran: what the plugin shows says so, and no toast does.
    expect(told, isEmpty);
    expect(gestures, isEmpty);
    // A command that did not run says why.
    fails = true;
    await manager.runAction({
      'action': 'navigate',
      'navigation_path': 'ks://plugin/chores/refresh',
    });
    await Future<void>.delayed(Duration.zero);
    expect(told.single.ok, isFalse);
    expect(told.single.error, 'Enable the plugin first');
    expect(told.single.action['type'], 'plugin_action');
    // A Kiosk Satellite action set on a card still runs as a gesture.
    await manager.runAction({
      'action': 'kiosk-action',
      'kiosk_action': {
        'type': 'plugin_action',
        'pluginId': 'chores',
        'command': 'refresh',
      },
    });
    expect(gestures.single['command'], 'refresh');
  });

  testWidgets('a question nobody answers goes away', (tester) async {
    var ran = 0;
    manager.runKioskAction = (a) async {
      ran++;
      return const CommandResult.ok();
    };
    bool? answer;
    unawaited(
      manager
          .runAction({
            'action': 'kiosk-action',
            'kiosk_action': {'type': 'calendar'},
            'confirmation': true,
          })
          .then((ok) => answer = ok),
    );
    await tester.pump(
      NativeDashboardManager.confirmationTimeout - const Duration(seconds: 1),
    );
    expect(manager.confirmation.value, isNotNull);
    await tester.pump(const Duration(seconds: 2));
    expect(manager.confirmation.value, isNull);
    expect(answer, isFalse);
    expect(ran, 0);
  });

  testWidgets('the confirmation dialog asks and answers', (tester) async {
    var ran = 0;
    manager.runKioskAction = (a) async {
      ran++;
      return const CommandResult.ok();
    };
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: NativeConfirmLayer(manager: manager)),
      ),
    );
    void ask(Object confirmation) => unawaited(
      manager.runAction({
        'action': 'kiosk-action',
        'kiosk_action': {'type': 'calendar'},
        'confirmation': confirmation,
      }),
    );
    expect(find.text('Confirm'), findsNothing);
    ask(true);
    await tester.pump();
    expect(find.text('Are you sure?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(find.text('Are you sure?'), findsNothing);
    expect(ran, 0);
    ask({'text': 'Lock all doors?'});
    await tester.pump();
    expect(find.text('Lock all doors?'), findsOneWidget);
    expect(find.text('Are you sure?'), findsNothing);
    await tester.tap(find.text('Confirm'));
    await tester.pump();
    expect(find.text('Lock all doors?'), findsNothing);
    expect(ran, 1);
    // A tap outside the dialog leaves it unanswered.
    ask(true);
    await tester.pump();
    await tester.tapAt(const Offset(5, 5));
    await tester.pump();
    expect(manager.confirmation.value, isNull);
    expect(ran, 1);
    expect(tester.takeException(), isNull);
  });

  test('an action with an input waits for its answer', () async {
    // A text: the answer is what was typed.
    var asked = manager.askInput({
      'type': 'text',
      'title': ' New item ',
      'placeholder': 'Milk',
      'value': 'Eggs',
      'max_length': 40,
    });
    var question = manager.confirmation.value!;
    expect(question.text, 'New item');
    expect(question.input!.type, 'text');
    expect(question.input!.value, 'Eggs');
    expect(question.input!.placeholder, 'Milk');
    expect(question.input!.maxLength, 40);
    expect(question.input!.required, isTrue);
    manager.answerConfirmation(true, question, 'Bread');
    expect((await asked)!.value, 'Bread');
    expect(manager.confirmation.value, isNull);
    // Left unanswered: no answer, so no action.
    asked = manager.askInput({'type': 'date'});
    question = manager.confirmation.value!;
    expect(question.text, isNull);
    expect(question.input!.hasDate, isTrue);
    expect(question.input!.hasTime, isFalse);
    manager.answerConfirmation(false);
    expect(await asked, isNull);
    // A date that was cleared answers with null.
    asked = manager.askInput({'type': 'date', 'clear': true});
    expect(manager.confirmation.value!.input!.clear, isTrue);
    manager.answerConfirmation(true, manager.confirmation.value);
    final cleared = await asked;
    expect(cleared, isNotNull);
    expect(cleared!.value, isNull);
    // No type is a text. A type nobody knows asks nothing.
    asked = manager.askInput({});
    expect(manager.confirmation.value!.input!.isText, isTrue);
    manager.answerConfirmation(false);
    expect(await asked, isNull);
    expect(await manager.askInput({'type': 'color'}), isNull);
    expect(manager.confirmation.value, isNull);
    // Another view takes the question down unanswered.
    asked = manager.askInput({'type': 'datetime'});
    expect(manager.confirmation.value!.input!.hasTime, isTrue);
    manager.viewPath.value = 'elsewhere again';
    expect(await asked, isNull);
  });

  test('an input reads the time it starts on', () {
    expect(inputTime('2026-12-14'), DateTime(2026, 12, 14));
    expect(inputTime('2026-12-14T14:30:00'), DateTime(2026, 12, 14, 14, 30));
    expect(
      inputTime('2026-12-14T14:30:00Z'),
      DateTime.utc(2026, 12, 14, 14, 30).toLocal(),
    );
    final clock = inputTime('07:05')!;
    expect((clock.hour, clock.minute), (7, 5));
    expect(inputTime('7:05:30')!.hour, 7);
    expect(inputTime('25:00'), isNull);
    expect(inputTime(1797258600), inputTime(1797258600000));
    expect(inputTime('soon'), isNull);
    expect(inputTime(null), isNull);
    expect(ActionInput.dateText(DateTime(2026, 3, 4)), '2026-03-04');
    expect(ActionInput.timeText(7, 5), '07:05');
    final input = ActionInput.of({
      'type': 'date',
      'min': '2026-12-01T10:00:00',
      'max': '2026-12-31',
      'required': false,
      'max_length': 100000,
    })!;
    expect(input.min, DateTime(2026, 12));
    expect(input.max, DateTime(2026, 12, 31));
    expect(input.required, isFalse);
    expect(input.maxLength, 4096);
  });

  testWidgets('typing keeps an input dialog up', (tester) async {
    final touches = <ActivityDetected>[];
    final sub = manager.bus.on<ActivityDetected>().listen(touches.add);
    addTearDown(sub.cancel);
    Object? answer = 'none';
    unawaited(manager.askInput({'type': 'text'}).then((a) => answer = a));
    final question = manager.confirmation.value!;
    await tester.pump(
      NativeDashboardManager.confirmationTimeout - const Duration(seconds: 1),
    );
    manager.confirmationTouched(question);
    await tester.pump(const Duration(seconds: 2));
    // A minute from the last key, not from the tap that asked.
    expect(manager.confirmation.value, question);
    expect(touches, hasLength(1));
    await tester.pump(NativeDashboardManager.confirmationTimeout);
    expect(manager.confirmation.value, isNull);
    expect(answer, isNull);
  });

  testWidgets('the input dialog takes a text', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: NativeConfirmLayer(manager: manager)),
      ),
    );
    InputAnswer? answer;
    var answered = false;
    void ask(Map<String, Object?> input) {
      answered = false;
      unawaited(
        manager.askInput(input).then((a) {
          answer = a;
          answered = true;
        }),
      );
    }

    ask({'type': 'text', 'title': 'New item', 'placeholder': 'Milk'});
    await tester.pump();
    expect(find.text('New item'), findsOneWidget);
    expect(find.text('Milk'), findsOneWidget);
    // Nothing typed: Confirm does nothing.
    await tester.tap(find.byKey(const ValueKey('input-confirm')));
    await tester.pump();
    expect(answered, isFalse);
    await tester.enterText(find.byKey(const ValueKey('input-text')), ' Bread ');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('input-confirm')));
    await tester.pump();
    expect(answered, isTrue);
    expect(answer!.value, 'Bread');
    expect(find.text('New item'), findsNothing);
    // It starts on the text it is given and cuts what is too long.
    ask({'type': 'text', 'value': 'Eggs', 'max_length': 6});
    await tester.pump();
    expect(find.text('Eggs'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('input-text')),
      'Twelve eggs',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(answer!.value, 'Twelve');
    // A text that may be empty confirms with nothing typed.
    ask({'type': 'text', 'value': 'Old note', 'required': false});
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('input-text')), '');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('input-confirm')));
    await tester.pump();
    expect(answer!.value, '');
    // Cancel leaves it.
    ask({'type': 'text'});
    await tester.pump();
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(answered, isTrue);
    expect(answer, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the input dialog picks a date and a time', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: NativeConfirmLayer(manager: manager)),
      ),
    );
    InputAnswer? answer;
    var answered = false;
    void ask(Map<String, Object?> input) {
      answered = false;
      unawaited(
        manager.askInput(input).then((a) {
          answer = a;
          answered = true;
        }),
      );
    }

    // A date starts on the day it is given.
    ask({'type': 'date', 'title': 'Due date', 'value': '2026-12-14'});
    await tester.pump();
    expect(find.text('Due date'), findsOneWidget);
    expect(find.byKey(const ValueKey('input-date')), findsOneWidget);
    expect(find.byKey(const ValueKey('input-hour')), findsNothing);
    expect(find.byKey(const ValueKey('input-clear')), findsNothing);
    await tester.tap(find.text('20'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('input-confirm')));
    await tester.pump();
    expect(answer!.value, '2026-12-20');
    // Clear, where the input offers it, answers with null.
    ask({'type': 'date', 'value': '2026-12-14', 'clear': true});
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('input-clear')));
    await tester.pump();
    expect(answered, isTrue);
    expect(answer, isNotNull);
    expect(answer!.value, isNull);
    // A day outside the days offered opens on the nearest one.
    ask({'type': 'date', 'value': '2026-11-02', 'min': '2026-12-10'});
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('input-confirm')));
    await tester.pump();
    expect(answer!.value, '2026-12-10');
    // A time steps its hour by one and its minute by fives.
    ask({'type': 'time', 'value': '14:31'});
    await tester.pump();
    expect(find.byKey(const ValueKey('input-date')), findsNothing);
    expect(find.text('14'), findsOneWidget);
    expect(find.text('31'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('input-hour-up')));
    await tester.tap(find.byKey(const ValueKey('input-minute-up')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('input-confirm')));
    await tester.pump();
    expect(answer!.value, '15:35');
    // Down goes to the five under a minute between two, and around the
    // clock at its ends.
    ask({'type': 'time', 'value': '00:31'});
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('input-hour-down')));
    await tester.tap(find.byKey(const ValueKey('input-minute-down')));
    await tester.pump();
    expect(find.text('23'), findsOneWidget);
    expect(find.text('30'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('input-minute-down')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('input-confirm')));
    await tester.pump();
    expect(answer!.value, '23:25');
    // A time that is none cannot be confirmed.
    ask({'type': 'time', 'value': '08:00'});
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('input-hour')), '31');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('input-confirm')));
    await tester.pump();
    expect(answered, isFalse);
    await tester.enterText(find.byKey(const ValueKey('input-hour')), '9');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('input-confirm')));
    await tester.pump();
    expect(answer!.value, '09:00');
    // A date and a time answer as one.
    ask({'type': 'datetime', 'value': '2026-12-14T23:55:00'});
    await tester.pump();
    expect(find.byKey(const ValueKey('input-date')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('input-minute-up')));
    await tester.tap(find.byKey(const ValueKey('input-minute-up')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('input-confirm')));
    await tester.tap(find.byKey(const ValueKey('input-confirm')));
    await tester.pump();
    expect(answer!.value, '2026-12-14T23:00:00');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the input dialog fits small and large screens', (tester) async {
    // Set KS_INPUT_REVIEW_DIR to keep a picture of each dialog.
    final review = Platform.environment['KS_INPUT_REVIEW_DIR'];
    await tester.runAsync(() async {
      await (FontLoader(
        'Rubik',
      )..addFont(rootBundle.load('assets/fonts/Rubik.ttf'))).load();
      final icons = File(
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/'
        'material_fonts/MaterialIcons-Regular.otf',
      );
      if (review != null && icons.existsSync()) {
        final bytes = await icons.readAsBytes();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
    });
    addTearDown(tester.view.reset);
    addTearDown(() => manager.themeId.value = 'default');
    final key = GlobalKey();
    const inputs = <String, Map<String, Object?>>{
      'text': {
        'type': 'text',
        'title': 'New item',
        'placeholder': 'Hook for dustpan',
      },
      'date': {
        'type': 'date',
        'title': 'Due date of Green gobbler',
        'value': '2026-12-14',
        'clear': true,
      },
      'time': {'type': 'time', 'title': 'Remind at', 'value': '14:31'},
      'datetime': {
        'type': 'datetime',
        'title': 'Due',
        'value': '2026-12-14T14:31:00',
        'clear': true,
      },
    };
    for (final (size, name) in const [
      // An Echo Show 5, a phone, an Echo Show 8 and a tablet.
      (Size(787, 393), 'show5'),
      (Size(390, 844), 'phone'),
      (Size(1024, 600), 'show8'),
      (Size(1280, 800), 'tablet'),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      for (final skin in const [
        'default',
        'notebook',
        'glass',
        'wood',
        'linen',
      ]) {
        for (final brightness in Brightness.values) {
          manager.themeId.value = skin;
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildTheme(brightness),
              home: RepaintBoundary(
                key: key,
                child: Scaffold(
                  backgroundColor: brightness == Brightness.dark
                      ? const Color(0xFF101418)
                      : const Color(0xFFE8ECF0),
                  body: NativeConfirmLayer(manager: manager),
                ),
              ),
            ),
          );
          // The app's theme eases from the one before.
          await tester.pump(const Duration(seconds: 1));
          for (final MapEntry(key: type, value: input) in inputs.entries) {
            unawaited(manager.askInput(input));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 300));
            await tester.pump(const Duration(milliseconds: 300));
            final what = '$name $skin ${brightness.name} $type';
            expect(tester.takeException(), isNull, reason: what);
            // Confirm is on screen, or a scroll away where the screen is
            // too short for the dialog.
            final confirm = find.byKey(const ValueKey('input-confirm'));
            await tester.ensureVisible(confirm);
            await tester.pump();
            expect(
              Offset.zero & size,
              (Rect screen) => screen.contains(tester.getCenter(confirm)),
              reason: what,
            );
            if (review != null) {
              await tester.drag(
                find.byType(SingleChildScrollView).first,
                const Offset(0, 2000),
              );
              await tester.pump();
              await tester.runAsync(() async {
                final image =
                    await (key.currentContext!.findRenderObject()!
                            as RenderRepaintBoundary)
                        .toImage();
                final data = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                await File(
                  '$review/$name-$skin-${brightness.name}-$type.png',
                ).writeAsBytes(data!.buffer.asUint8List());
                image.dispose();
              });
            }
            manager.answerConfirmation(false);
            await tester.pump();
          }
        }
      }
    }
    expect(tester.takeException(), isNull);
  });

  test('a condition offers the states Home Assistant names', () {
    manager.words.value = {
      'component.switch.entity_component._.state.on': 'Encendido',
      'component.switch.entity_component._.state.off': 'Apagado',
      'component.binary_sensor.entity_component._.state.on': 'On',
      'component.binary_sensor.entity_component._.state.off': 'Off',
      'component.binary_sensor.entity_component.door.state.on': 'Abierta',
      'component.binary_sensor.entity_component.door.state.off': 'Cerrada',
      'component.binary_sensor.entity_component.window.state.on': 'Ventana',
      // An attribute's states are not the entity's.
      'component.climate.entity_component._.state_attributes.hvac_action.state.cooling':
          'Enfriando',
    };
    manager.entities.applyCompressed({
      'a': {
        'binary_sensor.front_door': {
          's': 'off',
          'a': {'device_class': 'door'},
        },
        'select.mode': {
          's': 'eco',
          'a': {
            'options': ['eco', 'comfort'],
          },
        },
        'sensor.temperature': {'s': '21.5', 'a': <String, Object?>{}},
        // A template switch with a word of its own.
        'switch.alerts': {'s': 'none', 'a': <String, Object?>{}},
      },
    });
    expect(manager.knownStates('switch.lamp'), [
      ('on', 'Encendido'),
      ('off', 'Apagado'),
      ('unavailable', 'Unavailable'),
      ('unknown', 'Unknown'),
    ]);
    expect(manager.knownStates('binary_sensor.front_door').take(2).toList(), [
      ('on', 'Abierta'),
      ('off', 'Cerrada'),
    ]);
    expect(
      manager.knownStates('select.mode').map((s) => s.$1).take(2).toList(),
      ['eco', 'comfort'],
    );
    // The state it has now joins the ones Home Assistant names (#1775).
    expect(manager.knownStates('switch.alerts').map((s) => s.$1), [
      'on',
      'off',
      'none',
      'unavailable',
      'unknown',
    ]);
    // Free states are typed.
    expect(manager.knownStates('sensor.temperature'), isEmpty);
    expect(manager.knownStates('climate.office'), isEmpty);
  });

  testWidgets('a Camera card picks one of the kiosk cameras', (tester) async {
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
    manager.cameras = _Cameras();
    List<SettingRow> rows(Map<String, Object?> card) => cardSettings(
      context,
      card,
      h24: false,
      manager: manager,
    ).expand((g) => g.rows).toList();
    SettingRow row(Map<String, Object?> card, String id) =>
        rows(card).firstWhere((r) => r.id == id);
    var card = <String, Object?>{
      'type': 'picture-entity',
      'entity': 'camera.porch',
    };
    // A Home Assistant camera until a kiosk camera is picked.
    expect(row(card, 'camera').value, '');
    expect(row(card, 'camera').options.map((o) => o.$1), ['door', 'yard', '']);
    expect(rows(card).any((r) => r.id == 'entity'), isTrue);
    expect(rows(card).any((r) => r.id == 'show_state'), isTrue);
    // A kiosk camera plays live and has no entity or state.
    card = row(card, 'camera').apply!('door');
    expect(card['camera'], 'door');
    // What it plays goes with it, for the other kiosks of a fleet.
    expect(card['camera_source'], 'ha:camera.front_door');
    expect(card['camera_view'], 'live');
    expect(card.containsKey('entity'), isFalse);
    expect(rows(card).any((r) => r.id == 'entity'), isFalse);
    expect(rows(card).any((r) => r.id == 'show_state'), isFalse);
    // Another kiosk of the fleet has the same camera under its own id: the
    // select shows it, with no stray entry for the id it lacks.
    final shared = {...card, 'camera': 'b0b0'};
    expect(row(shared, 'camera').value, 'door');
    expect(row(shared, 'camera').options.map((o) => o.$1), [
      'door',
      'yard',
      '',
    ]);
    // A tap opens the camera full screen until the card sets its own.
    expect(defaultTapKind('picture-entity', null), 'fullscreen');
    expect(defaultTapKind('picture-entity', 'camera.porch'), 'fullscreen');
    expect(
      tapAction(DashboardCard.fromJson(card, ''), null),
      isNull,
      reason: 'the card opens full screen on its own',
    );
    expect(
      row(card, 'tap_action').options.first.$2,
      contains(l10n(context).nativeDashboardsFullScreen),
    );
    // The full screen button is on until turned off.
    expect(row(card, 'show_fullscreen').value, isTrue);
    card = row(card, 'show_fullscreen').apply!(false);
    expect(card['show_fullscreen'], isFalse);
    card = row(card, 'show_fullscreen').apply!(true);
    expect(card.containsKey('show_fullscreen'), isFalse);
    // The protocol label is off until turned on.
    expect(row(card, 'show_protocol').value, isFalse);
    card = row(card, 'show_protocol').apply!(true);
    expect(card['show_protocol'], isTrue);
    // Back to a Home Assistant camera.
    card = row(card, 'camera').apply!('');
    expect(card.containsKey('camera'), isFalse);
    expect(card.containsKey('camera_source'), isFalse);
    expect(rows(card).any((r) => r.id == 'entity'), isTrue);
    // Without kiosk cameras there is nothing to pick.
    manager.cameras = null;
    expect(rows(card).any((r) => r.id == 'camera'), isFalse);
  });

  testWidgets('Markdown and Template cards take templates in their settings', (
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
    List<SettingRow> group(Map<String, Object?> card, String key) =>
        cardSettings(
          context,
          card,
          h24: false,
          manager: manager,
        ).firstWhere((g) => g.key == key).rows;
    // A Template card: the entity first, then its lines, each a template,
    // and how often the ones that read the time are rendered again.
    var card = <String, Object?>{'type': 'template'};
    final general = group(card, 'general');
    expect(general.map((r) => r.id), [
      'entity',
      'primary',
      'secondary',
      'refresh_interval',
    ]);
    expect(general.skip(1).take(2).every((r) => r.kind == 'template'), isTrue);
    card = general[1].apply!("{{ states('sun.sun') }}");
    expect(card['primary'], "{{ states('sun.sun') }}");
    card = group(card, 'general')[1].apply!('  ');
    expect(card.containsKey('primary'), isFalse);
    expect(
      group(card, 'appearance').map((r) => r.id),
      containsAll(['icon', 'icon_color', 'picture', 'badge_icon', 'layout']),
    );
    // A Markdown card: a title over its content, on a card unless text
    // only.
    card = {'type': 'markdown'};
    expect(group(card, 'general').map((r) => r.id), [
      'title',
      'content',
      'refresh_interval',
    ]);
    final background = group(
      card,
      'appearance',
    ).firstWhere((r) => r.id == 'text_only');
    expect(background.value, isTrue);
    expect(background.apply!(false)['text_only'], isTrue);
  });

  test('a Camera card finds its camera by id, then by what it plays', () {
    final cameras = _Cameras();
    expect(pickedCamera(cameras, 'yard', 'ha:camera.front_door'), 'yard');
    expect(pickedCamera(cameras, 'b0b0', 'ha:camera.front_door'), 'door');
    expect(
      pickedCamera(cameras, 'b0b0', 'go2rtc:http://nvr:1984/yard'),
      'yard',
    );
    expect(pickedCamera(cameras, 'b0b0', 'whep:http://elsewhere'), isNull);
    expect(pickedCamera(cameras, 'b0b0', null), isNull);
    expect(pickedCamera(null, 'door', null), isNull);
  });

  test('a trickled candidate always carries a mid', () {
    final mids = offerMids('v=0\r\nm=video 9 UDP\r\na=mid:0\r\na=recvonly');
    expect(mids, ['0']);
    // Home Assistant sends the line index without the mid.
    final ice = candidateFor({
      'candidate': 'candidate:1 1 udp 1 192.168.1.20 8555 typ host',
      'sdpMLineIndex': 0,
    }, mids);
    expect(ice?.sdpMid, '0');
    expect(ice?.sdpMLineIndex, 0);
    expect(candidateFor({'candidate': '', 'sdpMLineIndex': 0}, mids), isNull);
    expect(
      candidateFor({'candidate': 'candidate:1', 'sdpMLineIndex': 3}, mids),
      isNull,
    );
    expect(
      candidateFor({'candidate': 'candidate:1', 'sdpMid': 'v'}, mids)?.sdpMid,
      'v',
    );
  });

  test('an answer loses candidates with a port out of range', () {
    const answer =
        'v=0\r\n'
        'a=candidate:1 1 udp 2130706431 192.168.1.20 8555 typ host\r\n'
        'a=candidate:2 1 udp 2130706431 192.168.1.20 99999 typ host\r\n'
        'a=candidate:3 1 udp 2130706431 192.168.1.20 port typ host\r\n'
        'a=end-of-candidates';
    expect(
      cleanAnswer(answer),
      'v=0\r\n'
      'a=candidate:1 1 udp 2130706431 192.168.1.20 8555 typ host\r\n'
      'a=end-of-candidates',
    );
  });
}

/// Two kiosk cameras, from Settings > Cameras.
class _Cameras implements KioskCameras {
  @override
  List<({String id, String name})> get list => const [
    (id: 'door', name: 'Front door'),
    (id: 'yard', name: 'Yard'),
  ];

  @override
  String? sourceOf(String id) => const {
    'door': 'ha:camera.front_door',
    'yard': 'go2rtc:http://nvr:1984/yard',
  }[id];

  @override
  List<String> transports(String id) => const ['webrtc'];

  @override
  Future<Map<String, Object?>?> rtcConfig(String id) async => null;

  @override
  Future<({String answer, Future<void> Function() close})> offer(
    String id,
    String offer,
    void Function(Map<String, Object?> candidate) onCandidate, {
    bool fullscreen = false,
  }) async => (answer: '', close: () async {});

  @override
  Future<String?> hlsUrl(String id) async => null;

  @override
  Future<String?> go2rtcHlsUrl(String id, {bool fullscreen = false}) async =>
      null;

  @override
  void releaseGo2rtcHls(String url) {}

  @override
  CameraMjpegTarget? mjpegTarget(String id, {bool fullscreen = false}) => null;

  @override
  Future<String?> snapshotUrl(String id, {bool fullscreen = false}) async =>
      null;

  @override
  bool get allowH265 => false;
}

/// A Home Assistant socket that never connects.
class _QuietSocket extends DashboardHaSocket {
  _QuietSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}
}
