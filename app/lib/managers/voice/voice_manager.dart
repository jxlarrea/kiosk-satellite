import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../core/app_locales.dart';
import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/headless.dart';
import '../../core/manager.dart';
import '../../core/rom_profile.dart';
import '../../l10n/generated/ui_strings.dart';
import '../btproxy/bt_proxy_manager.dart';
import '../analytics/usage_counters.dart';
import '../home_assistant/ha_tts.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import '../voice_timers/voice_timer_manager.dart';
import '../wake_word/engine.dart';
import '../wake_word/pryon/pryon_catalog.dart';
import '../wake_word/vsww/native_mic.dart';
import '../wake_word/wake_word_manager.dart';
import 'assist_view.dart';
import 'companion_voice.dart';
import 'chat_log.dart';
import 'custom_wake_models.dart';
import 'ha_socket.dart';
import 'reactive_level.dart';
import 'realtime/gateway_realtime.dart';
import 'realtime/gemini_live_backend.dart';
import 'realtime/mcp_client.dart';
import 'realtime/openai_realtime_backend.dart';
import 'realtime/realtime_backend.dart';
import 'realtime/realtime_player.dart';
import 'realtime/realtime_session.dart';
import 'realtime/realtime_speech.dart';
import 'realtime/realtime_tools.dart';
import 'remote_speaker.dart';
import 'voice_match_client.dart';
import 'voice_match_enroll.dart';
import 'voice_notice.dart';
import 'voice_session.dart';
import 'wake_catalog.dart';

/// Where Home Assistant stands with this kiosk's satellite.
class VoiceHaState {
  const VoiceHaState({
    this.subscribed = false,
    this.satelliteEntity = '',
    this.entities = const {},
    this.selectsMissing = false,
  });

  /// A Home Assistant session holds the voice assistant subscription: the
  /// kiosk is added and its satellite is live.
  final bool subscribed;

  /// The kiosk's assist_satellite entity, once found in the registry.
  final String satelliteEntity;

  /// Home Assistant's own selects on the kiosk's device, by key: pipeline,
  /// pipeline_2, vad_sensitivity, wake_word, wake_word_2.
  final Map<String, String> entities;

  /// Home Assistant has the satellite but not its Assistant and Wake word
  /// selects, and the kiosk could not reload its ESPHome entry to add them.
  final bool selectsMissing;
}

/// What a realtime provider's row on the Realtime page says.
enum RealtimeStatus { unconfigured, unvalidated, validated, failed }

/// Native Voice Satellite: the kiosk as an Assist satellite of its own,
/// through its ESPHome device. Owns the wake word config, runs the turns
/// ([VoiceSession]), plays announcements, keeps the timers and publishes
/// what the assist overlay draws.
///
/// Active only on the native runtime with Voice Satellite enabled. On the
/// dashboard runtime the Voice Satellite integration's engine in the page
/// drives the wake word manager itself, and this manager keeps its hands off.
class VoiceManager extends Manager implements CompanionVoice {
  VoiceManager(
    super.bus,
    super.commands,
    super.log,
    this._settings,
    this._esphome,
    this._wakeWord, {
    HaSocket? haSocket,
  }) : _haOverride = haSocket {
    // Wire before BtProxyManager opens the ESPHome server so an immediate
    // Home Assistant reconnect at startup never reads an empty wake word list.
    _esphome.onVoiceConfiguration = _configuration;
  }

  final SettingsManager _settings;
  final BtProxyManager _esphome;
  final WakeWordManager _wakeWord;
  final HaSocket? _haOverride;

  @override
  String get name => 'voice';

  /// What the assist overlay draws.
  @override
  final ValueNotifier<AssistView> view = ValueNotifier(AssistView.hidden);

  /// A Voice Match enrollment on this kiosk: the reading screen while it
  /// records, then its result card for a few seconds. Null otherwise.
  final enrollment = ValueNotifier<VoiceMatchEnrollment?>(null);
  late final VoiceMatchEnroller _enroller;

  /// Whether the overlay hides everything under it: a full screen turn
  /// with an opaque backdrop, or a see-through one once its blurred
  /// capture of the screen is in place. The kiosk screen then takes the
  /// dashboard's platform view out of the frame. With it in, Flutter
  /// draws every frame through an image reader and wraps it in a bitmap
  /// on the Java side, whose native allocations trigger a garbage
  /// collection every few frames and block the main thread while one
  /// runs: on an Echo Show 8 the overlay's animations stalled for 100 to
  /// 800 ms at a time with the collector on 60 percent of a core.
  final covers = ValueNotifier<bool>(false);

  /// The turn in Home Assistant's assist_satellite states, as the Voice
  /// Satellite sensor reports it. Home Assistant's own satellite entity
  /// stays idle through a realtime conversation, which runs no pipeline.
  String _satelliteState = 'idle';
  int? _satelliteAssistant;

  /// Which Assistant (1 or 2) owns the turn active or lingering now, or
  /// null when idle or playing a passive announcement.
  int? get activeAssistant {
    if (companionScreen) return null;
    if (view.value.phase == AssistPhase.announcement ||
        (_sessionMade && _session.announcing)) {
      return null;
    }
    if (busy || view.value.visible) return _assistant;
    return null;
  }

  void _publishSatelliteState() {
    final next = satelliteState(view.value, busy: busy);
    final assistant = activeAssistant;
    if (next == _satelliteState && assistant == _satelliteAssistant) return;
    _satelliteState = next;
    _satelliteAssistant = assistant;
    bus.publish(
      VoiceSatelliteStateChanged(
        next,
        announcement: view.value.phase == AssistPhase.announcement,
        assistant: assistant,
      ),
    );
  }

  /// Bumps when non-setting state behind [voiceProfile] changes, such as
  /// custom or external wake word models or realtime validation state.
  final profileRevision = ValueNotifier<int>(0);

  /// On a companion screen, the turn of the kiosk it shows in the same
  /// states, for plugins. Null when this kiosk is not one. The sensor, the
  /// lights and the broadcasts follow only this kiosk's own turns.
  String? get companionState => companionScreen
      ? satelliteState(_companionView, busy: _companionView.visible)
      : null;

  /// Seconds into the answer (or announcement) playing now and its length,
  /// while the player knows both; the overlay paces a long answer's scroll
  /// to it.
  @override
  ({double elapsed, double duration})? get playback =>
      companionScreen ? _companionPlayback : _session.playback;

  /// The bar's audio level, 0..1.
  @override
  final ValueNotifier<double> level = ValueNotifier(0);

  final homeAssistant = ValueNotifier<VoiceHaState>(const VoiceHaState());

  /// Problems to show as toasts.
  final notices = StreamController<VoiceNotice>.broadcast();

  /// Ids of notices whose problem has cleared, to take down.
  final clearedNotices = StreamController<String>.broadcast();

  /// The wake phrase of the last turn Home Assistant was asked for, which
  /// picks its pipeline.
  String _lastPhrase = '';

  /// The wake word engine's failure last reported, so each is shown once.
  EngineFailure? _wakeFailure;

  late final VoiceSession _session;

  /// Optional personal Home Assistant token override for Realtime MCP tool
  /// calls (resolved from the recognized Voice Match speaker or active user).
  String Function()? realtimeHaToken;

  /// Optional fallback speaker display name for Realtime conversations when
  /// Voice Match is off and a non-Guest user is active on the kiosk.
  String Function()? realtimeFallbackSpeaker;

  /// Resolves the Ground Control Voice Match policy (`'anyone'`, `'enrolled'`
  /// or `'people'`) and person IDs from `voice_match.policy` and Users & Roles.
  ({String policy, List<String> people}) Function(String policySetting)?
  resolveVoiceMatchGate;

  /// The user under Users & Roles a recognized voice belongs to: their
  /// color (`#RRGGBB`, null to keep Ground Control's) and their Home
  /// Assistant person. [id] and [name] are Ground Control's.
  ({String? color, String person}) Function(String? id, String name)?
  speakerProfile;

  /// Ground Control's `speaker` event with [speakerProfile]'s color and
  /// person, so the overlay, the lights and plugins all show the same.
  Map<String, Object?> _withProfile(Map<String, Object?> e) {
    final name = e['name'];
    final resolve = speakerProfile;
    if (e['type'] != 'speaker' || name is! String || name.isEmpty) return e;
    if (resolve == null) return e;
    final id = e['id'];
    final profile = resolve(id is String ? id : null, name);
    return {
      ...e,
      'color': profile.color ?? e['color'],
      'person': profile.person,
    };
  }

  /// Realtime conversations, for the wake words routed to them.
  late final RealtimeSession _realtime;

  /// How much of a realtime conversation's closing silence is left, 0..1:
  /// the docked bar drains with it. 1 while it is not counting down.
  @override
  final ValueNotifier<double> dockCountdown = ValueNotifier(1);

  /// The last problem each realtime provider ran into: a conversation
  /// that could not connect, or tools that were missing when it saved.
  /// Cleared by a conversation that connects or a save that works.
  final _realtimeProblems =
      <RealtimeProvider, ({bool tools, String message})>{};

  /// Ticks when a provider's status may read differently, for its row.
  final realtimeStatusRevision = ValueNotifier<int>(0);
  late final HaSocket _ha =
      _haOverride ??
      HaSocket(
        baseUrl: () => _settings.get(defs.haUrl),
        token: () => _settings.get(defs.haToken),
      );

  final _subs = <StreamSubscription<Object?>>[];

  /// The media player Voice Satellite's sounds play on, when one is set.
  late final RemoteSpeaker _speaker = RemoteSpeaker(
    ha: _ha,
    onEnded: (id, {error}) => bus.publish(SoundEnded(id: id, error: error)),
    onProgress: (id, position, length) => bus.publish(
      SoundProgress(id: id, position: position, duration: length),
    ),
    measure: _measure,
    volume: () => _settings.get(defs.voiceTtsOutputVolume).round(),
    log: (line) => log.info(name, 'speaker: $line'),
  );

  /// The media player set to play Voice Satellite's sounds, or '' for the
  /// kiosk itself.
  String get _speakerTarget => enabled
      ? _settings.get(defs.voiceTtsOutput).trim().replaceFirst('ha:', '')
      : '';

  /// Normal playback mode: no announce flag, the music put back after.
  bool get _normalPlayback =>
      _settings.get(defs.voiceTtsOutputMode) == 'normal_playback';

  /// Where a speaker gets the [kind] chime, and its length in seconds.
  Future<(String, double)?> _chimeMedia(String kind) async {
    final served = await commands.execute('voiceChimeUrl', {'kind': kind});
    final data = served.data;
    if (served.ok && data is Map) {
      return (data['url'] as String, (data['duration'] as num).toDouble());
    }
    log.warn(name, 'chime $kind not served: ${served.error}');
    return null;
  }

  /// How long the audio at [url] plays and how long Home Assistant took to
  /// have the first of it, fetched and measured on the kiosk.
  Future<MeasuredSound?> _measure(String url, Duration timeout) async {
    var target = url;
    if (target.startsWith('/')) {
      target =
          '${_settings.get(defs.haUrl).replaceFirst(RegExp(r'/+$'), '')}'
          '$target';
    }
    if (!target.startsWith('http://') && !target.startsWith('https://')) {
      return null;
    }
    final result = await commands.execute('soundDuration', {
      'url': target,
      'timeoutMs': timeout.inMilliseconds,
    });
    final data = result.data;
    if (!result.ok || data is! Map || data['seconds'] is! num) return null;
    return (
      seconds: (data['seconds'] as num).toDouble(),
      audioAfter: Duration(
        milliseconds: (data['audioAfterMs'] as num?)?.toInt() ?? 0,
      ),
    );
  }

  /// The custom wake words Home Assistant offered on its last request.
  List<ExternalWakeWord> _external = const [];

  /// The custom models added to the kiosk.
  late final CustomWakeModels _custom = CustomWakeModels(
    onChanged: _customChanged,
    log: (line) => log.info(name, line),
  );
  Future<void>? _customInit;
  Future<void> _ensureCustomInit() => _customInit ??= _custom.init();

  /// The wake words last offered to Home Assistant, to tell when its
  /// selects need the list again.
  String _offeredSent = '';
  Timer? _selectsTimer;

  /// When the kiosk's wake words last changed (another engine or language,
  /// a custom model). Until Home Assistant's Wake word selects offer them,
  /// or [_wakeWordsWait] passes, the settings pages show the selects
  /// loading: Home Assistant only learns them as it reconnects.
  DateTime? _wakeWordsChangedAt;
  Timer? _wakeWordsTimer;
  static const _wakeWordsWait = Duration(seconds: 30);

  /// The subscription following Home Assistant's selects into their
  /// settings, the entities it follows and the connection it rides.
  Future<void> Function()? _unwatchSelects;
  String _watchedSelects = '';
  int _watchedOn = -1;

  /// The selects as that subscription last saw them, {state, attributes}
  /// by entity id: the settings pages read them from here instead of a
  /// request to Home Assistant per select, which on a slow kiosk took
  /// seconds while an engine switch kept it busy.
  final _selectStates = <String, Map<String, Object?>>{};
  Future<void>? _watching;
  Timer? _watchTimer;

  /// The option a fleet push asked for, by select key, until Home
  /// Assistant shows it.
  final _applying = <String, String>{};

  /// The value each select's setting took from Home Assistant, so the
  /// write is not mistaken for a pick to send back there.
  final _mirrored = <String, String>{};

  /// Whether this manager configured the wake word engine (so it may release
  /// it); never on the dashboard runtime.
  bool _ownsWakeWord = false;

  /// The interaction reasons this manager has published as active.
  final _busyReasons = <String>{};

  /// Home Assistant's timers on this device, by id.
  final _timers = <String, _HaTimer>{};

  /// The timers with their alert up, by id.
  final _ringing = <String>{};

  static const timerEntity = VoiceTimerManager.nativeEntity;

  Timer? _previewTimer;

  /// The preview on screen asked for the docked bubble itself.
  bool _previewDocked = false;

  /// A sample turn for Preview.
  static const _previewView = AssistView(
    phase: AssistPhase.speaking,
    command: previewCommand,
    answer: previewAnswer,
  );

  /// The preview's sample turn, which the overlay shows in the kiosk's
  /// language.
  static const previewCommand = 'What is the weather?';
  static const previewAnswer = 'Sunny and 72° right now, with a light breeze.';

  /// The overlay's frame rate while it is up, for voiceStatus: frames in
  /// the last window and their average build and raster times.
  Map<String, Object?> overlayFrames = const {};

  /// Traffic counters for voiceStatus: what went up and what came back.
  int _audioSent = 0;
  int _audioRefused = 0;
  final _eventLog = <String>[];

  /// The kiosk runs the satellite. A companion screen does not: it shows
  /// the sessions of the kiosk it is a companion of ([companionScreen]).
  bool get enabled => _settings.voiceSatelliteOn;

  /// Voice Satellite on as a companion screen.
  @override
  bool get companionScreen => _settings.companionScreen;

  VoiceSessionOptions _options() => VoiceSessionOptions(
    seamless: _settings.get(defs.voiceSeamlessWake),
    wakeSound: _settings.get(defs.voiceWakeSound),
    followupDelayMs: _settings.get(defs.voiceFollowupDelayMs).toInt(),
    followupChime: _settings.get(defs.voiceFollowupChime),
    answerLingerSeconds: _settings.get(defs.voiceAnswerLinger).toInt(),
    resultsLingerSeconds: _settings.get(defs.voiceResultsLinger).toInt(),
    announcementLingerSeconds: _settings
        .get(defs.voiceAnnouncementLinger)
        .toInt(),
    stopWord: _settings.get(defs.voiceStopWord) && _wakeWord.stopWordAvailable,
    remoteSpeech: _settings.get(defs.voiceTtsOutput).trim().isNotEmpty,
    matchEndOnOtherVoice: _settings.get(defs.voiceMatchEndOnOtherVoice),
    matchRejectChime: _settings.get(defs.voiceMatchRejected) == 'chime',
  );

  /// Kiosk Satellite Ground Control's address while it is connected, from
  /// GroundControlManager.
  String? _groundControlUrl;
  String? _groundControlTicket;

  @override
  Future<void> init() async {
    homeAssistant.addListener(_announceStatus);
    _sessionMade = true;
    _session = VoiceSession(
      link: _EspLink(
        _esphome,
        onAudio: (ok) => ok ? _audioSent++ : _audioRefused++,
        onRequest: (start, phrase, ok) {
          if (start) _lastPhrase = phrase;
          _note('request start=$start phrase=$phrase -> $ok');
        },
      ),
      mic: _WakeMic(_wakeWord),
      player: _Player(commands),
      options: _options,
      onView: _onView,
      onLevel: (value) => level.value = value,
      onBusy: _onBusy,
      onStopArmed: (armed) => unawaited(_wakeWord.setStopWordArmed(armed)),
      onError: (code, message) => unawaited(_report(code, message)),
      onIntentEnd: (conversation) => unawaited(_readChatLog(conversation)),
      onTrace: _trace,
      onIdle: _resumeWake,
      voiceMatch: _VoiceMatch(this),
      onSpeaker: _publishSpeaker,
    );
    _subs.add(
      bus.on<GroundControlServiceChanged>().listen((e) {
        _groundControlUrl = e.baseUrl;
        _groundControlTicket = e.ticket;
      }),
    );
    _realtime = RealtimeSession(
      backend: _realtimeBackend,
      mic: _WakeMic(_wakeWord),
      player: NativeRealtimePlayer(
        log: (line) => log.info(name, 'realtime player: $line'),
      ),
      chimes: _Player(commands),
      options: _realtimeOptions,
      onView: _onView,
      onLevel: (value) => level.value = value,
      onCountdown: (left) => dockCountdown.value = left,
      onBusy: (busy, _) => _onBusy(busy, 'conversation'),
      onStopArmed: (armed) => unawaited(_wakeWord.setStopWordArmed(armed)),
      onError: (code, message) {
        if (code == 'realtime') _realtimeProblem(_activeProvider, message);
        unawaited(_report(code, message));
      },
      onWarning: (message) => unawaited(_report('realtime-warning', message)),
      onTrace: (step, {text}) {
        if (step == 'connected') _realtimeProblem(_activeProvider, null);
        _trace('realtime: $step', text: text);
      },
      onIdle: _resumeWake,
      location: realtimeLocation,
      voiceMatch: _VoiceMatch(this),
      fallbackSpeaker: () => realtimeFallbackSpeaker?.call() ?? '',
      onSpeaker: _publishSpeaker,
    );
    _enroller = VoiceMatchEnroller(
      mic: _WakeMic(_wakeWord),
      openSocket: _openEnrollSocket,
      chime: (kind) async {
        final played = await _Player(commands).chime(kind);
        if (played == null) return;
        await Future<void>.delayed(
          Duration(milliseconds: (played.$2 * 1000).round()),
        );
      },
      onChanged: _onEnrollment,
      pauseWake: () => _wakeWord.setActive(false),
      resumeWake: _resumeWake,
      log: (line) => log.info(name, 'voice match: $line'),
    );
    _subs.add(bus.on<VoiceMatchEnrollRequested>().listen(_onEnrollRequest));
    commands.register(
      Command(
        name: 'voiceMatchEnrollStop',
        description:
            'Stop the Voice Match enrollment recording on this kiosk. What '
            'was recorded is kept when it is at least 10 seconds of speech',
        handler: (_) async {
          if (!_enroller.active) return CommandResult.fail('not enrolling');
          await _enroller.stop();
          return CommandResult.ok();
        },
      ),
    );
    _esphome.onVoice = _onVoice;
    _esphome.onVoiceConfiguration = _configuration;
    for (final provider in RealtimeProvider.values) {
      unawaited(refreshRealtimeCatalog(provider));
      // A key that came over before this kiosk checked them itself.
      _scheduleRealtimeCheck(provider, after: const Duration(seconds: 30));
    }
    homeAssistant.addListener(_watchSelects);
    // A subscription dies with its socket and nothing says so: look again
    // now and then.
    _watchTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _watchSelects(),
    );

    _intents.setMethodCallHandler(_onIntent);

