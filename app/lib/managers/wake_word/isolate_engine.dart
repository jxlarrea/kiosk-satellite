import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/logging.dart';
import '../../core/permissions.dart';
import '../audio/mic_hub.dart';
import 'engine.dart';
import 'pcm_ring.dart';
import 'vsww/native_mic.dart';
import 'wake_msg.dart';

export 'wake_msg.dart' show WakeMsg;

/// One mic chunk, tagged with the absolute sample index it starts at so it can
/// be sliced at a wake-word boundary.
@visibleForTesting
class PreRollChunk {
  PreRollChunk(this.startSample, this.bytes);
  final int startSample;
  final Uint8List bytes;

  int get endSample => startSample + bytes.length ~/ 2; // PCM16

  /// The part of this chunk at or after [sample], or null if it is all older.
  Uint8List? after(int sample) {
    if (endSample <= sample) return null;
    if (startSample >= sample) return bytes;
    return Uint8List.sublistView(bytes, (sample - startSample) * 2);
  }
}

/// Recent mic audio, kept so a stream can start slightly in the past.
///
/// Covers the gap between the wake word firing and the card asking for audio,
/// so speech right after the wake word isn't clipped. Its sample counter is the
/// clock shared with the compute isolate: a detection reports the absolute
/// sample the wake word ended on, which indexes straight back into here.
class PreRollBuffer {
  PreRollBuffer({this.maxChunks = baseChunks});

  /// 8 x 80 ms = 640 ms.
  static const baseChunks = 8;

  /// Grown while wake word arbitration holds a wake back, so the command
  /// spoken during the wait is still here when the turn asks for it.
  int maxChunks;
  final List<PreRollChunk> _chunks = [];
  int _absSamples = 0;

  /// Samples seen from the mic since the last [reset].
  int get absSamples => _absSamples;

  void add(Uint8List bytes) {
    _chunks.add(PreRollChunk(_absSamples, bytes));
    _absSamples += bytes.length ~/ 2; // PCM16
    while (_chunks.length > maxChunks) {
      _chunks.removeAt(0);
    }
  }

  /// Buffered audio at or after [from], oldest first. A null [from] yields
  /// the usual 640 ms: nothing was detected, so there is no wake word to
  /// trim, and a pre-roll grown for arbitration would reach too far back.
  List<Uint8List> flush(int? from) {
    final out = <Uint8List>[];
    final skip = from == null && _chunks.length > baseChunks
        ? _chunks.length - baseChunks
        : 0;
    for (final chunk in _chunks.skip(skip)) {
      final pcm = from == null ? chunk.bytes : chunk.after(from);
      if (pcm != null && pcm.isNotEmpty) out.add(pcm);
    }
    return out;
  }

  /// Drop the audio *and* restart the clock at zero.
  ///
  /// Both halves matter. A compute isolate always starts counting from zero, so
  /// an engine whose clock kept running across a stop/start (the card's wake
  /// word tester does exactly that) would compare a detection's wake-end sample
  /// against pre-roll recorded millions of samples later, conclude every chunk
  /// was newer, and trim nothing — replaying the wake word into STT.
  void reset() {
    _chunks.clear();
    _absSamples = 0;
  }
}

/// The models to load, as handed to the compute isolate.
class WakeModelPayload {
  const WakeModelPayload({
    required this.models,
    this.hasStopModel = false,
    this.extraInit = const {},
  });

  /// Per-model init entries. Engine-specific apart from `id`/`wakeWord`, plus
  /// `stop: true` marking the stop classifier.
  final List<Map<String, Object>> models;

  /// The stop classifier loaded and can be armed.
  final bool hasStopModel;

  /// Extra init fields this engine needs (openWakeWord's shared stages).
  final Map<String, Object> extraInit;

  bool get isEmpty => models.isEmpty;
}

/// Opens the mic. Injectable so the engines are testable without a device.
typedef MicSource = Stream<Uint8List> Function();

/// Obtains the OS microphone grant, prompting if need be.
typedef MicPermission = Future<PermissionOutcome> Function();

Future<PermissionOutcome> _requestMicPermission() =>
    requestOsPermission(Permission.microphone);

/// Spawns the compute isolate; returns null if it did not really spawn one.
typedef IsolateSpawner =
    Future<Isolate?> Function(
      void Function(SendPort) entry,
      SendPort port,
      String debugName,
    );

