import 'browser_microphone_script.dart';
import 'page_ha_socket_script.dart';
import 'remote_settings_script.dart';

/// The `window.kioskSatellite` facade injected into every page at document
/// start. Pages never touch the flutter_inappwebview transport directly.
///
/// Contract: docs/js-api.md. All methods return promises; queries resolve
/// null on failure, commands resolve false — never reject.
String buildKioskSatelliteScript({
  required String version,
  required String os,
}) =>
    '''
(function () {
  if (window.kioskSatellite) return;

  function call(method, params) {
    try {
      return window.flutter_inappwebview
        .callHandler('ksApi', method, params || {})
        .catch(function () { return null; });
    } catch (e) {
      return Promise.resolve(null);
    }
  }

  function totalSeconds(opts) {
    opts = opts || {};
    return (Number(opts.hours) || 0) * 3600 +
      (Number(opts.minutes) || 0) * 60 + (Number(opts.seconds) || 0);
  }

  $browserMicrophoneScript
  $remoteSettingsScript
  $pageHaSocketScript

  window.kioskSatellite = {
    platform: 'kiosksatellite',
    version: '$version',
    os: '$os',

    getVoiceChimeDurations: function () { return call('getVoiceChimeDurations'); },
    setVoiceTimerAlert: function (snapshot) { return call('setVoiceTimerAlert', snapshot); },
    setVoiceTimers: function (snapshot) { return call('setVoiceTimers', snapshot); },
    voiceTimerActionFailed: function (entityId) {
      return call('voiceTimerActionFailed', { entityId: entityId });
    },

    // Native Voice Satellite's timers, for a dashboard that shows its own.
    // getVoiceTimers resolves {timers: [...]}, the vs_list_timers shape;
    // 'kiosksatellite:voice-timers' carries the same after every change.
    // controlVoiceTimer changes one by its timer_id ('' for the only one):
    // action 'pause', 'resume', 'cancel', 'add' or 'remove', with
    // {hours, minutes, seconds} for add and remove.
    getVoiceTimers: function () { return call('getVoiceTimers'); },
    controlVoiceTimer: function (id, action, opts) {
      opts = opts || {};
      return call('controlVoiceTimer', {
        timer_id: id == null ? '' : String(id),
        action: String(action),
        hours: Number(opts.hours) || 0,
        minutes: Number(opts.minutes) || 0,
        seconds: Number(opts.seconds) || 0
      });
    },

    // Every timer the kiosk shows, its own and the ones other kiosks share,
    // as the timers view lists them. getTimers resolves the timersStatus
    // shape; 'kiosksatellite:timers' carries the same after every change.
    // controlTimer changes one by its id: 'pause', 'resume', 'cancel',
    // 'dismiss', or 'set' with {hours, minutes, seconds} for the time left.
    // startTimer starts one on this kiosk with {hours, minutes, seconds,
    // name}.
    getTimers: function () { return call('getTimers'); },
    controlTimer: function (id, action, opts) {
      return call('controlTimer', {
        id: id == null ? '' : String(id),
        action: String(action),
        seconds: totalSeconds(opts)
      });
    },
    startTimer: function (opts) {
      opts = opts || {};
      return call('startTimer', {
        seconds: totalSeconds(opts),
        name: opts.name == null ? '' : String(opts.name)
      });
    },

    getDeviceInfo: function () { return call('getDeviceInfo'); },
    // The app's and Home Assistant's light or dark state, and the kiosk's
    // modes and overlays. 'kiosksatellite:theme' and
    // 'kiosksatellite:kiosk-state' carry the same shapes on every change.
    getTheme: function () { return call('getTheme'); },
    getKioskState: function () { return call('getKioskState'); },
    getBrightness: function () { return call('getBrightness'); },
    setBrightness: function (level) { return call('setBrightness', { level: level }); },
    screenOn: function () { return call('screenOn'); },
    screenOff: function () { return call('screenOff'); },
    isScreenOn: function () { return call('isScreenOn'); },

    stopScreensaver: function () { return call('stopScreensaver'); },
    pauseScreensaver: function (paused) { return call('pauseScreensaver', { paused: !!paused }); },

    // The page is running an interaction (a voice turn, a ringing timer
    // alert, media playback): ambient features (view rotation, the
    // screensaver) stand down until the matching false. This is the honest
    // name for what pauseScreensaver was being used for; prefer it.
    // The optional reason ('voice', 'announcement', 'ask_question',
    // 'start_conversation', 'timer', 'media') lets the app log and, later,
    // specialize per interaction kind.
    setInteractionActive: function (active, reason) {
      return call('setInteractionActive', {
        active: !!active,
        reason: reason == null ? '' : String(reason),
      });
    },

    // True when the page should stand down its own screensaver: the app's
    // screensaver is enabled and set to take precedence. Re-negotiated per
    // page load (the app reloads the page when the answer changes).
    getScreensaverSuppressed: function () { return call('getScreensaverSuppressed'); },

    // Bring the app to the foreground — for a server-initiated interaction that
    // arrives while the app is behind another one. Resolves true if it came (or
    // was already) forward, false if it could not (no overlay grant).
    bringToFront: function () { return call('bringToFront'); },

    getMotionEnabled: function () { return call('getMotionEnabled'); },
    getFaceEnabled: function () { return call('getFaceEnabled'); },
    getFaceRecognition: function () { return call('getFaceRecognition'); },
    getVisionMatch: function () { return call('getVisionMatch'); },
    getVoiceMatch: function () { return call('getVoiceMatch'); },
    getProximityEnabled: function () { return call('getProximityEnabled'); },

    setWakeWordConfig: function (config) { return call('setWakeWordConfig', config); },
    setWakeWordActive: function (active) { return call('setWakeWordActive', { active: !!active }); },

    // Hard mic-off: stops detection and closes the microphone (mute, or the
    // page switching to an engine we do not run natively). setWakeWordConfig
    // takes it back. Pass {reason: 'muted' | 'browser'} — both look identical
    // from here, and the app shows this state to a person.
    releaseWakeWord: function (opts) {
      return call('releaseWakeWord', { reason: (opts && opts.reason) || null });
    },
    getWakeWordState: function () { return call('getWakeWordState'); },

    // Stop word: armed by the page only while something interruptible is
    // playing. Fires as a 'kiosksatellite:stopword' event.
    setStopWordActive: function (active) { return call('setStopWordActive', { active: !!active }); },

    // Audio delegation: the app owns the mic, so a page can stream captured
    // audio from us instead of calling getUserMedia. Chunks arrive as
    // 'kiosksatellite:audio' events ({pcm: base64 PCM16 LE, sampleRate}),
    // beginning with a short pre-roll so speech right after a wake word is
    // not lost.
    startAudioStream: function () { return call('startAudioStream'); },
    stopAudioStream: function () { return call('stopAudioStream'); },

    // Pipeline delegation: the app subscribes voice_satellite/run_pipeline
    // on its own authenticated websocket and uploads mic audio as binary
    // frames natively, so during a voice turn no PCM crosses this bridge in
    // either direction. Subscription events arrive as
    // 'kiosksatellite:pipeline' ({runId, message}), transport death as
    // 'kiosksatellite:pipeline-closed' ({runId, reason}), and per-chunk
    // speech levels for the reactive bar as 'kiosksatellite:pipeline-level'
    // ({level}). The audio methods mirror the page's own send/buffer/mute
    // choreography one-to-one; see docs/js-api.md.
    pipelineRun: function (params) { return call('pipelineRun', params); },
    pipelineStop: function (runId) { return call('pipelineStop', { runId: runId }); },
    pipelineOpenMic: function () { return call('pipelineOpenMic'); },
    pipelineCloseMic: function () { return call('pipelineCloseMic'); },
    pipelineSetMuted: function (muted) { return call('pipelineSetMuted', { muted: !!muted }); },
    pipelineStartBuffering: function (opts) {
      return call('pipelineStartBuffering', { reset: !!(opts && opts.reset) });
    },
    pipelineStopBuffering: function (opts) {
      return call('pipelineStopBuffering', { clear: !!(opts && opts.clear) });
    },
    pipelineClearBuffer: function () { return call('pipelineClearBuffer'); },
    pipelineStartSending: function (runId) {
      return call('pipelineStartSending', { runId: runId });
    },
    pipelineStopSending: function () { return call('pipelineStopSending'); },

    // Sound delegation, the output half of the audio handoff: the app plays
    // the URL natively, on the user's selected speaker, with no autoplay
    // gate. Resolves {id} (or false); 'kiosksatellite:sound-started' ({id})
    // fires when audio begins and 'kiosksatellite:sound-ended' ({id,
    // error?}) exactly once when it finishes. opts: {volume: 0..1,
    // cache: bool, stream: bool} - cache keeps the download so replays
    // start instantly (chimes); stream plays while downloading, for
    // sources still being generated (TTS).
    playSound: function (url, opts) {
      return call('playSound', Object.assign({ url: url }, opts || {}));
    },
    prefetchSound: function (url) { return call('prefetchSound', { url: url }); },
    stopSound: function (id) { return call('stopSound', { id: id }); },
    setSoundVolume: function (id, volume) {
      return call('setSoundVolume', { id: id, volume: volume });
    },

    // The managed Home Assistant connection, for custom pages while Share
    // Home Assistant connection is on: createSocket for
    // home-assistant-js-websocket, or call and subscribe. The kiosk signs
    // in, so the page holds no token. See page_ha_socket_script.dart.
    ha: ha
  };
})();
''';
