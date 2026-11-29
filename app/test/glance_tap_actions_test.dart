import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/glance/glance_manager.dart';
import 'package:kiosk_satellite/managers/home_assistant/home_assistant_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/ui/glance_row.dart';
import 'package:kiosk_satellite/ui/ground_control_settings.dart';
import 'package:kiosk_satellite/ui/ground_control_tag.dart';
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// At a Glance tap actions: an entity can carry the action a gesture
/// saves, a tap on its chip runs it without dismissing the screensaver,
/// and Vision Match can hold the taps to the chosen people.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const light = {'type': 'ha_service', 'domain': 'light', 'service': 'toggle'};

  group('the stored entity', () {
    test('keeps its tap action through a save', () {
      final entity = GlanceEntity.fromJson({
        'entity_id': 'light.porch',
        'name': 'Porch',
        'action': light,
      });
      expect(entity.action, light);
      expect(entity.toJson()['action'], light);
      // A state update keeps it.
      expect(entity.merge(state: 'on').action, light);
    });

    test('Show confirmation is off by default and stored only when on', () {
      final loud = GlanceEntity.fromJson({
        'entity_id': 'light.porch',
        'name': 'Porch',
        'action': light,
        'confirmation': true,
      });
      expect(loud.confirmation, isTrue);
      expect(loud.toJson()['confirmation'], isTrue);
      expect(loud.merge(state: 'on').confirmation, isTrue);
      final plain = GlanceEntity.fromJson({
        'entity_id': 'light.porch',
        'name': 'Porch',
        'action': light,
      });
      expect(plain.confirmation, isFalse);
      expect(plain.toJson().containsKey('confirmation'), isFalse);
    });

    test('a cleared or missing action is no action', () {
      for (final json in <Map<String, Object?>>[
        {'entity_id': 'light.porch', 'name': 'Porch'},
        {'entity_id': 'light.porch', 'name': 'Porch', 'action': {}},
        {'entity_id': 'light.porch', 'name': 'Porch', 'action': 'x'},
      ]) {
        final entity = GlanceEntity.fromJson(json);
        expect(entity.action, isNull);
        expect(entity.toJson().containsKey('action'), isFalse);
      }
    });
  });

  test('the settings register on the At a Glance page', () {
    for (final def in [
      defs.screensaverGlanceHaptics,
      defs.screensaverGlanceFaceWho,
      defs.screensaverGlanceFacePeople,
      defs.visionMatchLinkGlanceWho,
    ]) {
      expect(defs.allSettings, contains(def));
    }
    expect(defs.screensaverGlanceHaptics.defaultValue, isTrue);
    expect(defs.screensaverGlanceTapSound.defaultValue, isTrue);
    expect(defs.screensaverGlanceTapSoundVolume.defaultValue, 50);
    expect(
      defs.screensaverGlanceTapSoundVolume.dependsOn,
      defs.screensaverGlanceTapSound.key,
    );
    expect(
      defs.screensaverGlanceHaptics.dependsOn,
      defs.screensaverGlanceEnabled.key,
    );
    expect(
      defs.screensaverGlanceFaceWho.section,
      'Ground Control Vision Match',
    );
    expect(defs.screensaverGlanceFaceWho.groundControl, 'vision');
    expect(
      defs.screensaverGlanceFaceWho.alsoDependsOn,
      defs.visionMatchFaceRecognition.key,
    );
    expect(defs.screensaverGlanceFacePeople.dependsOnValue, 'people');
    expect(
      defs.visionMatchLinkGlanceWho.linksTo,
      defs.screensaverGlanceFaceWho.key,
    );
    expect(
      defs.groundControlPeopleOf[defs.screensaverGlanceFaceWho.key],
      defs.screensaverGlanceFacePeople,
    );
  });

  group('running a tap', () {
    late EventBus bus;
    late SettingsManager settings;
    late GlanceManager glance;
    late List<Map<String, Object?>> ran;
    var result = const CommandResult.ok();

    const entity = GlanceEntity(
      entityId: 'light.porch',
      name: 'Porch',
      action: light,
    );

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      bus = EventBus();
      final log = Logger();
      final commands = CommandRegistry(log);
      settings = SettingsManager(bus, commands, log);
      await settings.init();
      ran = [];
      result = const CommandResult.ok();
      glance =
          GlanceManager(
              bus,
              commands,
              log,
              settings,
              HomeAssistantManager(bus, commands, log, settings),
            )
            ..runAction = (action) async {
              ran.add(action);
              return result;
            };
      await glance.init();
    });

    tearDown(() async {
      await glance.dispose();
      await bus.dispose();
    });

    Future<void> faceRecognition() async {
      for (final (def, value) in <(defs.SettingDef<bool>, bool)>[
        (defs.cameraEnabled, true),
        (defs.groundControlEnabled, true),
        (defs.visionMatchEnabled, true),
        (defs.visionMatchFaceDetection, true),
        (defs.visionMatchFaceRecognition, true),
        (defs.screensaverGlanceEnabled, true),
      ]) {
        await settings.set(def, value);
      }
    }

    Future<void> see(List<({String id, String name})> people) async {
      bus.publish(
        FaceInViewChanged(
          id: people.isEmpty ? null : people.first.id,
          name: people.isEmpty ? '' : people.first.name,
          people: people,
        ),
      );
      await Future<void>.delayed(Duration.zero);
    }

    test('runs the action through the gestures runner', () async {
      expect(await glance.tap(entity), GlanceTapOutcome.ran);
      expect(ran, [
        {...light, 'quiet': true},
      ]);
    });

    test(
      'Show confirmation off, the default, runs the action quietly',
      () async {
        await glance.tap(
          const GlanceEntity(
            entityId: 'lock.front_door',
            name: 'Front door',
            state: 'locked',
            action: {'type': 'toggle'},
          ),
        );
        expect(ran.single['quiet'], isTrue);
        expect(ran.single['service'], 'unlock');
        ran.clear();
        await glance.tap(
          const GlanceEntity(
            entityId: 'light.porch',
            name: 'Porch',
            action: light,
            confirmation: true,
          ),
        );
        expect(ran.single.containsKey('quiet'), isFalse);
      },
    );

    test('a failed action reports as failed', () async {
      result = const CommandResult.fail('Home Assistant said no');
      expect(await glance.tap(entity), GlanceTapOutcome.failed);
    });

    test('an entity without an action runs nothing', () async {
      expect(
        await glance.tap(const GlanceEntity(entityId: 'x.y', name: 'Y')),
        GlanceTapOutcome.refused,
      );
      expect(ran, isEmpty);
    });

    test('Lockdown Mode refuses it', () async {
      await settings.set(defs.lockdownEnabled, true);
      expect(await glance.tap(entity), GlanceTapOutcome.refused);
      expect(ran, isEmpty);
    });

    test("Toggle flips the chip's own entity from its current state", () async {
      Future<Map<String, Object?>> toggled(String id, String state) async {
        ran.clear();
        final outcome = await glance.tap(
          GlanceEntity(
            entityId: id,
            name: 'X',
            state: state,
            action: const {'type': 'toggle'},
          ),
        );
        expect(outcome, GlanceTapOutcome.ran);
        return ran.single;
      }

      expect(await toggled('lock.front_door', 'locked'), {
        'type': 'ha_service',
        'domain': 'lock',
        'service': 'unlock',
        'entityId': 'lock.front_door',
        'quiet': true,
      });
      expect((await toggled('lock.front_door', 'unlocked'))['service'], 'lock');
      expect((await toggled('lock.front_door', 'jammed'))['service'], 'lock');
      expect((await toggled('light.porch', 'on'))['service'], 'toggle');
      expect((await toggled('cover.garage', 'open'))['service'], 'toggle');
      expect(
        (await toggled('media_player.den', 'playing'))['service'],
        'media_play_pause',
      );
    });

    test('Toggle runs nothing without a state to go by', () async {
      for (final state in [null, 'unavailable']) {
        expect(
          await glance.tap(
            GlanceEntity(
              entityId: 'lock.front_door',
              name: 'Front door',
              state: state,
              action: const {'type': 'toggle'},
            ),
          ),
          GlanceTapOutcome.failed,
        );
      }
      expect(ran, isEmpty);
    });

    test('only domains with one service to flip them can toggle', () {
      expect(glanceCanToggle('lock.front_door'), isTrue);
      expect(glanceCanToggle('light.porch'), isTrue);
      expect(glanceCanToggle('sensor.temperature'), isFalse);
      expect(glanceCanToggle('climate.hall'), isFalse);
    });

    test('Detect faces on Chosen people runs a tap only while a chosen '
        'person is recognized', () async {
      await faceRecognition();
      await settings.set(defs.screensaverGlanceFaceWho, 'people');
      await settings.set(
        defs.screensaverGlanceFacePeople,
        '[{"id":"ana","name":"Ana"}]',
      );
      expect(await glance.tap(entity), GlanceTapOutcome.refused);
      await see([(id: 'leo', name: 'Leo')]);
      expect(await glance.tap(entity), GlanceTapOutcome.refused);
      await see([(id: 'leo', name: 'Leo'), (id: 'ana', name: 'Ana')]);
      expect(await glance.tap(entity), GlanceTapOutcome.ran);
      await see([]);
      expect(await glance.tap(entity), GlanceTapOutcome.refused);
      expect(ran, hasLength(1));
    });

    test('a tap Face Recognition allowed names the person for the action '
        'card', () async {
      final allowed = <FaceGlanceActionAllowed>[];
      bus.on<FaceGlanceActionAllowed>().listen(allowed.add);
      Future<void> settle() => Future<void>.delayed(Duration.zero);
      await faceRecognition();
      // Anyone: Face Recognition decided nothing, so no card.
      expect(await glance.tap(entity), GlanceTapOutcome.ran);
      await settle();
      expect(allowed, isEmpty);
      await settings.set(defs.screensaverGlanceFaceWho, 'people');
      await settings.set(
        defs.screensaverGlanceFacePeople,
        '[{"id":"ana","name":"Ana"},{"id":"bo","name":"Bo"}]',
      );
      // Refused: no card.
      await see([(id: 'leo', name: 'Leo')]);
      expect(await glance.tap(entity), GlanceTapOutcome.refused);
      await settle();
      expect(allowed, isEmpty);
      // Leo at the kiosk, Ana beside him: the card is Ana's.
      await see([(id: 'leo', name: 'Leo'), (id: 'ana', name: 'Ana')]);
      expect(await glance.tap(entity), GlanceTapOutcome.ran);
      await settle();
      expect([for (final e in allowed) (e.id, e.name)], [('ana', 'Ana')]);
      // Bo at the kiosk and chosen: the card is Bo's.
      await see([(id: 'bo', name: 'Bo'), (id: 'ana', name: 'Ana')]);
      await glance.tap(entity);
      await settle();
      expect(allowed.last.id, 'bo');
    });

    test('with nobody chosen, anyone recognized can', () async {
      await faceRecognition();
      await settings.set(defs.screensaverGlanceFaceWho, 'people');
      expect(await glance.tap(entity), GlanceTapOutcome.refused);
      await see([(id: 'leo', name: 'Leo')]);
      expect(await glance.tap(entity), GlanceTapOutcome.ran);
    });

    test('Chosen people means nothing without Face Recognition', () async {
      await settings.set(defs.screensaverGlanceEnabled, true);
      await settings.set(defs.screensaverGlanceFaceWho, 'people');
      expect(await glance.tap(entity), GlanceTapOutcome.ran);
    });
  });

  group('the chip', () {
    late AppContainer container;
    late List<Map<String, Object?>> ran;
    late List<Object?> buzzes;
    late List<Object?> tocks;
    var behind = 0;

    Future<void> pump(
      WidgetTester tester, {
      Map<String, Object> settings = const {},
    }) async {
      SharedPreferences.setMockInitialValues(settings);
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      buzzes = [];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('kiosk_satellite/haptics'),
        (call) async {
          if (call.method == 'hasVibrator') return true;
          buzzes.add(call.arguments);
          return null;
        },
      );
      tocks = [];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('kiosk_satellite/tap_sound'),
        (call) async {
          tocks.add(call.arguments);
          return null;
        },
      );
      container = AppContainer();
      await container.settings.init();
      ran = [];
      container.glance.runAction = (action) async {
        ran.add(action);
        return const CommandResult.ok();
      };
      container.glance.entities.value = const [
        GlanceEntity(
          entityId: 'light.porch',
          name: 'Porch',
          state: 'on',
          action: light,
        ),
        GlanceEntity(entityId: 'sensor.t', name: 'Temperature', state: '21'),
      ];
      behind = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                // The screensaver's tap-to-wake under the row.
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => behind++,
                  ),
                ),
                Center(child: GlanceRow(container: container)),
              ],
            ),
          ),
        ),
      );
    }

    testWidgets('every entity takes its own tap, only an action runs', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Porch'));
      await tester.pumpAndSettle();
      expect(ran, [
        {...light, 'quiet': true},
      ]);
      expect(behind, 0, reason: 'the screensaver under it saw nothing');
      expect(buzzes, hasLength(1), reason: 'Haptic feedback is on by default');

      // An entity without one takes the tap too and does nothing.
      await tester.tap(find.text('Temperature'));
      await tester.pumpAndSettle();
      expect(behind, 0);
      expect(ran, hasLength(1));
      expect(buzzes, hasLength(1), reason: 'nothing ran, nothing to feel');
      // Off the row, the tap still reaches the screensaver.
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(behind, 1);
    });

    testWidgets('Play tap sounds plays the tock at its share of the media '
        'volume', (tester) async {
      await pump(
        tester,
        settings: {'ks.screensaver.glance_tap_sound_volume': 30},
      );
      await tester.tap(find.text('Porch'));
      await tester.pumpAndSettle();
      expect(tocks, [
        {'kind': 'tock', 'volume': 0.3},
      ]);
      // An entity without an action stays silent.
      await tester.tap(find.text('Temperature'));
      await tester.pumpAndSettle();
      expect(tocks, hasLength(1));
    });

    testWidgets('Play tap sounds turned off stays silent', (tester) async {
      await pump(tester, settings: {'ks.screensaver.glance_tap_sound': false});
      await tester.tap(find.text('Porch'));
      await tester.pumpAndSettle();
      expect(ran, hasLength(1));
      expect(tocks, isEmpty);
    });

    testWidgets('Haptic feedback turned off stays still', (tester) async {
      await pump(tester, settings: {'ks.screensaver.glance_haptics': false});
      await tester.tap(find.text('Porch'));
      await tester.pumpAndSettle();
      expect(ran, hasLength(1));
      expect(buzzes, isEmpty);
    });

    testWidgets('Haptic feedback buzzes on the tap', (tester) async {
      await pump(
        tester,
        settings: {
          'ks.screensaver.glance_haptics': true,
          'ks.ha.haptics_strength': 'strong',
        },
      );
      await tester.tap(find.text('Porch'));
      await tester.pumpAndSettle();
      expect(buzzes, [
        {'kind': 'tap', 'strength': 'strong'},
      ]);
    });

    testWidgets('a refused tap shakes the chip and runs nothing', (
      tester,
    ) async {
      await pump(tester, settings: {'ks.lockdown.enabled': true});
      final before = tester.getTopLeft(find.text('Porch'));
      await tester.tap(find.text('Porch'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getTopLeft(find.text('Porch')), isNot(before));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Porch')), before);
      expect(ran, isEmpty);
    });
  });

  group('the At a Glance page', () {
    Future<void> open(WidgetTester tester, Map<String, Object> extra) async {
      SharedPreferences.setMockInitialValues({
        'ks.screensaver.glance_enabled': true,
        'ks.screensaver.glance_entities':
            '[{"entity_id":"light.porch","name":"Porch",'
            '"action":{"type":"timers"}}]',
        'ks.camera.enabled': true,
        'ks.ground_control.enabled': true,
        'ks.vision_match.enabled': true,
        'ks.vision_match.face_detection': true,
        ...extra,
      });
      final c = AppContainer();
      await c.settings.init();
      tester.view.physicalSize = const Size(1280, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: SubpageSettingsScreen(
            container: c,
            category: 'Screensaver',
            subpage: 'At a Glance',
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('Haptic feedback, and the Vision Match group with Face '
        'Recognition on', (tester) async {
      await open(tester, {
        'ks.vision_match.face_recognition': true,
        'ks.screensaver.glance_face_who': 'people',
      });
      expect(find.text('Haptic feedback'), findsOneWidget);
      expect(find.text('Ground Control Vision Match'), findsOneWidget);
      expect(find.text('Detect faces'), findsOneWidget);
      expect(find.byType(VoiceMatchPeopleRow), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(VoiceMatchPeopleRow),
          matching: find.byType(GroundControlTag),
        ),
        findsOneWidget,
      );
      // The entity's row names its tap action.
      expect(find.textContaining('Open the timers'), findsOneWidget);
    });

    testWidgets('without Face Recognition the group is not there', (
      tester,
    ) async {
      await open(tester, {
        'ks.vision_match.face_recognition': false,
        'ks.screensaver.glance_face_who': 'people',
      });
      expect(find.text('Haptic feedback'), findsOneWidget);
      expect(find.text('Ground Control Vision Match'), findsNothing);
      expect(find.text('Detect faces'), findsNothing);
    });

    testWidgets('Toggle leads the chooser for an entity that can toggle', (
      tester,
    ) async {
      await open(tester, {
        'ks.screensaver.glance_entities':
            '[{"entity_id":"lock.front_door","name":"Front door"},'
            '{"entity_id":"sensor.t","name":"Temperature"}]',
      });
      Future<void> chooser(String name) async {
        await tester.tap(find.text(name).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose an action'));
        await tester.pumpAndSettle();
      }

      await chooser('Temperature');
      expect(find.text('Toggle'), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await chooser('Front door');
      expect(find.text('Show confirmation'), findsNothing);
      await tester.tap(find.text('Toggle'));
      await tester.pumpAndSettle();
      // Toggle confirms itself, so the switch shows. Turned on, it saves.
      await tester.tap(find.text('Show confirmation'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final c = AppContainer();
      await c.settings.init();
      expect(
        c.settings.get(defs.screensaverGlanceEntities),
        contains('"action":{"type":"toggle"},"confirmation":true'),
      );
    });

    testWidgets('the entity editor carries the Tap action field', (
      tester,
    ) async {
      await open(tester, const {});
      await tester.tap(find.textContaining('Open the timers'));
      await tester.pumpAndSettle();
      expect(find.text('Tap action'), findsOneWidget);
      expect(find.text('Open the timers'), findsOneWidget);
    });
  });
}