Future<Isolate?> _spawnIsolate(
  void Function(SendPort) entry,
  SendPort port,
  String debugName,
) => Isolate.spawn(entry, port, onError: port, debugName: debugName);

/// A wake-word engine that owns the mic and runs its detector in a compute
/// isolate. The shared half of vsWakeWord, microWakeWord and openWakeWord.
///
/// The split is the point: inference must not run on the platform isolate (it
/// janks the WebView, which is the whole reason detection moved out of the
/// browser), while the mic EventChannel and the pre-roll ring must stay on it.
/// So this controller downloads models, owns the mic, forwards raw PCM to the
/// isolate, keeps the pre-roll, and surfaces detections; the subclass supplies
/// only what is actually engine-specific:
///
///  - [tag] / [engineType] / [isolateEntry] — identity
///  - [loadModels] — fetching and describing the models
///  - [wakeEndIsAligned] — whether it can locate where the wake word *ended*
///
/// Everything else here is the contract in [WakeWordEngine], and it is
/// deliberately implemented once: pre-roll trimming, the shared sample clock
/// and the delegated audio stream are the subtlest code in the wake path, and
/// three copies of it drifted (see the sample-clock reset in
/// [PreRollBuffer.reset]) before anyone noticed.
abstract class IsolateWakeEngine extends WakeWordEngine {
  IsolateWakeEngine(
    this.log, {
    MicSource? mic,
    IsolateSpawner? spawner,
    MicPermission? micPermission,
  })
    // Through the hub, not NativeMic directly: the clap detector shares
    // the capture, and MicRecorder only serves one native listener.
    // Dual-tap streaming feeds Head 2 (wake) only to the wake-word detector
    // isolate while Head 1 (clean voice) feeds pre-roll, wakeClip and Assist STT.
    : _dualMic = mic != null
           ? (() => mic().map((b) => (pcm: b, wake: b)))
           : (() => MicHub.instance.dualStream()),
       _spawn = spawner ?? _spawnIsolate,
       _micPermission = micPermission ?? _requestMicPermission;

  @protected
  final Logger log;
  final Stream<DualMicChunk> Function() _dualMic;
  final IsolateSpawner _spawn;
  final MicPermission _micPermission;

  /// Short name for logs and the isolate's debug name.
  @protected
  String get tag;

  /// The engine this subclass runs. One each; the manager picks by this.
  @protected
  WakeWordEngineType get engineType;

  /// Top-level entry point of the compute isolate.
  @protected
  void Function(SendPort) get isolateEntry;

  /// Download the models and describe them for the isolate. Returning null (or
  /// an empty payload) aborts the start.
  @protected
  Future<WakeModelPayload?> loadModels(WakeWordConfig config);

  /// True when a detection's `wakeEndSample` is the sample the wake word
  /// actually ended on rather than the detection instant. Only vsWakeWord can
  /// say (its CTC decode aligns the match); the window classifiers cannot.
  /// Diagnostic only — see [startAudioStream] for why the distinction is a
  /// quality difference and not a correctness one.
  @protected
  bool get wakeEndIsAligned => false;

  final _preRoll = PreRollBuffer();

  bool _running = false;

  /// Detection paused (during a voice turn) — the mic stays open and the models
  /// stay loaded; we just stop feeding the detector.
  bool _detectionPaused = false;

  /// The stop classifier is loaded and can be armed.
  bool _hasStopModel = false;

  /// Stop classifier currently listening (an interruptible state is running).
  bool _stopArmed = false;

  /// The kiosk is playing audio: the wake words run at their playback
  /// thresholds.
  bool _playbackActive = false;

  /// Streaming captured audio to the page (the card uses us instead of
  /// getUserMedia during a turn).
  void Function(Uint8List pcm, bool preRoll)? _onAudioChunk;

  /// Absolute sample the audio stream should start from after a detection.
  /// Null when the stream is not opening off the back of a detection (a manual
  /// wake, start_conversation), where there is no wake word to trim away and
  /// the full pre-roll is the useful answer.
  int? _wakeEndSample;

  Isolate? _isolate;
  SendPort? _isolatePort;
  ReceivePort? _fromIsolate;
  StreamSubscription<DualMicChunk>? _audioSub;
  DetectionCallback? _onDetection;
  StopDetectionCallback? _onStopDetection;
  EngineFailureCallback? _onFailure;
  void Function(Map<String, Object?>)? _onTelemetry;
  bool _telemetryOn = false;
  bool _testerOn = false;

