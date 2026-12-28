import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../gestures/gesture_mappings.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import 'client_key.dart';
import 'ground_control_socket.dart';
import 'mine.dart';

/// What Home Assistant says of a person entity: its name, the Home
/// Assistant user behind it and its picture's address.
typedef HaPerson = ({String name, String? user, String? picture});

/// Kiosk Satellite Ground Control: finds the service, keeps this kiosk's
/// control connection to it and tells the rest of the app where it is.
///
/// The service is a Home Assistant app or a Docker container that runs
/// what is too heavy for a kiosk on a capable machine. Its first feature is
/// Voice Match: who is talking, and when someone else starts. It advertises
/// `_ks-groundctl._tcp` over mDNS, unless the Address setting names it.
/// The kiosk signs in with its Home Assistant token.
///
/// The control connection (`/api/kiosk`) opens with a challenge from the
/// service, which this kiosk signs with Kiosk Satellite's client key
/// (client_key.dart) in its hello. The hello carries this kiosk's device
/// id, name, model and Voice Match features, so enrollments and sessions
/// know where they came from and the Kiosks page shows what is on. A new
/// kiosk waits until it is approved in the Ground Control app, which then
/// sends a ticket and everyone's names and colors. The voice turns open
/// their own session sockets (voice_match_client.dart) with that ticket;
/// this manager only publishes the address and ticket they use, as
/// [GroundControlServiceChanged].
class GroundControlManager extends Manager {
  GroundControlManager(
    super.bus,
    super.commands,
    super.log,
    this._settings, {
    Future<ClientKey?> Function()? clientKey,
  }) : _loadKey = clientKey ?? _bridgeKey;

  final SettingsManager _settings;
  final Future<ClientKey?> Function() _loadKey;
  Future<ClientKey?>? _key;

  /// The key this build was made with, from GroundControlBridge.
  static Future<ClientKey?> _bridgeKey() async {
    try {
      final raw = await _methods.invokeMethod<Map<Object?, Object?>>(
        'clientKey',
      );
      final id = raw?['id'];
      final seed = raw?['seed'];
      if (id is String && seed is List<int>) return ClientKey(id, seed);
    } on PlatformException {
      // No key.
    } on MissingPluginException {
      // Tests and platforms without the bridge.
    }
    return null;
  }

  @override
  String get name => 'ground_control';

  static const _methods = MethodChannel('kiosk_satellite/ground_control');
  static const _found = EventChannel('kiosk_satellite/ground_control_stream');

  /// off, searching, connecting, connected, unreachable, waiting_ha (Ground
  /// Control can't ask Home Assistant about the token), refused, pending
  /// (waiting for approval), declined or unsigned (a build without the
  /// client key).
  String status = 'off';
  String? baseUrl;
  String version = '';
  String model = '';
  List<Map<String, Object?>> people = const [];

  /// What Home Assistant says of the person entities Ground Control's
  /// people are linked to (their Person under What's theirs), by entity id,
  /// looked up once per people list. Null for an entity it doesn't have.
  /// Overrides Ground Control's saved [thing] for [speaker] when configured
  /// directly on a user in Users & Roles.
  String? Function(String thing, Speaking speaker)? mineOverride;

  /// Resolves a Ground Control person's Home Assistant `person.*` entity when
  /// linked in Users & Roles.
  String? Function(String personId)? personEntityOf;

  /// Resolves the Voice Match policy and allowed Ground Control person IDs for
  /// this kiosk from `voice_match.policy` and Users & Roles.
  ({String policy, List<String> people}) Function(String policySetting)?
  resolveVoiceMatchGate;

  /// What "my [thing]" is for a speaker Ground Control keeps none for, set
  /// by the composition root: the to-do list Settings > To-do links to
  /// their person or names after them.
  String? Function(String thing, Speaking speaker)? mineFallback;

  /// Whether someone in the home has a [thing] of their own that way.
  bool Function(String thing)? mineOthers;

  /// Whether a configured user in Users & Roles has [thing] set, independent
  /// of Ground Control enrollment.
  bool Function(String thing)? mineMultiUserOthers;

  /// Enriched active speaker for voice turns (combining Voice Match with
  /// Users & Roles and active-profile fallback when Voice Match is off).
  Speaking? Function()? effectiveSpeaking;

  final _haPersons = <String, Future<HaPerson?>>{};

  /// The lookups already answered, for the states read synchronously.
  final _haPersonsKnown = <String, HaPerson>{};

  /// Reads a person entity's state from Home Assistant. Tests replace it.
  @visibleForTesting
  late Future<Map<String, Object?>?> Function(String entity) haStateOf =
      _fetchHaState;

  /// Posts JSON to Ground Control HTTP endpoints. Tests replace it.
  @visibleForTesting
  late Future<http.Response> Function(
    Uri url, {
    Map<String, String>? headers,
    Object? body,
  })
  httpPost = http.post;

  /// The picture of the Home Assistant person a Ground Control person is
  /// linked to, as an address to load with the Home Assistant token. Null
  /// when they have none.
  Future<String?> pictureOf(String personId) async {
    final entity =
        personEntityOf?.call(personId) ?? thingsOf(personId, people)['person'];
    return entity == null ? null : pictureOfPerson(entity);
  }

  /// The picture of the Home Assistant person [entity], as an address to
  /// load with the Home Assistant token. Null when they have none.
  Future<String?> pictureOfPerson(String entity) async =>
      entity.isEmpty ? null : (await _haPerson(entity))?.picture;

  Future<HaPerson?> _haPerson(String entity) =>
      _haPersons[entity] ??= _lookUpHaPerson(entity);

  String get _haBase =>
      _settings.get(defs.haUrl).trim().replaceFirst(RegExp(r'/+$'), '');

