import 'package:flutter/services.dart';

import '../../core/events.dart';

/// Dart side of the native camera motion detector (`CameraMotion.kt`).
///
/// Listening starts the camera and binds the analyzer; each event is a motion
/// tick, a face sighting or a raised-hand report (the native side does the
/// frame-diffing and the inference, and rate-limits the first two to 1/s).
/// Cancelling the subscription unbinds the camera and frees it. Tuning
/// changes re-listen with fresh arguments.
class NativeMotion {
  static const _channel = EventChannel('kiosk_satellite/motion');
  static const _control = MethodChannel('kiosk_satellite/motion/control');

  /// Idle (or wake) the analysis of a running session without a rebind:
  /// the camera stays open and the motion grid keeps its baseline, but
  /// no tick, sighting or hand report is emitted and no model runs.
  /// Used for the span of a voice interaction. Throws where the plugin
  /// is missing (tests without a mock); callers treat that as best
  /// effort.
  static Future<void> setPaused(bool paused) =>
      _control.invokeMethod<void>('setPaused', {'paused': paused});

  /// Hold (or release) the hand looks of a running session without a
  /// rebind: a session set up for finger gestures keeps its frame rate
  /// and analysis size but looks for no hand. Lockdown Mode and kiosk
  /// mode's Disable Gestures hold them. Throws where the plugin is
  /// missing; callers treat that as best effort.
  static Future<void> setHandsHeld(bool held) =>
      _control.invokeMethod<void>('setHandsHeld', {'held': held});

  /// Hold (or release) camera air-swipe inference on a running session without
  /// rebinding CameraX: active while the screensaver is up, Lockdown Mode is on
  /// or the active user's role forbids gestures.
  static Future<void> setAirSwipeHeld(bool held) =>
      _control.invokeMethod<void>('setAirSwipeHeld', {'held': held});

  /// Update camera air-swipe sensitivity (`1..100`) live on a running session
  /// without rebinding CameraX.
  static Future<void> setAirSwipeSensitivity(int sensitivity) => _control
      .invokeMethod<void>('setAirSwipeSensitivity', {
        'sensitivity': sensitivity,
      });

  /// Toggle frontal-gaze gating for camera air swipes live on a running session
  /// without rebinding CameraX.
  static Future<void> setAirSwipeRequireLooking(bool requireLooking) => _control
      .invokeMethod<void>('setAirSwipeRequireLooking', {
        'requireLooking': requireLooking,
      });

  /// Open the camera preview window on a running session (discussion
  /// #371): for the next [duration] the native side also encodes the
  /// analyzed frames as small JPEGs and emits them as preview ticks
  /// (see [NativeMotionTick.previewJpeg]), paced to about ten a second
  /// and by their own encoding cost. A no-op without a session. Throws
  /// where the plugin is missing; callers treat that as best effort.
  static Future<void> showPreview(Duration duration) => _control
      .invokeMethod<void>('showPreview', {'ms': duration.inMilliseconds});

  /// Finish a release the native side still has queued after the
  /// stream was cancelled, so the camera is free when this returns. The
  /// barcode scanner calls it before it opens the camera itself. Throws
  /// where the plugin is missing; callers treat that as best effort.
  static Future<void> release() => _control.invokeMethod<void>('release');

  /// Vision Match: Ground Control's vision socket is ready and keeps up
  /// with [face] face looks, [hands] hand looks and [swipes] air-swipe
  /// burst frames a second (null when it didn't say). The analyzer paces
  /// its looks to them. Throws where the plugin is missing; callers treat
  /// that as best effort.
  static Future<void> visionReady(
    double? face,
    double? hands, {
    double? swipes,
    bool swipesSupported = false,
    bool fallbackLocalSwipes = false,
  }) => _control.invokeMethod<void>('visionReady', {
    'face': face,
    'hands': hands,
    'swipes': swipes,
    'swipesSupported': swipesSupported,
    'fallbackLocalSwipes': fallbackLocalSwipes,
  });