    _subs
      ..add(
        bus.on<WakeWordDetected>().listen((e) {
          if (!enabled || _settings.get(defs.voiceMute)) return;
          _wakeSlot(_slotForModel(e.model), e.phrase);
        }),
      )
      ..add(bus.on<StopWordDetected>().listen((_) => _onStopWord()))
      ..add(
        bus.on<SettingChanged>().listen((e) {
          // The earlier answers follow the old instructions and the model
          // copies its own answers over what it is told now.
          if (e.key == defs.voiceRealtimeInstructions.key &&
              '${e.value ?? ''}'.trim() != '${e.previous ?? ''}'.trim()) {
            _realtime.history.clear();
            log.info(name, 'realtime: instructions changed, history cleared');
          }
          // A provider's key or endpoint moved: its model and voice lists
          // may too. Vercel's voices are those of its model's provider.
          for (final provider in RealtimeProvider.values) {
            final d = _realtimeDefs(provider);
            final voices =
                provider == RealtimeProvider.vercel && e.key == d.model.key;
            if (e.key != d.apiKey.key && e.key != d.endpoint.key && !voices) {
              continue;
            }
            _scheduleRealtimeCheck(provider);
            _catalogTimers[provider]?.cancel();
            _catalogTimers[provider] = Timer(
              const Duration(seconds: 1),
              () => unawaited(refreshRealtimeCatalog(provider)),
            );
          }
        }),
      )
      ..add(
        bus.on<SoundEnded>().listen((e) {
          _session.onSoundEnded(e.id, error: e.error);
          _onPluginSpeechSoundEnded(e.id, error: e.error);
        }),
      )
      ..add(
        bus.on<SoundLevel>().listen((e) {
          _session.onSoundLevel(e.id, e.level);
          _onPluginSpeechSoundLevel(e.id, e.level);
        }),
      )
      ..add(
        bus.on<AlarmStateChanged>().listen((e) {
          final ringing = e.status['phase'] == 'ringing';
          _alarmRinging = ringing;
          if (ringing && _pluginSpeech != null) {
            unawaited(_cancelActivePluginSpeech());
          }
        }),
      )
      ..add(
        bus.on<IntercomStateChanged>().listen((e) {
          final active = const {
            'calling',
            'ringing',
            'in_call',
            'broadcasting',
            'listening',
          }.contains(e.status['state']);
          _intercomBusy = active;
          if (active && _pluginSpeech != null) {
            unawaited(_cancelActivePluginSpeech());
          }
        }),
      )
      // The remote admin's status rows follow Home Assistant taking or
      // dropping the satellite and the wake word starting or stopping,
      // neither of which is a settings change.
      ..add(
        bus.on<WakeWordStateChanged>().listen((_) {
          _announceStatus();
          _checkWakeFailure();
        }),
      )
      ..add(
        bus.on<SoundProgress>().listen(
          (e) => _session.onSoundProgress(e.id, e.position, e.duration),
        ),
      )
      ..add(bus.on<VoiceTimerAction>().listen(_onTimerAction))
      ..add(
        bus.on<SharedTimerAlertChanged>().listen((e) {
          _sharedRinging = e.ringing;
          _syncTimerHold();
        }),
      )
      ..add(
        bus.on<TimerRingQuiet>().listen((e) {
          _ringQuiet = e.quiet;
          _syncTimerHold();
        }),
      )
      ..add(
        bus.on<SettingChanged>().listen((e) {
          // Timers turned off: what this kiosk holds goes, and a ringing
          // timer stops (issue #1508).
          if (e.key == defs.timersEnabled.key &&
              !_settings.get(defs.timersEnabled)) {
            unawaited(_dropTimers());
          }
          if (e.key == defs.voiceEnabled.key ||
              e.key == defs.voiceCompanionMode.key ||
              e.key == defs.voiceMute.key ||
              e.key == defs.voiceWakeWordEngine.key ||
              e.key == defs.voiceAmazonLocale.key ||
              e.key == defs.voiceWakeWords.key ||
              e.key == defs.voiceWakeWordSensitivity.key ||
              e.key == defs.voiceWakeWordFineTune.key ||
              e.key == defs.voiceNoiseGate.key ||
              e.key == defs.voiceStopWord.key ||
              e.key == defs.voiceStopWordFineTune.key) {
            unawaited(_sync());
          }
          // Another engine offers other wake words, and Amazon's engine
          // other ones in another language.
          if (e.key == defs.voiceWakeWordEngine.key ||
              e.key == defs.voiceAmazonLocale.key) {
            _refreshSelects();
          }
          if (e.key == defs.voiceEnabled.key ||
              e.key == defs.voiceCompanionMode.key) {
            _watchSelects();
          }
          // A pick from the fleet leader (or a backup): Home Assistant owns
          // the select, so it is set there and comes back to this kiosk the
          // way a pick made by hand does.
          for (final entry in defs.voiceHaSelectSettings.entries) {
            if (e.key != entry.value.key) continue;
            final value = '${e.value ?? ''}';
            if (_mirrored.remove(entry.key) == value) continue;
            if (_settings.importing) unawaited(_applySelect(entry.key, value));
          }
          if ((e.key == defs.voiceMuteTimers.key ||
                  e.key == defs.timersDisplay.key ||
                  e.key == defs.voiceTimerNameOnAlert.key ||
                  e.key == defs.voiceTimerAlertPill.key) &&
              _ringing.isNotEmpty) {
            _pushAlert();
          }
        }),
      );

