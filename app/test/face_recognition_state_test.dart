import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/ground_control/ground_control_manager.dart';
import 'package:kiosk_satellite/managers/js_api/js_api_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Who Face Recognition sees at the kiosk, as plugins with the
/// face.recognition capability and Home Assistant and custom pages read
/// it through the JS API.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late EventBus bus;
  late CommandRegistry commands;
  late SettingsManager settings;
  late GroundControlManager gc;
  late List<FaceRecognitionChanged> changes;
  late List<FaceArrivalReported> arrivals;

  const ana = FaceInViewChanged(
    id: 'a1',
    name: 'Ana',
    score: 0.8,
    color: '#3366ff',
    people: [(id: 'a1', name: 'Ana'), (id: 'l1', name: 'Leo')],
    colors: {'a1': '#3366ff', 'l1': '#ff9900'},
    scores: {'a1': 0.8, 'l1': 0.6},
  );

  Future<void> on({bool presence = false}) async {
    await settings.set(defs.groundControlEnabled, true);
    await settings.set(defs.cameraEnabled, true);
    await settings.set(defs.visionMatchEnabled, true);
    await settings.set(defs.visionMatchPresenceSensors, presence);
  }

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('kiosk_satellite/ground_control'),
          (_) async => null,
        );
    SharedPreferences.setMockInitialValues({});
    bus = EventBus();
    final log = Logger();
    commands = CommandRegistry(log);
    settings = SettingsManager(bus, commands, log);
    await settings.init();
    gc = GroundControlManager(bus, commands, log, settings);
    await gc.init();
    gc.people = const [
      {
        'id': 'a1',
        'name': 'Ana',
        'things': {'person': 'person.ana'},
      },
      {'id': 'l1', 'name': 'Leo', 'things': <String, String>{}},
    ];
    changes = [];
    arrivals = [];
    bus.on<FaceRecognitionChanged>().listen(changes.add);
    bus.on<FaceArrivalReported>().listen(arrivals.add);
  });

  tearDown(() => gc.dispose());

  test('off, nobody is reported even with a face in view', () async {
    bus.publish(ana);
    await pumpEventQueue();
    expect(gc.faceRecognitionState(), {
      'enabled': false,
      'name': '',
      'person': '',
      'color': null,
      'people': <Object?>[],
      'present': null,
      'looking': null,
    });
  });

  test('the person at the kiosk and everyone in view, with their Home '
      'Assistant person and never the Ground Control id', () async {
    await on();
    bus.publish(ana);
    await pumpEventQueue();
    final state = gc.faceRecognitionState();
    expect(state, {
      'enabled': true,
      'name': 'Ana',
      'person': 'person.ana',
      'color': '#3366ff',
      'people': [
        {'name': 'Ana', 'person': 'person.ana', 'color': '#3366ff'},
        {'name': 'Leo', 'person': '', 'color': '#ff9900'},
      ],
      'present': null,
      'looking': null,
    });
    expect(changes.last.state, state);
    final result = await commands.execute('faceRecognitionState', const {});
    expect(result.data, state);
  });

  test('presence and looking come with Presence sensors on', () async {
    await on(presence: true);
    expect(gc.faceRecognitionState()['present'], isFalse);
    bus.publish(const VisionPresenceChanged(present: true, looking: true));
    await pumpEventQueue();
    expect(gc.faceRecognitionState()['present'], isTrue);
    expect(gc.faceRecognitionState()['looking'], isTrue);
  });

  test('a change is published once', () async {
    await on();
    await pumpEventQueue();
    changes.clear();
    bus.publish(ana);
    bus.publish(ana);
    await pumpEventQueue();
    expect(changes, hasLength(1));
  });

  test('arrivals and leaves carry the Home Assistant person', () async {
    bus.publish(const FaceArrived(id: 'a1', name: 'Ana'));
    bus.publish(const FaceLeft(id: 'l1', name: 'Leo'));
    await pumpEventQueue();
    expect(
      [for (final a in arrivals) a.toJson()],
      [
        {'event': 'arrived', 'name': 'Ana', 'person': 'person.ana'},
        {'event': 'left', 'name': 'Leo', 'person': ''},
      ],
    );
  });

  group('Vision Match', () {
    late List<VisionMatchChanged> visions;
    final looked = <String>[];

    setUp(() async {
      visions = [];
      looked.clear();
      bus.on<VisionMatchChanged>().listen(visions.add);
      gc.haStateOf = (entity) async {
        looked.add(entity);
        return {
          'entity_id': entity,
          'attributes': {'friendly_name': 'Ana Larrea', 'user_id': 'u-ana'},
        };
      };
      // A new Home Assistant address looks everyone's person up again.
      await settings.set(defs.haUrl, 'http://ha.local:8123');
      await pumpEventQueue();
    });

    test('off, nobody is reported', () async {
      bus.publish(ana);
      await pumpEventQueue();
      expect(gc.visionMatchState(), {
        'enabled': false,
        'atKiosk': null,
        'people': <Object?>[],
        'present': null,
        'looking': null,
      });
    });

    test('everyone carries their id, Home Assistant person, name and user '
        'and their score', () async {
      await on();
      bus.publish(ana);
      await pumpEventQueue();
      expect(looked, ['person.ana']);
      const anaWho = {
        'id': 'a1',
        'name': 'Ana',
        'color': '#3366ff',
        'person': 'person.ana',
        'personName': 'Ana Larrea',
        'user': 'u-ana',
        'score': 0.8,
      };
      final state = gc.visionMatchState();
      expect(state, {
        'enabled': true,
        'atKiosk': anaWho,
        'people': [
          anaWho,
          {
            'id': 'l1',
            'name': 'Leo',
            'color': '#ff9900',
            'person': '',
            'personName': '',
            'user': null,
            'score': 0.6,
          },
        ],
        'present': null,
        'looking': null,
      });
      expect(visions.last.state, state);
      final result = await commands.execute('visionMatchState', const {});
      expect(result.data, state);
    });

    test('a Home Assistant person that lands later is published', () async {
      final answer = Completer<Map<String, Object?>?>();
      gc.haStateOf = (_) => answer.future;
      await settings.set(defs.haUrl, 'http://other.local:8123');
      await on();
      bus.publish(ana);
      await pumpEventQueue();
      expect((gc.visionMatchState()['atKiosk'] as Map)['personName'], '');
      answer.complete({
        'attributes': {'friendly_name': 'Ana L', 'user_id': 'u-2'},
      });
      await pumpEventQueue();
      final who = visions.last.state['atKiosk'] as Map;
      expect(who['personName'], 'Ana L');
      expect(who['user'], 'u-2');
    });

    test('arrivals carry the person', () async {
      await on();
      bus.publish(ana);
      bus.publish(const FaceArrived(id: 'a1', name: 'Ana'));
      await pumpEventQueue();
      expect(arrivals.last.who, {
        'id': 'a1',
        'name': 'Ana',
        'color': '#3366ff',
        'person': 'person.ana',
        'personName': 'Ana Larrea',
        'user': 'u-ana',
        'score': 0.8,
      });
    });
  });

  group('Voice Match', () {
    late List<VoiceMatchChanged> voices;

    setUp(() async {
      voices = [];
      bus.on<VoiceMatchChanged>().listen(voices.add);
      gc.haStateOf = (_) async => {
        'attributes': {'friendly_name': 'Ana Larrea', 'user_id': 'u-ana'},
      };
      await settings.set(defs.haUrl, 'http://ha.local:8123');
      await settings.set(defs.groundControlEnabled, true);
      await settings.set(defs.voiceEnabled, true);
      await settings.set(defs.voiceMatchEnabled, true);
      // Turning Ground Control on starts looking for it: connect after.
      await pumpEventQueue();
      gc.status = 'connected';
    });

    Map<String, Object?> state() => gc.voiceMatchState();

    test('a turn goes from matching to the speaker, who stays after it '
        'ends', () async {
      expect(state(), {
        'enabled': true,
        'show': true,
        'showPicture': true,
        'state': 'none',
        'speaker': null,
      });
      bus.publish(const VoiceSpeakerChanged(''));
      await pumpEventQueue();
      expect(state()['state'], 'matching');
      bus.publish(
        const VoiceSpeakerChanged(
          'Ana',
          id: 'a1',
          color: '#3366ff',
          by: 'wake_word',
          score: 0.91,
        ),
      );
      bus.publish(const VoiceSatelliteStateChanged('idle'));
      await pumpEventQueue();
      final placed = {
        'enabled': true,
        'show': true,
        'showPicture': true,
        'state': 'recognized',
        'speaker': {
          'id': 'a1',
          'name': 'Ana',
          'color': '#3366ff',
          'person': 'person.ana',
          'personName': 'Ana Larrea',
          'user': 'u-ana',
          'score': 0.91,
          'by': 'wake_word',
          'picture': false,
        },
      };
      expect(state(), placed);
      expect(voices.last.state, placed);
      final result = await commands.execute('voiceMatchState', const {});
      expect(result.data, placed);
    });

    test('a voice nobody enrolled has only a score', () async {
      bus.publish(const VoiceSpeakerChanged(''));
      bus.publish(const VoiceSpeakerChanged('', score: 0.31, by: 'voice'));
      await pumpEventQueue();
      expect(state()['state'], 'unknown');
      expect(state()['speaker'], {
        'id': null,
        'name': '',
        'color': null,
        'person': '',
        'personName': '',
        'user': null,
        'score': 0.31,
        'by': null,
        'picture': false,
      });
    });

    test('a turn that ends with nobody placed goes back to none', () async {
      bus.publish(const VoiceSpeakerChanged(''));
      bus.publish(const VoiceSatelliteStateChanged('idle'));
      await pumpEventQueue();
      expect(state()['state'], 'none');
    });

    test('off, or Ground Control away, reports nobody', () async {
      bus.publish(const VoiceSpeakerChanged('Ana', id: 'a1', score: 0.9));
      await pumpEventQueue();
      await settings.set(defs.voiceMatchEnabled, false);
      await pumpEventQueue();
      expect(state(), {
        'enabled': false,
        'show': true,
        'showPicture': true,
        'state': 'none',
        'speaker': null,
      });
      expect(voices.last.state['enabled'], false);
      // Back on, the old speaker doesn't come back.
      await settings.set(defs.voiceMatchEnabled, true);
      await pumpEventQueue();
      expect(state()['speaker'], isNull);
    });

    test('Show who is talking is passed on', () async {
      await settings.set(defs.voiceMatchShowSpeaker, false);
      await pumpEventQueue();
      expect(voices.last.state['show'], false);
      expect(voices.last.state['showPicture'], false);
    });

    test('the name and the picture are passed on each on its own', () async {
      await settings.set(defs.voiceShowSpeakerName, false);
      await pumpEventQueue();
      expect(voices.last.state['show'], false);
      expect(voices.last.state['showPicture'], true);
      await settings.set(defs.voiceShowSpeakerName, true);
      await settings.set(defs.voiceShowSpeakerPicture, false);
      await pumpEventQueue();
      expect(voices.last.state['show'], true);
      expect(voices.last.state['showPicture'], false);
    });

    test('a speaker linked under Users & Roles comes with that person and '
        'whether there is a picture', () async {
      gc.haStateOf = (entity) async => {
        'attributes': {
          'friendly_name': 'Maya',
          'user_id': 'u-maya',
          if (entity == 'person.maya')
            'entity_picture': 'https://ha.example.com/maya.png',
        },
      };
      bus.publish(
        const VoiceSpeakerChanged(
          'Ana',
          id: 'a1',
          color: '#112233',
          person: 'person.maya',
          score: 0.9,
        ),
      );
      await pumpEventQueue();
      final speaker = voices.last.state['speaker'] as Map;
      expect(speaker['person'], 'person.maya');
      expect(speaker['personName'], 'Maya');
      expect(speaker['color'], '#112233');
      expect(speaker['picture'], true);
    });
  });

  group('JS API', () {
    late JsApiManager api;

    setUp(() async {
      await on();
      bus.publish(ana);
      await pumpEventQueue();
      api = JsApiManager(bus, commands, Logger(), '1.0.0')
        ..faceRecognitionOrigins = () => {
          'http://homeassistant.local:8123',
          'https://pages.example.com',
        };
    });

    Future<Object?> read(String? origin) =>
        api.handleCall(['getFaceRecognition'], origin: origin);

    test('Home Assistant and custom pages read who is at the kiosk', () async {
      expect(
        (await read('http://homeassistant.local:8123') as Map)['name'],
        'Ana',
      );
      expect((await read('https://pages.example.com') as Map)['name'], 'Ana');
    });

    test('any other site and frames inside a page read nothing', () async {
      expect(await read('https://elsewhere.example.com'), isNull);
      expect(await read('http://homeassistant.local:8124'), isNull);
      expect(await read('file:///sdcard/page.html'), isNull);
      expect(await read(null), isNull);
    });

    test('without a source of origins no page reads it', () async {
      api.faceRecognitionOrigins = null;
      expect(await read('http://homeassistant.local:8123'), isNull);
    });

    test('Vision Match and Voice Match go to the same pages', () async {
      for (final method in ['getVisionMatch', 'getVoiceMatch']) {
        expect(
          await api.handleCall([
            method,
          ], origin: 'http://homeassistant.local:8123'),
          isA<Map<String, Object?>>(),
        );
        expect(
          await api.handleCall([
            method,
          ], origin: 'https://elsewhere.example.com'),
          isNull,
        );
      }
      final vision =
          await api.handleCall([
                'getVisionMatch',
              ], origin: 'https://pages.example.com')
              as Map;
      expect((vision['atKiosk'] as Map)['id'], 'a1');
    });
  });
}
