/// Tags exchanged with a wake-word compute isolate.
///
/// One vocabulary for all three engines: they run different models but the
/// conversation is the same shape, and three copies of these constants only
/// ever drifted in the direction of a typo.
///
/// Deliberately a leaf with no imports: the compute isolates depend on this,
/// and they must not pull in the mic's platform channel — a channel is bound to
/// the platform isolate and unusable from theirs.
library;

class WakeMsg {
  // isolate -> main
  static const ready = 'ready';
  static const detection = 'detection';
  static const error = 'error';
  static const log = 'log';
  static const stopped = 'stopped';

  /// Per-inference score, sent only while the wake-word tester is open. One
  /// per model per inference: {id, wakeWord, t, score, threshold, fired,
  /// nearMiss, editDistance, latencyUs, chunkLatencyUs}. The chunk time includes
  /// PCM conversion, shared features and all active models. High volume,
  /// hence gated.
  static const telemetry = 'telemetry';

  /// A wake word that scored within reach of its threshold and fell back
  /// without firing, one per episode (see NearMissTracker): {id, wakeWord,
  /// score, threshold, ...}, with `stop: true` for the armed stop word.
  /// Enabled only while diagnostics are recording.
  static const nearMiss = 'nearMiss';

  // main -> isolate (control; audio arrives as a bare Uint8List)
  static const init = 'init';
  static const stop = 'stop';

  /// Wake word scoring stops until [resume], as it does after a detection:
  /// main paused detection without one (an intercom call), and audio only
  /// keeps coming for an armed stop word.
  static const pause = 'pause';
  static const resume = 'resume';
  static const armStop = 'armStop';

  /// Turn per-inference [telemetry] on or off: {enabled}.
  static const setTelemetry = 'setTelemetry';

  /// Turn near-miss tracking on or off: {enabled}.
  static const setNearMisses = 'setNearMisses';

  /// Move the wake words to their playback thresholds while the kiosk plays
  /// audio, or back: {active}.
  static const setPlayback = 'setPlayback';
}