  /// Hold the vision gate of a running session open for [duration] with
  /// nothing moving, so its paced face looks go on: after a touch on a
  /// screensaver that waits for a face and while the face light is on.
  /// Answers the frame's average brightness out of 255, or null with no
  /// frame analyzed yet or no session. Throws where the plugin is missing;
  /// callers treat that as best effort.
  static Future<int?> visionNudge(Duration duration) async {
    final answer = await _control.invokeMapMethod<String, Object?>(
      'visionNudge',
      {'ms': duration.inMilliseconds},
    );
    return (answer?['mean'] as num?)?.toInt();
  }

  /// A frame darker than this on average, out of 255, is a dark room
  /// (DARK_FRAME_MEAN in CameraMotion.kt).
  static const darkFrameMean = 40;

  /// Vision Match: Ground Control's answer to a look ([VisionLook.id]):
  /// `faces` and `hand` as the vision socket sent them, or `failed: true`
  /// when the look got no answer. Throws where the plugin is missing;
  /// callers treat that as best effort.
  static Future<void> visionResult(Map<String, Object?> answer) =>
      _control.invokeMethod<void>('visionResult', answer);

  static Stream<NativeMotionTick> stream({
    required double fps,
    required int sensitivity,
    required String camera,
    int rotation = 0,
    required int snapshotWidth,
    required int snapshotHeight,
    int startDelayMs = 0,
    bool motion = true,
    bool faces = false,
    double faceMinWidth = 0.1,
    bool fingers = false,
    bool airSwipes = false,
    int airSwipeSensitivity = 50,
    bool airSwipeRequireLooking = true,
    bool remoteFaces = false,
    bool remoteHands = false,
    bool remoteAirSwipes = false,
    bool darkLooks = false,
    bool enroll = false,
    bool paused = false,
    bool handsHeld = false,
    bool airSwipeHeld = false,
    bool preview = false,
    bool rtsp = false,
    Map<String, Object>? intercom,
    ({int width, int height})? plugin,
  }) {
    return _channel
        .receiveBroadcastStream(<String, Object?>{
          'fps': fps,
          'sensitivity': sensitivity,
          'camera': camera,
          // Camera rotation (issue #1616): clockwise degrees added to the
          // orientation the camera reports, for every reader of a frame.
          'rotation': rotation,
          // For the snapshot capture use case pre-bound into this session, so
          // a frame taken mid-screensaver matches the configured resolution.
          'snapshotWidth': snapshotWidth,
          'snapshotHeight': snapshotHeight,
          // Extra blindness after the stream starts, for cameras that move as
          // they open (discussion #159). Applied natively so the analyzer keeps
          // tracking frames without letting the movement train its noise model.
          'startDelayMs': startDelayMs,
          // Which legs want events (issue #304): motion ticks, face
          // sightings, or both. The frame analysis runs regardless (its
          // exposure-hunt watchdog guards the CPU either way); only the
          // emissions are gated.
          'motion': motion,
          'faces': faces,
          // Smallest face worth reporting, as a fraction of the frame's
          // longer side; see [faceMinWidthFor].
          'faceMinWidth': faceMinWidth,
          // Hands (the Show fingers gesture): found, confirmed and counted
          // natively, reported as a hand count and a finger count.
          'fingers': fingers,
          'airSwipes': airSwipes,
          'airSwipeSensitivity': airSwipeSensitivity,
          'airSwipeRequireLooking': airSwipeRequireLooking,
          // Vision Match: the face looks, the hand looks or air-swipe bursts
          // go to Ground Control. The native side hands each due frame over as
          // a vision tick instead of running its own models for them.
          'remoteFaces': remoteFaces,
          'remoteHands': remoteHands,
          'remoteAirSwipes': remoteAirSwipes,
          // Look for faces in the dark: a face look a second to Ground
          // Control while the frame is dark, with nothing moving.
          if (darkLooks) 'darkLooks': true,
          // Face Recognition's guided capture: a frame every quarter second.
          if (enroll) 'enroll': true,
          // Whether a voice interaction is running as the session starts
          // (see [setPaused]): the flag rides the bind too, so a session
          // rebound mid-turn, on a native side recreated with the
          // Activity, starts idle like the one it replaces.
          'paused': paused,
          // Whether the hand looks are held as the session starts (see
          // [setHandsHeld]).
          'handsHeld': handsHeld,
          'airSwipeHeld': airSwipeHeld,
          // The camera preview (discussion #371) may be asked for on this
          // session (see [showPreview]): the analysis stream is sized up
          // for it, since its frames are what the preview is made of.
          'preview': preview,
          'rtsp': rtsp,
          // An intercom call's video: the size, rate and bitrate it wants.
          'intercom': intercom,
          // A plugin holds the camera: the analysis stream is sized for
          // it and its frames go to the plugin natively.
          if (plugin != null)
            'plugin': {'width': plugin.width, 'height': plugin.height},
        })
        .map(NativeMotionTick.fromNative);
  }
}