  Future<Map<String, Object?>?> _fetchHaState(String entity) async {
    final base = _haBase;
    final token = _settings.get(defs.haToken);
    if (base.isEmpty || token.isEmpty) return null;
    final r = await http
        .get(
          Uri.parse('$base/api/states/$entity'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return null;
    final state = jsonDecode(r.body);
    return state is Map ? state.cast<String, Object?>() : null;
  }

  Future<HaPerson?> _lookUpHaPerson(String entity) async {
    try {
      final state = await haStateOf(entity);
      final attrs = state?['attributes'];
      if (attrs is! Map) return null;
      String? text(Object? v) => v is String && v.isNotEmpty ? v : null;
      final picture = text(attrs['entity_picture']);
      final base = _haBase;
      final person = (
        name: text(attrs['friendly_name']) ?? '',
        user: text(attrs['user_id']),
        picture: picture == null
            ? null
            : picture.startsWith('http://') || picture.startsWith('https://')
            ? picture
            : base.isEmpty
            ? null
            : '$base${picture.startsWith('/') ? '' : '/'}$picture',
      );
      _haPersonsKnown[entity] = person;
      _recognitionChanged();
      return person;
    } on Object catch (e) {
      log.debug(name, 'no Home Assistant details for $entity: $e');
      // Try again next time: Home Assistant may have been away.
      unawaited(Future(() => _haPersons.remove(entity)));
      return null;
    }
  }

  /// Looks up the Home Assistant person of everyone linked to one, so the
  /// vision.match and voice.match states carry their name and user.
  void _lookUpHaPersons() {
    _haPersons.clear();
    _haPersonsKnown.clear();
    for (final p in people) {
      final entity = thingsOf(p['id'] as String?, people)['person'];
      if (entity != null && entity.isNotEmpty) unawaited(_haPerson(entity));
    }
  }

  /// A person as the vision.match and voice.match states and
  /// vision.arrival carry them: Ground Control's id, name and color, the
  /// Home Assistant person they are linked to with its name and user, and
  /// how close the match was (0 to 1). [id] null is someone nobody
  /// enrolled. [person] is their Home Assistant person where Users & Roles
  /// has another than Ground Control.
  Map<String, Object?> who(
    String? id, {
    String name = '',
    String? color,
    double? score,
    String? person,
  }) {
    final entity = person ?? thingsOf(id, people)['person'] ?? '';
    final ha = entity.isEmpty ? null : _haPersonsKnown[entity];
    final known = id == null
        ? null
        : people.where((p) => p['id'] == id).firstOrNull;
    final fallback = known?['color'];
    return {
      'id': id,
      'name': name,
      'color': color ?? (fallback is String ? fallback : null),
      'person': entity,
      'personName': ha?.name ?? '',
      'user': ha?.user,
      'score': score == null ? null : (score * 1000).round() / 1000,
    };
  }

  ({String? id, String name, String? by})? _speaking;

  /// Who Voice Match placed in this kiosk's last voice turn, with their
  /// things as Ground Control has them now. Null before the voice is
  /// placed, for a voice nobody enrolled and with Voice Match off.
  Speaking? get speaking {
    final s = _speaking;
    if (s == null || s.id == null) return null;
    return Speaking(
      id: s.id,
      name: s.name,
      by: s.by,
      things: thingsOf(s.id, people),
    );
  }

  /// The enrollment on this kiosk, as VoiceMatchEnrollment.toJson gives
  /// it, while it runs and its result shows.
  Map<String, Object?>? enrollment;

  /// The app's page in Home Assistant (`/hassio/ingress/<slug>`) when the
  /// service runs as a Home Assistant app.
  String? appPath;

  /// How the service is installed, for the Ground Control page and Kiosk
  /// Satellite Analytics: `install` (ha_app, docker or python), `arch`,
  /// `cuda` (the CUDA image's version, empty for the other images), `onGpu`
  /// and `gpu` (what the GPU is used through: cuda, openvino, vulkan or empty
  /// on a CPU). Empty from a Ground Control that doesn't say. One from before
  /// the OpenVINO and Vulkan images has no `gpu`.
  Map<String, Object?> install = const {};

  /// What the Ground Control page shows under Runs on. A Ground Control
  /// that doesn't say what its GPU is used through only had CUDA.
  static String runsOn(Map<String, Object?> install) {
    final gpu = install['gpu'];
    if (gpu is! String) return install['onGpu'] == true ? 'CUDA' : 'CPU';
    if (gpu.isEmpty) return 'CPU';
    return const {
          'cuda': 'CUDA',
          'openvino': 'OpenVINO',
          'vulkan': 'Vulkan',
        }[gpu] ??
        gpu;
  }

  /// Where Open goes: the app's page in Home Assistant, or the Docker
  /// container's own web page. Null until connected.
  String? get appUrl {
    final base = baseUrl;
    if (status != 'connected' || base == null) return null;
    final path = appPath;
    final ha = _settings
        .get(defs.haUrl)
        .trim()
        .replaceFirst(RegExp(r'/+$'), '');
    if (path != null && ha.isNotEmpty) return '$ha$path';
    return '$base/';
  }

  final _subs = <StreamSubscription<Object?>>[];
  StreamSubscription<Object?>? _discovery;
  final _discovered = <String, String>{};
  bool _discovering = false;
  WebSocketChannel? _socket;
  StreamSubscription<Object?>? _socketSub;
  Timer? _retry;
  int _attempt = 0;
  int _generation = 0;

  /// How long to wait before asking about a refused token again.
  static const _refusedWait = Duration(minutes: 5);

  /// Asks Home Assistant about this kiosk's token: null when it is good,
  /// `invalid token` when it is not and anything else when it could not be
  /// asked (HomeAssistantManager.checkConnection).
  Future<String?> Function()? checkHomeAssistant;
  String? _published;
  String? _publishedTicket;

  /// The ticket the service gave this kiosk once it was approved, for the
  /// session and enrollment sockets.
  String? ticket;

  /// The hello to sign when the service's challenge comes.
  Map<String, Object?>? _pendingHello;

  bool get _enabled => _settings.get(defs.groundControlEnabled);

  /// Whether the Ground Control app can record a voice here: Allow
  /// enrollment here, on a kiosk that runs Voice Match.
  bool get _enrollAllowed =>
      _settings.voiceSatelliteOn &&
      _settings.get(defs.voiceMatchEnabled) &&
      _settings.get(defs.voiceMatchAllowEnroll);

  /// The settings that make what [features] says.
  static final _featureKeys = {
    defs.voiceEnabled.key,
    defs.voiceCompanionMode.key,
    defs.voiceMatchEnabled.key,
    defs.voiceMatchPolicy.key,
    defs.usersDirectory.key,
    defs.usersAllowedProfiles.key,
    defs.voiceMatchEndOnOtherVoice.key,
    defs.voiceMatchIsolation.key,
    defs.voiceMatchWakeWordAligner.key,
    defs.voiceMatchSpeakerSensor.key,
    defs.voiceMatchShowSpeaker.key,
    defs.voiceMatchAllowEnroll.key,
    defs.visionMatchEnabled.key,
    defs.visionMatchFaceDetection.key,
    defs.visionMatchFaceRecognition.key,
    defs.visionMatchFaceConfirmsVoice.key,
    defs.visionMatchHandGestures.key,
    defs.screensaverDismissOnFace.key,
    defs.screensaverPostponeOnFace.key,
    defs.gestureMappings.key,
    defs.groundControlFleetEnabled.key,
    defs.groundControlFleetSync.key,
    defs.groundControlFleetBackups.key,
    defs.fleetLeader.key,
    defs.fleetLeaderInfo.key,
  };

  /// Face Recognition on this kiosk: Vision Match with its faces looked at
  /// on Ground Control, and the switch.
  bool get faceRecognition =>
      _settings.get(defs.groundControlEnabled) &&
      _settings.get(defs.cameraEnabled) &&
      _settings.get(defs.visionMatchEnabled) &&
      _settings.get(defs.visionMatchFaceDetection) &&
      _settings.get(defs.visionMatchFaceRecognition);

  /// The Voice Match and Vision Match features this kiosk has on, for the
  /// Kiosks page of the Ground Control app.
  Map<String, Object?> get features {
    final s = _settings;
    final rawPolicy = s.get(defs.voiceMatchPolicy);
    final gate = resolveVoiceMatchGate != null
        ? resolveVoiceMatchGate!(rawPolicy)
        : (
            policy: (rawPolicy == 'allowed' || rawPolicy == 'people')
                ? 'enrolled'
                : 'anyone',
            people: const <String>[],
          );
    return {
      'voice_match': s.voiceSatelliteOn && s.get(defs.voiceMatchEnabled),
      'policy': gate.policy,
      if (gate.policy == 'people' && gate.people.isNotEmpty)
        'people': gate.people,
      'trimming': s.get(defs.voiceMatchEndOnOtherVoice),
      'isolation': s.get(defs.voiceMatchIsolation),
      // Ground Control 2026.12.4 to 2026.12.7 had a Wake Word Verifier.
      // Its Kiosks page shows it as on for a kiosk that doesn't say, and
      // each session says no (VoiceMatchTurn), so the kiosk says no here.
      'wake_word_verifier': false,
      'wake_word_aligner': s.get(defs.voiceMatchWakeWordAligner),
      'speaker_sensor': s.get(defs.voiceMatchSpeakerSensor),
      'show_speaker': s.get(defs.voiceMatchShowSpeaker),
      'vision_match': s.get(defs.visionMatchEnabled),
      'face_detection': s.get(defs.visionMatchFaceDetection),
      'face_recognition': faceRecognition,
      // Confirm voices with faces: Ground Control takes a close voice for
      // the person it sees at the kiosk.
      'face_confirms_voice':
          faceRecognition && s.get(defs.visionMatchFaceConfirmsVoice),
      'hand_gestures': s.get(defs.visionMatchHandGestures),
      'dismiss_on_face': s.get(defs.screensaverDismissOnFace),
      'postpone_on_face': s.get(defs.screensaverPostponeOnFace),
      'finger_gestures': decodeGestureMappings(
        s.get(defs.gestureMappings),
      ).where((m) => m.triggerType == 'fingers').length,
      'fleet_management': s.get(defs.groundControlFleetEnabled),
      'settings_sync': s.get(defs.groundControlFleetSync),
      'automatic_backups': s.get(defs.groundControlFleetBackups),
      'fleet_leader': s.get(defs.fleetLeader),
      if (_followedLeaderId case final String fid when fid.isNotEmpty)
        'fleet_follows': fid,
    };
  }

  String? get _followedLeaderId {
    final raw = _settings.get(defs.fleetLeaderInfo);
    if (raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw);
      final id = m is Map ? '${m['id'] ?? ''}' : '';
      return id.isEmpty ? null : id;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> init() async {
    _subs.add(
      bus.on<SettingChanged>().listen((e) {
        if (_faceRecognitionKeys.contains(e.key)) _recognitionChanged();
        if (_voiceMatchKeys.contains(e.key)) _voiceMatchChanged();
        if (e.key == defs.haUrl.key || e.key == defs.haToken.key) {
          _lookUpHaPersons();
        }
        if (_featureKeys.contains(e.key)) {
          _sendSettings();
          return;
        }
        if (e.key == defs.groundControlEnabled.key ||
            e.key == defs.groundControlAddress.key ||
            e.key == defs.haToken.key ||
            e.key == defs.fleetId.key ||
            e.key == defs.deviceName.key ||
            (e.key == defs.deviceHostname.key &&
                _settings.get(defs.fleetId).isEmpty)) {
          unawaited(_apply());
        }
      }),
    );
    _subs.add(bus.on<VoiceMatchEnrollmentChanged>().listen(_onEnrollment));
    _subs.add(
      bus.on<VoiceSpeakerChanged>().listen((e) {
        _speaking = e.name.isEmpty ? null : (id: e.id, name: e.name, by: e.by);
        // A new turn clears the speaker: nothing was placed yet.
        if (e.name.isNotEmpty || e.score != null) _speakerEvent(e);
        // Its name and picture, for whoever Users & Roles links.
        if (e.person case final person?) unawaited(_haPerson(person));
        _voiceSpeaker = e;
        _voicePhase = e.name.isNotEmpty
            ? 'recognized'
            : e.score != null
            ? 'unknown'
            : 'matching';
        _voiceMatchChanged();
      }),
    );
    _subs.add(
      bus.on<VoiceSatelliteStateChanged>().listen((e) {
        // A turn that ended before its voice was placed placed nobody.
        if (e.state == 'idle' && _voicePhase == 'matching') {
          _voicePhase = 'none';
          _voiceMatchChanged();
        }
      }),
    );
    _subs
      ..add(
        bus.on<FaceArrived>().listen(
          (e) => _faceEvent('arrived', e.id, e.name),
        ),
      )
      ..add(bus.on<FaceLeft>().listen((e) => _faceEvent('left', e.id, e.name)))
      ..add(
        bus.on<FaceInViewChanged>().listen((e) {
          _inView = e;
          _recognitionChanged();
        }),
      )
      ..add(
        bus.on<VisionPresenceChanged>().listen((e) {
          _presence = e;
          _recognitionChanged();
        }),
      )
      ..add(
        bus.on<FacePinSkipped>().listen(
          (e) => _faceEvent('pin_skipped', e.id, e.name, {
            'mode': e.lockdown ? 'lockdown' : 'kiosk',
          }),
        ),
      )
      ..add(
        bus.on<FaceLockdownChanged>().listen((e) {
          if (!e.locked) _faceEvent('lockdown_off', e.id, e.name ?? '');
        }),
      );
    commands.register(
      Command(
        name: 'groundControlStatus',
        description:
            'Kiosk Satellite Ground Control: whether it is on and connected, '
            'its address and version, and who is enrolled',
        quiet: true,
        handler: (_) async => CommandResult.ok(describe()),
      ),
    );
    commands.register(
      Command(
        name: 'faceRecognitionState',
        description:
            'Kiosk Satellite Face Recognition: who is at the kiosk, everyone '
            'recognized in view and, with Presence sensors on, whether '
            'someone is in front of the kiosk and looking at it',
        quiet: true,
        handler: (_) async => CommandResult.ok(faceRecognitionState()),
      ),
    );
    commands.register(
      Command(
        name: 'visionMatchState',
        description:
            'Kiosk Satellite Vision Match: who Face Recognition sees at the '
            'kiosk with their Home Assistant person and user and match '
            'score, everyone recognized in view and, with Presence sensors '
            'on, whether someone is in front of the kiosk and looking at it',
        quiet: true,
        handler: (_) async => CommandResult.ok(visionMatchState()),
      ),
    );
    commands.register(
      Command(
        name: 'voiceMatchState',
        description:
            'Kiosk Satellite Voice Match: who is speaking in this kiosk\'s '
            'voice turn, with their Home Assistant person and user, the '
            'match score and how the voice was placed',
        quiet: true,
        handler: (_) async => CommandResult.ok(voiceMatchState()),
      ),
    );
    commands.register(
      Command(
        name: 'groundControlMine',
        description:
            'What "my" to-do list, calendar, playlist or person means for '
            'the person speaking in this kiosk\'s voice turn, as the Kiosk '
            'Satellite scripts ask for it',
        params: const {'thing': 'todo_list, calendar, playlist or person'},
        // The voice requests manager logs each one with its outcome.
        quiet: true,
        handler: (p) async {
          final thing = '${p['thing'] ?? ''}'.trim();
          return CommandResult.ok(
            resolveMine(
              thing,
              p.containsKey('speaking')
                  ? Speaking.from(p['speaking'])
                  : (effectiveSpeaking?.call() ?? speaking),
              people,
              override: (speaker) => mineOverride?.call(thing, speaker),
              fallback: (speaker) => mineFallback?.call(thing, speaker),
              othersHave: mineOthers?.call(thing) ?? false,
              multiUserOthers: mineMultiUserOthers?.call(thing) ?? false,
            ),
          );
        },
      ),
    );
    await _apply();
  }

  Map<String, Object?> describe() => {
    'enabled': _enabled,
    'status': status,
    'baseUrl': baseUrl,
    'version': version,
    'model': model,
    'people': people,
    'appUrl': appUrl,
    // Runs as a Home Assistant app, not a Docker container.
    'haApp': appPath != null,
    'install': install,
    'allowEnroll': _enrollAllowed,
    'enrollment': enrollment,
  };

  /// Puts the voice Voice Match placed on Home Assistant's bus as
  /// `esphome.kiosk_satellite_speaker`, for automations: who it is, their
  /// Home Assistant person when Ground Control has one, the score and how
  /// it was placed. A voice nobody enrolled comes with an empty name.
  void _speakerEvent(VoiceSpeakerChanged e) {
    final person =
        e.person ??
        personEntityOf?.call(e.id ?? '') ??
        thingsOf(e.id, people)['person'];
    bus.publish(
      HaEventRequested('kiosk_satellite_speaker', {
        'event_type': e.name.isEmpty ? 'unknown' : 'recognized',
        'name': e.name,
        'person': person ?? '',
        'score': e.score,
        'by': e.name.isEmpty ? '' : e.by ?? 'voice',
      }),
    );
  }

  /// The latest of who Face Recognition sees and of the Presence sensors.
  FaceInViewChanged _inView = const FaceInViewChanged();
  VisionPresenceChanged? _presence;
  String? _faceRecognitionSent;

  /// The settings [faceRecognitionState] follows.
  static final _faceRecognitionKeys = {
    defs.groundControlEnabled.key,
    defs.cameraEnabled.key,
    defs.visionMatchEnabled.key,
    defs.visionMatchFaceDetection.key,
    defs.visionMatchFaceRecognition.key,
    defs.visionMatchPresenceSensors.key,
  };

  /// What plugins with the face.recognition capability and Home Assistant
  /// and custom pages read of Face Recognition: whether it runs, the person
  /// at the kiosk (empty name when nobody known is in view), everyone
  /// recognized in view with the person at the kiosk first, and the
  /// Presence and Looking at the kiosk sensors, null while Presence sensors
  /// is off. Ground Control's person ids stay private: the Home Assistant
  /// person is the key to act on.
  Map<String, Object?> faceRecognitionState() {
    final on = faceRecognition;
    final sensors = _presenceSensors;
    final view = on ? _inView : const FaceInViewChanged();
    String person(String? id) => thingsOf(id, people)['person'] ?? '';
    final id = view.id;
    return {
      'enabled': on,
      'name': id == null ? '' : view.name,
      'person': person(id),
      'color': id == null ? null : view.color ?? view.colors[id],
      'people': [
        for (final p in view.people)
          {'name': p.name, 'person': person(p.id), 'color': view.colors[p.id]},
      ],
      'present': sensors ? _presence?.present ?? false : null,
      'looking': sensors ? _presence?.looking ?? false : null,
    };
  }

  /// Vision Match > Presence sensors, with what it needs.
  bool get _presenceSensors {
    final s = _settings;
    return s.get(defs.groundControlEnabled) &&
        s.get(defs.cameraEnabled) &&
        s.get(defs.visionMatchEnabled) &&
        s.get(defs.visionMatchFaceDetection) &&
        s.get(defs.visionMatchPresenceSensors);
  }

  /// The most people in view the vision.match state lists. Ground Control
  /// names up to three faces at once, so this leaves room without letting
  /// the list grow unbounded.
  static const maxPeopleInView = 8;

  /// What plugins with the vision.match capability and Home Assistant and
  /// custom pages read of Vision Match: whether Face Recognition runs, the
  /// person at the kiosk (null when nobody known is in view), everyone
  /// recognized in view with the person at the kiosk first, each as [who]
  /// gives them and the Presence and Looking at the kiosk sensors, null
  /// while Presence sensors is off.
  Map<String, Object?> visionMatchState() {
    final on = faceRecognition;
    final sensors = _presenceSensors;
    final view = on ? _inView : const FaceInViewChanged();
    final id = view.id;
    return {
      'enabled': on,
      'atKiosk': id == null
          ? null
          : who(
              id,
              name: view.name,
              color: view.color ?? view.colors[id],
              score: view.score ?? view.scores[id],
            ),
      'people': [
        for (final p in view.people.take(maxPeopleInView))
          who(
            p.id,
            name: p.name,
            color: view.colors[p.id],
            score: p.id == id
                ? view.score ?? view.scores[p.id]
                : view.scores[p.id],
          ),
      ],
      'present': sensors ? _presence?.present ?? false : null,
      'looking': sensors ? _presence?.looking ?? false : null,
    };
  }

  /// The latest voice Voice Match placed and where the turn is:
  /// `none` (no turn yet or the turn ended with nobody placed),
  /// `matching`, `recognized` or `unknown`.
  VoiceSpeakerChanged? _voiceSpeaker;
  String _voicePhase = 'none';
  String? _voiceMatchSent;

  /// The settings [voiceMatchState] follows.
  static final _voiceMatchKeys = {
    defs.groundControlEnabled.key,
    defs.voiceEnabled.key,
    defs.voiceCompanionMode.key,
    defs.voiceMatchEnabled.key,
    defs.voiceMatchShowSpeaker.key,
    defs.voiceShowSpeakerName.key,
    defs.voiceShowSpeakerPicture.key,
  };

  /// Voice Match runs on this kiosk's voice turns: it is on and Ground
  /// Control is connected.
  bool get voiceMatchOn => _voiceMatchOn;
  bool get _voiceMatchOn =>
      _enabled &&
      _settings.voiceSatelliteOn &&
      _settings.get(defs.voiceMatchEnabled) &&
      status == 'connected';

  /// What plugins with the voice.match capability and Home Assistant and
  /// custom pages read of Voice Match: whether it runs, whether the overlay
  /// shows the speaker's name (`show`) and picture (`showPicture`), where
  /// the voice turn is and the speaker as [who] gives them with how the
  /// voice was placed (`by`) and whether Home Assistant has a picture of
  /// them (`picture`). The speaker stays
  /// after the turn until the next one starts, like the Speaker sensor. A
  /// voice nobody enrolled has only a score.
  Map<String, Object?> voiceMatchState() {
    final on = _voiceMatchOn;
    final e = _voiceSpeaker;
    final phase = on ? _voicePhase : 'none';
    final placed = phase == 'recognized' || phase == 'unknown';
    final shown = _settings.get(defs.voiceMatchShowSpeaker);
    return {
      'enabled': on,
      'show': shown && _settings.get(defs.voiceShowSpeakerName),
      'showPicture': shown && _settings.get(defs.voiceShowSpeakerPicture),
      'state': phase,
      'speaker': !placed || e == null
          ? null
          : {
              ...who(
                e.name.isEmpty ? null : e.id,
                name: e.name,
                color: e.color,
                score: e.score,
                person: e.name.isEmpty ? null : e.person,
              ),
              'by': e.name.isEmpty ? null : e.by ?? 'voice',
              'picture':
                  e.name.isNotEmpty &&
                  _haPersonsKnown[e.person ??
                              thingsOf(e.id, people)['person']]
                          ?.picture !=
                      null,
            },
    };
  }

  /// Publishes [FaceRecognitionChanged] and [VisionMatchChanged] when what
  /// they report moved.
  void _recognitionChanged() {
    final face = faceRecognitionState();
    final faceValue = jsonEncode(face);
    if (faceValue != _faceRecognitionSent) {
      _faceRecognitionSent = faceValue;
      bus.publish(FaceRecognitionChanged(face));
    }
    final vision = visionMatchState();
    final visionValue = jsonEncode(vision);
    if (visionValue != _visionMatchSent) {
      _visionMatchSent = visionValue;
      bus.publish(VisionMatchChanged(vision));
    }
    // A Home Assistant person landed: the speaker carries it too.
    _voiceMatchChanged();
  }

  String? _visionMatchSent;

  /// Publishes [VoiceMatchChanged] when what it reports moved.
  void _voiceMatchChanged() {
    if (!_voiceMatchOn) {
      _voiceSpeaker = null;
      _voicePhase = 'none';
    }
    final state = voiceMatchState();
    final value = jsonEncode(state);
    if (value == _voiceMatchSent) return;
    _voiceMatchSent = value;
    bus.publish(VoiceMatchChanged(state));
  }

  /// Face Recognition on Home Assistant's bus as
  /// `esphome.kiosk_satellite_face`, for automations: someone arrived or
  /// left on the arrival card's rule, or the PIN was skipped or Lockdown
  /// Mode turned off because they were recognized. With their Home
  /// Assistant person when Ground Control has one.
  void _faceEvent(
    String type,
    String? id,
    String who, [
    Map<String, Object?> extra = const {},
  ]) {
    final person = thingsOf(id, people)['person'] ?? '';
    bus.publish(
      HaEventRequested('kiosk_satellite_face', {
        'event_type': type,
        'name': who,
        'person': person,
        ...extra,
      }),
    );
    if (type == 'arrived' || type == 'left') {
      final view = _inView;
      bus.publish(
        FaceArrivalReported(
          type: type,
          name: who,
          person: person,
          who: this.who(
            id,
            name: who,
            color: id == null ? null : view.colors[id],
            score: id == null ? null : view.scores[id],
          ),
        ),
      );
    }
  }

  /// Tell the service when an enrollment it asked for did not start or
  /// ended on the kiosk's side, so the app is not left waiting.
  void _onEnrollment(VoiceMatchEnrollmentChanged e) {
    final state = e.state;
    if (state?['phase'] != 'refused') {
      enrollment = state;
      bus.publish(const RemoteStatusChanged('ground-control'));
    }
    if (state == null) return;
    final phase = state['phase'];
    final code = state['code'];
    if (phase == 'refused' ||
        (phase == 'failed' &&
            const {'no_mic', 'stopped', 'lost'}.contains(code))) {
      _send({
        'type': 'enroll_error',
        'person_id': state['personId'],
        'code': code,
        'message': state['message'] ?? '',
      });
    }
  }

  /// Starts over from the settings: stop what runs, then connect again.
  Future<void> _apply() async {
    final gen = ++_generation;
    _retry?.cancel();
    _attempt = 0;
    await _closeSocket();
    if (!_enabled) {
      await _stopDiscovery();
      _setStatus('off', null);
      return;
    }
    final typed = _settings.get(defs.groundControlAddress).trim();
    if (typed.isNotEmpty) {
      await _stopDiscovery();
      baseUrl = normalizeAddress(typed);
      _connect(gen);
      return;
    }
    baseUrl = null;
    _setStatus('searching', null);
    await _startDiscovery();
    if (_discovered.isNotEmpty) {
      baseUrl = _discovered.values.first;
      _connect(gen);
    }
  }

  /// `host`, `host:port` or a URL, as an http(s) base URL. A URL without a
  /// port uses its scheme's default, 443 for https and 80 for http, and a
  /// bare host uses 10900. A typed port is kept even when it is the
  /// scheme's default, which Uri drops from `hasPort`. An IPv6 address keeps its brackets, and one typed
  /// without them and without a port gets them.
  @visibleForTesting
  static String normalizeAddress(String typed) {
    var t = typed.trim();
    final hasScheme = t.contains('://');
    if (!hasScheme) {
      // Two or more colons without brackets can only be a bare IPv6 address.
      if (!t.contains('[') && ':'.allMatches(t).length > 1) {
        final end = t.indexOf(RegExp(r'[/?#]'));
        t = end < 0 ? '[$t]' : '[${t.substring(0, end)}]${t.substring(end)}';
      }
      t = 'http://$t';
    }
    final uri = Uri.parse(t);
    final rest = t.substring(t.indexOf('://') + 3);
    final authority = rest.split(RegExp(r'[/?#]')).first;
    final hostPort = authority.substring(authority.lastIndexOf('@') + 1);
    final typedPort = RegExp(
      hostPort.startsWith('[') ? r'\]:\d+$' : r':\d+$',
    ).hasMatch(hostPort);
    // A typed scheme brings its default port, 443 or 80, for a reverse proxy.
    final port = typedPort || hasScheme ? uri.port : 10900;
    final host = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
    return '${uri.scheme}://$host:$port';
  }

  Future<void> _startDiscovery() async {
    _discovery ??= _found.receiveBroadcastStream().listen((raw) {
      if (raw is! Map) return;
      final e = raw.cast<String, Object?>();
      final name = '${e['name'] ?? ''}';
      if (e['event'] == 'found') {
        final host = '${e['host'] ?? ''}';
        final port = e['port'];
        if (host.isEmpty || port is! int) return;
        final url = host.contains(':')
            ? 'http://[$host]:$port'
            : 'http://$host:$port';
        _discovered[name] = url;
        log.info(this.name, 'found Ground Control at $url');
        if (_enabled &&
            baseUrl == null &&
            _settings.get(defs.groundControlAddress).trim().isEmpty) {
          baseUrl = url;
          _connect(_generation);
        }
      } else if (e['event'] == 'lost') {
        _discovered.remove(name);
      }
    }, onError: (Object _) {});
    if (_discovering) return;
    _discovering = true;
    try {
      await _methods.invokeMethod<void>('start');
    } on PlatformException catch (err) {
      log.warn(name, 'discovery did not start: ${err.message}');
    } on MissingPluginException {
      // Tests and platforms without the bridge.
    }
  }

  Future<void> _stopDiscovery() async {
    if (!_discovering) return;
    _discovering = false;
    _discovered.clear();
    try {
      await _methods.invokeMethod<void>('stop');
    } on PlatformException {
      // Stopped anyway.
    } on MissingPluginException {
      // Tests.
    }
  }

  void _connect(int gen) {
    final base = baseUrl;
    if (base == null || gen != _generation) return;
    _setStatus('connecting', null);
    final uri = Uri.parse(base).replace(
      scheme: base.startsWith('https') ? 'wss' : 'ws',
      path: '/api/kiosk',
    );
    unawaited(() async {
      final hello = await _hello();
      if (gen != _generation) return;
      try {
        final socket = await openGroundControlSocket(
          uri,
          timeout: const Duration(seconds: 8),
        );
        if (gen != _generation) {
          await socket.sink.close();
          return;
        }
        _socket = socket;
        // The hello goes out signed, once the service's challenge comes.
        _pendingHello = hello;
        _socketSub = socket.stream.listen(
          (data) => _onMessage(gen, data),
          onDone: () => _lost(gen, socket.closeCode),
          onError: (Object _) => _lost(gen, null),
          cancelOnError: true,
        );
      } on Object catch (err) {
        log.info(name, 'Ground Control not reachable at $base: $err');
        _lost(gen, null);
      }
    }());
  }

  Future<Map<String, Object?>> _hello() async {
    final info = await commands.execute('getDeviceInfo', const {});
    final data = info.ok && info.data is Map
        ? (info.data as Map).cast<String, Object?>()
        : const <String, Object?>{};
    final deviceName = _settings.get(defs.deviceName).trim();
    final fleetId = _settings.get(defs.fleetId).trim();
    final legacy = legacyDeviceIds;
    return {
      'type': 'hello',
      'token': _settings.get(defs.haToken),
      'device_id': deviceId,
      if (fleetId.isNotEmpty) 'fleet_id': fleetId,
      if (legacy.isNotEmpty) 'legacy_ids': legacy,
      'name': deviceName.isNotEmpty ? deviceName : '${data['name'] ?? ''}',
      'model': '${data['model'] ?? ''}',
      'version': '${data['appVersion'] ?? ''}',
      'enroll': _enrollAllowed,
      'features': features,
    };
  }

  /// Allow enrollment here or a Voice Match feature changed: update the
  /// kiosk entry on Ground Control.
  void _sendSettings() {
    final deviceName = _settings.get(defs.deviceName).trim();
    final fleetId = _settings.get(defs.fleetId).trim();
    _send({
      'type': 'settings',
      if (deviceName.isNotEmpty) 'name': deviceName,
      if (fleetId.isNotEmpty) 'fleet_id': fleetId,
      'enroll': _enrollAllowed,
      'features': features,
    });
  }

  /// Signs the service's challenge into the hello and sends it.
  Future<void> _answer(int gen, String nonce) async {
    final hello = _pendingHello;
    _pendingHello = null;
    if (hello == null) return;
    final key = await (_key ??= _loadKey());
    if (gen != _generation) return;
    if (key == null) {
      log.warn(
        name,
        'this build has no Ground Control client key, so Ground Control '
        'turns it away',
      );
    }
    final proof = key == null
        ? null
        : await key.proof(nonce, '${hello['device_id'] ?? ''}');
    if (gen != _generation) return;
    _send({...hello, 'proof': ?proof});
  }

  void _send(Map<String, Object?> message) {
    try {
      _socket?.sink.add(jsonEncode(message));
    } on Object {
      // Gone: the next connection says hello with the current settings.
    }
  }

  /// The id for this kiosk in Ground Control and on the session sockets.
  String get deviceId => defs.groundControlDeviceId(
    _settings.get(defs.deviceHostname),
    _settings.get(defs.deviceName).trim(),
    _settings.get(defs.fleetId),
  );

  /// Earlier name-based ids for this kiosk so Ground Control can migrate its
  /// existing entry to [deviceId].
  List<String> get legacyDeviceIds => defs.groundControlLegacyDeviceIds(
    _settings.get(defs.deviceHostname),
    _settings.get(defs.deviceName).trim(),
    _settings.get(defs.fleetId),
  );

  void _onMessage(int gen, Object? data) {
    if (gen != _generation || data is! String) return;
    final Map<String, Object?> msg;
    try {
      msg = (jsonDecode(data) as Map).cast<String, Object?>();
    } on Object {
      return;
    }
    switch (msg['type']) {
      case 'challenge':
        final nonce = msg['nonce'];
        if (nonce is String) unawaited(_answer(gen, nonce));
      case 'ticket':
        final t = msg['ticket'];
        ticket = t is String && t.isNotEmpty ? t : null;
      case 'pending':
      case 'declined':
        ticket = null;
        log.info(
          name,
          msg['type'] == 'pending'
              ? 'waiting for approval in the Ground Control app'
              : 'declined in the Ground Control app',
        );
        _attempt = 0;
        _setStatus('${msg['type']}', null);
      case 'people':
        people = [
          for (final p in (msg['people'] as List? ?? const []))
            if (p is Map) p.cast<String, Object?>(),
        ];
        // A person may have been linked to another Home Assistant person.
        _lookUpHaPersons();
        _recognitionChanged();
        version = '${msg['version'] ?? version}';
        model = '${msg['model'] ?? model}';
        final path = msg['app_path'];
        appPath = path is String && path.startsWith('/') ? path : null;
        final kind = msg['install'];
        if (kind is String) {
          install = {
            'install': kind,
            'arch': '${msg['arch'] ?? ''}',
            'cuda': '${msg['cuda'] ?? ''}',
            'onGpu': msg['on_gpu'] == true,
            if (msg['gpu'] is String) 'gpu': msg['gpu'],
          };
        } else {
          // An older Ground Control: nothing left from the one before it.
          install = const {};
        }
        _attempt = 0;
        _setStatus('connected', baseUrl);
      case 'error':
        log.warn(name, 'Ground Control turned this kiosk away: ${msg['code']}');
        if (msg['code'] == 'unauthorized') _setStatus('refused', null);
        if (msg['code'] == 'not_kiosk_satellite') _setStatus('unsigned', null);
      case 'enroll_face':
        final personId = '${msg['person_id'] ?? ''}';
        if (personId.isEmpty) return;
        if (!faceRecognition) {
          log.info(
            name,
            'face enrollment for ${msg['name']} refused: Face Recognition is off',
          );
          _send({
            'type': 'enroll_error',
            'person_id': personId,
            'code': 'off',
            'message': '',
          });
          return;
        }
        bus.publish(
          FaceEnrollRequested(
            personId: personId,
            name: '${msg['name'] ?? ''}',
            color: msg['color'] is String ? msg['color'] as String : null,
          ),
        );
      case 'enroll_face_stop':
        bus.publish(const FaceEnrollStopRequested());
      case 'enroll':
        final personId = '${msg['person_id'] ?? ''}';
        if (personId.isEmpty) return;
        if (!_enrollAllowed) {
          log.info(
            name,
            'enrollment for ${msg['name']} refused: Allow enrollment here is off',
          );
          _send({
            'type': 'enroll_error',
            'person_id': personId,
            'code': 'off',
            'message': '',
          });
          return;
        }
        final target = msg['target_s'];
        bus.publish(
          VoiceMatchEnrollRequested(
            personId: personId,
            name: '${msg['name'] ?? ''}',
            color: msg['color'] is String ? msg['color'] as String : null,
            targetS: target is num ? target.toDouble().clamp(10.0, 300.0) : 45,
          ),
        );
      case 'fleet_backup_request':
        unawaited(_uploadBackup('${msg['kind'] ?? 'automatic'}'));
      case 'fleet_nudge':
      case 'fleet_promote':
      case 'fleet_step_down':
      case 'fleet_follower_reported':
      case 'fleet_invite_answered':
      case 'fleet_auto_update':
      case 'fleet_update_now':
      case 'fleet_install_apk':
        bus.publish(GroundControlFleetEvent('${msg['type']}', msg));
      default:
        break;
    }
  }

  Future<void> _uploadBackup(String kind) async {
    if (!_enabled ||
        !_settings.get(defs.groundControlFleetEnabled) ||
        !_settings.get(defs.groundControlFleetBackups)) {
      return;
    }
    final base = baseUrl;
    final pass = ticket;
    if (base == null || pass == null || pass.isEmpty) return;
    try {
      final exported = await commands.execute('exportConfig', const {
        'dashboards': true,
      });
      if (!exported.ok || exported.data is! Map) return;
      final info = await commands.execute('getDeviceInfo', const {});
      final appVer = info.ok && info.data is Map
          ? '${(info.data as Map)['appVersion'] ?? ''}'
          : '';
      final res = await httpPost(
        Uri.parse('$base/api/fleet/kiosk/backup'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${_settings.get(defs.haToken)}',
          'X-Kiosk-Device': deviceId,
          'X-Kiosk-Ticket': pass,
        },
        body: jsonEncode({
          'kind': kind == 'manual' ? 'manual' : 'automatic',
          'version': appVer,
          'config': exported.data,
        }),
      ).timeout(const Duration(seconds: 30));
      if (res.statusCode == 200) {
        await _settings.set(
          defs.groundControlLastBackupAt,
          DateTime.now().millisecondsSinceEpoch,
        );
        log.info(name, 'sent $kind configuration backup to Ground Control');
      } else {
        log.warn(
          name,
          'Ground Control refused $kind configuration backup (${res.statusCode})',
        );
      }
    } on Object catch (err) {
      log.warn(name, 'could not send configuration backup: $err');
    }
  }

  void _lost(int gen, int? code) {
    if (gen != _generation) return;
    _socketSub?.cancel();
    _socketSub = null;
    _socket = null;
    _pendingHello = null;
    ticket = null;
    if (code == 4401) {
      _setStatus('refused', null);
      _retryRefused(gen);
      return;
    }
    if (code == 4403) {
      // Not Kiosk Satellite to the service: a build without the key.
      _setStatus('unsigned', null);
      return;
    }
    // Ground Control answered, so the address it was found at stays.
    final waitingForHa = code == 4503;
    _setStatus(waitingForHa ? 'waiting_ha' : 'unreachable', null);
    if (!waitingForHa &&
        _settings.get(defs.groundControlAddress).trim().isEmpty &&
        _discovered.isEmpty) {
      baseUrl = null;
      _setStatus('searching', null);
    }
    // Back off: 2, 4, 8 ... up to 60 seconds.
    final wait = Duration(seconds: (2 << _attempt.clamp(0, 5)).clamp(2, 60));
    _attempt++;
    _retry?.cancel();
    _retry = Timer(wait, () {
      if (gen != _generation || !_enabled) return;
      if (baseUrl == null && _discovered.isNotEmpty) {
        baseUrl = _discovered.values.first;
      }
      _connect(gen);
    });
  }

  /// Ground Control before 2026.12.17 also says the token was refused when it
  /// could not reach Home Assistant. Home Assistant counts every refused
  /// token as a failed login and can ban the address it came from, so the
  /// kiosk checks its own token first and only connects again with a good one.
  /// A bad one stops here: a new token starts over in [_apply].
  void _retryRefused(int gen) {
    _retry?.cancel();
    _retry = Timer(_refusedWait, () async {
      final error = await checkHomeAssistant?.call();
      if (gen != _generation || !_enabled) return;
      if (error == null) {
        _connect(gen);
      } else if (error != 'invalid token') {
        _retryRefused(gen);
      }
    });
  }

  Future<void> _closeSocket() async {
    await _socketSub?.cancel();
    _socketSub = null;
    final s = _socket;
    _socket = null;
    if (s != null) {
      try {
        await s.sink.close();
      } on Object {
        // Already gone.
      }
    }
  }

  void _setStatus(String next, String? url) {
    status = next;
    final usable = next == 'connected' ? url : null;
    final pass = usable == null ? null : ticket;
    if (usable != _published || pass != _publishedTicket) {
      _published = usable;
      _publishedTicket = pass;
      bus.publish(
        GroundControlServiceChanged(
          usable,
          ticket: pass,
          deviceId: usable == null ? null : deviceId,
        ),
      );
    }
    // The status row on both settings surfaces.
    bus.publish(const RemoteStatusChanged('ground-control'));
    _voiceMatchChanged();
  }

  @override
  Future<void> dispose() async {
    _generation++;
    _retry?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    await _discovery?.cancel();
    await _closeSocket();
    await _stopDiscovery();
  }
}