  @override
  set onTelemetry(void Function(Map<String, Object?>)? sink) =>
      _onTelemetry = sink;

  @override
  void setTelemetry(bool enabled, {bool tester = false}) {
    _telemetryOn = enabled;
    _testerOn = enabled && tester;
    _isolatePort?.send({
      'type': WakeMsg.setTelemetry,
      'enabled': enabled,
      'tester': _testerOn,
    });
  }

  /// Recent audio for the tester's playback and the diagnostics clips, from
  /// the tap the detector listens to. Allocated only while someone wants it: 10 seconds is 320 KB.
  PcmRing? _recent;

  /// The last few seconds, always: the wake word for [wakeClip], which a
  /// turn asks for a moment after the detection. 256 KB.
  final _wakeRing = PcmRing(8 * 16000);

  @override
  set recordAudio(bool enabled) {
    if (!enabled) {
      _recent = null;
    } else {
      _recent ??= PcmRing(WakeWordEngine.recentAudioLimit.inMilliseconds * 16);
    }
  }

  @override
  set preRollExtra(Duration extra) => _preRoll.maxChunks =
      PreRollBuffer.baseChunks + (extra.inMilliseconds / 80).ceil();

  @override
  Uint8List? recentAudio(Duration length) =>
      _recent?.last(length.inMilliseconds * 16);

  @override
  int get heardSamples => _preRoll.absSamples;

  /// The isolate's own sample count: what it was sent since it started,
  /// put back on the microphone's clock by a resume. It falls behind that
  /// clock while detection is paused.
  int _isolateSamples = 0;

  /// What the detector reported, with the word's place moved from the
  /// isolate's clock to the microphone's ([heardSamples]).
  Map<String, Object?> _detail(Map msg) {
    final behind = _preRoll.absSamples - _isolateSamples;
    return {
      for (final e in msg.entries)
        if (e.key != 'type')
          '${e.key}': switch ((e.key, e.value)) {
            ('wordStartSample' || 'wordEndSample', final int v) => v + behind,
            (_, final v) => v,
          },
    };
  }

  /// How far past the detection a wake clip runs. A detector fires before
  /// the last syllable is over ("Hey Jarv"), so the clip waits for the rest.
  static const wakeTail = Duration(milliseconds: 400);

  @override
  Uint8List? wakeClip(Duration length) {
    final end = _wakeEndSample;
    if (end == null) return null;
    // The ring ends at the newest sample: count back to the wake end, then
    // keep what came after it, up to the tail.
    final after = _preRoll.absSamples - end;
    final want = length.inMilliseconds * 16;
    if (after < 0 || after >= _wakeRing.length) return null;
    final tail = math.min(after, wakeTail.inMilliseconds * 16);
    final pcm = _wakeRing.last(math.min(after + want, _wakeRing.length));
    return Uint8List.sublistView(pcm, 0, pcm.length - (after - tail) * 2);
  }

  Map<String, Object?>? _lastDetection;

  void Function(WakeWordModelRef, Map<String, Object?>)? _onNearMiss;

  @override
  set onNearMiss(
    void Function(WakeWordModelRef model, Map<String, Object?> detail)? sink,
  ) {
    _onNearMiss = sink;
    final enabled = sink != null;
    _pendingInit?['nearMisses'] = enabled;
    _isolatePort?.send({'type': WakeMsg.setNearMisses, 'enabled': enabled});
  }

  @override
  Map<String, Object?>? get lastDetection => _lastDetection;

  Completer<bool>? _ready;
  Completer<void>? _stopped;
  Map<String, Object>? _pendingInit;

  @override
  Set<WakeWordEngineType> get supportedEngines => {engineType};

  @override
  bool get running => _running;

  @override
  bool get supportsStopWord => _hasStopModel;