/// One event off the native stream: a motion tick, a face sighting
/// carrying the face's width as a fraction of the frame's longer side, or
/// a hand report carrying the hand count (0 when the hand has gone) and
/// the fingers shown.
class NativeMotionTick {
  const NativeMotionTick._(
    this.faceWidth,
    this.palms,
    this.fingers, {
    this.fingersUp,
    this.airSwipe,
    this.preview,
    this.vision,
    this.facePosition,
    this.faceGone = false,
    this.isReady = false,
  });

  /// Extended fingers on the largest hand, when the landmark stage judged
  /// it (null otherwise).
  final int? fingers;

  /// Which digits of that hand are up, thumb first then index to pinky,
  /// when judged (null otherwise). The thumb is up only when it counts,
  /// on an open hand.
  final List<bool>? fingersUp;

  /// Directional air swipe (`'left'`, `'right'`, `'down'` or `'up'`) when one
  /// committed on this tick.
  final String? airSwipe;

  final double? faceWidth;
  final int? palms;

  /// A camera preview frame (see [NativeMotion.showPreview]).
  final FacePreviewFrame? preview;

  /// A frame for Ground Control to look at (Vision Match).
  final VisionLook? vision;

  /// Where the largest face in view is, or [faceGone] when the face that
  /// was reported has left.
  final FacePosition? facePosition;
  final bool faceGone;
  final bool isReady;

  bool get isFace => faceWidth != null;
  bool get isPalms => palms != null;
  bool get isAirSwipe => airSwipe != null;
  bool get isPreview => preview != null;
  bool get isVision => vision != null;
  bool get isFacePosition => facePosition != null || faceGone;

  /// Anything that is not a face sighting, a hand report or a preview
  /// frame is a motion tick, which keeps the wire compatible with the
  /// original null events.
  static NativeMotionTick fromNative(Object? raw) {
    if (raw is Map) {
      if (raw['ready'] == true) {
        return const NativeMotionTick._(null, null, null, isReady: true);
      }
      final airSwipe = raw['airSwipe'];
      if (airSwipe is String && airSwipe.isNotEmpty) {
        return NativeMotionTick._(null, null, null, airSwipe: airSwipe);
      }
      final face = raw['face'];
      if (face is num) {
        return NativeMotionTick._(face.toDouble(), null, null);
      }
      if (raw.containsKey('facePosition')) {
        final p = raw['facePosition'];
        double at(String key) {
          final v = p is Map ? p[key] : null;
          return v is num ? v.toDouble() : 0;
        }

        return p is Map
            ? NativeMotionTick._(
                null,
                null,
                null,
                facePosition: FacePosition(
                  x: at('x'),
                  y: at('y'),
                  width: at('width'),
                  height: at('height'),
                  frontal: p['frontal'] == true,
                  score: at('score'),
                ),
              )
            : const NativeMotionTick._(null, null, null, faceGone: true);
      }
      final palms = raw['palms'];
      if (palms is num) {
        final fingers = raw['fingers'];
        final up = raw['up'];
        return NativeMotionTick._(
          null,
          palms.toInt(),
          fingers is num && fingers >= 0 ? fingers.toInt() : null,
          fingersUp: up is List && up.length == 5 && up.every((b) => b is bool)
              ? up.cast<bool>()
              : null,
        );
      }
      final vision = raw['vision'];
      final id = raw['id'];
      if (vision is Uint8List && id is num) {
        final rotation = raw['rotation'];
        final want = raw['want'];
        final encodeMs = raw['encode_ms'];
        final enroll = raw['enroll'] == true;
        final sens = raw['sensitivity'];
        return NativeMotionTick._(
          null,
          null,
          null,
          vision: VisionLook(
            id: id.toInt(),
            jpeg: vision,
            rotation: rotation is num ? rotation.toInt() : 0,
            want: want is List ? want.whereType<String>().toList() : const [],
            encodeMs: encodeMs is num ? encodeMs.toDouble() : null,
            enroll: enroll,
            mirror: raw['mirror'] == true,
            burstStart: raw['burst_start'] == true,
            prewake: raw['prewake'] == true,
            sensitivity: sens is num ? sens.toInt() : null,
            requireLooking: raw.containsKey('require_looking')
                ? raw['require_looking'] != false
                : null,
          ),
        );
      }
      final preview = raw['preview'];
      if (preview is Uint8List) {
        final rotation = raw['rotation'];
        return NativeMotionTick._(
          null,
          null,
          null,
          preview: FacePreviewFrame(
            jpeg: preview,
            rotation: rotation is num ? rotation.toInt() : 0,
            mirror: raw['mirror'] == true,
          ),
        );
      }
    }
    return const NativeMotionTick._(null, null, null);
  }
}

