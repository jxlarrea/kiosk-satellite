import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/entity_store.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/mdi_icon.dart';
import 'package:kiosk_satellite/ui/native_dashboard/confirm_dialog.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/more_info.dart';
import 'package:kiosk_satellite/ui/theme.dart';

const _skins = ['default', 'glass', 'notebook', 'wood', 'linen'];

/// Texts and numbers of Home Assistant a tap on a native dashboard edits:
/// `input_text`, `text`, `input_number` and `number`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  EntityState entity(
    String id,
    String state, [
    Map<String, Object?> attributes = const {},
  ]) {
    final store = EntityStore()
      ..applyCompressed({
        'a': {
          id: {'s': state, 'a': attributes},
        },
      });
    return store[id]!;
  }

  group('what an entity takes', () {
    NumberRange range(Map<String, Object?> a) =>
        ActionInput.forEntity(entity('number.a', '1', a))!.number!;

    test('a number has the decimals of its step', () {
      expect(range({'min': 0, 'max': 10, 'step': 1}).decimals, 0);
      expect(range({'min': 0, 'max': 100, 'step': 5}).decimals, 0);
      expect(range({'min': 16, 'max': 30, 'step': .5}).decimals, 1);
      expect(range({'min': 0, 'max': 1, 'step': .01}).decimals, 2);
      // Steps from a half are on halves, though a step is a whole one.
      expect(range({'min': .5, 'max': 9.5, 'step': 1}).decimals, 1);
      // A 32 bit float, as an ESPHome number may send.
      expect(
        range({'min': 0, 'max': 1, 'step': 0.10000000149011612}).decimals,
        1,
      );
    });

    test('a number is in the range and on a step', () {
      final r = range({'min': 16, 'max': 30, 'step': .5});
      expect([16.0, 19.5, 30.0].every(r.takes), isTrue);
      expect([15.5, 30.5, 19.3, double.nan].any(r.takes), isFalse);
      final tenth = range({'min': 0, 'max': 1, 'step': .1});
      expect([for (var i = 0; i <= 10; i++) i / 10].every(tenth.takes), isTrue);
    });

    test('a step stays in the range and on its steps', () {
      final r = range({'min': 16, 'max': 30, 'step': .5});
      expect(r.moved(21.5, 1), 22);
      expect(r.moved(21.5, -1), 21);
      expect(r.moved(30, 1), 30);
      expect(r.moved(16, -1), 16);
      // From between two steps to the next one that way.
      expect(r.moved(19.3, 1), 19.5);
      expect(r.moved(19.3, -1), 19);
      expect(range({'min': 0, 'max': 1, 'step': .1}).moved(.2, 1), .3);
      // The last step a range has room for.
      expect(range({'min': 0, 'max': 10, 'step': 3}).moved(9, 1), 9);
    });

    test('a text counts characters and matches its pattern whole', () {
      final spec = ActionInput.forEntity(
        entity('input_text.plate', 'AB-1', {
          'min': 4,
          'max': 7,
          'pattern': '[A-Z]{2}-[0-9]+',
        }),
      )!;
      expect(spec.value, 'AB-1');
      expect(spec.fits('AB'), isFalse);
      expect(spec.fits('AB-12345'), isFalse);
      // Four characters to Home Assistant, eight units of UTF-16.
      expect(spec.fits('🍕🍕🍕🍕'), isTrue);
      expect(spec.matches('AB-12'), isTrue);
      expect(spec.matches('xAB-12x'), isFalse);
      expect(spec.matches(''), isTrue);
    });

    test('an empty text matches the pattern of a text entity too', () {
      final spec = ActionInput.forEntity(
        entity('text.a', 'x', {'pattern': '[a-z]+'}),
      )!;
      expect(spec.matches(''), isFalse);
    });

    test('a pattern that cannot be read is left to Home Assistant', () {
      final spec = ActionInput.forEntity(
        entity('text.a', 'x', {'pattern': '(?P<a>[a-z'}),
      )!;
      expect(spec.pattern, isNull);
      expect(spec.matches('anything'), isTrue);
    });

    test('a password starts empty and an unknown text is an empty one', () {
      final secret = ActionInput.forEntity(
        entity('input_text.pin', 'hunter2', {'mode': 'password'}),
      )!;
      expect(secret.password, isTrue);
      expect(secret.value, isNull);
      expect(
        ActionInput.forEntity(entity('input_text.a', 'unknown'))!.value,
        '',
      );
      expect(entity('input_text.a', 'unknown').unavailable, isFalse);
      expect(entity('sensor.a', 'unknown').unavailable, isTrue);
      expect(
        ActionInput.forEntity(entity('input_text.a', 'unavailable')),
        isNull,
      );
      expect(ActionInput.forEntity(entity('sensor.a', '1')), isNull);
    });
  });

  group('on a card', () {
    late Directory dir;
    late NativeDashboardManager manager;
    late _Socket socket;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('dashboard-values');
      final log = Logger();
      socket = _Socket(log);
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
      manager.entities.applyCompressed({
        'a': {
          'input_text.station': {
            's': 'radio_bob',
            'a': {'friendly_name': 'Station', 'min': 0, 'max': 20},
          },
          'input_text.empty': {
            's': 'unknown',
            'a': {'friendly_name': 'Note', 'min': 0, 'max': 100},
          },
          'input_text.pin': {
            's': 'hunter2',
            'a': {'friendly_name': 'Pin', 'mode': 'password', 'max': 100},
          },
          'text.plate': {
            's': 'AB-1234',
            'a': {
              'friendly_name': 'Plate',
              'min': 4,
              'max': 10,
              'pattern': '[A-Z]{2}-[0-9]{4}',
            },
          },
          'input_number.target': {
            's': '21.5',
            'a': {
              'friendly_name': 'Target',
              'min': 16,
              'max': 30,
              'step': .5,
              'unit_of_measurement': '°C',
            },
          },
          'number.gone': {
            's': 'unavailable',
            'a': {'friendly_name': 'Gone'},
          },
        },
      });
    });

    tearDown(() async {
      manager.answerConfirmation(false);
      await dir.delete(recursive: true);
    });

    Future<void> pump(
      WidgetTester tester,
      Map<String, Object?> config, {
      String skin = 'default',
      Brightness brightness = Brightness.light,
      double width = 420,
    }) async {
      manager.themeId.value = skin;
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: buildTheme(brightness),
          home: Scaffold(
            body: Builder(
              builder: (context) => Stack(
                children: [
                  Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: width,
                      height: 200,
                      child: DashboardCardView(
                        card: DashboardCard.fromJson(config, 'card'),
                        scope: CardScope(
                          manager,
                          DashboardTheme.of(context, id: skin),
                          DashboardMetrics.of(ScreenClass.regular),
                        ),
                      ),
                    ),
                  ),
                  NativeMoreInfoLayer(manager: manager),
                  NativeConfirmLayer(manager: manager),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    Finder key(String k) => find.byKey(ValueKey(k));
    String help(WidgetTester tester) =>
        tester.widget<Text>(key('value-help')).data!;
    bool canConfirm(WidgetTester tester) =>
        tester.widget<ButtonStyleButton>(key('value-confirm')).onPressed !=
        null;
    String typed(WidgetTester tester) =>
        tester.widget<TextField>(key('value-text')).controller!.text;
    Finder pencil() => find.byWidgetPredicate(
      (w) => w is MdiIcon && w.name == 'mdi:pencil-outline',
    );
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Map<String, Object?> rows(List<Object?> ids, {bool? icon}) => {
      'type': 'entities',
      'entities': ids,
      'show_edit_icon': ?icon,
    };

    testWidgets('a row shows the text as it is and a tap edits it', (
      tester,
    ) async {
      await pump(tester, rows(['input_text.station', 'input_text.empty']));
      expect(find.text('radio_bob'), findsOneWidget);
      expect(find.text('Empty'), findsOneWidget);
      expect(pencil(), findsNothing);
      await tester.tap(key('row-value-input_text.station'));
      await settle(tester);
      expect(find.text('Station'), findsNWidgets(2));
      expect(typed(tester), 'radio_bob');
      await tester.enterText(key('value-text'), 'jazz_fm ');
      await tester.pump();
      await tester.tap(key('value-confirm'));
      await settle(tester);
      expect(socket.calls, [
        'input_text.set_value input_text.station {value: jazz_fm}',
      ]);
      expect(manager.confirmation.value, isNull);
    });

    testWidgets('the name of a row opens more info and Cancel sends nothing', (
      tester,
    ) async {
      await pump(tester, rows(['input_text.station']));
      await tester.tap(find.text('Station'));
      await settle(tester);
      expect(manager.moreInfo.value, 'input_text.station');
      // The whole text and a pencil, which asks for another.
      expect(pencil(), findsOneWidget);
      await tester.tap(key('more-info-value'));
      await settle(tester);
      expect(key('value-text'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(key('value-text'), findsNothing);
      expect(socket.calls, isEmpty);
    });

    testWidgets('the pencil is on a card that asks for it', (tester) async {
      await pump(
        tester,
        rows(['input_text.station', 'input_number.target'], icon: true),
      );
      expect(pencil(), findsNWidgets(2));
      Map<String, Object?> tile({bool? icon}) => {
        'type': 'tile',
        'entity': 'input_text.station',
        'features': [
          {'type': 'text-input', 'show_edit_icon': ?icon},
        ],
      };
      await pump(tester, tile());
      expect(key('text-input'), findsOneWidget);
      expect(pencil(), findsNothing);
      await pump(tester, tile(icon: true));
      expect(pencil(), findsOneWidget);
    });

    testWidgets('a tile with a Text input field shows its text once', (
      tester,
    ) async {
      Map<String, Object?> tile(Map<String, Object?> more) => {
        'type': 'tile',
        'entity': 'input_text.station',
        ...more,
      };
      const field = {
        'features': [
          {'type': 'text-input'},
        ],
      };
      await pump(tester, tile({}));
      expect(find.text('radio_bob'), findsOneWidget);
      for (final more in [
        field,
        {...field, 'vertical': true},
        {...field, 'layout': 'square'},
      ]) {
        await pump(tester, tile(more));
        expect(find.text('Station'), findsOneWidget);
        expect(find.text('radio_bob'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      // What was picked for the line under the name still shows there.
      await pump(
        tester,
        tile({
          ...field,
          'state_content': 'entities',
          'state_entities': ['input_number.target'],
        }),
      );
      expect(find.textContaining('21.5'), findsOneWidget);
      // A feature of another kind of entity draws no field.
      await pump(tester, {
        'type': 'tile',
        'entity': 'input_number.target',
        ...field,
      });
      expect(find.textContaining('21.5'), findsOneWidget);
    });

    testWidgets('a password shows as dots and starts empty', (tester) async {
      await pump(tester, rows(['input_text.pin']));
      expect(find.text('hunter2'), findsNothing);
      expect(find.text('•' * 8), findsOneWidget);
      await tester.tap(key('row-value-input_text.pin'));
      await settle(tester);
      TextField field() => tester.widget<TextField>(key('value-text'));
      expect(typed(tester), isEmpty);
      expect(field().obscureText, isTrue);
      // Confirm as it opens would empty the one stored.
      expect(canConfirm(tester), isFalse);
      await tester.enterText(key('value-text'), ' new one ');
      await tester.pump();
      await tester.tap(key('value-reveal'));
      await tester.pump();
      expect(field().obscureText, isFalse);
      await tester.tap(key('value-confirm'));
      await settle(tester);
      // A space counts in a password.
      expect(socket.calls, [
        'input_text.set_value input_text.pin {value:  new one }',
      ]);
    });

    testWidgets('a text waits for its length and its pattern', (tester) async {
      await pump(tester, {'type': 'button', 'entity': 'text.plate'});
      await tester.tap(find.text('Plate'));
      await settle(tester);
      expect(help(tester), isEmpty);
      expect(canConfirm(tester), isTrue);
      await tester.enterText(key('value-text'), 'AB');
      await tester.pump();
      expect(help(tester), 'Minimum length: 4');
      expect(canConfirm(tester), isFalse);
      await tester.enterText(key('value-text'), '1234');
      await tester.pump();
      expect(help(tester), 'This text is not in the right format');
      // The keyboard's Done does not send it either.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(socket.calls, isEmpty);
      expect(key('value-text'), findsOneWidget);
      // No more than the entity takes.
      await tester.enterText(key('value-text'), 'AB-123456789');
      await tester.pump();
      expect(typed(tester).length, lessThanOrEqualTo(10));
      await tester.tap(key('value-clear'));
      await tester.pump();
      expect(typed(tester), isEmpty);
      await tester.enterText(key('value-text'), 'CD-5678');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(socket.calls, ['text.set_value text.plate {value: CD-5678}']);
    });

    testWidgets('a number is stepped or typed, in its range and on its steps', (
      tester,
    ) async {
      await pump(tester, {
        'type': 'tile',
        'entity': 'input_number.target',
        'name': 'Bedroom',
      });
      await tester.tap(find.text('Bedroom'), warnIfMissed: false);
      await settle(tester);
      // The dialog has the card's own name.
      expect(find.text('Bedroom'), findsNWidgets(2));
      expect(typed(tester), '21.5');
      expect(
        tester.getSize(key('value-text')).height,
        tester.getSize(key('value-up')).height,
      );
      expect(help(tester), '16 to 30 in steps of 0.5');
      final keyboard = tester.widget<TextField>(key('value-text')).keyboardType;
      expect(keyboard.decimal, isTrue);
      await tester.tap(key('value-up'));
      await tester.pump();
      expect(typed(tester), '22');
      await tester.tap(key('value-down'));
      await tester.tap(key('value-down'));
      await tester.pump();
      expect(typed(tester), '21');
      await tester.enterText(key('value-text'), '31');
      await tester.pump();
      expect(canConfirm(tester), isFalse);
      await tester.enterText(key('value-text'), '19.3');
      await tester.pump();
      expect(canConfirm(tester), isFalse);
      // A comma does as a decimal sign.
      await tester.enterText(key('value-text'), '');
      await tester.enterText(key('value-text'), '19,5');
      await tester.pump();
      await tester.tap(key('value-confirm'));
      await settle(tester);
      expect(socket.calls, [
        'input_number.set_value input_number.target {value: 19.5}',
      ]);
    });

    testWidgets('an unavailable one opens more info', (tester) async {
      await pump(tester, {'type': 'button', 'entity': 'number.gone'});
      await tester.tap(find.text('Gone'));
      await settle(tester);
      expect(manager.confirmation.value, isNull);
      expect(manager.moreInfo.value, 'number.gone');
    });

    for (final skin in _skins) {
      for (final b in Brightness.values) {
        testWidgets('$skin in ${b.name} draws the rows, the field and both '
            'dialogs', (tester) async {
          // As tall as an Echo Show 5 leaves over its keyboard.
          tester.view.physicalSize = const Size(960, 236);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          for (final config in [
            rows(['input_text.station', 'input_number.target'], icon: true),
            {
              'type': 'tile',
              'entity': 'text.plate',
              'features': [
                {'type': 'text-input', 'show_edit_icon': true},
              ],
            },
          ]) {
            await pump(tester, config, skin: skin, brightness: b, width: 260);
            expect(tester.takeException(), isNull);
          }
          for (final id in ['text.plate', 'input_number.target']) {
            manager.editValue(id);
            await settle(tester);
            expect(key('value-text'), findsOneWidget);
            // All of it is in reach over the keyboard.
            expect(
              tester.getRect(key('value-confirm')).bottom,
              lessThanOrEqualTo(236),
            );
            expect(tester.takeException(), isNull);
            manager.answerConfirmation(false);
            await settle(tester);
          }
        });
      }
    }
  });
}

class _Socket extends DashboardHaSocket {
  _Socket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  final calls = <String>[];

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async => null;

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
  int subscribe(
    Map<String, Object?> message,
    void Function(Map) onEvent, {
    void Function(String error)? onError,
  }) => 1;

  @override
  void unsubscribe(int handle) {}
}