    commands
      ..register(
        Command(
          name: 'voiceStatus',
          description:
              'Native Voice Satellite state: runtime, enabled, whether Home '
              'Assistant holds the satellite, the satellite entity and the '
              'turn on screen',
          quiet: true,
          handler: (_) async => CommandResult.ok(describe()),
        ),
      )
      ..register(
        Command(
          name: 'voiceTestAnnouncement',
          description:
              'Have Home Assistant announce a message on this kiosk through '
              'its satellite (assist_satellite.announce), so it plays the '
              'way announcements do, at the Assistant volume. Answers once '
              'it has played.',
          params: const {'message': 'what Home Assistant says'},
          handler: (p) => testAnnouncement('${p['message'] ?? ''}'),
        ),
      )
      ..register(
        Command(
          name: 'voiceWake',
          description:
              'Start listening as if a wake word fired (slot 1 or 2), the '
              'vs_wake action',
          params: const {'slot': '1 or 2 (default 1)'},
          handler: (p) async {
            if (!enabled) {
              return const CommandResult.fail('Voice Satellite is off');
            }
            final slot = (p['slot'] as num?)?.toInt() ?? 1;
            _wakeSlot(slot, _phraseForSlot(slot));
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'setWakeWordMuted',
          description:
              'Mute or unmute wake word detection, the same mute as the '
              'Voice Satellite Mute switch in Home Assistant (issue #991). '
              'Answers the muted state it set',
          params: const {'muted': 'true to mute, false to unmute'},
          handler: (p) async {
            final muted = p['muted'];
            if (muted is! bool) {
              return const CommandResult.fail('muted must be true or false');
            }
            if (!enabled) {
              return const CommandResult.fail('Voice Satellite is off');
            }
            final privacy = RomChannel.privacy.value;
            if (!muted && privacy.micHardwareLocked && privacy.micMuted) {
              return const CommandResult.fail(
                'the hardware microphone switch is muted',
              );
            }
            await _settings.set(defs.voiceMute, muted, source: 'command');
            return CommandResult.ok(muted);
          },
        ),
      )
      ..register(
        Command(
          name: 'voiceCancel',
          description: 'End the voice turn or announcement on screen',
          handler: (_) async {
            dismiss();
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'voiceEndAfterAnswer',
          description:
              'End a realtime conversation once the assistant finishes its '
              'next answer, without waiting out the closing silence',
          handler: (_) async {
            _realtime.endAfterAnswer();
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'voiceRealtimeState',
          description:
              'A realtime provider\'s status as its row reads it: {status '
              '(unconfigured, unvalidated, validated or failed), error, '
              'toolsError (the error is about the tools), ready, provider}',
          params: const {'provider': 'openai, xai, gemini or vercel'},
          quiet: true,
          handler: (p) async {
            final provider = RealtimeProvider.byId('${p['provider'] ?? ''}');
            final status = realtimeStatus(provider);
            return CommandResult.ok({
              'status': status.status.name,
              if (status.error.isNotEmpty) 'error': status.error,
              if (status.tools) 'toolsError': true,
              'ready': realtimeReady(provider),
              'provider': providerName(provider),
            });
          },
        ),
      )
      ..register(
        Command(
          name: 'voiceRealtimeSave',
          description:
              'Save & Validate a realtime provider: connects with the given '
              'settings first and stores them only when the provider takes '
              'the session: {connected, error, tools, toolsError}. A saved '
              'provider is a choice in the Assistant selects',
          params: const {
            'provider': 'openai, xai, gemini or vercel',
            'apiKey': 'optional, the key to use (left out keeps the saved one)',
            'endpoint': 'the endpoint, empty for the provider\'s own',
            'model': 'the model, empty for the provider\'s default',
            'voice': 'the voice, empty for the provider\'s default',
            'reasoning':
                'OpenAI, and Vercel with an OpenAI model: minimal, low, '
                'medium, high or xhigh. Gemini: minimal, low, medium or '
                'high. Empty for the model\'s default',
            'search': 'Gemini and xAI: true for the provider\'s own web search',
            'x_search': 'xAI only: true for its X search',
            'proactive':
                'Gemini only: true for proactive audio (talk not meant '
                'for it gets no answer)',
            'semantic_vad':
                'OpenAI only: true for semantic turn detection (semantic_vad)',
          },
          secretParams: const {'apiKey'},
          handler: (p) async => CommandResult.ok(
            await realtimeSave(
              RealtimeProvider.byId('${p['provider'] ?? ''}'),
              apiKey: p['apiKey'] == null ? null : '${p['apiKey']}',
              endpoint: '${p['endpoint'] ?? ''}',
              model: '${p['model'] ?? ''}',
              voice: '${p['voice'] ?? ''}',
              reasoning: '${p['reasoning'] ?? ''}',
              search: p['search'] == true || p['search'] == 'true',
              xSearch: p['x_search'] == true || p['x_search'] == 'true',
              proactive: p['proactive'] == true || p['proactive'] == 'true',
              semanticVad:
                  p['semantic_vad'] == true || p['semantic_vad'] == 'true',
            ),
          ),
        ),
      )
      ..register(
        Command(
          name: 'voiceRealtimeClear',
          description:
              'Clear a realtime provider: its key, endpoint, model, voice '
              'and switches go back to their defaults and it leaves the '
              'Assistant selects. A wake word it answered goes back to '
              'Assist',
          params: const {'provider': 'openai, xai, gemini or vercel'},
          handler: (p) async {
            final id = '${p['provider'] ?? ''}';
            if (!RealtimeProvider.values.any((r) => r.id == id)) {
              return const CommandResult.fail('unknown provider');
            }
            await realtimeClear(RealtimeProvider.byId(id));
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'voiceRealtimeVoices',
          description:
              'The voices a realtime provider offers for a model: {voices}. '
              'Vercel AI Gateway\'s depend on whose model it is',
          params: const {
            'provider': 'openai, xai, gemini or vercel',
            'model': 'the model, empty for the provider\'s default',
          },
          quiet: true,
          handler: (p) async => CommandResult.ok({
            'voices': realtimeVoices(
              RealtimeProvider.byId('${p['provider'] ?? ''}'),
              '${p['model'] ?? ''}',
            ),
          }),
        ),
      )
      ..register(
        Command(
          name: 'voicePreview',
          description:
              'Show the overlay with a sample answer for five seconds, in '
              'the chosen skin',
          params: const {
            'kind':
                'optional result panel to include: weather, financial, '
                'images, featured or videos',
            'data': 'optional tool result for that panel',
            'seconds': 'how long it stays (default 5)',
            'level': 'the bar level it shows, 0..1 (default 0.5)',
            'docked': 'true for the realtime conversation\'s docked bubble',
          },
          handler: (p) async {
            if (_session.busy || _realtime.busy) {
              return const CommandResult.fail('a turn is on screen');
            }
            final kind = '${p['kind'] ?? ''}';
            final data = p['data'];
            final shown = kind.isEmpty
                ? _previewView
                : _previewView.copyWith(
                    results: [
                      AssistResult(
                        kind,
                        data is Map ? data.cast<String, Object?>() : const {},
                      ),
                    ],
                  );
            final seconds = (p['seconds'] as num?)?.toInt() ?? 5;
            _previewTimer?.cancel();
            _previewDocked = p['docked'] == true;
            _assistant = 1;
            _onView(_previewDocked ? shown.copyWith(docked: true) : shown);
            level.value = ((p['level'] as num?)?.toDouble() ?? 0.5).clamp(
              0.0,
              1.0,
            );
            _previewTimer = Timer(Duration(seconds: seconds.clamp(1, 120)), () {
              if (view.value.answer == _previewView.answer) {
                _previewDocked = false;
                _onView(AssistView.hidden);
              }
            });
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'voiceSpeak',
          description:
              "Play Voice Satellite's speech: on the kiosk, or on the media "
              'player set to play its sounds. Returns the id sound-ended '
              'fires with when it is over.',
          params: const {
            'url': 'the audio',
            'text': 'what it says, optional',
            'kind': 'speech (default), announcement or timer',
          },
          handler: (p) async {
            final url = '${p['url'] ?? ''}'.trim();
            if (url.isEmpty) return const CommandResult.fail('no url');
            final target = _speakerTarget;
            if (target.isEmpty) {
              return commands.execute('playSound', {
                'url': url,
                'stream': true,
                // The phrase of a ringing timer goes where its sound goes
                // (issue #2157), at the same volume: on the alarm stream
                // the assistant volume does not reach it.
                if (p['kind'] == 'timer' &&
                    _settings.get(defs.timersAlarmStream)) ...{
                  'alarmStream': true,
                  'volume': _settings.get(defs.voiceChimeTimerVolume) / 100,
                },
              });
            }
            final id = await _speaker.play(
              target,
              url,
              normal: _normalPlayback,
              text: '${p['text'] ?? ''}',
              kind: switch (p['kind']) {
                'announcement' => RemoteSound.notification,
                'timer' => RemoteSound.timed,
                _ => RemoteSound.speech,
              },
            );
            return id == null
                ? const CommandResult.fail('the speaker could not play it')
                : CommandResult.ok({'id': id});
          },
        ),
      )
      ..register(
        Command(
          name: 'voiceChime',
          description:
              'Play a Voice Satellite chime: on the kiosk, or on the media '
              'player set to play its sounds. Resolves {id, duration} in '
              'seconds; sound-ended fires when it is over.',
          params: const {'kind': 'wake | done | error | alert | announce'},
          handler: (p) async {
            final kind = '${p['kind'] ?? ''}';
            final target = _speakerTarget;
            if (target.isNotEmpty) {
              final chime = await _chimeMedia(kind);
              if (chime != null) {
                final (media, seconds) = chime;
                // The preannounce sound is part of the announcement, and
                // followed like it.
                final id = kind == 'announce'
                    ? await _speaker.play(
                        target,
                        media,
                        normal: _normalPlayback,
                        kind: RemoteSound.notification,
                      )
                    : await _speaker.chime(
                        target,
                        media,
                        seconds,
                        normal: _normalPlayback,
                        end: kind == 'done' || kind == 'error',
                      );
                if (id != null) {
                  return CommandResult.ok({'id': id, 'duration': seconds});
                }
              }
            }
            if (kind == 'alert') {
              return commands.execute('playTimerChime', const {});
            }
            return commands.execute('playVoiceChime', {'kind': kind});
          },
        ),
      )
      ..register(
        Command(
          name: 'voiceStopSpeech',
          description:
              'Stop a sound voiceSpeak, voiceChime or playSound started.',
          params: const {'id': 'the sound'},
          handler: (p) async {
            final id = '${p['id'] ?? ''}';
            if (_speaker.owns(id)) {
              await _speaker.stop(id);
              return const CommandResult.ok();
            }
            return commands.execute('stopSound', {'id': id});
          },
        ),
      )
      ..register(
        Command(
          name: 'voiceSpeakerDone',
          description:
              'Voice Satellite is done with the media player for now: in '
              'normal playback mode, what it played before comes back.',
          handler: (_) async {
            _speaker.settle();
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'voiceHaSelects',
          description:
              "Home Assistant's selects on this kiosk's device (Assistant 1 "
              'and 2, Wake word 1 and 2, Finished speaking detection) with '
              'their state and options',
          quiet: true,
          handler: (_) async => CommandResult.ok(await haSelects()),
        ),
      )
      ..register(
        Command(
          name: 'voicePipelines',
          description:
              "Home Assistant's Assist pipelines by name, the preferred one "
              'first, for picking the Assistant before Home Assistant has '
              'this kiosk',
          quiet: true,
          handler: (_) async {
            try {
              final list = await _ha.request({
                'type': 'assist_pipeline/pipeline/list',
              });
              final pipelines = list is Map ? list['pipelines'] : null;
              final preferred = list is Map ? list['preferred_pipeline'] : null;
              return CommandResult.ok({
                'preferred': [
                  for (final p in (pipelines as List? ?? const []))
                    if (p is Map && p['id'] == preferred) '${p['name']}',
                ].firstOrNull,
                'pipelines': [
                  for (final p in pipelines ?? const [])
                    if (p is Map) '${p['name']}',
                ],
              });
            } catch (e) {
              return CommandResult.fail('$e');
            }
          },
        ),
      )
      ..register(
        Command(
          name: 'voiceWakeWordChoices',
          description:
              'The wake words an engine offers on this kiosk, id and phrase: '
              'its bundled models and the custom ones added here',
          params: const {
            'engine':
                'ks_wake, vswakeword, microwakeword, openwakeword or pryon',
          },
          quiet: true,
          handler: (p) async {
            final engine = voiceEngines['${p['engine'] ?? ''}'] ?? _engine;
            return CommandResult.ok([
              for (final w in offeredWakeWords(
                engine,
                external: _external,
                custom: _custom.models,
                pryonLocale: _pryonLocale,
              ))
                {'id': w.id, 'phrase': w.phrase},
            ]);
          },
        ),
      )
      ..register(
        Command(
          name: 'voiceSelectOption',
          description: "Set one of Home Assistant's selects on this kiosk",
          params: const {
            'key':
                'pipeline, pipeline_2, vad_sensitivity, wake_word, '
                'wake_word_2',
            'option': 'the option to set',
          },
          handler: (p) async {
            final key = '${p['key'] ?? ''}';
            final option = '${p['option'] ?? ''}';
            final engine = switch (key) {
              'pipeline' => defs.voiceEngine1,
              'pipeline_2' => defs.voiceEngine2,
              _ => null,
            };
            final provider = RealtimeProvider.values
                .where((p) => realtimeOption(p) == option)
                .firstOrNull;
            if (engine != null && provider != null) {
              if (!realtimeReady(provider)) {
                return const CommandResult.fail('realtime not validated');
              }
              await _settings.set(engine, provider.id);
              return const CommandResult.ok();
            }
            // A pipeline picked for a wake word on Realtime takes it back
            // to Assist.
            if (engine != null) await _settings.set(engine, 'assist');
            final ok = await selectOption(key, option);
            return ok
                ? const CommandResult.ok()
                : const CommandResult.fail('option not set');
          },
        ),
      )
      ..register(
        Command(
          name: 'voiceShow',
          description:
              'Send a prompt to the assistant and show its answer and results '
              'on this kiosk (the vs_show action)',
          params: const {
            'prompt': 'what to ask the assistant',
            'speak': 'true to speak the answer too',
            'pipeline': '1 or 2: the assistant that answers (default 1)',
            'duration': 'seconds the answer stays, 0 until dismissed',
          },
          handler: (p) async {
            final prompt = '${p['prompt'] ?? ''}'.trim();
            if (prompt.isEmpty) return const CommandResult.fail('no prompt');
            if (!enabled) {
              return const CommandResult.fail('Voice Satellite is off');
            }
            if (_session.busy || _realtime.busy) {
              return const CommandResult.fail('a turn is on screen');
            }
            if (_pluginSpeech != null) await _cancelActivePluginSpeech();
            final slot = (p['pipeline'] as num?)?.toInt() == 2 ? 2 : 1;
            _assistant = slot;
            _wakePhrase = '';
            final gen = _session.beginShow(prompt);
            if (gen == null) {
              return const CommandResult.fail('a turn is on screen');
            }
            unawaited(
              _runShow(
                gen,
                prompt,
                speak: p['speak'] == true,
                slot: slot,
                seconds: ((p['duration'] as num?)?.toInt() ?? 0).clamp(0, 3600),
              ),
            );
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'voiceStartTimer',
          description:
              'Start a voice timer on this kiosk (the vs_start_timer action), '
              'through the timer intent so Home Assistant owns it',
          params: const {
            'name': 'optional timer name',
            'hours': '0..168',
            'minutes': '0..59',
            'seconds': '0..59',
          },
          handler: (p) async {
            if (!_settings.get(defs.timersEnabled)) {
              return const CommandResult.fail('timers are off on this kiosk');
            }
            final hours = (p['hours'] as num?)?.toInt() ?? 0;
            final minutes = (p['minutes'] as num?)?.toInt() ?? 0;
            final seconds = (p['seconds'] as num?)?.toInt() ?? 0;
            if (hours + minutes + seconds <= 0) {
              return const CommandResult.fail('the timer needs a duration');
            }
            final name = '${p['name'] ?? ''}'.trim();
            final error = await _intent('HassStartTimer', {
              if (hours > 0) 'hours': hours,
              if (minutes > 0) 'minutes': minutes,
              if (seconds > 0) 'seconds': seconds,
              if (name.isNotEmpty) 'name': name,
            });
            return error == null
                ? const CommandResult.ok()
                : CommandResult.fail(error);
          },
        ),
      )
      ..register(
        Command(
          name: 'voiceTimers',
          description:
              'The timers on this kiosk, running, paused and ringing (the '
              'vs_list_timers action)',
          quiet: true,
          handler: (_) async => CommandResult.ok({'timers': timerList()}),
        ),
      )
      ..register(
        Command(
          name: 'voiceTimerControl',
          description:
              'Pause, resume, cancel or add or remove time from a timer on '
              'this kiosk by its id (the vs_pause_timer family of actions)',
          params: const {
            'timer_id': 'the timer, empty for the only one',
            'action': 'pause, resume, cancel, add or remove',
            'hours': 'for add and remove',
            'minutes': 'for add and remove',
            'seconds': 'for add and remove',
          },
          handler: (p) async {
            if (!_settings.get(defs.timersEnabled)) {
              return const CommandResult.fail('timers are off on this kiosk');
            }
            int amount(String key) =>
                ((p[key] as num?)?.toInt() ?? 0).clamp(0, 604800);
            final error = await controlTimer(
              '${p['timer_id'] ?? ''}'.trim(),
              '${p['action'] ?? ''}',
              hours: amount('hours'),
              minutes: amount('minutes'),
              seconds: amount('seconds'),
            );
            return error == null
                ? const CommandResult.ok()
                : CommandResult.fail(error);
          },
        ),
      );

    _registerCustomModelCommands();
    await _ensureCustomInit();
    await _sync();
  }

  // ── custom models ──────────────────────────────────────────────────────

  void _customChanged() {
    profileRevision.value++;
    bus.publish(const RemoteStatusChanged('wake-models'));
    unawaited(_sync());
    _refreshSelects();
  }

  String _offeredSignature() => [
    for (final w in offeredWakeWords(
      _engine,
      external: _external,
      custom: _custom.models,
      pryonLocale: _pryonLocale,
    ))
      '${w.id}=${w.phrase}',
  ].join('|');

  /// Home Assistant reads the wake words for its selects only when it asks
  /// the kiosk for its configuration, which it does each time it connects.
  /// When the list changed (a custom model, another engine), its session is
  /// closed so it connects again and the selects offer what the kiosk has
  /// now. Reloading the ESPHome entry did the same until Home Assistant
  /// 2026.12, which clears the device's timers on a reload but keeps them
  /// across a reconnect.
  void _refreshSelects() {
    _wakeWordsChangedAt = DateTime.now();
    bus.publish(const RemoteStatusChanged('voice-selects'));
    // Past the wait the pages show what Home Assistant has, whatever it is.
    _wakeWordsTimer?.cancel();
    _wakeWordsTimer = Timer(
      _wakeWordsWait,
      () => bus.publish(const RemoteStatusChanged('voice-selects')),
    );
    _selectsTimer?.cancel();
    _selectsTimer = Timer(const Duration(seconds: 2), _reconnectForSelects);
  }

  void _reconnectForSelects() {
    if (!enabled || !homeAssistant.value.subscribed) return;
    if (_offeredSent.isEmpty || _offeredSignature() == _offeredSent) return;
    // Closing the session ends a turn or an announcement, so wait it out.
    if (_session.busy) {
      _selectsTimer = Timer(const Duration(seconds: 2), _reconnectForSelects);
      return;
    }
    log.info(name, 'reconnecting Home Assistant for the new wake words');
    unawaited(_esphome.voiceReconnect());
  }

  // ── Home Assistant's selects, mirrored ─────────────────────────────────

  /// Follows Home Assistant's selects on this kiosk into their settings
  /// while the native satellite runs, so a fleet leader carries its picks
  /// and a follower's own pick reads as drift.
  void _watchSelects() {
    _watching ??= _rewatchSelects().whenComplete(() => _watching = null);
  }

  Future<void> _rewatchSelects() async {
    final entities = homeAssistant.value.entities;
    final want = enabled && entities.isNotEmpty;
    final signature = want
        ? jsonEncode(SplayTreeMap<String, String>.from(entities))
        : '';
    final live =
        _unwatchSelects != null &&
        _ha.connected &&
        _ha.connections == _watchedOn;
    if (signature == _watchedSelects && (signature.isEmpty || live)) return;
    final unwatch = _unwatchSelects;
    _unwatchSelects = null;
    _watchedSelects = '';
    _selectStates.clear();
    if (unwatch != null) await unwatch();
    if (!want) return;
    final keyOf = {for (final e in entities.entries) e.value: e.key};
    // Each select's choices as last seen. New ones (a custom model added,
    // another engine) are no setting, so the pickers are told to read the
    // selects again. A reload removes the entities and adds them back,
    // so they can come in either kind of event.
    final seenOptions = <String, String>{};
    var optionsChanged = false;
    void noteOptions(Object? entity, Object? attributes) {
      if (attributes is! Map || !attributes.containsKey('options')) return;
      final options = jsonEncode(attributes['options']);
      final before = seenOptions['$entity'];
      seenOptions['$entity'] = options;
      if (before != null && before != options) optionsChanged = true;
    }

    try {
      _unwatchSelects = await _ha.subscribe(
        {'type': 'subscribe_entities', 'entity_ids': keyOf.keys.toList()},
        (event) {
          optionsChanged = false;
          // subscribe_entities: "a" carries whole states, "c" the changes
          // ("+" set, "-" attributes dropped), "r" the entities removed.
          final added = event['a'];
          if (added is Map) {
            added.forEach((entity, raw) {
              if (raw is! Map) return;
              final attributes = raw['a'];
              _selectStates['$entity'] = {
                'state': raw['s'],
                'attributes': {
                  if (attributes is Map) ...attributes.cast<String, Object?>(),
                },
              };
              _mirrorSelect(keyOf['$entity'], raw['s']);
              noteOptions(entity, attributes);
            });
          }
          final changed = event['c'];
          if (changed is Map) {
            changed.forEach((entity, raw) {
              if (raw is! Map) return;
              final plus = raw['+'];
              final minus = raw['-'];
              final cached = _selectStates['$entity'];
              final attributes = cached?['attributes'];
              if (plus is Map && cached != null) {
                if (plus.containsKey('s')) cached['state'] = plus['s'];
                final more = plus['a'];
                if (more is Map && attributes is Map) {
                  more.forEach((k, v) => attributes['$k'] = v);
                }
              }
              final gone = minus is Map ? minus['a'] : null;
              if (gone is List && attributes is Map) {
                gone.forEach(attributes.remove);
              }
              if (plus is! Map) return;
              _mirrorSelect(keyOf['$entity'], plus['s']);
              noteOptions(entity, plus['a']);
            });
          }
          final removed = event['r'];
          if (removed is List) {
            for (final entity in removed) {
              _selectStates.remove('$entity');
            }
          }
          if (optionsChanged) {
            bus.publish(const RemoteStatusChanged('voice-selects'));
          }
        },
      );
      _watchedSelects = signature;
      _watchedOn = _ha.connections;
      _applyPending();
    } catch (e) {
      log.debug(name, 'selects not followed: $e');
    }
  }

  /// Picks made before Home Assistant had this kiosk (at onboarding, or a
  /// migration then), set now that its selects are there, once.
  void _applyPending() {
    final raw = _settings.get(defs.voicePendingSelects);
    if (raw.isEmpty) return;
    unawaited(_settings.set(defs.voicePendingSelects, '', source: 'setup'));
    Object? picks;
    try {
      picks = jsonDecode(raw);
    } catch (_) {}
    if (picks is! Map) return;
    for (final entry in picks.entries) {
      final option = '${entry.value ?? ''}';
      if (option.isEmpty) continue;
      unawaited(_applySelect('${entry.key}', option, reason: 'setup'));
    }
  }

  void _mirrorSelect(String? key, Object? state) {
    final def = defs.voiceHaSelectSettings[key];
    if (def == null || state is! String) return;
    if (state.isEmpty || state == 'unavailable' || state == 'unknown') return;
    final wanted = _applying[key];
    if (wanted != null) {
      // A fleet pick on its way: the select passing through another option
      // (the wake words while an engine switch reloads them) is not drift.
      if (state != wanted) return;
      _applying.remove(key);
    }
    if (_settings.get(def) == state) return;
    _mirrored[key!] = state;
    unawaited(_settings.set(def, state, source: 'Home Assistant'));
  }

  /// A wake word that went away (its engine switched, its model deleted)
  /// leaves the kiosk listening for the ones left, or for the engine's
  /// first with none left. Home Assistant would show No wake word for it
  /// and never learn what the kiosk listens for instead, so the kiosk sets
  /// its selects to that, as a pick by hand would.
  void _reportFallback(
    List<OfferedWakeWord> offered,
    List<OfferedWakeWord> listened,
  ) {
    final stored = _activeIds();
    final ids = {for (final w in offered) w.id};
    if (listened.isEmpty || stored.every(ids.contains)) return;
    final now = [for (final w in listened) w.id];
    log.info(name, 'wake words $stored are gone, listening for $now');
    unawaited(
      _settings.set(defs.voiceWakeWords, jsonEncode(now), source: 'fallback'),
    );
    final slots = {
      'wake_word': listened.first.phrase,
      'wake_word_2': listened.length > 1 ? listened[1].phrase : 'no_wake_word',
    };
    for (final slot in slots.entries) {
      // A pick on its way from the fleet leader settles the slot itself.
      if (_applying.containsKey(slot.key)) continue;
      unawaited(_applySelect(slot.key, slot.value, reason: 'the fallback'));
    }
  }

  /// Sets Home Assistant's [key] select to [option]. The option may not be
  /// offered yet, as when the same push switched the wake word engine and
  /// Home Assistant is still reloading the list, so this tries for a
  /// minute.
  Future<void> _applySelect(
    String key,
    String option, {
    String reason = 'the fleet',
  }) async {
    if (option.isEmpty) return;
    _applying[key] = option;
    for (var attempt = 0; attempt < 20; attempt++) {
      if (attempt > 0) await Future<void>.delayed(const Duration(seconds: 3));
      if (_applying[key] != option) return;
      if (!enabled) break;
      final entity = homeAssistant.value.entities[key];
      if (entity == null) continue;
      final state = await _haEntityState(entity);
      if (state?['state'] == option) {
        _applying.remove(key);
        return;
      }
      final attributes = state?['attributes'];
      final options = attributes is Map ? attributes['options'] : null;
      if (options is! List || !options.contains(option)) continue;
      if (await selectOption(key, option)) {
        log.info(name, 'set $key to $option for $reason');
        return;
      }
    }
    if (_applying[key] == option) _applying.remove(key);
    log.warn(name, 'Home Assistant did not offer $option for $key');
  }

  /// A follower whose leader syncs Voice Satellite: its custom models are
  /// the leader's, kept in step by the fleet, so they are not changed here.
  Future<bool> _modelsManaged() async {
    final r = await commands.execute('fleetStatus', const {});
    final following = r.ok && r.data is Map
        ? (r.data as Map)['following']
        : null;
    final keys = following is Map ? following['syncedKeys'] : null;
    return keys is List && keys.contains(defs.voiceWakeWordEngine.key);
  }

  String? _offeredName(Map<String, Object?> model) {
    final engine = voiceEngines[model['engine']];
    if (engine == null) return null;
    for (final w in offeredWakeWords(
      engine,
      external: _external,
      custom: _custom.models,
      pryonLocale: _pryonLocale,
    )) {
      if (w.id == model['id']) return w.phrase;
    }
    return null;
  }

  static const _managedError =
      'The fleet leader manages the custom models on this kiosk.';

  void _registerCustomModelCommands() {
    CommandResult fail(Object e) =>
        CommandResult.fail(e is StateError ? e.message : '$e');
    commands
      ..register(
        Command(
          name: 'customWakeModels',
          description:
              'The custom wake word models on this kiosk, with the engine in '
              'use',
          quiet: true,
          handler: (_) async => CommandResult.ok({
            'models': [
              // Named as Home Assistant's selects offer them.
              for (final m in _custom.describe())
                {...m, 'wakeWord': _offeredName(m) ?? m['wakeWord']},
            ],
            'engine': _settings.get(defs.voiceWakeWordEngine),
            'managed': await _modelsManaged(),
          }),
        ),
      )
      ..register(
        Command(
          name: 'stageCustomWakeModel',
          description:
              'One file of a custom wake word upload, before '
              'commitCustomWakeModels checks them together.',
          params: const {'name': 'the file name', 'stream': 'the body'},
          quiet: true,
          handler: (p) async {
            final body = p['stream'];
            if (body is! Stream<List<int>>) {
              return const CommandResult.fail('no body');
            }
            if (await _modelsManaged()) {
              await body.drain<void>();
              return const CommandResult.fail(_managedError);
            }
            final name = '${p['name'] ?? ''}';
            try {
              await _custom.stage(name, body, (p['length'] as num?)?.toInt());
              return const CommandResult.ok();
            } on WakeModelError catch (e) {
              // Refused, not failed: the upload goes on with its other files
              // and the page says why this one was left out.
              return CommandResult.ok({
                'rejected': RejectedWakeFile(
                  name,
                  e.english,
                  code: e.code,
                  values: e.values,
                ).toJson(),
              });
            } catch (e) {
              return fail(e);
            }
          },
        ),
      )
      ..register(
        Command(
          name: 'addCustomWakeModelFiles',
          description:
              'Add custom wake word models from files on the device, checked '
              'together.',
          params: const {'paths': 'the files'},
          handler: (p) async {
            final paths = p['paths'];
            if (paths is! List) return const CommandResult.fail('no paths');
            if (await _modelsManaged()) {
              return const CommandResult.fail(_managedError);
            }
            final refused = <Map<String, Object?>>[];
            try {
              for (final path in paths) {
                try {
                  await _custom.stageCopy('$path');
                } on WakeModelError catch (e) {
                  refused.add(
                    RejectedWakeFile(
                      '$path'.split('/').last,
                      e.english,
                      code: e.code,
                      values: e.values,
                    ).toJson(),
                  );
                }
              }
            } catch (e) {
              await _custom.commit();
              return fail(e);
            }
            final result = await _custom.commit();
            return CommandResult.ok({
              ...result,
              'rejected': [...refused, ...(result['rejected'] as List)],
            });
          },
        ),
      )
      ..register(
        Command(
          name: 'commitCustomWakeModels',
          description:
              'Check the uploaded custom wake word files and keep the models '
              'that work.',
          handler: (_) async => CommandResult.ok(await _custom.commit()),
        ),
      )
      ..register(
        Command(
          name: 'deleteCustomWakeModel',
          description: 'Delete a custom wake word model.',
          params: const {
            'engine': 'ks_wake, microwakeword, openwakeword or vswakeword',
            'id': 'the model',
          },
          handler: (p) async {
            if (await _modelsManaged()) {
              return const CommandResult.fail(_managedError);
            }
            return await _custom.delete(
                  '${p['engine'] ?? ''}',
                  '${p['id'] ?? ''}',
                )
                ? const CommandResult.ok()
                : const CommandResult.fail('no such model');
          },
        ),
      )
      ..register(
        Command(
          name: 'customWakeModelsManifest',
          description:
              'Every custom wake word file with its SHA-256, for the fleet',
          quiet: true,
          handler: (_) async =>
              CommandResult.ok({'files': await _custom.manifest()}),
        ),
      )
      ..register(
        Command(
          name: 'customWakeModelPath',
          description: 'Where a custom wake word file is, for the fleet',
          params: const {'path': 'folder/name'},
          quiet: true,
          handler: (p) async {
            final file = await _custom.file('${p['path'] ?? ''}');
            return file == null
                ? const CommandResult.fail('no such file')
                : CommandResult.ok({'path': file.path});
          },
        ),
      )
      ..register(
        Command(
          name: 'receiveCustomWakeModelFile',
          description: 'A custom wake word file from the fleet leader.',
          params: const {'path': 'folder/name', 'stream': 'the body'},
          quiet: true,
          handler: (p) async {
            final body = p['stream'];
            if (body is! Stream<List<int>>) {
              return const CommandResult.fail('no body');
            }
            try {
              await _custom.receive(
                '${p['path'] ?? ''}',
                body,
                (p['length'] as num?)?.toInt(),
              );
              return const CommandResult.ok();
            } catch (e) {
              return fail(e);
            }
          },
        ),
      )
      ..register(
        Command(
          name: 'removeCustomWakeModelFile',
          description: 'Remove a custom wake word file the leader dropped.',
          params: const {'path': 'folder/name'},
          quiet: true,
          handler: (p) async {
            await _custom.remove('${p['path'] ?? ''}');
            return const CommandResult.ok();
          },
        ),
      );
  }

  /// One entity's state from Home Assistant's REST API, or null.
  Future<Map<String, Object?>?> _haEntityState(String entityId) async {
    final base = _settings
        .get(defs.haUrl)
        .trim()
        .replaceFirst(RegExp(r'/+$'), '');
    if (base.isEmpty) return null;
    try {
      final response = await http
          .get(
            Uri.parse('$base/api/states/$entityId'),
            headers: {'Authorization': 'Bearer ${_settings.get(defs.haToken)}'},
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body);
      return body is Map ? body.cast<String, Object?>() : null;
    } catch (_) {
      return null;
    }
  }

  /// Home Assistant's selects on the kiosk, for the settings pages:
  /// {key: {entity_id, state, options, available}}, plus selectsMissing and
  /// the stop word.
  Future<Map<String, Object?>> haSelects() async {
    if (homeAssistant.value.entities.isEmpty) await refreshHomeAssistant();
    final out = <String, Object?>{};
    for (final entry in homeAssistant.value.entities.entries) {
      final state = await _selectState(entry.value);
      final attributes = state?['attributes'];
      out[entry.key] = {
        'entity_id': entry.value,
        'state': state?['state'],
        'options': attributes is Map ? attributes['options'] : const [],
        'available':
            state != null &&
            state['state'] != 'unavailable' &&
            state['state'] != 'unknown',
      };
    }
    out['selectsMissing'] = homeAssistant.value.selectsMissing;
    // No select: shown under the wake words, and it follows the engine.
    out['stopWord'] = stopWordPhrase;
    final wakeWord = out['wake_word'];
    out['wakeWordsPending'] =
        wakeWord is Map && _wakeWordsPending(wakeWord['options']);
    // Every validated realtime provider, more choices for each Assistant,
    // and the one each wake word is on (its option, or null for Assist).
    out['realtime'] = {
      'options': [
        for (final provider in RealtimeProvider.values)
          if (realtimeReady(provider))
            {
              'value': realtimeOption(provider),
              'provider': providerName(provider),
            },
      ],
      'pipeline': _slotOption(1),
      'pipeline_2': _slotOption(2),
    };
    return out;
  }

  /// One of Home Assistant's selects, {state, attributes}: as the live
  /// subscription last saw it, else asked of Home Assistant.
  Future<Map<String, Object?>?> _selectState(String entity) async {
    final live =
        _unwatchSelects != null &&
        _ha.connected &&
        _ha.connections == _watchedOn;
    final cached = live ? _selectStates[entity] : null;
    return cached ?? await _haEntityState(entity);
  }

  /// Home Assistant's Wake word select still offers other wake words than
  /// the kiosk has, shortly after they changed. Its options are None and
  /// the phrases the kiosk offered.
  bool _wakeWordsPending(Object? options) {
    final since = _wakeWordsChangedAt;
    if (since == null || DateTime.now().difference(since) > _wakeWordsWait) {
      return false;
    }
    final offered = {
      for (final w in offeredWakeWords(
        _engine,
        external: _external,
        custom: _custom.models,
        pryonLocale: _pryonLocale,
      ))
        w.phrase,
    };
    final listed = {
      if (options is List)
        for (final o in options)
          if (o != 'no_wake_word') '$o',
    };
    return !setEquals(offered, listed);
  }

  /// Sets one of Home Assistant's selects on the kiosk ([key] as in
  /// [VoiceHaState.entities]); false when it has no such option.
  Future<bool> selectOption(String key, String option) async {
    final entity = homeAssistant.value.entities[key];
    if (entity == null) return false;
    final state = await _selectState(entity);
    final attributes = state?['attributes'];
    final options = attributes is Map ? attributes['options'] : null;
    if (options is List && !options.contains(option)) return false;
    try {
      await _ha.request({
        'type': 'call_service',
        'domain': 'select',
        'service': 'select_option',
        'service_data': {'option': option},
        'target': {'entity_id': entity},
      });
      return true;
    } catch (e) {
      log.warn(name, 'select $entity not set: $e');
      return false;
    }
  }

  /// Whether Home Assistant can announce on this kiosk: the satellite runs
  /// and Home Assistant has its entity. The Test Assistant volume row
  /// under Adaptive volume waits for it.
  bool get canAnnounce =>
      enabled && homeAssistant.value.satelliteEntity.isNotEmpty;

  /// An announcement through Home Assistant on this kiosk's own satellite,
  /// the Test Assistant volume row's sound. It plays like any other
  /// announcement, the preannounce chime first. Home Assistant answers once
  /// the kiosk has played it, so the wait runs well past a long message.
  Future<CommandResult> testAnnouncement(String message) async {
    final text = message.trim();
    if (text.isEmpty) return const CommandResult.fail('message required');
    if (!enabled) return const CommandResult.fail('Voice Satellite is off');
    if (homeAssistant.value.satelliteEntity.isEmpty) {
      await refreshHomeAssistant();
    }
    final satellite = homeAssistant.value.satelliteEntity;
    if (satellite.isEmpty) {
      return const CommandResult.fail(
        'Home Assistant has no satellite for this kiosk',
      );
    }
    try {
      await _ha.request({
        'type': 'call_service',
        'domain': 'assist_satellite',
        'service': 'announce',
        'service_data': {'message': text},
        'target': {'entity_id': satellite},
      }, timeout: const Duration(seconds: 60));
      log.info(name, 'test announcement played on $satellite');
      return const CommandResult.ok();
    } catch (e) {
      return CommandResult.fail('the announcement failed: $e');
    }
  }

  /// A turn or an announcement is running. False before [init] made the
  /// session: a settings page can draw first.
  bool get busy => _sessionMade && (_session.busy || _realtime.busy);
  bool _sessionMade = false;

  Map<String, Object?> describe() => {
    'enabled': enabled,
    'serving': _esphome.voiceServing,
    'subscribed': homeAssistant.value.subscribed,
    'satelliteEntity': homeAssistant.value.satelliteEntity,
    'entities': homeAssistant.value.entities,
    'selectsMissing': homeAssistant.value.selectsMissing,
    'busy': _session.busy || _realtime.busy,
    'conversation': _realtime.busy,
    'listening': _wakeWord.listening,
    'phase': view.value.phase.name,
    'state': _satelliteState,
    'assistant': activeAssistant,
    'command': view.value.command,
    'answer': view.value.answer,
    'wakeWords': _activeIds(),
    'engine': _settings.get(defs.voiceWakeWordEngine),
    // What answers each wake word: 'assist', or the realtime provider
    // when one is picked and still validated.
    'answers': [
      for (final slot in [1, 2]) _slotProvider(slot)?.id ?? 'assist',
    ],
    'timers': _timers.length,
    'overlayFrames': overlayFrames,
    'audioSent': _audioSent,
    'audioRefused': _audioRefused,
    'events': _eventLog,
  };

  void _note(String line) {
    _eventLog.add(
      '${DateTime.now().toIso8601String().substring(11, 19)} $line',
    );
    if (_eventLog.length > 30) _eventLog.removeAt(0);
  }

  // ── wake word ──────────────────────────────────────────────────────────

  List<String> _activeIds() {
    try {
      final raw = jsonDecode(_settings.get(defs.voiceWakeWords));
      if (raw is List) return [for (final id in raw) '$id'];
    } catch (_) {}
    return const ['ok_nabu'];
  }

  /// The locale Amazon's engine listens with: the Wake word language
  /// setting, which reads as an installed locale.
  String get _pryonLocale => _settings.get(defs.voiceAmazonLocale);

  WakeWordEngineType get _engine {
    final engine = voiceEngines[_settings.get(defs.voiceWakeWordEngine)];
    // Amazon's engine set on a device without an Echo image's service,
    // such as a fleet follower: listen with the default instead of nothing.
    if (engine == null ||
        (engine == WakeWordEngineType.pryon && !PryonCatalog.available)) {
      return WakeWordEngineType.ksWake;
    }
    return engine;
  }

  /// The wake word slot (1 or 2) of the model [id]: the Wake word select in
  /// Home Assistant that shows its phrase, which is how Home Assistant
  /// picks the pipeline. Home Assistant sends the active wake words in the
  /// order their selects were last set, not in slot order, so a select
  /// that went through No wake word puts its wake word last (issue #1712).
  /// The place in that list decides only when no select shows the phrase,
  /// and 1 when the model is not one of the configured ones.
  int _slotForModel(String id) {
    final models = _wakeWord.config?.models ?? const [];
    final index = models.indexWhere((m) => m.id == id);
    if (index < 0) return 1;
    final phrase = models[index].wakeWord;
    if (phrase == _settings.get(defs.voiceHaWakeWord)) return 1;
    if (phrase == _settings.get(defs.voiceHaWakeWord2)) return 2;
    return index + 1;
  }

  /// The wake word model of [slot]: the one its Wake word select shows, or
  /// the one at its place in the list (see [_slotForModel]). Null with no
  /// wake word configured.
  WakeWordModelRef? _modelOfSlot(int slot) {
    final models = _wakeWord.config?.models ?? const <WakeWordModelRef>[];
    if (models.isEmpty) return null;
    final shown = _settings.get(
      slot == 2 ? defs.voiceHaWakeWord2 : defs.voiceHaWakeWord,
    );
    return models.where((m) => m.wakeWord == shown).firstOrNull ??
        models[(slot - 1).clamp(0, models.length - 1)];
  }

  /// The settings of one realtime provider: each has its own connection,
  /// model and voice.
  static ({
    SettingDef<String> apiKey,
    SettingDef<String> endpoint,
    SettingDef<String> model,
    SettingDef<String> voice,
    SettingDef<String>? reasoning,
    SettingDef<bool>? search,
    SettingDef<bool>? xSearch,
    SettingDef<bool>? proactive,
    SettingDef<bool>? semanticVad,
    SettingDef<String> validated,
  })
  _realtimeDefs(RealtimeProvider provider) => switch (provider) {
    RealtimeProvider.openai => (
      apiKey: defs.voiceRealtimeOpenAiApiKey,
      endpoint: defs.voiceRealtimeOpenAiEndpoint,
      model: defs.voiceRealtimeOpenAiModel,
      voice: defs.voiceRealtimeOpenAiVoice,
      reasoning: defs.voiceRealtimeOpenAiReasoning,
      search: null,
      xSearch: null,
      proactive: null,
      semanticVad: defs.voiceRealtimeOpenAiSemanticVad,
      validated: defs.voiceRealtimeOpenAiValidated,
    ),
    RealtimeProvider.xai => (
      apiKey: defs.voiceRealtimeXaiApiKey,
      endpoint: defs.voiceRealtimeXaiEndpoint,
      model: defs.voiceRealtimeXaiModel,
      voice: defs.voiceRealtimeXaiVoice,
      reasoning: null,
      search: defs.voiceRealtimeXaiSearch,
      xSearch: defs.voiceRealtimeXaiXSearch,
      proactive: null,
      semanticVad: null,
      validated: defs.voiceRealtimeXaiValidated,
    ),
    RealtimeProvider.gemini => (
      apiKey: defs.voiceRealtimeGeminiApiKey,
      endpoint: defs.voiceRealtimeGeminiEndpoint,
      model: defs.voiceRealtimeGeminiModel,
      voice: defs.voiceRealtimeGeminiVoice,
      reasoning: defs.voiceRealtimeGeminiReasoning,
      search: defs.voiceRealtimeGeminiSearch,
      xSearch: null,
      proactive: defs.voiceRealtimeGeminiProactive,
      semanticVad: null,
      validated: defs.voiceRealtimeGeminiValidated,
    ),
    RealtimeProvider.vercel => (
      apiKey: defs.voiceRealtimeVercelApiKey,
      endpoint: defs.voiceRealtimeVercelEndpoint,
      model: defs.voiceRealtimeVercelModel,
      voice: defs.voiceRealtimeVercelVoice,
      reasoning: defs.voiceRealtimeVercelReasoning,
      search: null,
      xSearch: null,
      proactive: null,
      semanticVad: null,
      validated: defs.voiceRealtimeVercelValidated,
    ),
  };

  /// The provider answering [slot]'s wake word: picked in its Assistant
  /// select, and still validated. Null for Assist.
  RealtimeProvider? _slotProvider(int slot) {
    final engine = _settings.get(
      slot == 2 ? defs.voiceEngine2 : defs.voiceEngine1,
    );
    final provider = RealtimeProvider.values
        .where((p) => p.id == engine)
        .firstOrNull;
    return provider != null && realtimeReady(provider) ? provider : null;
  }

  /// [slot]'s Assistant select's value when a provider answers it.
  String? _slotOption(int slot) {
    final provider = _slotProvider(slot);
    return provider == null ? null : realtimeOption(provider);
  }

  /// A provider's choice in the Assistant selects. No Home Assistant
  /// pipeline is named this.
  static String realtimeOption(RealtimeProvider provider) =>
      '__realtime_${provider.id}__';

  /// What Save & Validate records: the settings it connected with.
  String realtimeSignature(RealtimeProvider provider) {
    final d = _realtimeDefs(provider);
    return _signature(
      provider,
      endpoint: _settings.get(d.endpoint),
      apiKey: _settings.get(d.apiKey),
    );
  }

  static String _signature(
    RealtimeProvider provider, {
    required String endpoint,
    required String apiKey,
  }) => sha256
      .convert(
        utf8.encode([provider.id, endpoint.trim(), apiKey.trim()].join('\n')),
      )
      .toString();

  /// The provider connected with its settings as they are now.
  bool realtimeReady(RealtimeProvider provider) =>
      _settings.get(_realtimeDefs(provider).validated) ==
      realtimeSignature(provider);

  /// What a provider's row says: nothing set up yet, set up but not
  /// validated with its settings as they are now, validated, or validated
  /// with a problem since.
  /// [tools] tells a problem with the tools from one with the connection.
  ({RealtimeStatus status, String error, bool tools}) realtimeStatus(
    RealtimeProvider provider,
  ) {
    final d = _realtimeDefs(provider);
    if (_settings.get(d.apiKey).trim().isEmpty &&
        _settings.get(d.endpoint).trim().isEmpty) {
      return (status: RealtimeStatus.unconfigured, error: '', tools: false);
    }
    final problem = _realtimeProblems[provider];
    if (!realtimeReady(provider)) {
      // Its own check (_checkRealtime) failed.
      return problem == null
          ? (status: RealtimeStatus.unvalidated, error: '', tools: false)
          : (
              status: RealtimeStatus.failed,
              error: problem.message,
              tools: false,
            );
    }
    return problem == null
        ? (status: RealtimeStatus.validated, error: '', tools: false)
        : (
            status: RealtimeStatus.failed,
            error: problem.message,
            tools: problem.tools,
          );
  }

  void _realtimeProblem(
    RealtimeProvider provider,
    String? message, {
    bool tools = false,
  }) {
    final before = _realtimeProblems[provider];
    if (message == null || message.isEmpty) {
      _realtimeProblems.remove(provider);
    } else {
      _realtimeProblems[provider] = (tools: tools, message: message);
    }
    if (before != _realtimeProblems[provider]) {
      realtimeStatusRevision.value++;
      profileRevision.value++;
    }
  }

  /// Read-only assistant profile for plugins (issue #2189): each slot's
  /// configured provider, upstream family, effective voice and wake word
  /// without exposing keys, custom endpoints or instructions.
  Map<String, Object?> voiceProfile() => buildVoiceProfile(
    _settings,
    external: _external,
    custom: _custom.models,
    pryonAvailable: PryonCatalog.available,
  );

  static Map<String, Object?> buildVoiceProfile(
    SettingsManager settings, {
    List<ExternalWakeWord> external = const [],
    List<CustomWakeWord> custom = const [],
    bool? pryonAvailable,
  }) {
    var engine = voiceEngines[settings.get(defs.voiceWakeWordEngine)];
    final hasPryon = pryonAvailable ?? PryonCatalog.available;
    if (engine == null || (engine == WakeWordEngineType.pryon && !hasPryon)) {
      engine = WakeWordEngineType.ksWake;
    }
    List<String> activeIds = const ['ok_nabu'];
    try {
      final raw = jsonDecode(settings.get(defs.voiceWakeWords));
      if (raw is List) activeIds = [for (final id in raw) '$id'];
    } catch (_) {}
    final offered = offeredWakeWords(
      engine,
      external: external,
      custom: custom,
      pryonLocale: settings.get(defs.voiceAmazonLocale),
    );
    final listened = listenedWakeWords(activeIds, offered);
    final wake1 = settings.get(defs.voiceHaWakeWord);
    final wake2 = settings.get(defs.voiceHaWakeWord2);

    OfferedWakeWord? slot1Wake;
    if (wake1 != 'no_wake_word' && listened.isNotEmpty) {
      slot1Wake =
          listened.where((w) => w.phrase == wake1).firstOrNull ??
          (wake2.isNotEmpty &&
                  wake2 != 'no_wake_word' &&
                  listened.first.phrase == wake2
              ? (listened.length > 1 ? listened[1] : null)
              : listened.first);
    }
    OfferedWakeWord? slot2Wake;
    if (wake2 != 'no_wake_word' && listened.isNotEmpty) {
      slot2Wake =
          listened.where((w) => w.phrase == wake2).firstOrNull ??
          (listened.length > 1
              ? listened.where((w) => w.id != slot1Wake?.id).firstOrNull
              : null);
    }
    if (slot1Wake != null && slot2Wake?.id == slot1Wake.id) {
      slot2Wake = null;
    }

    Map<String, Object?> slotJson(int slot, OfferedWakeWord? wake) {
      final picked = settings.get(
        slot == 2 ? defs.voiceEngine2 : defs.voiceEngine1,
      );
      final provider = RealtimeProvider.values
          .where((p) => p.id == picked)
          .firstOrNull;
      var ready = false;
      if (provider != null) {
        final d = _realtimeDefs(provider);
        ready =
            settings.get(d.validated) ==
            _signature(
              provider,
              endpoint: settings.get(d.endpoint),
              apiKey: settings.get(d.apiKey),
            );
      }
      final active = ready ? provider : null;
      String? family;
      String? voice;
      if (active != null) {
        final d = _realtimeDefs(active);
        final cfg = RealtimeConfig(
          provider: active,
          model: settings.get(d.model),
          voice: settings.get(d.voice),
        );
        if (active == RealtimeProvider.vercel) {
          final resolved = GatewayFamily.of(cfg.effectiveModel);
          family = resolved.name;
          voice = gatewayUpstream(cfg).effectiveVoice;
        } else {
          family = active.id;
          voice = cfg.effectiveVoice;
        }
      }
      return {
        'slot': slot,
        'provider': active?.id ?? 'assist',
        'family': family,
        'voice': voice,
        'wakeWord': wake == null
            ? null
            : {'model': wake.id, 'phrase': wake.phrase},
      };
    }

    return {
      'enabled': settings.voiceSatelliteOn,
      'assistants': [slotJson(1, slot1Wake), slotJson(2, slot2Wake)],
    };
  }

  /// A provider's name, for the Assistant selects' choice.
  static String providerName(RealtimeProvider provider) => switch (provider) {
    RealtimeProvider.openai => 'OpenAI',
    RealtimeProvider.xai => 'xAI Grok',
    RealtimeProvider.gemini => 'Google Gemini',
    RealtimeProvider.vercel => 'Vercel AI Gateway',
  };

  /// Who answers the realtime conversation starting now.
  RealtimeProvider _activeProvider = RealtimeProvider.openai;

  /// Starts what answers [slot]'s wake word. One conversation at a time:
  /// a wake word during either kind is ignored, except over an
  /// announcement, which the Assist turn takes over as it always has.
  void _wakeSlot(int slot, String phrase) {
    if (_pluginSpeech != null) {
      unawaited(
        _cancelActivePluginSpeech().then((_) => _wakeSlot(slot, phrase)),
      );
      return;
    }
    if (_realtime.busy) return;
    final provider = _slotProvider(slot);
    if (provider != null) {
      if (_session.busy) return;
      _activeProvider = provider;
      _assistant = slot;
      _wakePhrase = phrase;
      unawaited(UsageCounters.bump(_settings, 'vs_turns_${provider.id}'));
      unawaited(_realtime.wake(phrase));
      return;
    }
    if (!_session.busy || _session.announcing) {
      _assistant = slot;
      _wakePhrase = phrase;
    }
    unawaited(UsageCounters.bump(_settings, 'vs_turns_assist'));
    unawaited(_session.wake(phrase));
  }

  /// Who answers the turn on screen, 1 or 2, which picks its skin. Turns
  /// no wake word starts run on Assistant 1, as Home Assistant runs them,
  /// except a vs_show on pipeline 2.
  int _assistant = 1;

  /// The wake word that started the turn on screen, '' when none did. It
  /// goes out with the started event beside [_assistant] (issue #1545).
  String _wakePhrase = '';

  RealtimeOptions _realtimeOptions() => RealtimeOptions(
    wakeSound: _settings.get(defs.voiceWakeSound),
    idleSeconds: _settings.get(defs.voiceRealtimeIdleSeconds).toInt(),
    talkOver: _settings.get(defs.voiceRealtimeTalkOver),
    talkOverLevel: RealtimeSession.talkOverLevel(
      _settings.get(defs.voiceRealtimeTalkOverSensitivity),
    ),
    language: _settings.get(defs.uiLanguage),
    historyHours: _settings.get(defs.voiceRealtimeHistoryHours).toDouble(),
    follow: _settings.get(defs.voiceMatchEndOnOtherVoice),
    rejectChime: _settings.get(defs.voiceMatchRejected) == 'chime',
    fastEchoSettle: NativeMic.fastEchoSettle,
  );

  String _location = '';
  DateTime? _locationAt;

  /// The kiosk's name and area in Home Assistant, as a line for a realtime
  /// conversation's instructions. With Assist, Home Assistant knows which
  /// satellite asks and "the lights" are the ones in its area. Through the
  /// MCP server a tool call comes from nowhere, and an unqualified command
  /// reached every light in the house. Read from the device and area
  /// registries, kept for a few minutes. Empty without Home Assistant.
  Future<String> realtimeLocation() async {
    final at = _locationAt;
    if (at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 5)) {
      return _location;
    }
    try {
      if (homeAssistant.value.satelliteEntity.isEmpty) {
        await refreshHomeAssistant();
      }
      final satellite = homeAssistant.value.satelliteEntity;
      if (satellite.isEmpty) return '';
      final entity = await _ha.request({
        'type': 'config/entity_registry/get',
        'entity_id': satellite,
      });
      if (entity is! Map || entity['device_id'] == null) return '';
      final devices = await _ha.request({
        'type': 'config/device_registry/list',
      });
      final device = devices is List
          ? devices
                .whereType<Map>()
                .where((d) => d['id'] == entity['device_id'])
                .firstOrNull
          : null;
      if (device == null) return '';
      final kiosk = '${device['name_by_user'] ?? device['name'] ?? ''}'.trim();
      // An area set on the entity wins over the device's.
      final areaId = entity['area_id'] ?? device['area_id'];
      var area = '';
      if (areaId != null) {
        final areas = await _ha.request({'type': 'config/area_registry/list'});
        final match = areas is List
            ? areas
                  .whereType<Map>()
                  .where((a) => a['area_id'] == areaId)
                  .firstOrNull
            : null;
        area = '${match?['name'] ?? ''}'.trim();
      }
      _location = realtimeLocationLine(name: kiosk, area: area);
      _locationAt = DateTime.now();
      return _location;
    } catch (e) {
      log.debug(name, 'kiosk location lookup failed: $e');
      return _location;
    }
  }

  /// A provider's settings as the backend takes them.
  RealtimeConfig realtimeConfig(
    RealtimeProvider provider, {
    String? endpoint,
    String? apiKey,
    String? model,
    String? voice,
    String? reasoning,
    bool? search,
    bool? xSearch,
    bool? proactive,
    bool? semanticVad,
  }) {
    final d = _realtimeDefs(provider);
    final effort = d.reasoning;
    final searchDef = d.search;
    final xSearchDef = d.xSearch;
    final proactiveDef = d.proactive;
    final semanticVadDef = d.semanticVad;
    return RealtimeConfig(
      provider: provider,
      endpoint: endpoint ?? _settings.get(d.endpoint),
      apiKey: apiKey ?? _settings.get(d.apiKey),
      model: model ?? _settings.get(d.model),
      voice: voice ?? _settings.get(d.voice),
      instructions: _settings.get(defs.voiceRealtimeInstructions),
      speed: _settings.get(defs.voiceRealtimeSpeed).toDouble(),
      reasoning: effort == null ? '' : reasoning ?? _settings.get(effort),
      search: searchDef != null && (search ?? _settings.get(searchDef)),
      xSearch: xSearchDef != null && (xSearch ?? _settings.get(xSearchDef)),
      proactive:
          proactiveDef != null && (proactive ?? _settings.get(proactiveDef)),
      semanticVad:
          semanticVadDef != null &&
          (semanticVad ?? _settings.get(semanticVadDef)),
    );
  }

  /// Home Assistant answered 404 on /api/mcp. Translated where it shows.
  static const mcpMissing =
      'Add the MCP Server integration in Home Assistant to control your home.';

  /// Built-in camera snapshot toolbox for realtime sessions, wired by the
  /// composition root when Camera settings are available.
  RealtimeToolbox Function()? realtimeCameraToolbox;

  /// The tools a realtime conversation gets: Home Assistant's MCP server
  /// (or the one set instead) and the app's own.
  RealtimeToolbox realtimeToolbox() {
    // The app's own first. ElevenLabs' mini model said goodbye and never
    // called end_conversation behind 13 Home Assistant tools, and called it
    // every time in front of them (2026-11-25). First also wins a name
    // Home Assistant shares with them.
    final boxes = <RealtimeToolbox>[
      const LocalToolbox(),
      if (!Headless.active &&
          _settings.get(defs.voiceRealtimeCamera) &&
          realtimeCameraToolbox != null)
        realtimeCameraToolbox!(),
    ];
    switch (_settings.get(defs.voiceRealtimeTools)) {
      case 'home_assistant':
        final base = _settings
            .get(defs.haUrl)
            .trim()
            .replaceFirst(RegExp(r'/+$'), '');
        final token = _settings.get(defs.haToken);
        if (base.isNotEmpty && token.isNotEmpty) {
          boxes.add(
            McpToolbox(
              McpClient(
                url: Uri.parse('$base/api/mcp'),
                token: token,
                tokenProvider: realtimeHaToken,
                deviceId: _deviceId,
                deviceName: () => _settings.get(defs.deviceName),
              ),
              notFound: mcpMissing,
            ),
          );
        }
      case 'custom':
        final url = _settings.get(defs.voiceRealtimeMcpUrl).trim();
        final parsed = Uri.tryParse(url);
        if (url.isNotEmpty && parsed != null && parsed.hasScheme) {
          boxes.add(
            McpToolbox(
              McpClient(
                url: parsed,
                token: _settings.get(defs.voiceRealtimeMcpToken).trim(),
              ),
            ),
          );
        }
    }
    return CombinedToolbox(boxes);
  }

  /// Save & Validate: connects once with [apiKey], [endpoint], [model]
  /// and [voice] before anything is stored, and reads the tools. Only a
  /// connection the provider takes stores them and marks the provider
  /// validated, which makes it a choice for the wake words. A refused one
  /// stores nothing. A null [apiKey] keeps the saved one (the remote admin
  /// never sees it).
  Future<Map<String, Object?>> realtimeSave(
    RealtimeProvider provider, {
    String? apiKey,
    required String endpoint,
    required String model,
    required String voice,
    String reasoning = '',
    bool search = false,
    bool xSearch = false,
    bool proactive = false,
    bool semanticVad = false,
  }) async {
    final d = _realtimeDefs(provider);
    final String saved = _settings.get(d.apiKey);
    final key = (apiKey ?? saved).trim();
    endpoint = endpoint.trim();
    final toolbox = realtimeToolbox();
    var tools = 0;
    var toolsError = '';
    final listing = () async {
      try {
        final list = await toolbox.list();
        tools = list
            .where(
              (t) =>
                  t.name != LocalToolbox.endConversation &&
                  t.name != CameraToolbox.cameraSnapshot,
            )
            .length;
        if (toolbox case final CombinedToolbox box
            when box.problems.isNotEmpty) {
          toolsError = box.problems.first;
        }
      } catch (e) {
        toolsError = '$e';
      } finally {
        toolbox.close();
      }
    }();
    final error = await _realtimeConnects(
      realtimeConfig(
        provider,
        endpoint: endpoint,
        apiKey: key,
        model: model,
        voice: voice,
        reasoning: reasoning,
        search: search,
        xSearch: xSearch,
        proactive: proactive,
        semanticVad: semanticVad,
      ),
    );
    await listing;
    if (error != null) return {'connected': false, 'error': error};
    await _settings.set(d.apiKey, key, source: 'voice');
    await _settings.set(d.endpoint, endpoint, source: 'voice');
    await _settings.set(d.model, model, source: 'voice');
    await _settings.set(d.voice, voice, source: 'voice');
    if (d.reasoning case final effort?) {
      await _settings.set(effort, reasoning, source: 'voice');
    }
    if (d.search case final def?) {
      await _settings.set(def, search, source: 'voice');
    }
    if (d.xSearch case final def?) {
      await _settings.set(def, xSearch, source: 'voice');
    }
    if (d.proactive case final def?) {
      await _settings.set(def, proactive, source: 'voice');
    }
    if (d.semanticVad case final def?) {
      await _settings.set(def, semanticVad, source: 'voice');
    }

    await _settings.set(
      d.validated,
      _signature(provider, endpoint: endpoint, apiKey: key),
      source: 'voice',
    );
    _realtimeProblem(
      provider,
      toolsError.isEmpty ? null : toolsError,
      tools: true,
    );
    realtimeStatusRevision.value++;
    profileRevision.value++;
    unawaited(refreshRealtimeCatalog(provider));
    return {
      'connected': true,
      'tools': tools,
      if (toolsError.isNotEmpty) 'toolsError': toolsError,
    };
  }

  /// Puts a provider back to Not configured: its key, endpoint, model,
  /// voice and switches go back to their defaults and it leaves the
  /// Assistant selects. A wake word it answered goes back to Assist.
  Future<void> realtimeClear(RealtimeProvider provider) async {
    final d = _realtimeDefs(provider);
    _checkTimers[provider]?.cancel();
    _checkFailed.remove(provider);
    for (final def in [d.apiKey, d.endpoint, d.model, d.voice, ?d.reasoning]) {
      await _settings.set(def, def.defaultValue, source: 'voice');
    }
    for (final def in [
      ?d.search,
      ?d.xSearch,
      ?d.proactive,
      ?d.semanticVad,
    ]) {
      await _settings.set(def, def.defaultValue, source: 'voice');
    }
    await _settings.set(d.validated, d.validated.defaultValue, source: 'voice');
    for (final engine in [defs.voiceEngine1, defs.voiceEngine2]) {
      if (_settings.get(engine) == provider.id) {
        await _settings.set(engine, 'assist', source: 'voice');
      }
    }
    _realtimeProblem(provider, null);
    realtimeStatusRevision.value++;
    profileRevision.value++;
    log.info(name, 'realtime: ${provider.id} cleared');
  }

  /// Whether [config] gets a session: null when the provider takes it, the
  /// reason otherwise.
  Future<String?> _realtimeConnects(RealtimeConfig config) async {
    final backend = _backendFor(
      config,
      const LocalToolbox(),
      (line) => log.info(name, 'realtime test: $line'),
    );
    final done = Completer<String?>();
    final sub = backend.events.listen((e) {
      if (done.isCompleted) return;
      if (e is RealtimeReady) done.complete(null);
      if (e is RealtimeClosed) done.complete(e.error ?? 'closed');
    });
    unawaited(backend.start(const RealtimeStart()));
    final error = await done.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () => 'no answer from the provider',
    );
    await sub.cancel();
    await backend.close();
    return error;
  }

  final _checkTimers = <RealtimeProvider, Timer>{};

  /// The providers whose row shows a failed check, not a conversation's.
  final _checkFailed = <RealtimeProvider>{};

  /// A provider whose key or endpoint changed outside its dialog, from a
  /// fleet leader or a settings import, gets the test Save & Validate runs.
  /// Validation is per device, and without it a follower's wake word fell
  /// back to Assist with the leader's working key. A change from the dialog
  /// is validated by the time this runs and is left alone.
  void _scheduleRealtimeCheck(
    RealtimeProvider provider, {
    Duration after = const Duration(seconds: 3),
  }) {
    _checkTimers[provider]?.cancel();
    _checkTimers[provider] = Timer(
      after,
      () => unawaited(_checkRealtime(provider)),
    );
  }

  Future<void> _checkRealtime(RealtimeProvider provider) async {
    final d = _realtimeDefs(provider);
    final key = _settings.get(d.apiKey).trim();
    final endpoint = _settings.get(d.endpoint).trim();
    if (realtimeReady(provider) || (key.isEmpty && endpoint.isEmpty)) {
      // Back to settings that worked, or to none: an earlier check's
      // failure is about settings that are gone.
      if (_checkFailed.remove(provider)) _realtimeProblem(provider, null);
      return;
    }
    _checkFailed.remove(provider);
    _realtimeProblem(provider, null);
    final error = await _realtimeConnects(realtimeConfig(provider));
    // Changed again meanwhile: that change has a check of its own.
    if (_settings.get(d.apiKey).trim() != key ||
        _settings.get(d.endpoint).trim() != endpoint) {
      return;
    }
    if (error != null) {
      log.info(name, 'realtime: ${provider.id} not validated: $error');
      _checkFailed.add(provider);
      _realtimeProblem(provider, error);
      return;
    }
    await _settings.set(
      d.validated,
      _signature(provider, endpoint: endpoint, apiKey: key),
      source: 'voice',
    );
    log.info(name, 'realtime: ${provider.id} validated');
    realtimeStatusRevision.value++;
  }

  // What each provider offers when it cannot be asked: xAI documents these
  // voices and its voice models by name (its model list leaves the voice
  // models out), and neither OpenAI nor Gemini lists voices over its API
  // at all.
  static const _openAiModels = ['gpt-realtime', 'gpt-realtime-mini'];
  static const _openAiVoices = [
    'alloy',
    'ash',
    'ballad',
    'cedar',
    'coral',
    'echo',
    'marin',
    'sage',
    'shimmer',
    'verse',
  ];
  static const _xaiModels = ['grok-voice-latest', 'grok-voice-3.0'];
  static const _xaiVoices = ['ara', 'eve', 'rex'];
  static const _geminiModels = [
    'gemini-3.8-live',
    'gemini-3.8-live-extended-thinking',
    'gemini-3.1-flash-live-preview',
  ];
  static const _geminiVoices = [
    'Achernar',
    'Achird',
    'Algenib',
    'Algieba',
    'Alnilam',
    'Aoede',
    'Autonoe',
    'Callirrhoe',
    'Charon',
    'Despina',
    'Enceladus',
    'Erinome',
    'Fenrir',
    'Gacrux',
    'Iapetus',
    'Kore',
    'Laomedeia',
    'Leda',
    'Orus',
    'Puck',
    'Pulcherrima',
    'Rasalgethi',
    'Sadachbia',
    'Sadaltager',
    'Schedar',
    'Sulafat',
    'Umbriel',
    'Vindemiatrix',
    'Zephyr',
    'Zubenelgenubi',
  ];

  /// What Vercel AI Gateway lists as realtime models (2026-11-25). Its
  /// GPT-Live models are left out: they speak a protocol of their own.
  static const _vercelModels = [
    'elevenlabs/eleven-realtime-v1-max',
    'elevenlabs/eleven-realtime-v1-mini',
    'google/gemini-3.8-live',
    'google/gemini-3.8-live-extended-thinking',
    'openai/gpt-realtime-1.5',
    'openai/gpt-realtime-2',
    'openai/gpt-realtime-2.1',
    'openai/gpt-realtime-mini',
    'spacexai/grok-voice-3.0',
  ];

  /// ElevenLabs' own voices, as its refusal of any other name lists them.
  /// It takes OpenAI's names and the voice ids of the account too.
  static const _elevenLabsVoices = [
    'brian',
    'chris',
    'george',
    'jessica',
    'liam',
    'lily',
    'matilda',
    'michael',
    'sarah',
    'will',
  ];

  /// The voices [provider] has for [model]. On Vercel AI Gateway they are
  /// those of the model's own provider.
  static List<String> realtimeVoices(RealtimeProvider provider, String model) =>
      switch (provider) {
        RealtimeProvider.openai => _openAiVoices,
        RealtimeProvider.xai => _xaiVoices,
        RealtimeProvider.gemini => _geminiVoices,
        RealtimeProvider.vercel => switch (GatewayFamily.of(
          model.trim().isEmpty ? provider.model : model,
        )) {
          GatewayFamily.openai => _openAiVoices,
          GatewayFamily.xai => _xaiVoices,
          GatewayFamily.gemini => _geminiVoices,
          GatewayFamily.elevenlabs => _elevenLabsVoices,
        },
      };

  final _catalogTimers = <RealtimeProvider, Timer>{};

  /// A provider's Model and Voice choices: its own lists when the kiosk
  /// talks to it directly with a key (OpenAI's and Gemini's realtime
  /// models, xAI's voices), the ones above otherwise. A relay has no such
  /// lists to ask.
  Future<void> refreshRealtimeCatalog(RealtimeProvider provider) async {
    final d = _realtimeDefs(provider);
    final xai = provider == RealtimeProvider.xai;
    var (models, voices) = switch (provider) {
      RealtimeProvider.openai => (_openAiModels, _openAiVoices),
      RealtimeProvider.xai => (_xaiModels, _xaiVoices),
      RealtimeProvider.gemini => (_geminiModels, _geminiVoices),
      RealtimeProvider.vercel => (
        _vercelModels,
        realtimeVoices(provider, _settings.get(d.model)),
      ),
    };
    final key = _settings.get(d.apiKey).trim();
    if (_settings.get(d.endpoint).trim().isEmpty && key.isNotEmpty) {
      final headers = {'Authorization': 'Bearer $key'};
      try {
        if (provider == RealtimeProvider.vercel) {
          // A public list: every model the gateway serves, by kind.
          final response = await http
              .get(Uri.parse('https://ai-gateway.vercel.sh/v1/models'))
              .timeout(const Duration(seconds: 10));
          final list = (jsonDecode(response.body) as Map)['data'];
          final ids = [
            for (final m in (list as List? ?? const []))
              if (m is Map &&
                  m['type'] == 'realtime' &&
                  !'${m['id']}'.contains('/gpt-live'))
                '${m['id']}',
          ]..sort();
          if (ids.isNotEmpty) models = ids;
        } else if (provider == RealtimeProvider.gemini) {
          final response = await http
              .get(
                Uri.parse(
                  'https://generativelanguage.googleapis.com/v1beta/models'
                  '?pageSize=1000',
                ),
                headers: {'x-goog-api-key': key},
              )
              .timeout(const Duration(seconds: 10));
          final list = (jsonDecode(response.body) as Map)['models'];
          final ids = [
            for (final m in (list as List? ?? const []))
              // The models the Live API serves.
              if (m is Map &&
                  (m['supportedGenerationMethods'] as List? ?? const [])
                      .contains('bidiGenerateContent') &&
                  RegExp('live|native-audio').hasMatch('${m['name']}'))
                '${m['name']}'.replaceFirst('models/', ''),
          ]..sort();
          if (ids.isNotEmpty) models = ids;
        } else if (xai) {
          final response = await http
              .get(
                Uri.parse('https://api.x.ai/v1/tts/voices'),
                headers: headers,
              )
              .timeout(const Duration(seconds: 10));
          final list = (jsonDecode(response.body) as Map)['voices'];
          final ids = [
            for (final v in (list as List? ?? const []))
              if (v is Map && '${v['voice_id'] ?? ''}'.isNotEmpty)
                '${v['voice_id']}'.toLowerCase(),
          ]..sort();
          if (ids.isNotEmpty) voices = ids;
        } else {
          final response = await http
              .get(
                Uri.parse('https://api.openai.com/v1/models'),
                headers: headers,
              )
              .timeout(const Duration(seconds: 10));
          final list = (jsonDecode(response.body) as Map)['data'];
          final ids = [
            for (final m in (list as List? ?? const []))
              // Conversation models only: not transcription, translation
              // or speech recognition.
              if (m is Map &&
                  '${m['id']}'.contains('realtime') &&
                  !RegExp('transcri|translat|whisper').hasMatch('${m['id']}'))
                '${m['id']}',
          ]..sort();
          if (ids.isNotEmpty) models = ids;
        }
      } catch (e) {
        log.info(name, 'realtime catalog: using the built-in lists ($e)');
      }
    }
    _settings.updateRealtimeCatalog(
      provider.id,
      models: models,
      voices: voices,
    );
  }

  RealtimeBackend _realtimeBackend() => _backendFor(
    realtimeConfig(_activeProvider),
    realtimeToolbox(),
    (line) => log.info(name, 'realtime: $line'),
  );

  /// The backend that speaks [config]'s provider's protocol.
  static RealtimeBackend _backendFor(
    RealtimeConfig config,
    RealtimeToolbox toolbox,
    void Function(String line) log,
  ) => switch (config.provider) {
    RealtimeProvider.gemini => GeminiLiveBackend(
      config: config,
      toolbox: toolbox,
      log: log,
    ),
    RealtimeProvider.vercel => gatewayBackend(config, toolbox, log: log),
    _ => OpenAiRealtimeBackend(config: config, toolbox: toolbox, log: log),
  };

  /// The phrase of the wake word in [slot], what pipeline 1 or 2 is
  /// picked by.
  String _phraseForSlot(int slot) => _modelOfSlot(slot)?.wakeWord ?? '';

  /// The id of [slot]'s wake word model, empty when there is none.
  String _modelForSlot(int slot) => _modelOfSlot(slot)?.id ?? '';

  /// The stop word the picked engine listens for, as it is said, or empty
  /// when it has none. The same with Stop word interruption off.
  String get stopWordPhrase =>
      stopWordOf(
        _engine,
        listenedWakeWords(
          _activeIds(),
          offeredWakeWords(
            _engine,
            external: _external,
            custom: _custom.models,
            pryonLocale: _pryonLocale,
          ),
        ),
      )?.phrase ??
      '';

  /// Brings the wake word engine in line with the settings: configured and
  /// listening while enabled and unmuted, released otherwise (only when this
  /// manager configured it: the dashboard runtime's page owns it there).
  Future<void> _sync() async {
    if (!enabled) {
      if (_pluginSpeech != null) await _cancelActivePluginSpeech();
      await _session.dispose();
      await _realtime.dispose();
      if (_ownsWakeWord) {
        _ownsWakeWord = false;
        await _wakeWord.release('native-off', source: 'native satellite');
      }
      return;
    }
    if (_settings.get(defs.voiceMute)) {
      if (_pluginSpeech != null) await _cancelActivePluginSpeech();
      if (_session.busy) await _session.cancel();
      if (_realtime.busy) await _realtime.cancel();
      _ownsWakeWord = true;
      await _wakeWord.release('muted', source: 'native satellite');
      return;
    }
    final config = buildWakeConfig(
      engine: _engine,
      activeIds: _activeIds(),
      sensitivity: _settings.get(defs.voiceWakeWordSensitivity),
      fineTune: _settings.get(defs.voiceWakeWordFineTune),
      stopFineTune: _settings.get(defs.voiceStopWordFineTune),
      noiseGate: _settings.get(defs.voiceNoiseGate),
      stopWord: _settings.get(defs.voiceStopWord),
      external: _external,
      custom: _custom.models,
      pryonLocale: _pryonLocale,
    );
    _ownsWakeWord = true;
    await _wakeWord.configure(config, source: 'native satellite');
  }

  void _resumeWake() {
    if (enabled && !_settings.get(defs.voiceMute)) _wakeWord.setActive(true);
  }

  void _onStopWord() {
    if (_sharedRinging && _ringing.isEmpty) {
      // A shared timer rings on a kiosk whether or not it runs Voice
      // Satellite itself.
      _dismissRinging();
      return;
    }
    if (!enabled) return;
    if (_ringing.isNotEmpty) {
      _dismissRinging();
      return;
    }
    if (_realtime.busy) {
      if (_realtime.stopWordHeld) return _stopWordTooSoon();
      // A conversation keeps going: the stop word stops the answer.
      unawaited(_realtime.stopAnswer());
      return;
    }
    if (_pluginSpeech case final speech?) {
      if (speech.stopWordHeld) return _stopWordTooSoon();
      unawaited(_cancelActivePluginSpeech());
      return;
    }
    if (_session.busy) {
      if (_session.stopWordHeld) return _stopWordTooSoon();
      unawaited(_session.cancel());
    } else {
      _session.dismiss();
    }
  }

  /// The stop word within the first second and a half of an answer or an
  /// announcement is its own echo, not someone in the room
  /// ([VoiceSession.stopWordHold]).
  void _stopWordTooSoon() {
    log.info(name, 'stop word ignored: the sound had only just started');
  }

  // ── a companion screen ─────────────────────────────────────────────────

  /// What the kiosk this companion screen shows has on screen.
  AssistView _companionView = AssistView.hidden;
  ({double elapsed, double duration})? _companionPlayback;

  /// The companion manager's way back to that kiosk: a dismissal or a
  /// result opened here acts on its session.
  @override
  void Function()? companionDismiss;
  @override
  void Function({bool silence})? companionHold;

  /// The session of the kiosk this companion screen shows, drawn here with
  /// this kiosk's own appearance. Hidden when it is not a companion
  /// screen, or the link to that kiosk is gone.
  @override
  void showCompanion(AssistView next) {
    if (!companionScreen) next = AssistView.hidden;
    final was = _companionView;
    if (identical(was, next)) return;
    _companionView = next;
    if (!next.visible) _companionPlayback = null;
    if (next.visible) _assistant = next.assistant;
    _onView(next);
    // Holds like a turn of its own: the screensaver waits, the rotation
    // pauses and the music ducks. An answer left on screen does not hold.
    final active = next.visible && !next.lingering;
    if (active != (was.visible && !was.lingering)) {
      bus.publish(
        VoiceInteractionChanged(
          active: active,
          reason: VoiceInteractionChanged.companionReason,
          source: InteractionSource.native,
        ),
      );
    }
    // A session starting there lands on a lit screen here, in front.
    if (next.visible && !was.visible && !Headless.active) {
      unawaited(commands.execute('screenOn', const {}));
      unawaited(
        commands.execute('bringToFront', const {'voiceInteraction': true}),
      );
    }
  }

  /// The bar's level, the docked countdown and the answer's playback on the
  /// kiosk this companion screen shows, a few times a second.
  @override
  void companionTick({
    double? level,
    double? countdown,
    ({double elapsed, double duration})? playback,
  }) {
    if (!companionScreen || !_companionView.visible) return;
    if (level != null) this.level.value = level.clamp(0.0, 1.0);
    if (countdown != null) dockCountdown.value = countdown.clamp(0.0, 1.0);
    _companionPlayback = playback;
  }

  // ── the overlay ────────────────────────────────────────────────────────

  void _onView(AssistView next) {
    // Docked or full screen, the Appearance page's pick, for Assist turns
    // and realtime conversations alike. A preview says for itself.
    var shown = next.visible && !_previewDocked
        ? next.copyWith(
            docked: _settings.get(defs.voiceOverlayMode) == 'docked',
          )
        : next;
    if (next.visible) shown = shown.copyWith(assistant: _assistant);
    if (_settings.get(defs.voiceHideSentimentTags)) {
      shown = withoutSentimentTags(shown);
    }
    // Visible either way: the screensaver holds its screen off timer
    // under both, and what is under it pauses (see [underlayPaused]).
    final was = view.value;
    if (!shown.visible) _underlayWoken = false;
    // Before the view: the overlay reads it as the view changes.
    underlayPaused.value = _pausesUnder(shown);
    view.value = shown;
    if (!next.visible) level.value = 0;
    _publishOverlay(was);
    _publishSatelliteState();
  }

  /// What is under the overlay holds its last frame: the dashboard, a
  /// camera view and an expensive screensaver stop rendering while a
  /// conversation runs over them, which on a slow kiosk is most of what it
  /// draws. Docked, a touch outside the bubble wants the screen under it:
  /// it wakes them until the overlay goes ([wakeUnderlay]).
  final underlayPaused = ValueNotifier<bool>(false);
  bool _underlayWoken = false;

  void wakeUnderlay() {
    if (_underlayWoken || !view.value.visible) return;
    _underlayWoken = true;
    underlayPaused.value = _pausesUnder(view.value);
    _publishOverlay(view.value);
  }

  bool _pausesUnder(AssistView shown) =>
      shown.visible && (!shown.docked || !_underlayWoken);

  /// What the last [AssistOverlayVisibility] said it paused.
  bool _publishedPauses = false;

  void _publishOverlay(AssistView was) {
    final shown = view.value;
    final wasCovering = was.visible && !was.docked;
    final covers = shown.visible && !shown.docked;
    final pauses = _pausesUnder(shown);
    if (was.visible != shown.visible ||
        wasCovering != covers ||
        _publishedPauses != pauses) {
      _publishedPauses = pauses;
      bus.publish(
        AssistOverlayVisibility(shown.visible, covers: covers, pauses: pauses),
      );
    }
  }

  /// A result was opened on the overlay: keep it up until dismissed. On a
  /// companion screen the kiosk it shows keeps it up.
  @override
  void holdResults({bool silence = false}) {
    if (companionScreen) {
      companionHold?.call(silence: silence);
      return;
    }
    _session.holdResults(silence: silence);
  }

  /// Double tap on the overlay, or the voiceCancel command: a ringing timer
  /// first, then the turn or the lingering answer.
  @override
  void dismiss() {
    if (_ringing.isNotEmpty || _sharedRinging) {
      _dismissRinging();
      return;
    }
    if (companionScreen) {
      if (_companionView.visible) companionDismiss?.call();
      return;
    }
    if (_realtime.busy) {
      unawaited(_realtime.cancel());
      return;
    }
    if (_pluginSpeech != null) {
      unawaited(_cancelActivePluginSpeech());
      return;
    }
    _session.dismiss();
  }

  /// Who is talking, for the Speaker sensor and the lights.
  void _publishSpeaker(Map<String, Object?>? e) => bus.publish(
    VoiceSpeakerChanged(
      '${e?['name'] ?? ''}',
      color: e?['color'] is String ? e!['color'] as String : null,
      id: e?['id'] is String ? e!['id'] as String : null,
      by: e?['by'] is String ? e!['by'] as String : null,
      score: e?['score'] is num ? (e!['score'] as num).toDouble() : null,
      person: switch (e?['person']) {
        final String p when p.isNotEmpty => p,
        _ => null,
      },
    ),
  );

  // ── Voice Match enrollment ─────────────────────────────────────────────

  void _onEnrollRequest(VoiceMatchEnrollRequested e) {
    final request = EnrollRequest(
      personId: e.personId,
      name: e.name,
      color: e.color,
      targetS: e.targetS,
    );
    // The kiosk records with the wake word engine's microphone, the one
    // the voice turns use.
    final refuse = !enabled || _groundControlUrl == null
        ? 'no_mic'
        : _settings.get(defs.voiceMute)
        ? 'muted'
        : busy || _ringing.isNotEmpty || _sharedRinging
        ? 'busy'
        : null;
    unawaited(_enroller.start(request, refuse: refuse));
  }

  EnrollSocketPort _openEnrollSocket(
    EnrollRequest request,
    void Function(Map<String, Object?> event) onEvent,
  ) {
    final s = _settings;
    final deviceName = s.get(defs.deviceName).trim();
    return EnrollSocket.open(
      baseUrl: _groundControlUrl ?? '',
      token: s.get(defs.haToken),
      ticket: _groundControlTicket,
      request: request,
      deviceId: defs.groundControlDeviceId(
        s.get(defs.deviceHostname),
        deviceName,
        s.get(defs.fleetId),
      ),
      deviceName: deviceName,
      model: '',
      passage: enrollPassage(
        lookupUiStrings(appLocaleForLanguage(s.get(defs.uiLanguage))),
      ),
      onEvent: onEvent,
      log: (line) => log.info(name, line),
    );
  }

  bool _enrollHeld = false;

  void _onEnrollment(VoiceMatchEnrollment? state) {
    bus.publish(VoiceMatchEnrollmentChanged(state?.toJson()));
    if (state?.phase == EnrollPhase.refused) return;
    final was = enrollment.value;
    enrollment.value = state;
    // While recording it is a voice interaction: music ducks and the
    // screensaver waits, as for a voice turn.
    final hold = state?.active ?? false;
    if (hold != _enrollHeld) {
      _enrollHeld = hold;
      bus.publish(
        VoiceInteractionChanged(
          active: hold,
          reason: VoiceInteractionChanged.enrollmentReason,
          source: InteractionSource.native,
        ),
      );
    }
    if (was == null && state != null && !Headless.active) {
      unawaited(commands.execute('screenOn', const {}));
      unawaited(
        commands.execute('bringToFront', const {'voiceInteraction': true}),
      );
    }
  }

  void _onBusy(bool busy, String reason) {
    // A voice turn, an announcement or a ringing timer needs the kiosk:
    // an enrollment stops and keeps what it has.
    if (busy && _enroller.active) unawaited(_enroller.interrupt());
    // The remote admin's status rows say Busy for the whole turn: the wake
    // word's microphone stays open through it, so nothing else moves them.
    _announceStatus();
    _publishSatelliteState();
    if (busy) {
      _previewDocked = false;
      if (_busyReasons.add(reason)) {
        // Which Assistant answers and the wake word that started it, for
        // automations that branch on them (issue #1545). An announcement
        // is Home Assistant's, not an Assistant's.
        final answered = reason != 'announcement';
        bus.publish(
          VoiceInteractionChanged(
            active: true,
            reason: reason,
            source: InteractionSource.native,
            slot: answered ? _assistant : 0,
            wakeWord: answered ? _wakePhrase : '',
          ),
        );
      }
      if (reason == 'announcement') {
        unawaited(commands.execute('screenOn', const {}));
        unawaited(
          commands.execute('bringToFront', const {'voiceInteraction': true}),
        );
      }
      return;
    }
    for (final held in _busyReasons.toList()) {
      bus.publish(
        VoiceInteractionChanged(
          active: false,
          reason: held,
          source: InteractionSource.native,
        ),
      );
    }
    _busyReasons.clear();
  }

  Future<void> _readChatLog(String conversationId) async {
    if (!_settings.get(defs.voiceShowTools) &&
        !_settings.get(defs.voiceShowAnswer)) {
      return;
    }
    try {
      final initial = Completer<Map<String, Object?>>();
      final unsubscribe = await _ha.subscribe(
        {
          'type': 'conversation/chat_log/subscribe',
          'conversation_id': conversationId,
        },
        (event) {
          if (event['event_type'] == 'initial_state' && !initial.isCompleted) {
            final data = event['data'];
            if (data is Map) initial.complete(data.cast<String, Object?>());
          }
        },
      );
      final chat = await initial.future.timeout(const Duration(seconds: 5));
      await unsubscribe();
      final content = chat['content'];
      if (content is! List) return;
      final digest = digestLatestTurn(content);
      _session.showResults(
        tools: _settings.get(defs.voiceShowTools) ? digest.tools : const [],
        results: digest.results,
      );
    } catch (e) {
      // A regular user token cannot read the chat log: the overlay keeps
      // the command and the answer, which is all the ESPHome events carry.
      log.debug(name, 'chat log not read: $e');
    }
  }

  // ── Home Assistant over ESPHome ────────────────────────────────────────

  void _onVoice(String kind, Map<String, Object?> fields) {
    switch (kind) {
      case 'subscribed':
        final on = fields['subscribed'] == true;
        if (on) {
          clearedNotices
            ..add('connection')
            ..add('not-connected');
        } else {
          unawaited(_session.connectionLost());
        }
        homeAssistant.value = VoiceHaState(
          subscribed: on,
          satelliteEntity: homeAssistant.value.satelliteEntity,
          entities: homeAssistant.value.entities,
          selectsMissing: homeAssistant.value.selectsMissing,
        );
        log.info(
          name,
          on
              ? 'Home Assistant took the satellite'
              : 'Home Assistant dropped the satellite',
        );
        if (on) {
          // Home Assistant may have been updated or restarted meanwhile.
          _timerList = null;
          unawaited(refreshHomeAssistant());
          unawaited(_resyncTimers());
        }
        if (!on && _session.busy) unawaited(_session.cancel());
      case 'response':
        _note('response port=${fields['port']} error=${fields['error']}');
        unawaited(_session.onResponse(error: fields['error'] == true));
      case 'event':
        final data = <String, String>{};
        final raw = fields['data'];
        if (raw is Map) {
          raw.forEach((k, v) => data['$k'] = '$v');
        }
        final type = (fields['type'] as num?)?.toInt() ?? -1;
        _note('event $type $data');
        log.debug(name, 'pipeline event $type $data');
        unawaited(_session.onEvent(type, data));
      case 'timer':
        _onTimerEvent(fields);
      case 'announce':
        if (!enabled) return;
        final announcement = VoiceAnnouncement(
          mediaId: '${fields['mediaId'] ?? ''}',
          text: '${fields['text'] ?? ''}',
          preannounceMediaId: '${fields['preannounceMediaId'] ?? ''}',
          startConversation: fields['startConversation'] == true,
        );
        if (_openRealtime(announcement)) return;
        unawaited(
          _announceOverConversation().then((_) {
            _assistant = 1;
            _wakePhrase = '';
            return _session.announce(announcement);
          }),
        );
      case 'setConfiguration':
        final active = [
          for (final id in (fields['active'] as List?) ?? const []) '$id',
        ];
        log.info(name, 'Home Assistant set the wake words: $active');
        unawaited(
          _settings.set(
            defs.voiceWakeWords,
            jsonEncode(active),
            source: 'esphome',
          ),
        );
    }
  }

  /// start_conversation with a provider on Assistant 1, the one Home
  /// Assistant runs when no wake word started the turn: the realtime
  /// conversation takes it, and the model says the start message in its
  /// own voice instead of Home Assistant's speech. Home Assistant hears the
  /// announcement finished once the line has played. Its extra system
  /// prompt never reaches the kiosk and is not part of it. False leaves the
  /// announcement to Assist: no provider, or no message to say (an
  /// automation that plays its own media).
  bool _openRealtime(VoiceAnnouncement announcement) {
    if (!announcement.startConversation) return false;
    final opening = announcement.text.trim();
    final provider = _slotProvider(1);
    if (opening.isEmpty || provider == null) return false;
    unawaited(() async {
      if (_pluginSpeech != null) await _cancelActivePluginSpeech();
      if (_realtime.busy) await _realtime.cancel();
      if (_session.busy) await _session.cancel();
      _activeProvider = provider;
      _assistant = 1;
      _wakePhrase = '';
      unawaited(UsageCounters.bump(_settings, 'vs_turns_${provider.id}'));
      // Home Assistant started it, not someone at the screen: the screen
      // comes on as it does for an announcement.
      unawaited(commands.execute('screenOn', const {}));
      unawaited(
        commands.execute('bringToFront', const {'voiceInteraction': true}),
      );
      await _realtime.wake(
        '',
        opening: opening,
        announceChime: announcement.preannounceMediaId.isNotEmpty,
        onOpened: () => unawaited(_esphome.voiceAnnounceFinished()),
      );
    }());
    return true;
  }

  /// An announcement ends a realtime conversation or plugin speech first:
  /// they share the speaker.
  Future<void> _announceOverConversation() async {
    if (_pluginSpeech != null) await _cancelActivePluginSpeech();
    if (_realtime.busy) await _realtime.cancel();
  }

  /// The wake words Home Assistant's selects offer: the engine's bundled
  /// models and the custom microWakeWord ones Home Assistant has.
  Future<Map<String, Object?>> _configuration(
    List<Map<Object?, Object?>> external,
  ) async {
    await _ensureCustomInit();
    _external = [for (final raw in external) ?ExternalWakeWord.fromMap(raw)];
    profileRevision.value++;
    final offered = offeredWakeWords(
      _engine,
      external: _external,
      custom: _custom.models,
      pryonLocale: _pryonLocale,
    );
    _offeredSent = _offeredSignature();
    final listened = listenedWakeWords(_activeIds(), offered);
    final active = [for (final w in listened) w.id];
    _reportFallback(offered, listened);
    // Custom wake words may have arrived with this request.
    unawaited(_sync());
    return {
      'available': [
        for (final w in offered) {'id': w.id, 'wakeWord': w.phrase},
      ],
      'active': active,
      'maxActive': 2,
    };
  }

  /// Finds the kiosk's satellite and Home Assistant's selects on its device.
  Future<void> refreshHomeAssistant() async {
    final mac = (await _esphome.identityMac()).toLowerCase();
    if (mac.isEmpty) return;
    try {
      final list = await _ha.request({'type': 'config/entity_registry/list'});
      if (list is! List) return;
      var satellite = '';
      final entities = <String, String>{};
      for (final raw in list) {
        if (raw is! Map || raw['platform'] != 'esphome') continue;
        final unique = '${raw['unique_id'] ?? ''}'.toLowerCase();
        if (!unique.startsWith('$mac-')) continue;
        final key = unique.substring(mac.length + 1);
        final entityId = '${raw['entity_id']}';
        if (entityId.startsWith('assist_satellite.')) satellite = entityId;
        if (const {
          'pipeline',
          'pipeline_2',
          'vad_sensitivity',
          'wake_word',
          'wake_word_2',
        }.contains(key)) {
          entities[key] = entityId;
        }
      }
      // Home Assistant adds its Assistant and Wake word selects when the
      // ESPHome entry sets up. A kiosk that turned voice on after that has
      // the satellite but not the selects until the entry reloads. They are
      // missing from the registry, or kept there from an earlier setup but
      // not loaded (restored). Reload the entry once, as the user would
      // have to by hand. Reloading takes an administrator's token.
      var missing = false;
      if (satellite.isNotEmpty) {
        final pipeline = entities['pipeline'];
        final state = pipeline == null ? null : await _haEntityState(pipeline);
        final attributes = state?['attributes'];
        missing =
            pipeline == null ||
            (attributes is Map && attributes['restored'] == true);
      }
      if (missing && !_reloadedEntry) {
        _reloadedEntry = true;
        if (await _reloadEsphomeEntry(satellite)) missing = false;
      }
      homeAssistant.value = VoiceHaState(
        subscribed: homeAssistant.value.subscribed,
        satelliteEntity: satellite,
        entities: entities,
        selectsMissing: missing,
      );
    } catch (e) {
      log.debug(name, 'satellite lookup failed: $e');
    }
  }

  bool _reloadedEntry = false;

  Future<bool> _reloadEsphomeEntry(String satellite) async {
    try {
      final entry = await _ha.request({
        'type': 'config/entity_registry/get',
        'entity_id': satellite,
      });
      final id = entry is Map ? entry['config_entry_id'] : null;
      if (id is! String) return false;
      log.info(name, 'reloading the ESPHome entry for the assistant selects');
      await _ha.request({
        'type': 'call_service',
        'domain': 'homeassistant',
        'service': 'reload_config_entry',
        'service_data': {'entry_id': id},
      }, timeout: const Duration(seconds: 30));
      return true;
    } catch (e) {
      log.warn(name, 'ESPHome entry not reloaded: $e');
      return false;
    }
  }

  /// Runs a Home Assistant intent on this kiosk's device (the timers).
  /// Null on success, else why not.
  Future<String?> _intent(String intent, Map<String, Object?> slots) async =>
      (await _intentResponse(intent, slots)).error;

  /// Runs a Home Assistant intent on this kiosk's device and returns its
  /// response, or why it failed.
  Future<({Map<String, Object?>? body, String? error})> _intentResponse(
    String intent,
    Map<String, Object?> slots,
  ) async {
    ({Map<String, Object?>? body, String? error}) fail(String why) =>
        (body: null, error: why);
    final base = _settings
        .get(defs.haUrl)
        .trim()
        .replaceFirst(RegExp(r'/+$'), '');
    final token = _settings.get(defs.haToken);
    if (base.isEmpty || token.isEmpty) {
      return fail('Home Assistant not configured');
    }
    final device = await _deviceId();
    try {
      final response = await http
          .post(
            Uri.parse('$base/api/intent/handle'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'name': intent,
              'data': slots,
              'device_id': ?device,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        return fail('HTTP ${response.statusCode}');
      }
      final body = jsonDecode(response.body);
      if (body is! Map) return fail('unexpected answer');
      if (body['response_type'] == 'error') {
        final speech = body['speech'];
        return fail(
          speech is Map
              ? '${speech['plain']?['speech'] ?? 'failed'}'
              : 'failed',
        );
      }
      return (body: body.cast<String, Object?>(), error: null);
    } catch (e) {
      return fail('$e');
    }
  }

  String? _deviceIdCache;

  Future<String?> _deviceId() async {
    if (_deviceIdCache case final cached?) return cached;
    final satellite = homeAssistant.value.satelliteEntity;
    if (satellite.isEmpty) await refreshHomeAssistant();
    final entity = homeAssistant.value.satelliteEntity;
    if (entity.isEmpty) return null;
    try {
      final entry = await _ha.request({
        'type': 'config/entity_registry/get',
        'entity_id': entity,
      });
      if (entry is Map && entry['device_id'] is String) {
        return _deviceIdCache = entry['device_id'] as String;
      }
    } catch (_) {}
    return null;
  }

  // ── timers ─────────────────────────────────────────────────────────────

  /// Forgets this kiosk's timers and stops a ringing one. The running and
  /// paused ones are cancelled in Home Assistant first: it keeps them once
  /// the kiosk stops offering timers, and one that ended after timers came
  /// back on would ring for a timer the kiosk no longer showed.
  Future<void> _dropTimers() async {
    if (_ringing.isNotEmpty) _dismissAlert();
    for (final id in [..._timers.keys]) {
      final error = await controlTimer(id, 'cancel');
      if (error != null) log.warn(name, 'timer $id not cancelled: $error');
    }
    if (_timers.isEmpty) return;
    _timers.clear();
    _pushTimers();
    _publishTimers();
  }

  void _onTimerEvent(Map<String, Object?> fields) {
    // Until the ESPHome server restarts, Home Assistant still sends the
    // events of timers it holds for this kiosk.
    if (!_settings.get(defs.timersEnabled)) return;
    final id = '${fields['id'] ?? ''}';
    if (id.isEmpty) return;
    _timerEventCount++;
    final type = (fields['type'] as num?)?.toInt() ?? -1;
    // A timer the resync already rang can come as finished again from Home
    // Assistant, which resends the timers that ended while the kiosk was
    // away. It rings once.
    if (type == 3 && _ringing.contains(id)) {
      log.debug(name, 'timer $id already ringing');
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final timerName = '${fields['name'] ?? ''}';
    final secondsLeft = (fields['secondsLeft'] as num?)?.toInt() ?? 0;
    final active = fields['isActive'] == true;
    // What it was started with: Home Assistant's total grows with added
    // time, and the intents name an unnamed timer by its first duration.
    final created =
        _timers[id]?.createdSeconds ??
        _ringingTotals[id] ??
        (fields['totalSeconds'] as num?)?.toInt() ??
        0;
    // Usage analytics: how often timers start, never their names.
    if (type == 0) {
      unawaited(UsageCounters.bump(_settings, 'timers_started'));
    }
    switch (type) {
      case 0: // started
      case 1: // updated
        _timers[id] = _HaTimer(
          id: id,
          name: timerName,
          createdSeconds: created,
          totalSeconds: [
            (fields['totalSeconds'] as num?)?.toInt() ?? 0,
            created,
            secondsLeft,
          ].reduce((a, b) => a > b ? a : b),
          secondsLeft: secondsLeft,
          active: active,
          at: now,
        );
      case 2: // cancelled
        _timers.remove(id);
        if (_ringing.remove(id)) _pushAlert();
      case 3: // finished
        final timer = _timers.remove(id);
        _ringing.add(id);
        _ringingNames[id] = timer?.name ?? timerName;
        _ringingTotals[id] = created;
        _alertSpeech = null;
        _pushAlert();
        unawaited(_speakAlert());
    }
    final event = switch (type) {
      0 => 'started',
      1 => 'updated',
      2 => 'cancelled',
      3 => 'finished',
      _ => null,
    };
    if (event != null) {
      _timerEvent(
        event,
        id: id,
        name: timerName,
        totalSeconds: created,
        secondsLeft: secondsLeft,
        active: active,
      );
    }
    _pushTimers();
    _publishTimers();
  }

  /// Timer events taken so far, so a resync can tell that one came in while
  /// it waited for Home Assistant's answer.
  int _timerEventCount = 0;
  int _timerResyncGen = 0;
  Timer? _timerResyncRetry;

  /// How long after a resync that could not finish the next try runs, one
  /// wait per try. Home Assistant may not answer yet when it takes the
  /// satellite after a restart.
  @visibleForTesting
  static List<Duration> timerResyncRetries = const [
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(minutes: 1),
    Duration(minutes: 2),
    Duration(minutes: 5),
  ];

  /// Brings this kiosk's timers in line with Home Assistant's each time it
  /// takes the satellite. Home Assistant sends no timer events while the
  /// kiosk is not connected and does not send its timers again when it
  /// connects, so a timer that finished, was cancelled or changed in the
  /// meantime would be missed, and so would one that started while the
  /// app was not running. HassTimerStatus lists the timers on every Home
  /// Assistant version, from the intent integration or, from 2026.12, the
  /// device's timer list. A resync that could not finish runs again after
  /// each of [timerResyncRetries]: without one, a timer Home Assistant lost
  /// in a restart stayed on the kiosk and nothing could change it (issue
  /// #1927).
  Future<void> _resyncTimers() {
    _timerResyncRetry?.cancel();
    return _resyncTimersTry(++_timerResyncGen, 0);
  }

  Future<void> _resyncTimersTry(int gen, int attempt) async {
    if (!enabled || !_settings.get(defs.timersEnabled)) return;
    final missing = await _resyncTimersOnce(gen);
    if (missing == null || gen != _timerResyncGen) return;
    if (attempt >= timerResyncRetries.length) {
      log.warn(name, 'timer resync gave up: $missing');
      return;
    }
    log.debug(name, 'timer resync not finished: $missing');
    _timerResyncRetry?.cancel();
    _timerResyncRetry = Timer(timerResyncRetries[attempt], () {
      // Home Assistant dropped the satellite: the next take starts over.
      if (gen != _timerResyncGen || !homeAssistant.value.subscribed) return;
      unawaited(_resyncTimersTry(gen, attempt + 1));
    });
  }

  /// One pass of the resync. Null when it finished or a newer one took
  /// over, else what kept it from finishing.
  Future<String?> _resyncTimersOnce(int gen) async {
    final device = await _deviceId();
    if (gen != _timerResyncGen) return null;
    final events = _timerEventCount;
    final answer = await _haTimers();
    if (gen != _timerResyncGen || !_settings.get(defs.timersEnabled)) {
      return null;
    }
    // An event that came in meanwhile is newer than the answer.
    if (events != _timerEventCount) return 'a timer event came in';
    final listed = answer.timers;
    if (listed == null) return answer.error ?? 'no list';
    final now = DateTime.now().millisecondsSinceEpoch;
    final changes = timerResync(
      device: device,
      listed: listed,
      known: [
        for (final t in _timers.values)
          (
            id: t.id,
            name: t.name,
            totalSeconds: t.totalSeconds,
            secondsLeft: t.active
                ? t.secondsLeft - ((now - t.at) / 1000).floor()
                : t.secondsLeft,
            active: t.active,
          ),
      ],
      ringing: _ringing,
    );
    if (changes.isEmpty) {
      log.debug(name, 'timer resync: ${_timers.length} timers in step');
    } else {
      final summary = [
        for (final c in changes)
          '${c['id']} ${switch (c['type']) {
            2 => 'cancelled',
            3 => 'finished',
            _ => 'updated',
          }}',
      ];
      log.info(name, 'timer resync: ${summary.join(', ')}');
      changes.forEach(_onTimerEvent);
    }
    // The timers the kiosk holds are in step either way. One it lacks
    // waits for the device, which tells this kiosk's timers from others.
    return device == null ? 'this kiosk\'s device is not known' : null;
  }

  /// The timers Home Assistant holds, as HassTimerStatus lists them, or why
  /// it did not answer.
  Future<({List<Object?>? timers, String? error})> _haTimers() async {
    final answer = await _intentResponse('HassTimerStatus', const {});
    final slots = answer.body?['speech_slots'];
    final listed = slots is Map ? slots['timers'] : null;
    return (timers: listed is List ? listed : null, error: answer.error);
  }

  /// Whether Home Assistant no longer holds the timer [id], asked after it
  /// refused a change because it found no such timer. The kiosk then drops
  /// the timer as cancelled, so one Home Assistant lost can be cleared from
  /// the screen.
  Future<bool> _dropLostTimer(String id) async {
    final listed = (await _haTimers()).timers;
    if (listed == null) return false;
    if (listed.any((raw) => raw is Map && '${raw['id'] ?? ''}' == id)) {
      return false;
    }
    final timer = _timers[id];
    // Gone already: a timer event removed it meanwhile.
    if (timer == null) return true;
    log.info(name, 'timer $id is gone from Home Assistant');
    _onTimerEvent({
      'type': 2,
      'id': id,
      'name': timer.name,
      'totalSeconds': timer.totalSeconds,
      'secondsLeft': 0,
      'isActive': false,
    });
    return true;
  }

  static const _timerLost = 'Home Assistant no longer has that timer';

  /// How long after a timer ran out it still rings late, as Home
  /// Assistant's `LATE_FINISH` for a timer that ran out while the device
  /// was away or Home Assistant was stopped.
  static const lateFinish = Duration(minutes: 15);

  /// The timer events that bring the kiosk's timers ([known], their time
  /// left counted down to now) in line with what HassTimerStatus [listed].
  /// A listed timer of this [device] that the kiosk lacks or shows another
  /// way comes as updated. A kiosk timer that Home Assistant no longer has
  /// comes as finished when its countdown ran out at most [lateFinish] ago,
  /// else as cancelled: Home Assistant drops a timer once it ends either
  /// way, so the countdown is what tells them apart. Without a [device]
  /// (its lookup failed) only the timers the kiosk holds are compared, by
  /// their ids, and a listed timer it lacks is left out.
  @visibleForTesting
  static List<Map<String, Object?>> timerResync({
    required String? device,
    required List<Object?> listed,
    required List<
      ({String id, String name, int totalSeconds, int secondsLeft, bool active})
    >
    known,
    required Set<String> ringing,
  }) {
    int number(Object? v) => (v as num?)?.toInt() ?? 0;
    final byId = {for (final t in known) t.id: t};
    final theirs = <String>{};
    final changes = <Map<String, Object?>>[];
    for (final raw in listed) {
      if (raw is! Map) continue;
      final id = '${raw['id'] ?? ''}';
      if (device == null ? !byId.containsKey(id) : raw['device_id'] != device) {
        continue;
      }
      if (id.isEmpty || ringing.contains(id)) continue;
      theirs.add(id);
      final left = number(raw['total_seconds_left']);
      final active = raw['is_active'] == true;
      final mine = byId[id];
      // A second or two apart is the time the answer took.
      if (mine != null &&
          mine.active == active &&
          (mine.secondsLeft - left).abs() <= 2) {
        continue;
      }
      final started =
          number(raw['start_hours']) * 3600 +
          number(raw['start_minutes']) * 60 +
          number(raw['start_seconds']);
      changes.add({
        'type': 1,
        'id': id,
        'name': '${raw['name'] ?? ''}',
        'totalSeconds': mine?.totalSeconds ?? started,
        'secondsLeft': left,
        'isActive': active,
      });
    }
    for (final t in known) {
      if (theirs.contains(t.id)) continue;
      // Home Assistant rings a timer late only up to lateFinish after it
      // ran out, and drops an older one without a ring.
      final due =
          t.active &&
          t.secondsLeft <= 2 &&
          t.secondsLeft >= -lateFinish.inSeconds;
      changes.add({
        'type': due ? 3 : 2,
        'id': t.id,
        'name': t.name,
        'totalSeconds': t.totalSeconds,
        'secondsLeft': 0,
        'isActive': false,
      });
    }
    return changes;
  }

  /// Puts a timer change on Home Assistant's bus as
  /// `esphome.kiosk_satellite_timer`, with the fields the Voice Satellite
  /// integration's `voice_satellite_timer` event carried (issue #765).
  void _timerEvent(
    String event, {
    required String id,
    required String name,
    required int totalSeconds,
    required int secondsLeft,
    required bool active,
  }) {
    log.info(this.name, 'timer $event: ${name.isEmpty ? id : name}');
    bus.publish(
      HaEventRequested('kiosk_satellite_timer', {
        'event_type': event,
        'timer_id': id,
        'name': name,
        'total_seconds': totalSeconds,
        'seconds_left': secondsLeft,
        'is_active': active,
      }),
    );
  }

  final _ringingNames = <String, String>{};
  final _ringingTotals = <String, int>{};

  /// The spoken phrase of the ringing alert, once Home Assistant made it.
  String? _alertSpeech;
  String _alertSpeechText = '';
  int _speechGen = 0;

  /// The phrase for the ringing timers: the named one when any has a name.
  String timerPhrase(Iterable<String> names) {
    final named = [
      for (final n in names)
        if (n.trim().isNotEmpty) n.trim(),
    ];
    if (named.isEmpty) return _settings.get(defs.voiceTimerPhrase).trim();
    return _settings
        .get(defs.voiceTimerNamedPhrase)
        .replaceAll('{name}', named.join(', '))
        .trim();
  }

  /// Makes the alert's phrase with Home Assistant's text to speech and adds
  /// it to the ring.
  Future<void> _speakAlert() async {
    if (!_settings.get(defs.voiceTimerSpeak) ||
        _settings.get(defs.voiceMuteTimers) ||
        _ringing.isEmpty) {
      return;
    }
    final gen = ++_speechGen;
    final text = timerPhrase([
      for (final id in _ringing) _ringingNames[id] ?? '',
    ]);
    if (text.isEmpty) return;
    // The engine picked under Settings > Timers speaks it, with its
    // language and voice, or the first one Home Assistant has: the Alarms
    // rule.
    final engine = _settings.get(defs.timersTtsEngine).trim();
    final url = await haSpeakUrl(
      base: _settings.get(defs.haUrl),
      token: _settings.get(defs.haToken),
      engine: engine,
      // A language or voice only goes with an engine picked by name.
      language: engine.isEmpty
          ? ''
          : _settings.get(defs.timersTtsLanguage).trim(),
      voice: engine.isEmpty ? '' : _settings.get(defs.timersTtsVoice).trim(),
      message: text,
    );
    if (gen != _speechGen || _ringing.isEmpty) return;
    if (url == null) {
      log.warn(name, 'Home Assistant did not speak the timer phrase');
      return;
    }
    _alertSpeech = _absolute(url);
    _alertSpeechText = text;
    _pushAlert();
  }

  /// Runs a vs_show prompt through Home Assistant from the intent stage,
  /// on this kiosk's device so its tools know where they were asked.
  Future<void> _runShow(
    int gen,
    String prompt, {
    required bool speak,
    required int slot,
    required int seconds,
  }) async {
    var answer = '';
    var url = '';
    var conversationId = '';
    String? error;
    try {
      final device = await _deviceId();
      final pipeline = await _pipelineId(slot: slot);
      final done = Completer<void>();
      final unsubscribe = await _ha.subscribe(
        {
          'type': 'assist_pipeline/run',
          'start_stage': 'intent',
          'end_stage': speak ? 'tts' : 'intent',
          'input': {'text': prompt},
          'pipeline': ?pipeline,
          'device_id': ?device,
        },
        (event) {
          final raw = event['data'];
          final data = raw is Map ? raw : const {};
          switch (event['type']) {
            case 'intent-progress':
              final delta = data['chat_log_delta'];
              final content = delta is Map ? delta['content'] : null;
              if (content is String) {
                answer += content;
                _session.showAnswer(gen, answer);
              }
            case 'intent-end':
              final output = data['intent_output'];
              if (output is Map) {
                conversationId = '${output['conversation_id'] ?? ''}';
                final speech = _speechOf(output['response']);
                if (speech.isNotEmpty) answer = speech;
                _session.showAnswer(gen, answer, streaming: false);
              }
            case 'tts-end':
              final output = data['tts_output'];
              if (output is Map) url = '${output['url'] ?? ''}';
            case 'error':
              error = '${data['message'] ?? data['code'] ?? 'error'}';
              if (!done.isCompleted) done.complete();
            case 'run-end':
              if (!done.isCompleted) done.complete();
          }
        },
      );
      await done.future
          .timeout(const Duration(seconds: 90))
          .whenComplete(unsubscribe);
    } catch (e) {
      error ??= '$e';
    }
    if (conversationId.isNotEmpty) await _readChatLog(conversationId);
    if (error != null) {
      log.warn(name, 'vs_show failed: $error');
      if (answer.isEmpty) unawaited(_report('show', error!));
    }
    if (speak && url.isNotEmpty) await _session.showSpeak(gen, _absolute(url));
    await _session.endShow(
      gen,
      seconds: seconds,
      failed: error != null && answer.isEmpty,
    );
  }

  static String _speechOf(Object? response) {
    if (response is! Map) return '';
    final speech = response['speech'];
    if (speech is! Map) return '';
    final plain = speech['plain'];
    return plain is Map ? '${plain['speech'] ?? ''}' : '';
  }

  /// The id of the pipeline Home Assistant's Assistant 1 (or 2) select
  /// names, or null for the preferred one.
  Future<String?> _pipelineId({int slot = 1}) async {
    final entity =
        homeAssistant.value.entities[slot == 2 ? 'pipeline_2' : 'pipeline'];
    if (entity == null) return null;
    final state = await _haEntityState(entity);
    final chosen = '${state?['state'] ?? ''}';
    if (chosen.isEmpty || chosen == 'preferred') return null;
    try {
      final list = await _ha.request({'type': 'assist_pipeline/pipeline/list'});
      final pipelines = list is Map ? list['pipelines'] : null;
      for (final p in (pipelines as List? ?? const [])) {
        if (p is Map && p['name'] == chosen) return '${p['id']}';
      }
    } catch (_) {}
    return null;
  }

  /// Home Assistant's media paths are relative to its base URL.
  String _absolute(String url) {
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    final base = _settings
        .get(defs.haUrl)
        .trim()
        .replaceFirst(RegExp(r'/+$'), '');
    return '$base${url.startsWith('/') ? '' : '/'}$url';
  }

  /// The timers as `vs_list_timers` answers and the ESPHome sensors read
  /// them: running and paused ones with their time left as of now, then
  /// the ringing ones. `ends_at` is null while a timer is paused.
  List<Map<String, Object?>> timerList() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return [
      for (final t in _timers.values)
        () {
          final left = t.active
              ? (t.secondsLeft - (now - t.at) ~/ 1000).clamp(0, t.secondsLeft)
              : t.secondsLeft;
          return {
            'timer_id': t.id,
            'name': t.name,
            'total_seconds': t.createdSeconds,
            'duration_seconds': t.totalSeconds,
            'seconds_left': left,
            'is_active': t.active,
            'ends_at': t.active
                ? DateTime.fromMillisecondsSinceEpoch(
                    t.at + t.secondsLeft * 1000,
                  ).toUtc().toIso8601String()
                : null,
            'finished': false,
          };
        }(),
      for (final id in _ringing)
        {
          'timer_id': id,
          'name': _ringingNames[id] ?? '',
          'total_seconds': _ringingTotals[id] ?? 0,
          'seconds_left': 0,
          'is_active': false,
          'ends_at': null,
          'finished': true,
        },
    ];
  }

  void _publishTimers() => bus.publish(VoiceTimersChanged(timerList()));

  void _pushTimers() {
    // The full screen view always names its timers. The name setting is
    // the pills' own.
    final showNames =
        _settings.get(defs.timersDisplay) != defs.timersDisplayPills ||
        _settings.get(defs.voiceTimerNameInPill);
    unawaited(
      commands.execute('setVoiceTimers', {
        'entityId': timerEntity,
        'timers': [
          for (final t in _timers.values)
            {
              'id': t.id,
              'name': showNames ? t.name : '',
              'totalSeconds': t.secondsLeft,
              'startedAt': t.at,
              'isActive': t.active,
              'duration': t.totalSeconds,
            },
        ],
      }),
    );
  }

  void _pushAlert() {
    // The finished pill and its name are the pills' own settings: the
    // full screen view always shows a finished timer and names it.
    final pills = _settings.get(defs.timersDisplay) == defs.timersDisplayPills;
    final showNames = !pills || _settings.get(defs.voiceTimerNameOnAlert);
    unawaited(
      commands.execute('setVoiceTimerAlert', {
        'entityId': timerEntity,
        'muted': _settings.get(defs.voiceMuteTimers),
        // Without its pill the alert still rings and the stop word still
        // takes it down.
        'hidden': pills && !_settings.get(defs.voiceTimerAlertPill),
        'speech': ?(_ringing.isEmpty ? null : _alertSpeech),
        'speechText': _alertSpeechText,
        'timers': [
          for (final id in _ringing)
            {
              'id': id,
              'name': showNames ? (_ringingNames[id] ?? '') : '',
              'totalSeconds': 0,
              'startedAt': 0,
            },
        ],
      }),
    );
    _syncTimerHold();
  }

  /// Timers other kiosks share are ringing here.
  bool _sharedRinging = false;

  /// The ring went quiet under Silence after while the alert still shows.
  bool _ringQuiet = false;

  /// While a timer rings, this kiosk's own or a shared one, the stop word
  /// listens and the screen is held as for a voice turn. The ring holds the
  /// stop word under its own name: an announcement or a turn that ends
  /// while it rings lets go of the voice holder only (issue #1478). Once
  /// the ring goes quiet, the stop word still dismisses the alert but the
  /// music comes back.
  void _syncTimerHold() {
    final ringing = _ringing.isNotEmpty || _sharedRinging;
    unawaited(_wakeWord.setStopWordArmed(ringing, holder: 'timer'));
    if (ringing && !_ringQuiet) {
      _onBusy(true, 'timer');
    } else {
      if (_busyReasons.remove('timer')) {
        bus.publish(
          const VoiceInteractionChanged(
            active: false,
            reason: 'timer',
            source: InteractionSource.native,
          ),
        );
      }
    }
  }

  /// Ends every ringing timer, this kiosk's own and the shared ones.
  void _dismissRinging() {
    if (_ringing.isNotEmpty) _dismissAlert();
    if (_sharedRinging) bus.publish(const SharedTimerDismissRequested());
  }

  /// Silences every ringing timer, or only the one with [id].
  void _dismissAlert([String? id]) {
    for (final ringing in id == null ? [..._ringing] : [id]) {
      if (!_ringing.remove(ringing)) continue;
      _timerEvent(
        'dismissed',
        id: ringing,
        name: _ringingNames.remove(ringing) ?? '',
        totalSeconds: _ringingTotals.remove(ringing) ?? 0,
        secondsLeft: 0,
        active: false,
      );
    }
    if (_ringing.isEmpty) {
      _ringingNames.clear();
      _ringingTotals.clear();
    }
    _alertSpeech = null;
    _speechGen++;
    _pushAlert();
    _publishTimers();
    // The spoken phrase names the ringing timers, so the ones left get a
    // new one.
    if (_ringing.isNotEmpty) unawaited(_speakAlert());
  }

  Future<void> _onTimerAction(VoiceTimerAction action) async {
    if (action.entityId != timerEntity) return;
    if (action.action == 'dismiss') {
      _dismissAlert();
      return;
    }
    if (_timers[action.id] == null) return;
    final error = await controlTimer(
      action.id,
      action.action,
      hours: action.seconds ~/ 3600,
      minutes: action.seconds % 3600 ~/ 60,
      seconds: action.seconds % 60,
    );
    if (error != null) {
      log.warn(name, 'timer ${action.action} failed: $error');
      await commands.execute('voiceTimerActionFailed', {
        'entityId': timerEntity,
      });
    }
  }

  /// Pauses, resumes, cancels or adds or removes time from the timer with
  /// [id], or the kiosk's only timer when [id] is empty. Cancelling a
  /// ringing timer silences it. Answers null when it worked, else why not.
  /// Pausing a paused timer or resuming a running one is a no-op.
  Future<String?> controlTimer(
    String id,
    String action, {
    int hours = 0,
    int minutes = 0,
    int seconds = 0,
  }) async {
    if (id.isEmpty) {
      final all = [..._timers.keys, ..._ringing];
      if (all.isEmpty) return 'no timer is running, paused or ringing';
      if (all.length > 1) return 'several timers are running, pass a timer_id';
      id = all.single;
    }
    // A finished timer is gone from Home Assistant and only rings here.
    if (_ringing.contains(id)) {
      if (action != 'cancel') return 'that timer has finished';
      _dismissAlert(id);
      return null;
    }
    final timer = _timers[id];
    if (timer == null) return 'no timer with that id';
    final amount = <String, Object?>{
      if (hours > 0) 'hours': hours,
      if (minutes > 0) 'minutes': minutes,
      if (seconds > 0) 'seconds': seconds,
    };
    final intent = switch (action) {
      'pause' => 'HassPauseTimer',
      'resume' => 'HassUnpauseTimer',
      'cancel' => 'HassCancelTimer',
      'add' => 'HassIncreaseTimer',
      'remove' => 'HassDecreaseTimer',
      _ => null,
    };
    if (intent == null) return 'unknown timer action $action';
    if ((action == 'pause' && !timer.active) ||
        (action == 'resume' && timer.active)) {
      return null;
    }
    if ((action == 'add' || action == 'remove') && amount.isEmpty) {
      return 'the change needs a duration';
    }
    // Home Assistant 2026.12 and later keep the kiosk's timers in a timer
    // list, whose actions take the timer's id.
    final byId = await _timerListControl(
      id,
      action,
      seconds: hours * 3600 + minutes * 60 + seconds,
    );
    if (byId != null) {
      if (byId.lost && await _dropLostTimer(id)) {
        return action == 'cancel' ? null : _timerLost;
      }
      return byId.error;
    }
    // The timer intents take no id: they find a timer by its name, else by
    // the duration it was started with, split the way it was asked for,
    // and this kiosk's device narrows that down. The split is not known,
    // so a miss tries the others.
    String? error;
    for (final slots in timerSlots(timer.name, timer.createdSeconds)) {
      error = await _intent(intent, {...slots, ...amount});
      if (error != 'Timer not found') break;
    }
    if (error == null) return null;
    if (error == 'Timer not found' && await _dropLostTimer(id)) {
      return action == 'cancel' ? null : _timerLost;
    }
    final twin = _timers.values.any(
      (t) =>
          t.id != timer.id &&
          (timer.name.isNotEmpty
              ? t.name.trim().toLowerCase() == timer.name.trim().toLowerCase()
              : t.name.isEmpty && t.createdSeconds == timer.createdSeconds),
    );
    return twin
        ? 'another timer on this kiosk has the same name or duration, so '
              'Home Assistant cannot tell them apart'
        : error;
  }

  /// Runs a timer change through the `timer_list` action that takes the
  /// timer's [id]. Null when Home Assistant has no timer list for this
  /// kiosk (before 2026.12, or the entity is disabled) or the call did not
  /// reach it, so the intents take over. Else the call's outcome: a null
  /// error when it worked, and lost when Home Assistant has no timer with
  /// that id.
  Future<({String? error, bool lost})?> _timerListControl(
    String id,
    String action, {
    required int seconds,
  }) async {
    final service = switch (action) {
      'pause' => 'pause_timer',
      'resume' => 'unpause_timer',
      'cancel' => 'cancel_timer',
      'add' => 'add_time',
      'remove' => 'subtract_time',
      _ => null,
    };
    if (service == null) return null;
    final entity = await (_timerList ??= _findTimerList());
    if (entity == null) return null;
    try {
      await _ha.request({
        'type': 'call_service',
        'domain': 'timer_list',
        'service': service,
        'target': {'entity_id': entity},
        'service_data': {
          'timer_id': id,
          if (action == 'add' || action == 'remove') 'duration': seconds,
        },
      });
      return (error: null, lost: false);
    } on HaError catch (e) {
      // Home Assistant ran the action and refused it.
      log.warn(name, 'timer_list.$service on $id failed: ${e.message}');
      return (error: e.message, lost: e.translationKey == 'timer_not_found');
    } catch (e) {
      log.debug(name, 'timer_list.$service not sent, using the intent: $e');
      return null;
    }
  }

  /// The lookup of this kiosk's timer list entity, once per connection to
  /// Home Assistant. Home Assistant may add the entity after it takes the
  /// satellite, so it is looked up when a timer first changes.
  Future<String?>? _timerList;

  Future<String?> _findTimerList() async {
    final mac = (await _esphome.identityMac()).toLowerCase();
    if (mac.isEmpty) return null;
    try {
      final list = await _ha.request({'type': 'config/entity_registry/list'});
      if (list is List) {
        for (final raw in list) {
          if (raw is! Map ||
              raw['platform'] != 'esphome' ||
              '${raw['unique_id'] ?? ''}'.toLowerCase() != '$mac-timer_list' ||
              raw['disabled_by'] != null) {
            continue;
          }
          final entity = '${raw['entity_id']}';
          log.debug(name, 'timers change through $entity');
          return entity;
        }
      }
      return null;
    } catch (e) {
      // Not known: look again next time.
      _timerList = null;
      log.debug(name, 'timer list lookup failed: $e');
      return null;
    }
  }

  /// The slots a timer intent can find a timer by: its name, else each way
  /// its starting duration may have been split, the plain one first.
  @visibleForTesting
  static List<Map<String, Object?>> timerSlots(String name, int total) {
    if (name.isNotEmpty) {
      return [
        {'name': name},
      ];
    }
    Map<String, Object?> split(int h, int m, int s) => {
      if (h > 0) 'start_hours': h,
      if (m > 0) 'start_minutes': m,
      if (s > 0) 'start_seconds': s,
    };
    final candidates = [
      split(total ~/ 3600, total % 3600 ~/ 60, total % 60), // 1 h 30 min
      split(0, total ~/ 60, total % 60), // 90 minutes
      split(0, 0, total), // 90 seconds
    ];
    final seen = <String>{};
    return [
      for (final c in candidates)
        if (seen.add('$c')) c,
    ];
  }

  /// A step of a turn in the App Logs, with what was said or answered.
  void _trace(String step, {String? text}) {
    final said = text != null && text.isNotEmpty;
    log.info(name, said ? '$step: "$text"' : step);
  }

  /// A problem from the session, logged and put on screen as Voice
  /// Satellite's toasts put the same ones.
  Future<void> _report(String code, String message) async {
    log.warn(name, 'voice error $code: $message');
    final notice = switch (code) {
      'microphone' => VoiceNotice(
        id: code,
        severity: VoiceSeverity.error,
        category: 'Microphone',
        message: message,
      ),
      'not-connected' => VoiceNotice(
        id: code,
        severity: VoiceSeverity.error,
        category: 'Connection',
        message: message,
      ),
      'connection-lost' => VoiceNotice(
        id: 'connection',
        severity: VoiceSeverity.error,
        category: 'Connection',
        message:
            'Lost connection to Home Assistant. Reconnecting automatically.',
      ),
      'realtime' => VoiceNotice(
        id: code,
        severity: VoiceSeverity.error,
        category: 'Realtime',
        message: message,
      ),
      'realtime-warning' => VoiceNotice(
        id: code,
        severity: VoiceSeverity.warning,
        category: 'Realtime',
        message: message,
      ),
      'playback' => VoiceNotice(
        id: code,
        severity: VoiceSeverity.warning,
        category: 'Text-to-speech',
        message: message,
      ),
      'watchdog' => VoiceNotice(
        id: code,
        severity: VoiceSeverity.warning,
        category: await _pipelineCategory(),
        message: message,
      ),
      'refused' => VoiceNotice(
        id: 'start',
        severity: VoiceSeverity.error,
        category: await _pipelineCategory(),
        message: message,
      ),
      _ => VoiceNotice(
        id: 'pipeline',
        severity: VoiceSeverity.error,
        category: await _pipelineCategory(),
        message: message.isNotEmpty
            ? message
            : 'An unexpected pipeline error occurred.',
      ),
    };
    notices.add(notice);
  }

  /// The pipeline of the last turn, as the notices name it: by its name,
  /// or plainly when it is the preferred one.
  Future<String> _pipelineCategory() async {
    final second = _phraseForSlot(2);
    final slot =
        _lastPhrase.isNotEmpty &&
            _lastPhrase == second &&
            second != _phraseForSlot(1)
        ? 2
        : 1;
    final entity =
        homeAssistant.value.entities[slot == 2 ? 'pipeline_2' : 'pipeline'];
    var chosen = '';
    if (entity != null) {
      try {
        final state = await _haEntityState(entity);
        chosen = '${state?['state'] ?? ''}';
      } catch (_) {}
    }
    if (chosen.isEmpty || chosen == 'preferred' || chosen == 'unavailable') {
      return 'Assist pipeline';
    }
    return 'Pipeline "$chosen"';
  }

  /// The wake word engine failing to start is shown once per failure, and
  /// taken down when it runs again.
  void _checkWakeFailure() {
    final failure = enabled && _ownsWakeWord ? _wakeWord.failure : null;
    if (failure == _wakeFailure) return;
    _wakeFailure = failure;
    if (failure == null) {
      clearedNotices.add('wake-word');
      return;
    }
    log.warn(name, 'wake word engine failed: ${failure.name}');
    notices.add(
      VoiceNotice(
        id: 'wake-word',
        severity: VoiceSeverity.error,
        category: 'Wake word',
        message: switch (failure) {
          EngineFailure.micBlocked =>
            'Microphone access is blocked. Allow it for Kiosk Satellite '
                'in the Android settings.',
          EngineFailure.micDeclined =>
            'Microphone access was declined, so the wake word cannot be '
                'heard.',
          EngineFailure.micLost => 'The microphone stopped working.',
          EngineFailure.modelsUnavailable =>
            'The wake word models could not be loaded.',
          EngineFailure.crashed =>
            'The wake word detector kept crashing on this device, so it '
                'was stopped.',
        },
      ),
    );
  }

  /// The VOICE_WAKE and VOICE_CANCEL broadcasts (VoiceIntentBridge.kt),
  /// sent by ADB, a remote's button mapper or an automation app.
  static const _intents = MethodChannel('kiosk_satellite/voice_intents');

  Future<void> _onIntent(MethodCall call) async {
    final (command, params) = switch (call.method) {
      'wake' => (
        'voiceWake',
        {'slot': ((call.arguments as Map?)?['slot'] as num?) ?? 1},
      ),
      'cancel' => ('voiceCancel', const <String, Object?>{}),
      _ => (null, const <String, Object?>{}),
    };
    if (command == null) return;
    log.info(name, '${call.method} broadcast');
    final result = await commands.execute(command, params);
    if (!result.ok) log.warn(name, '${call.method} broadcast: ${result.error}');
  }

  /// Tells the remote admin's status rows to read the status again.
  void _announceStatus() =>
      bus.publish(const RemoteStatusChanged('voice-status'));

  // ── plugin speech (issue #2189) ─────────────────────────────────────────

  static const maxPluginSpeechLength = 500;

  bool _alarmRinging = false;
  bool _intercomBusy = false;
  int _pluginSpeechSeq = 0;
  _PluginSpeechRun? _pluginSpeech;

  /// Test seams for one-shot plugin speech.
  @visibleForTesting
  RealtimeBackend Function(RealtimeConfig config)? pluginSpeechBackendOverride;

  @visibleForTesting
  RealtimePlayerPort Function()? pluginSpeechPlayerOverride;

  @visibleForTesting
  Future<String?> Function({
    required String base,
    required String token,
    required String engine,
    required String message,
    String language,
    String voice,
  })?
  pluginHaSpeakUrlOverride;

  /// Starts speaking [text] for [owner] in [assistant]'s configured voice
  /// (1 or 2). Returns `{id, assistant}` once accepted, while completion,
  /// cancellation and errors follow on [PluginSpeechChanged].
  Future<CommandResult> speakPlugin({
    required String owner,
    required String text,
    int assistant = 1,
    bool chime = false,
    bool overlay = false,
  }) async {
    final clean = RealtimeSpeechRunner.sanitizeLine(text);
    if (clean.isEmpty || clean.length > maxPluginSpeechLength) {
      return const CommandResult.fail(
        'text must be 1 to $maxPluginSpeechLength characters',
      );
    }
    final slot = assistant == 2 ? 2 : 1;
    if (!enabled) {
      return const CommandResult.fail('Voice Satellite is off');
    }
    if (_alarmRinging) {
      return const CommandResult.fail('an alarm is ringing');
    }
    if (_intercomBusy) {
      return const CommandResult.fail('in a call');
    }
    if (!_sessionMade ||
        _session.busy ||
        _realtime.busy ||
        _ringing.isNotEmpty ||
        _sharedRinging ||
        _enroller.active ||
        _pluginSpeech != null) {
      return const CommandResult.fail('voice is busy');
    }
    final provider = _slotProvider(slot);
    if (provider == null &&
        (_settings.get(defs.haUrl).trim().isEmpty ||
            _settings.get(defs.haToken).trim().isEmpty)) {
      return const CommandResult.fail('Home Assistant is not configured');
    }
    final id = 'speech_${++_pluginSpeechSeq}';
    final run = _PluginSpeechRun(
      owner: owner,
      id: id,
      assistant: slot,
      text: clean,
      chime: chime,
      overlay: overlay && !Headless.active,
    );
    _pluginSpeech = run;
    unawaited(_runPluginSpeech(run, provider));
    return CommandResult.ok({'id': id, 'assistant': slot});
  }

  /// Cancels an active plugin speech owned by [owner] (matching [id] when
  /// provided). Returns true when an active utterance was stopped.
  bool cancelPluginSpeech(String owner, {String? id}) {
    final current = _pluginSpeech;
    if (current == null || current.owner != owner) return false;
    if (id != null && id.isNotEmpty && current.id != id) return false;
    if (current.canceled) return false;
    unawaited(_cancelActivePluginSpeech());
    return true;
  }

  Future<void> _cancelActivePluginSpeech() async {
    final current = _pluginSpeech;
    if (current == null) return;
    await current.cancel(_Player(commands));
    await current.completed.future;
  }

  void _onPluginSpeechSoundEnded(String id, {String? error}) {
    final current = _pluginSpeech;
    if (current == null) return;
    if (current.chimeId == id) {
      final done = current.chimeDone;
      if (done != null && !done.isCompleted) done.complete();
      return;
    }
    if (current.soundId == id) {
      final done = current.soundDone;
      if (done != null && !done.isCompleted) done.complete(error);
    }
  }

  void _onPluginSpeechSoundLevel(String id, double rawLevel) {
    final current = _pluginSpeech;
    if (current == null || !current.overlay || current.soundId != id) return;
    level.value = current.levels.playback(rawLevel);
  }

  Future<({String engine, String language, String voice})> _slotAssistTts(
    int slot,
  ) async {
    final key = slot == 2 ? 'pipeline_2' : 'pipeline';
    var chosen = '';
    if (homeAssistant.value.entities.isEmpty) {
      await refreshHomeAssistant();
    }
    final entity = homeAssistant.value.entities[key];
    if (entity != null) {
      try {
        final state = await _selectState(entity);
        chosen = '${state?['state'] ?? ''}'.trim();
      } catch (_) {}
    }
    if (chosen.isEmpty) {
      chosen = _settings
          .get(slot == 2 ? defs.voiceHaPipeline2 : defs.voiceHaPipeline)
          .trim();
    }
    try {
      final list = await _ha.request({'type': 'assist_pipeline/pipeline/list'});
      final pipelines = list is Map ? list['pipelines'] : null;
      final preferred = list is Map ? list['preferred_pipeline'] : null;
      if (pipelines is List) {
        Map? picked;
        if (chosen.isNotEmpty &&
            chosen != 'preferred' &&
            chosen != 'unavailable' &&
            chosen != 'unknown') {
          picked = pipelines
              .whereType<Map>()
              .where((p) => '${p['name'] ?? ''}' == chosen)
              .firstOrNull;
        }
        picked ??=
            pipelines
                .whereType<Map>()
                .where((p) => p['id'] == preferred)
                .firstOrNull ??
            pipelines.whereType<Map>().firstOrNull;
        if (picked != null) {
          return (
            engine: '${picked['tts_engine'] ?? ''}'.trim(),
            language: '${picked['tts_language'] ?? ''}'.trim(),
            voice: '${picked['tts_voice'] ?? ''}'.trim(),
          );
        }
      }
    } catch (_) {}
    return (engine: '', language: '', voice: '');
  }

  Future<void> _runPluginSpeech(
    _PluginSpeechRun run,
    RealtimeProvider? provider,
  ) async {
    final playerPort = _Player(commands);
    var outcome = 'error';
    String? error = 'Playback failed';
    var stopArmed = false;
    var remoteUsed = false;

    void emitSpeaking() {
      if (run.canceled || run.speakingEmitted) return;
      run.speakingEmitted = true;
      run.audioStartedAt = DateTime.now();
      bus.publish(
        PluginSpeechChanged(
          owner: run.owner,
          id: run.id,
          assistant: run.assistant,
          state: 'speaking',
        ),
      );
    }

    if (run.overlay) {
      _assistant = run.assistant;
      _wakePhrase = '';
      _onBusy(true, 'announcement');
      _onView(
        AssistView(
          phase: AssistPhase.announcement,
          answer: run.text,
          assistant: run.assistant,
          reactive: provider != null || !_options().remoteSpeech,
        ),
      );
    } else {
      bus.publish(
        const VoiceInteractionChanged(
          active: true,
          reason: VoiceInteractionChanged.pluginSpeechReason,
          source: InteractionSource.command,
        ),
      );
    }

    try {
      if (run.chime && !run.canceled) {
        final chime = await playerPort.chime('announce');
        if (chime != null && !run.canceled) {
          run.chimeId = chime.$1;
          final wait = Completer<void>();
          run.chimeDone = wait;
          final safety = Duration(
            milliseconds: (chime.$2 * 1000).round() + 3000,
          );
          await wait.future.timeout(safety, onTimeout: () {});
          run.chimeId = null;
          run.chimeDone = null;
        }
      }
      if (run.canceled) {
        outcome = 'canceled';
        error = null;
        return;
      }
      if (_options().stopWord) {
        stopArmed = true;
        unawaited(_wakeWord.setStopWordArmed(true, holder: 'plugin_speech'));
      }
      if (provider != null) {
        final config = realtimeAnnouncementConfig(realtimeConfig(provider));
        final runner = RealtimeSpeechRunner(
          backendFactory: () =>
              pluginSpeechBackendOverride?.call(config) ??
              _backendFor(
                config,
                CombinedToolbox(const []),
                (line) => log.info(name, 'plugin speech: $line'),
              ),
          player:
              pluginSpeechPlayerOverride?.call() ??
              NativeRealtimePlayer(
                log: (line) => log.info(name, 'plugin speech player: $line'),
              ),
          text: run.text,
          language: _settings.get(defs.uiLanguage),
          onSpeaking: emitSpeaking,
          onLevel: run.overlay ? (v) => level.value = v : null,
        );
        run.realtime = runner;
        if (run.canceled) {
          await runner.cancel();
        }
        final res = await runner.run();
        run.realtime = null;
        switch (res.outcome) {
          case RealtimeSpeechOutcome.done:
            outcome = 'done';
            error = null;
          case RealtimeSpeechOutcome.canceled:
            outcome = 'canceled';
            error = null;
          case RealtimeSpeechOutcome.error:
            outcome = 'error';
            error = res.error ?? 'Playback failed';
        }
      } else {
        final base = _settings.get(defs.haUrl).trim();
        final token = _settings.get(defs.haToken).trim();
        if (base.isEmpty || token.isEmpty) {
          outcome = 'error';
          error = 'Home Assistant is not configured';
          return;
        }
        final tts = await _slotAssistTts(run.assistant);
        if (run.canceled) {
          outcome = 'canceled';
          error = null;
          return;
        }
        final speakUrl = pluginHaSpeakUrlOverride ??
            ({
              required base,
              required token,
              required engine,
              required message,
              language = '',
              voice = '',
            }) => haSpeakUrl(
              base: base,
              token: token,
              engine: engine,
              message: message,
              language: language,
              voice: voice,
            );
        final url = await speakUrl(
          base: base,
          token: token,
          engine: tts.engine,
          message: run.text,
          language: tts.language,
          voice: tts.voice,
        );
        if (run.canceled) {
          outcome = 'canceled';
          error = null;
          return;
        }
        if (url == null || url.isEmpty) {
          outcome = 'error';
          error = 'Home Assistant did not speak the text';
          return;
        }
        remoteUsed = _speakerTarget.isNotEmpty;
        final wait = Completer<String?>();
        run.soundDone = wait;
        final soundId = await playerPort.play(
          url,
          text: run.text,
          announcement: true,
        );
        if (run.canceled) {
          if (soundId != null) await playerPort.stop(soundId);
          outcome = 'canceled';
          error = null;
          return;
        }
        if (soundId == null) {
          run.soundDone = null;
          outcome = 'error';
          error = 'Audio could not be played on the device';
          return;
        }
        run.soundId = soundId;
        emitSpeaking();
        final playError = await wait.future.timeout(
          const Duration(seconds: 120),
          onTimeout: () => 'timed_out',
        );
        run.soundId = null;
        run.soundDone = null;
        if (run.canceled) {
          outcome = 'canceled';
          error = null;
        } else if (playError != null) {
          if (playError == 'timed_out') await playerPort.stop(soundId);
          outcome = 'error';
          error = 'Playback failed';
        } else {
          outcome = 'done';
          error = null;
        }
      }
    } catch (_) {
      if (run.canceled) {
        outcome = 'canceled';
        error = null;
      } else {
        outcome = 'error';
        error = 'Playback failed';
      }
    } finally {
      if (remoteUsed) unawaited(playerPort.settle());
      if (stopArmed) {
        unawaited(_wakeWord.setStopWordArmed(false, holder: 'plugin_speech'));
      }
      if (identical(_pluginSpeech, run)) _pluginSpeech = null;
      if (run.overlay) {
        if (!_session.busy && !_realtime.busy) {
          _onView(AssistView.hidden);
        }
        _onBusy(false, 'announcement');
      } else {
        bus.publish(
          const VoiceInteractionChanged(
            active: false,
            reason: VoiceInteractionChanged.pluginSpeechReason,
            source: InteractionSource.command,
          ),
        );
      }
      bus.publish(
        PluginSpeechChanged(
          owner: run.owner,
          id: run.id,
          assistant: run.assistant,
          state: outcome,
          error: outcome == 'error' ? error : null,
        ),
      );
      if (!run.completed.isCompleted) run.completed.complete();
    }
  }

  @override
  Future<void> dispose() async {
    _enroller.dispose();
    _intents.setMethodCallHandler(null);
    homeAssistant.removeListener(_announceStatus);
    homeAssistant.removeListener(_watchSelects);
    _watchTimer?.cancel();
    for (final timer in [..._catalogTimers.values, ..._checkTimers.values]) {
      timer.cancel();
    }
    await _unwatchSelects?.call();
    _speaker.dispose();
    _custom.dispose();
    _selectsTimer?.cancel();
    _wakeWordsTimer?.cancel();
    _timerResyncRetry?.cancel();
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    _esphome.onVoice = null;
    _esphome.onVoiceConfiguration = null;
    if (_pluginSpeech != null) await _cancelActivePluginSpeech();
    await _session.dispose();
    await _realtime.dispose();
    await _ha.close();
    await notices.close();
    await clearedNotices.close();
  }
}

class _HaTimer {
  const _HaTimer({
    required this.id,
    required this.name,
    required this.createdSeconds,
    required this.totalSeconds,
    required this.secondsLeft,
    required this.active,
    required this.at,
  });

  final String id;
  final String name;

  /// The duration it was started with, what the intents name it by.
  final int createdSeconds;

  /// Its whole length as Home Assistant counts it now, added time
  /// included: what a progress bar measures against.
  final int totalSeconds;
  final int secondsLeft;
  final bool active;

  /// When [secondsLeft] was true, in epoch milliseconds.
  final int at;
}

class _EspLink implements VoiceLinkPort {
  _EspLink(this._esphome, {required this.onAudio, required this.onRequest});
  final BtProxyManager _esphome;
  final void Function(bool sent) onAudio;
  final void Function(bool start, String phrase, bool ok) onRequest;

  @override
  Future<bool> request({
    required bool start,
    String wakeWordPhrase = '',
  }) async {
    final ok = await _esphome.voiceRequest(
      start: start,
      wakeWordPhrase: wakeWordPhrase,
    );
    onRequest(start, wakeWordPhrase, ok);
    return ok;
  }

  @override
  Future<bool> audio(Uint8List pcm) async {
    final ok = await _esphome.voiceAudio(pcm);
    onAudio(ok);
    return ok;
  }

  @override
  Future<bool> audioEnd() => _esphome.voiceAudio(Uint8List(0), end: true);

  @override
  Future<bool> finished() => _esphome.voiceAnnounceFinished();
}

class _WakeMic implements VoiceMicPort {
  _WakeMic(this._wakeWord);
  final WakeWordManager _wakeWord;

  @override
  Future<bool> open(void Function(Uint8List pcm, bool preRoll) onChunk) =>
      _wakeWord.openNativeAudioStream(onChunk);

  @override
  Future<void> close() => _wakeWord.closeNativeAudioStream();
}

class _Player implements VoicePlayerPort {
  _Player(this._commands);
  final CommandRegistry _commands;

  @override
  Future<String?> play(
    String url, {
    String text = '',
    bool announcement = false,
  }) async {
    final result = await _commands.execute('voiceSpeak', {
      'url': url,
      'text': text,
      if (announcement) 'kind': 'announcement',
    });
    final data = result.data;
    return result.ok && data is Map ? data['id'] as String? : null;
  }

  @override
  Future<(String, double)?> chime(String kind) async {
    final result = await _commands.execute('voiceChime', {'kind': kind});
    final data = result.data;
    if (!result.ok || data is! Map) return null;
    final id = data['id'];
    final duration = data['duration'];
    if (id is! String || duration is! num) return null;
    return (id, duration.toDouble());
  }

  @override
  Future<void> stop(String id) async {
    await _commands.execute('voiceStopSpeech', {'id': id});
  }

  @override
  Future<void> settle() async {
    await _commands.execute('voiceSpeakerDone', const {});
  }
}

/// The instructions' line about where the kiosk is. The kiosk's name is
/// the device's: said plainly, or the model takes it for its own.
String realtimeLocationLine({required String name, required String area}) {
  if (name.isEmpty && area.isEmpty) return '';
  final device = name.isEmpty
      ? ''
      : 'You run on a device named "$name" in Home Assistant. That is its '
            'name, not yours.';
  if (area.isEmpty) return device;
  return [
    if (device.isNotEmpty) device,
    "The device is in the $area area. When the user doesn't name an area, "
        'use this one.',
  ].join(' ');
}

/// Voice Match sessions for the Assist turns, in live mode: the kiosk's own
/// audio keeps going to Home Assistant and a copy goes to the service.
class _VoiceMatch implements VoiceMatchPort {
  _VoiceMatch(this._voice);
  final VoiceManager _voice;

  /// The wake word that started the conversation: later turns (a follow
  /// up) have none of their own, and the same person answers.
  Uint8List? _anchor;

  /// Who Ground Control recognized in this conversation. A follow-up starts
  /// with them, so a one-word answer like "yes" needs no identifying.
  String? _speaker;

  /// The conversation's session in Ground Control: a follow-up joins it, so
  /// the Sessions page shows the conversation as one.
  String? _conversation;

  @override
  VoiceMatchTurnPort? begin(
    void Function(Map<String, Object?> event) onEvent, {
    bool follow = false,
    bool trimming = true,
    bool followup = false,
    bool seamless = false,
    bool asked = false,
    void Function(Uint8List pcm)? onAudio,
    void Function()? onLost,
  }) {
    final url = _voice._groundControlUrl;
    final s = _voice._settings;
    // The address is only known while Ground Control is connected.
    if (url == null || !s.get(defs.voiceMatchEnabled)) return null;
    final name = s.get(defs.deviceName).trim();
    final clip = followup ? null : _voice._wakeWord.wakeClip();
    if (!followup) {
      _anchor = clip;
      _speaker = null;
      _conversation = null;
      _voice.log.info(
        _voice.name,
        clip == null
            ? 'voice match: no wake word, following who talks'
            : 'voice match: following the wake word '
                  '(${clip.length ~/ 32} ms)',
      );
    }
    final rawPolicy = s.get(defs.voiceMatchPolicy);
    final gate = _voice.resolveVoiceMatchGate != null
        ? _voice.resolveVoiceMatchGate!(rawPolicy)
        : (
            policy: (rawPolicy == 'allowed' || rawPolicy == 'people')
                ? 'enrolled'
                : 'anyone',
            people: const <String>[],
          );
    final turn = VoiceMatchTurn.open(
      baseUrl: url,
      token: s.get(defs.haToken),
      ticket: _voice._groundControlTicket,
      deviceId: defs.groundControlDeviceId(
        s.get(defs.deviceHostname),
        name,
        s.get(defs.fleetId),
      ),
      deviceName: name,
      policy: gate.policy,
      people: gate.people,
      isolation: s.get(defs.voiceMatchIsolation),
      wakeWordAligner: s.get(defs.voiceMatchWakeWordAligner),
      onEvent: (e) {
        if (e['type'] == 'speaker' && e['id'] is String) {
          _speaker = e['id'] as String;
        }
        onEvent(_voice._withProfile(e));
      },
      log: (line) => _voice.log.info(_voice.name, line),
      follow: follow,
      trimming: trimming,
      anchor: _anchor,
      speaker: followup ? _speaker : null,
      continues: followup ? _conversation : null,
      // A wake word someone said, not a turn Home Assistant or a button
      // started: only that one has a clip.
      wakeWord: clip == null ? null : _voice._wakePhrase,
      wakeWordEngine: _voice._engine.name,
      wakeWordModel: _voice._modelForSlot(_voice._assistant),
      seamless: seamless && clip != null,
      assistant: _voice._realtime.busy ? 'realtime' : 'assist',
      // How the turn started. Ground Control takes a short answer like
      // "yes" only for a reply to something Home Assistant asked.
      interaction: followup
          ? 'follow_up'
          : asked
          ? 'question'
          : clip != null
          ? 'wake_word'
          : 'manual',
      language: s.get(defs.uiLanguage),
      kiosk: {
        // Which echo canceller runs over the microphone, with Automatic's
        // verdict as the one it picked.
        'echo_cancellation': !s.get(defs.micSoftwareEchoCancellation)
            ? 'off'
            : switch (s
                  .get(defs.micEchoCancellationMethod)
                  .replaceFirst('auto:', '')) {
                'gtcrn' => 'ks_aec',
                final m => m,
              },
        'noise_suppression': s.get(defs.micNoiseSuppression),
        'gain_db': s.get(defs.micGainDb),
        if (_voice._realtime.busy)
          'talk_over': s.get(defs.voiceRealtimeTalkOver),
      },
      onReady: (session) => _conversation = session,
      onAudio: onAudio,
      onLost: onLost,
    );
    return _Turn(turn);
  }
}

class _Turn implements VoiceMatchTurnPort {
  _Turn(this._turn);
  final VoiceMatchTurn _turn;

  @override
  void feed(Uint8List pcm) => _turn.feed(pcm);

  @override
  void end({String? reason}) => _turn.end(reason: reason);

  @override
  void signal(String name, [Map<String, Object?> fields = const {}]) =>
      _turn.signal(name, fields);

  @override
  bool get ready => _turn.ready;

  @override
  void interaction(String kind) => _turn.interaction(kind);
}

class _PluginSpeechRun {
  _PluginSpeechRun({
    required this.owner,
    required this.id,
    required this.assistant,
    required this.text,
    required this.chime,
    required this.overlay,
  });

  final String owner;
  final String id;
  final int assistant;
  final String text;
  final bool chime;
  final bool overlay;
  final levels = ReactiveLevel();
  final completed = Completer<void>();

  bool canceled = false;
  bool speakingEmitted = false;
  DateTime? audioStartedAt;
  RealtimeSpeechRunner? realtime;
  String? chimeId;
  Completer<void>? chimeDone;
  String? soundId;
  Completer<String?>? soundDone;

  bool get stopWordHeld {
    final started = audioStartedAt;
    return started != null &&
        DateTime.now().difference(started) < VoiceSession.stopWordHold;
  }

  Future<void> cancel(_Player player) async {
    if (canceled) return;
    canceled = true;
    final chime = chimeId;
    if (chime != null) {
      chimeId = null;
      unawaited(player.stop(chime));
    }
    final cDone = chimeDone;
    if (cDone != null && !cDone.isCompleted) cDone.complete();
    final runner = realtime;
    if (runner != null) await runner.cancel();
    final sound = soundId;
    if (sound != null) {
      soundId = null;
      unawaited(player.stop(sound));
    }
    final sDone = soundDone;
    if (sDone != null && !sDone.isCompleted) sDone.complete('canceled');
  }
}