/// A frame the analyzer wants Ground Control to look at (Vision Match): a
/// JPEG of the analysis frame as the sensor delivered it, the clockwise
/// rotation that turns it upright, what to look for (`face`, `hands`) and
/// how long the frame took to encode. Every look must be answered with
/// [NativeMotion.visionResult].
class VisionLook {
  const VisionLook({
    required this.id,
    required this.jpeg,
    required this.rotation,
    required this.want,
    this.encodeMs,
    this.enroll = false,
    this.mirror = false,
    this.burstStart = false,
    this.prewake = false,
    this.sensitivity,
    this.requireLooking,
  });

  final int id;
  final Uint8List jpeg;
  final int rotation;
  final List<String> want;
  final double? encodeMs;

  /// A frame of Face Recognition's guided capture, not a look.
  final bool enroll;

  /// The camera faces the person: the frame is shown mirrored.
  final bool mirror;

  /// First frame of a new air-swipe motion burst.
  final bool burstStart;

  /// Pre-motion resting frame priming causal TSM shift buffers.
  final bool prewake;

  /// Air-swipe sensitivity (`1..100`) when `want` includes `'swipes'`.
  final int? sensitivity;

  /// Frontal-gaze gating flag when `want` includes `'swipes'`.
  final bool? requireLooking;
}

/// One frame of the camera preview (discussion #371), as the native side
/// hands it over: a JPEG of the analysis frame in sensor orientation,
/// the rotation that turns it upright on this display (the frame's
/// rotationDegrees, a multiple of 90) and whether it should be mirrored,
/// which it is for a front camera so the view reads like a mirror to the
/// person in it.
class FacePreviewFrame {
  const FacePreviewFrame({
    required this.jpeg,
    required this.rotation,
    required this.mirror,
  });

  final Uint8List jpeg;
  final int rotation;
  final bool mirror;
}

/// The Face sensitivity slider (1..100) as the minimum face width the
/// native detector reports, relative to the frame's longer side.
///
/// The slider is read as a distance: 1 means only a face right at the
/// screen (about 0.3 m), 100 means as far as the detector can see (about
/// 2.5 m), linear in between. A face about 15 cm wide seen through a
/// typical 80-degree front camera spans 0.15 / (2 d tan 40) of the frame,
/// roughly 0.09 / d, which is what the mapping returns. Beyond roughly two
/// meters the detector's own reach (faces of a dozen pixels in its 192
/// pixel input) is the limit, not the slider.
double faceMinWidthFor(int sensitivity) {
  final s = sensitivity.clamp(1, 100);
  final meters = 0.3 + (s - 1) / 99 * 2.2;
  return 0.09 / meters;
}