  @override
  Future<void> start({
    required WakeWordConfig config,
    required DetectionCallback onDetection,
    StopDetectionCallback? onStopDetection,
    EngineFailureCallback? onFailure,
  }) async {
    if (_running) return;
    if (config.engine != engineType) return;
    _onDetection = onDetection;
    _onStopDetection = onStopDetection;
    _onFailure = onFailure;

    // Ask for the microphone before anything else, including the models: it is
    // the one thing that can make all of this pointless, and it is worth
    // neither the megabytes nor the wait if the answer is no.
    //
    // We must ask ourselves. It is tempting to assume the WebView already did —
    // it has its own permission flow for getUserMedia — but the whole point of
    // the Voice Satellite handoff is that the card stops calling getUserMedia
    // once we say we can do this natively. So on a fresh device that request
    // never fires, Android never prompts, and AudioRecord fails on a permission
    // nobody ever asked for. Every wake word, silently, forever.
    // A check that throws (no permission plugin on this platform, an OS that
    // refuses to answer) is not a grant. Treat it as a refusal and say so: the
    // alternative is opening the mic on an assumption and going quietly deaf,
    // which is the failure this whole path exists to prevent.
    var outcome = PermissionOutcome.declined;
    try {
      outcome = await _micPermission();
    } catch (e) {
      log.error(tag, 'could not check the microphone permission: $e');
    }
    if (outcome != PermissionOutcome.granted) {
      final blocked = outcome == PermissionOutcome.blocked;
      log.error(
        tag,
        blocked
            ? 'microphone blocked: Android will not ask again, so this needs '
                  'the app settings screen'
            : 'microphone declined; will ask again on the next config push',
      );
      onFailure?.call(
        blocked ? EngineFailure.micBlocked : EngineFailure.micDeclined,
        'microphone ${blocked ? 'blocked' : 'declined'}',
      );
      return;
    }

    // Models are downloaded here, on the main isolate: http and path_provider
    // are platform channels and only work on the isolate that owns them.
    final payload = await loadModels(config);
    if (payload == null || payload.isEmpty) {
      log.warn(tag, 'no models; not starting');
      onFailure?.call(EngineFailure.modelsUnavailable, 'no models loaded');
      return;
    }
    _hasStopModel = payload.hasStopModel;

    _ready = Completer<bool>();
    _fromIsolate = ReceivePort();
    _fromIsolate!.listen(_onIsolateMessage);
    _isolate = await _spawn(isolateEntry, _fromIsolate!.sendPort, tag);

    // _onIsolateMessage sends this once it has the isolate's port.
    _pendingInit = {
      'type': WakeMsg.init,
      'models': payload.models,
      'energyGate': config.energyGate.toJson(),
      'nearMisses': _onNearMiss != null,
      'playback': _playbackActive,
      ...payload.extraInit,
    };

    final ready = await _ready!.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () => false,
    );
    if (!ready) {
      log.error(tag, 'isolate failed to become ready');
      await stop();
      return;
    }

    // The mic EventChannel stays on the main isolate; per chunk we hand the raw
    // bytes to the compute isolate (unless detection is paused), keep a short
    // pre-roll, and feed the page's audio stream when it wants one.
    _audioSub = _dualMic().listen(_onMicChunk, onError: _onMicError);
    _running = true;
    log.info(
      tag,
      'listening (${config.models.length} wake word(s)'
      '${_hasStopModel ? ' + stop word' : ''}, isolate)',
    );
  }

  /// The mic stream died. Fatal, and deliberately not a warning we shrug off.
  ///
  /// A dropped mic is silent in every sense: no audio arrives, nothing throws
  /// again, and the engine goes on reporting `running` while hearing nothing.
  /// Meanwhile Voice Satellite has stopped its own browser detection because we
  /// said we had this. So tear down and say so. The manager reports
  /// unavailable and retries from scratch on a backoff (issue #1145).
  ///
  /// Seen for real: revoking the microphone permission (an app-data clear does
  /// this) leaves `AudioRecord init failed` here and a satellite that looks
  /// perfectly healthy in the logs while ignoring every wake word.
  void _onMicError(Object e) {
    if (!_running) return;
    log.error(tag, 'microphone failed: $e');
    final report = _onFailure;
    stop().whenComplete(
      () => report?.call(EngineFailure.micLost, 'microphone failed: $e'),
    );
  }

  /// Real mic chunks are dropped while [injectAudio] feeds its own.
  bool _injecting = false;

  @override
  Future<int?> injectAudio(Uint8List pcm) async {
    if (!_running) return null;
    final startMs = _preRoll.absSamples ~/ 16;
    _injecting = true;
    try {
      // 80 ms chunks, the size the mic delivers.
      const chunkBytes = 1280 * 2;
      for (var off = 0; off < pcm.length; off += chunkBytes) {
        final end = off + chunkBytes > pcm.length
            ? pcm.length
            : off + chunkBytes;
        _feed(Uint8List.sublistView(pcm, off, end));
      }
    } finally {
      _injecting = false;
    }
    log.info(tag, 'injected ${pcm.length ~/ 32} ms of audio at $startMs ms');
    return startMs;
  }

  void _onMicChunk(DualMicChunk chunk) {
    if (_injecting) return;
    _feed(chunk.pcm, chunk.wake);
  }

  void _feed(Uint8List bytes, [Uint8List? wakeBytes]) {
    // Detection listens to the phoneme-preserving wake tap while pre-roll,
    // wakeClip and Assist STT listen to the studio-clean human voice tap.
    if (!_detectionPaused || _stopArmed) {
      _isolatePort?.send(wakeBytes ?? bytes);
      _isolateSamples += bytes.length ~/ 2;
    }
    _preRoll.add(bytes);
    _wakeRing.add(bytes);
    _recent?.add(wakeBytes ?? bytes);
    // Live stream to the page.
    _onAudioChunk?.call(bytes, false);
  }

  @override
  Future<void> pauseDetection() async {
    if (_detectionPaused) return;
    _detectionPaused = true;
    // An armed stop word keeps the audio going to the isolate, which
    // would score the wake words on it too: a call or a turn that paused
    // them pays for the stop word alone.
    _isolatePort?.send({'type': WakeMsg.pause});
    log.info(tag, 'detection paused (mic stays open)');
  }

  @override
  Future<void> resumeDetection() async {
    if (!_detectionPaused) return;
    // Clear the isolate's audio window + detector state so speech from the turn
    // we just handled can't fire a stale detection, and re-sync its sample
    // clock: it stopped counting when we stopped feeding it.
    _isolatePort?.send({
      'type': WakeMsg.resume,
      'absSample': _preRoll.absSamples,
    });
    _isolateSamples = _preRoll.absSamples;
    _wakeEndSample = null;
    _detectionPaused = false;
    log.info(tag, 'detection re-armed');
  }

  @override
  Future<void> startAudioStream(
    void Function(Uint8List pcm, bool preRoll) onChunk,
  ) async {
    _onAudioChunk = onChunk;
    // Flush the pre-roll first so the caller gets the audio captured between
    // the wake word firing and this call, otherwise the start of the user's
    // command is lost. Flagged as pre-roll: it is past audio, so live renderers
    // must skip it (see AudioChunk.preRoll).
    //
    // Trimmed so the wake word itself never reaches STT, which is what makes
    // one-shot phrases work ("okay nabu turn off the lights"): to the wake end
    // when the engine can align it, otherwise to the detection instant.
    final wakeEnd = _wakeEndSample;
    var samples = 0;
    for (final pcm in _preRoll.flush(wakeEnd)) {
      samples += pcm.length ~/ 2;
      onChunk(pcm, true);
    }
    log.info(
      tag,
      'audio stream started (${(samples / 16).round()}ms pre-roll'
      '${wakeEnd == null ? '' : ', trimmed to '
                '${wakeEndIsAligned ? 'wake end' : 'detection'}'})',
    );
  }

  @override
  Future<void> stopAudioStream() async {
    if (_onAudioChunk == null) return;
    _onAudioChunk = null;
    log.info(tag, 'audio stream stopped');
  }

  void _onIsolateMessage(dynamic msg) {
    if (msg is SendPort) {
      _isolatePort = msg;
      if (_pendingInit != null) {
        _isolatePort!.send(_pendingInit);
        _pendingInit = null;
      }
      // A restart mid-test must re-arm telemetry on the fresh isolate.
      if (_telemetryOn) {
        _isolatePort!.send({
          'type': WakeMsg.setTelemetry,
          'enabled': true,
          'tester': _testerOn,
        });
      }
      return;
    }
    if (msg is List) {
      // Uncaught isolate error: [error, stackTrace]. The isolate is gone —
      // spawn's errorsAreFatal defaults to true — so this is not a passing
      // complaint, it is the detector dying. The stack goes to the log too:
      // without it a crash inside a plugin is a single unattributable line,
      // and the next person to hit it has nothing to report (issue #52).
      log.error(tag, 'isolate error: ${msg.first}');
      if (msg.length > 1 && '${msg.last}'.isNotEmpty) {
        log.error(tag, 'isolate stack: ${msg.last}');
      }
      if (_running) {
        // Mid-run: nothing will ever be detected again on this isolate, and
        // the mic subscription is now feeding a dead port. Say so, so the
        // manager can bring a fresh one up instead of leaving the app
        // reporting that it is listening.
        _running = false;
        _onFailure?.call(EngineFailure.crashed, 'detector isolate died');
      }
      _completeReady(false);
      return;
    }
    if (msg is! Map) return;
    switch (msg['type']) {
      case WakeMsg.ready:
        _completeReady(true);
      case WakeMsg.log:
        final message = '${msg['message']}';
        switch (msg['level']) {
          case 'error':
            log.error(tag, message);
          case 'warn':
            log.warn(tag, message);
          default:
            log.info(tag, message);
        }
      case WakeMsg.detection:
        _onDetectionMessage(msg);
      case WakeMsg.telemetry:
        _onTelemetry?.call(msg.cast<String, Object?>());
      case WakeMsg.nearMiss:
        _onNearMiss?.call(
          WakeWordModelRef(
            id: msg['id'] as String? ?? '',
            wakeWord: msg['wakeWord'] as String? ?? '',
            manifestUrl: '',
          ),
          _detail(msg),
        );
      case WakeMsg.error:
        log.error(tag, 'isolate: ${msg['message']}');
        _completeReady(false);
      case WakeMsg.stopped:
        if (_stopped?.isCompleted == false) _stopped?.complete();
    }
  }

  /// Readiness can be signalled more than once (an isolate that reported
  /// ready and later hits an uncaught error, or two errors in a row);
  /// completing an already-completed Future is an unhandled crash in the
  /// message handler.
  void _completeReady(bool ok) {
    if (_ready?.isCompleted == false) _ready?.complete(ok);
  }

  Future<void> _onDetectionMessage(Map msg) async {
    _lastDetection = _detail(msg);
    if (msg['stop'] == true) {
      // Report only. The card decides what "stop" means and disarms us as part
      // of ending the interruptible state; unlike a wake word, the stop
      // classifier does not suspend itself (Voice Satellite's own engine
      // behaves the same way, see WakeWordManager._onStopDetection).
      await _onStopDetection?.call();
      return;
    }
    final ref = WakeWordModelRef(
      id: msg['id'] as String? ?? '',
      wakeWord: msg['wakeWord'] as String? ?? '',
      manifestUrl: '',
    );
    // Fall back to "now": an engine that cannot align its match still must not
    // replay the wake word, and detection never precedes the wake word ending.
    _wakeEndSample = msg['wakeEndSample'] as int? ?? _preRoll.absSamples;
    // Keep the mic open — we are the audio source for the turn (the card
    // streams PCM from us instead of opening its own mic, which is what makes
    // wake -> STT instant and loses no speech). Just stop detecting.
    await pauseDetection();
    await _onDetection?.call(ref);
  }

  @override
  Future<void> setStopWordActive(bool active) async {
    if (!_hasStopModel || _stopArmed == active) return;
    _stopArmed = active;
    _isolatePort?.send({'type': WakeMsg.armStop, 'active': active});
  }

  @override
  Future<void> setPlaybackActive(bool active) async {
    if (_playbackActive == active) return;
    _playbackActive = active;
    _pendingInit?['playback'] = active;
    _isolatePort?.send({'type': WakeMsg.setPlayback, 'active': active});
  }

  @override
  Future<void> stop() async {
    if (!_running && _isolate == null) return;
    _running = false;
    await _audioSub?.cancel();
    _audioSub = null;

    // Ask the isolate to release its models, then tear it down.
    if (_isolatePort != null) {
      _stopped = Completer<void>();
      _isolatePort!.send({'type': WakeMsg.stop});
      await _stopped!.future.timeout(
        const Duration(seconds: 2),
        onTimeout: () {},
      );
    }
    _isolate?.kill(priority: Isolate.beforeNextEvent);
    _isolate = null;
    _isolatePort = null;
    _fromIsolate?.close();
    _fromIsolate = null;
    _pendingInit = null;

    // Per-run state: a restart re-negotiates from the next config, so leaving
    // these set would have us claim a stop model we no longer have loaded, and
    // the clock must restart with the next isolate's.
    _hasStopModel = false;
    _stopArmed = false;
    _playbackActive = false;
    _detectionPaused = false;
    _wakeEndSample = null;
    _lastDetection = null;
    _isolateSamples = 0;
    _preRoll.reset();
    _wakeRing.clear();
    _recent?.clear();
    // The page's audio stream too: left set, the next run would base64 every
    // mic chunk into the bridge for a listener that died with the old page.
    _onAudioChunk = null;
  }
}
