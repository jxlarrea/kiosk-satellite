import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:permission_handler/permission_handler.dart';

import '../../core/headless.dart';
import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../../core/permissions.dart';
import '../device_camera/native_camera.dart' show snapshotResolution;
import '../ground_control/face_enroll.dart';
import '../ground_control/face_light.dart';
import '../ground_control/vision_match_client.dart';
import '../device_camera/camera_resolutions.dart';
import '../gestures/gesture_mappings.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import 'native_motion.dart';
import 'native_rtsp.dart';
import 'rtsp_audio.dart';
import 'camera_diagnostics.dart';
import 'vision_presence.dart';
import 'vision_support.dart';

/// Camera-based motion detection.
///
/// The optimisation that keeps this off the CPU is deciding *when* to look, not
/// just how: the camera runs only while the screensaver is showing. That is the
/// only moment motion matters on a kiosk — someone approaching a dimmed screen —
/// so during normal use the camera is not bound at all. The native side
/// ([native_motion.dart] → `CameraMotion.kt`) does the frame-diffing on the YUV
/// luminance plane at a configurable low frame rate and emits a rate-limited
/// tick; here we translate that to [MotionDetected], which the screensaver
/// consumes to wake (when "dismiss on motion" is on) and the JS API / remote
/// admin observe.
///
/// "Postpone on motion" (discussion #126) is the deliberate exception to that
/// optimisation: opted in, the camera ALSO runs while the screensaver is away,
/// so nearby movement can keep resetting the idle timer and the screensaver
/// never starts over someone actually using the room. The cost warning lives
/// on the setting; the one gate kept here regardless is the screen being on —
/// a panel someone turned off has no screensaver to postpone, and a camera
/// burning CPU behind a dark screen would be the worst version of the trade.
///
/// The "Motion sensor" leg (Camera section) is the third and least gated:
/// motion as its own Home Assistant binary sensor, independent of the screensaver
/// features. It ignores even the screen-on gate above, and a truly
/// powered-off panel is its headline use: an already-open session now
/// survives screen-off because the Kiosk Satellite Service carries the
/// camera foreground type while the camera is enabled, the exemption newer
/// Android gates on — without it the OS revokes within seconds of the panel
/// going dark (measured on Android 16). Not every vendor honors the exemption:
/// One UI 11 (issue #271) suspends the session seconds after screen-off
/// regardless, and silently, so the native side runs a frame watchdog that
/// reports the suspension as a stream error. On such hardware motion
/// through a truly dark panel simply cannot work, and the Black screensaver
/// is the answer. What no version allows is *opening* the camera under a
/// dark panel, so binds are the fragile edge, not open sessions: a
/// revocation is reported as a stream error and [_onCameraLost] rebinds on
/// the next screen-on, and a bind that happened while the panel was off is
/// treated as suspect and restarted on wake (see [_boundBlind]). The cost
/// warning lives on its setting too.
///
/// The "Raise a hand" gesture is the fourth leg, and the one that is not
/// about the screensaver at all: while any gesture mapping wants a raised
/// hand, the camera runs whenever the screen is on, screensaver or not,
/// and the native palm detector reports hands held up; the gestures
/// manager turns those into the mapped action. It follows the gates the
/// other gestures follow (Lockdown Mode, kiosk mode's Disable Gestures),
/// so a locked screen does not even bind the camera for it.
///
/// All of it pauses for a voice interaction: from the wake word until
/// Voice Satellite resumes wake detection, the camera stays bound but
/// the native side emits nothing and runs no model, and anything still
/// in flight is dropped here. Someone talking at the satellite is not
/// the motion a screensaver wakes for, a face it should dismiss for, or
/// a hand showing fingers, and the turn wants the cores the detectors
/// would take. The pause is bounded (see [_pauseCeiling]) so a page that
/// never resumes wake detection cannot leave the camera blind.
class MotionManager extends Manager {
  MotionManager(
    super.bus,
    super.commands,
    super.log,
    this._settings, {
    this._selfLightQuiet = const Duration(milliseconds: 2500),
    this._retryFloor = const Duration(seconds: 5),
    this._pauseCeiling = const Duration(minutes: 3),
    this._maxStartFailures = 4,
  });

  final SettingsManager _settings;
  late final CameraDiagnostics _diagnostics = CameraDiagnostics(log);
  final _rtspAudio = RtspAudio();
  bool _rtspDemand = false;
  bool _streamRtsp = false;

  /// What an intercom call asked of the camera, null with no call sending.
  Map<String, Object>? _intercomVideo;
  Map<String, Object>? _streamIntercom;
  bool _disposed = false;
  Future<void> _rtspConfiguration = Future.value();
  Map<String, Object>? _lastRtspConfig;
  String? _rtspTlsError;
  StreamSubscription<TlsIdentityChanged>? _tlsSubscription;

  /// A call sending video takes the stream's place: RTSP stops for as long
  /// as it lasts, so viewers cannot set the call's quality or watch and
  /// listen during it. The setting itself never changes, so a crash in the
  /// middle of a call cannot leave streaming off.
  bool get _rtspEnabled =>
      _settings.get(defs.cameraEnabled) &&
      _settings.get(defs.cameraRtspEnabled) &&
      _intercomVideo == null;

  void _configureRtsp({bool force = false}) {
    final (width, height) = cameraStreamResolution(
      _settings.get(defs.cameraRtspResolution),
    );
    final config = <String, Object>{
      'enabled': _rtspEnabled,
      'camera': _settings.get(defs.cameraDevice),
      'analysis': _settings.get(defs.cameraRtspAnalysis),
      'protocol': _settings.get(defs.cameraStreamingProtocol),
      'tls': _settings.get(defs.cameraRtspTls),
      'name': _settings.get(defs.deviceName),
      'audio': _settings.get(defs.cameraRtspAudio),
      'dateTime': _settings.get(defs.cameraRtspDateTime),
      'dateTimeBackground': _settings.get(defs.cameraRtspDateTimeBackground),
      'dateTime24h': _settings.get(defs.cameraRtspDateTime24h),
      'port': _settings
          .get(
            _settings.get(defs.cameraStreamingProtocol) == 'onvif'
                ? defs.cameraOnvifPort
                : defs.cameraRtspPort,
          )
          .toInt(),
      'width': width,
      'height': height,
      'fps': _settings.get(defs.cameraRtspFps).toInt().clamp(5, 30),
      'bitrate':
          _settings.get(defs.cameraRtspBitrate).toInt().clamp(100, 8000) * 1000,
      'auth': _settings.get(defs.cameraRtspAuth),
      'username': _settings.get(defs.cameraRtspUsername),
      'password': _settings.get(defs.cameraRtspPassword),
    };
    if (!force && mapEquals(config, _lastRtspConfig)) return;
    final overlayOnly =
        !force &&
        _lastRtspConfig != null &&
        mapEquals(
          Map.of(config)
            ..remove('dateTime')
            ..remove('dateTimeBackground')
            ..remove('dateTime24h'),
          Map.of(_lastRtspConfig!)
            ..remove('dateTime')
            ..remove('dateTimeBackground')
            ..remove('dateTime24h'),
        );
    _lastRtspConfig = config;
    if (!overlayOnly) {
      _rtspDemand = false;
      _rtspAudio.demand(false);
      _sync();
    }
    _rtspConfiguration = _rtspConfiguration.then((_) async {
      if (_disposed) return;
      try {
        if (config['enabled'] == true) {
          await _ensurePermission();
          if (config['audio'] == true) {
            await ensureOsPermission(Permission.microphone);
          }
        }
        Map<String, Object> native = config;
        _rtspTlsError = null;
        if (config['enabled'] == true && config['tls'] == true) {
          try {
            final material = await _settings.tls.load();
            material.securityContext();
            native = {
              ...config,
              'certificate': material.certificate,
              'privateKey': material.privateKey,
            };
          } catch (e) {
            _rtspTlsError = 'Encrypted stream unavailable: $e';
            native = {...config, 'enabled': false};
            _lastRtspConfig = null;
          }
        }
        final status = await NativeRtsp.configure(native);
        if (status['error'] != null) log.warn(name, 'RTSP: ${status['error']}');
      } catch (e) {
        _lastRtspConfig = null;
        log.debug(name, 'RTSP control unavailable: $e');
      }
    });
  }

  /// How long motion ticks are suppressed after the app relights the room
  /// itself (screensaver transitions, screen power, brightness). The
  /// native analyzer rejects lighting-shaped change, but the transition
  /// plus the AE resettle that follows it takes a few analyzed frames to
  /// look like lighting again; this window covers them. Injectable for
  /// tests only.
  final Duration _selfLightQuiet;

  /// Motion ticks before this instant are the app's own light change
  /// bouncing off the room, not a body.
  DateTime _quietUntil = DateTime.fromMillisecondsSinceEpoch(0);

  void _selfLit() {
    _quietUntil = DateTime.now().add(_selfLightQuiet);
  }

  @override
  String get name => 'motion';

  /// Motion detection needs the screensaver's "dismiss on motion" switch AND
  /// the Camera section's master switch: the camera choice lives there, and a
  /// disabled camera means no camera feature runs, this one included. The
  /// dismiss switch keeps its value while the camera is off, so re-enabling
  /// the camera brings motion detection back without re-setup. An active
  /// schedule entry's motion override (issue #89) stands in for the dismiss
  /// switch while it holds — a Black entry overnight can keep the camera off
  /// entirely. A Home Assistant entity picked in the camera's place (issue
  /// #973) leaves the camera out of it.
  bool get enabled =>
      _dismissOnMotion &&
      _settings.get(defs.cameraEnabled) &&
      !_settings.get(defs.motionUseEntity);

  /// Dismiss on motion as the screensaver reads it, whatever the source.
  bool get _dismissOnMotion =>
      _schedulePolicy ?? _settings.get(defs.screensaverDismissOnMotion);

  /// Whether the postpone leg wants the camera: between screensavers, with
  /// the screen actually lit, on a device whose screensaver can start at
  /// all. Rides on Dismiss on motion — the postpone switch is an extension
  /// of it (hidden and inert without it), never a second way to turn
  /// motion detection on. The raw switch, not [_schedulePolicy]: schedule
  /// overrides are session-scoped and this leg runs between sessions.
  bool get _postponeEnabled =>
      _settings.get(defs.screensaverPostponeOnMotion) &&
      _settings.get(defs.screensaverDismissOnMotion) &&
      _settings.get(defs.screensaverEnabled) &&
      _settings.get(defs.cameraEnabled) &&
      !_settings.get(defs.motionUseEntity);

  /// Whether the standalone motion sensor wants the camera: whenever it is
  /// on. No screensaver or screen-state gates (see the class comment).
  bool get _sensorEnabled =>
      _settings.get(defs.motionSensor) && _settings.get(defs.cameraEnabled);

  /// The face leg (issue #304): "Dismiss on face" rides the same session
  /// under the same gates as Dismiss on motion (screensaver showing, camera
  /// on, the schedule's per-entry override standing in for the switch),
  /// plus one of its own: Dismiss on motion takes precedence, from the
  /// camera or from a Home Assistant entity. With motion effectively on,
  /// the face leg is idle, which the settings pages say under the switch.
  bool get faceEnabled =>
      _support.faces &&
      // Only chosen people dismiss it: motion does nothing then, so the
      // faces are looked for beside it.
      (!_dismissOnMotion ||
          (_settings.visible(defs.screensaverFaceLock) &&
              _settings.get(defs.screensaverFaceLock))) &&
      (_faceSchedulePolicy ?? _settings.get(defs.screensaverDismissOnFace)) &&
      _settings.get(defs.cameraEnabled);

  /// The postpone counterpart, with Postpone on motion's rules: rides on
  /// Dismiss on face (never a second way in), runs between screensavers
  /// with the screen lit, raw switches rather than the session-scoped
  /// schedule overrides, and the same precedence: Dismiss on motion on
  /// means the face legs are idle, this one included.
  bool get _postponeFaceEnabled =>
      _support.faces &&
      _settings.get(defs.screensaverPostponeOnFace) &&
      _settings.get(defs.screensaverDismissOnFace) &&
      !_settings.get(defs.screensaverDismissOnMotion) &&
      _settings.get(defs.screensaverEnabled) &&
      _settings.get(defs.cameraEnabled);

  /// The hand leg: a gesture mapping wants a raised hand and the camera
  /// is on. Screen-on is applied where the leg is consulted, like the
  /// postpone legs: nobody raises a hand at a dark panel. Lockdown Mode
  /// and kiosk mode's Disable Gestures only hold it ([_handsHeld]).
  bool get palmEnabled =>
      _support.hands &&
      hasFingersTrigger(
        decodeGestureMappings(_settings.get(defs.gestureMappings)),
      ) &&
      _settings.get(defs.cameraEnabled);

  /// Camera air swipes for Compass navigation: uses ONNX Runtime (available on
  /// every ABI), gated on Enable camera and the Compass air-swipe toggle.
  bool get airSwipeEnabled =>
      _settings.get(defs.navCompassAirSwipe) &&
      _settings.get(defs.cameraEnabled);

  /// Optional multi-user override deciding whether hand looks are suppressed.
  bool Function()? handsHeldOverride;

  /// True when Now Playing was opened explicitly as a Compass view rather than
  /// starting on the idle screensaver clock, so camera air swipes stay active
  /// on that view while shutting down completely during real screensavers.
  bool Function()? airSwipeScreensaverExempt;

  bool get _screensaverBlocksAirSwipe =>
      _screensaverActive && !(airSwipeScreensaverExempt?.call() ?? false);

  /// Re-evaluates whether camera air swipes want the camera after Compass view
  /// transitions (such as entering or leaving a hand-opened Now Playing view).
  void refreshAirSwipeState() {
    if (_disposed) return;
    _sync();
    _syncAirSwipeHeld();
  }

  /// Lockdown Mode or kiosk mode's Disable Gestures (or the active role when
  /// Users & Roles is configured) suppresses the finger gestures. A session set
  /// up for hands keeps that setup and the native side stops looking
  /// (NativeMotion.setHandsHeld), so turning either off costs no camera
  /// restart.
  bool get _handsHeld =>
      _settings.get(defs.lockdownEnabled) ||
      (handsHeldOverride != null ? handsHeldOverride!() : false);

  /// What the running session was last told about [_handsHeld] and
  /// [_airSwipeHeld].
  bool _streamHandsHeld = false;
  bool _streamAirSwipeHeld = false;

  bool get _airSwipeHeld => _handsHeld || _screensaverBlocksAirSwipe;

  void _syncAirSwipeHeld() {
    final held = _airSwipeHeld;
    if (_camera == null || held == _streamAirSwipeHeld) return;
    _streamAirSwipeHeld = held;
    unawaited(
      NativeMotion.setAirSwipeHeld(held).catchError((Object e) {
        log.debug(name, 'setAirSwipeHeld($held) failed: $e');
      }),
    );
  }

  void _syncHandsHeld() {
    _syncAirSwipeHeld();
    final held = _handsHeld;
    if (_camera == null || held == _streamHandsHeld) return;
    _streamHandsHeld = held;
    log.info(name, held ? 'hand looks held' : 'hand looks released');
    unawaited(
      NativeMotion.setHandsHeld(held).catchError((Object e) {
        log.debug(name, 'setHandsHeld($held) failed: $e');
      }),
    );
    if (held && _streamPalms) {
      bus.publish(const PalmDetected(hands: 0, fingers: null));
    }
  }

  /// What the running native stream was asked to emit, so a change in
  /// any (the screensaver starting under a face-only setup while the
  /// sensor leg already holds the camera, a schedule boundary flipping the
  /// motion override, a hand mapping added) restarts the stream with
  /// fresh arguments.
  bool _streamMotion = true;
  bool _streamFaces = false;
  bool _streamPreview = false;
  bool _streamPalms = false;
  bool _streamAirSwipes = false;

  bool get _wantMotion =>
      _sensorEnabled ||
      (_screensaverActive ? enabled : _postponeEnabled && _screenOn);
  bool get _wantFaces =>
      (_screensaverActive ? faceEnabled : _postponeFaceEnabled) ||
      (_recognize && _screenOn) ||
      _presenceSensors;

  /// The camera preview (discussion #371): the latest frame the native
  /// side handed over while a preview is showing, null otherwise. The
  /// kiosk screen's FacePreviewOverlay draws it; frames are JPEGs in
  /// sensor orientation with their rotation and mirroring alongside
  /// (see [FacePreviewFrame]).
  final facePreview = ValueNotifier<FacePreviewFrame?>(null);

  /// A camera preview is on its way or showing, from the moment a face
  /// asks for one until it ends. The recognition cards step aside for it
  /// before its first frame lands, so a card never shows in its corner
  /// and beside the preview at once. It goes back to false when no frame
  /// comes within [previewFirstFrame].
  final previewComing = ValueNotifier<bool>(false);
  Timer? _previewWait;
  static const previewFirstFrame = Duration(seconds: 1);

  /// Whether a session should ask for the preview: the switch, on a
  /// session that looks for faces (the only thing that can open the
  /// window). The native side sizes its analysis stream up for it.
  bool get _wantPreview => _wantFaces && _settings.get(defs.facePreview);

  /// The hold that keeps the camera bound through a preview: a face
  /// dismisses the screensaver, and without Postpone on face the session
  /// would end with it, frames and all. While it runs, [_shouldRun] is
  /// true and [_sync] leaves the session alone (a restart would close
  /// the camera mid-preview); when it ends, [_sync] settles the camera
  /// the way the session's end would have.
  Timer? _previewHold;
  bool get _previewHolding => _previewHold != null;

  /// The hand gesture tester (Settings > Gestures): while it is open the
  /// hand leg runs whether or not a fingers mapping exists, behind the
  /// same camera switch and runtime check, and every report lands on
  /// [handTest] instead of the gestures manager, so trying counts fires
  /// nothing. Null between hands and while the tester is closed.
  final handTest = ValueNotifier<HandTestReading?>(null);

  /// Face Recognition's guided capture while it runs, then its result for a
  /// few seconds. The kiosk screen's FaceEnrollOverlay shows it.
  final faceEnrollment = ValueNotifier<FaceEnrollState?>(null);
  FaceEnrollSocket? _enrollSocket;
  bool _streamEnroll = false;
  Timer? _enrollClear;
  bool get _enrolling => _enrollSocket != null;
  bool _handTesting = false;
  bool get handTesting => _handTesting;
  bool get _handTestWanted =>
      _handTesting && _support.hands && _settings.get(defs.cameraEnabled);
  bool get _wantPalms => (palmEnabled || _handTestWanted) && _screenOn;
  bool get _wantAirSwipes =>
      airSwipeEnabled && _screenOn && !_screensaverBlocksAirSwipe;
  bool get _airSwipeRequireLooking =>
      _settings.get(defs.navCompassAirSwipeRequireLooking);

  /// A session that looks for faces, hands or air swipes looks through Ground
  /// Control when Vision Match is on. Air-swipe gaze verification also uses
  /// Ground Control face looks when Air Swipes runs on-device while Vision
  /// Match > Face Detection is on without enabling screensaver [_wantFaces]
  /// emissions.
  bool get _wantRemoteFaces =>
      _remoteFaces &&
      (_wantFaces ||
          (_wantAirSwipes &&
              !_remoteAirSwipes &&
              !_handsHeld &&
              _airSwipeRequireLooking));
  bool get _wantRemoteHands => _remoteHands && _wantPalms;
  bool get _wantRemoteAirSwipes => _remoteAirSwipes && _wantAirSwipes;

  /// The plugin holding the camera (the SDK's openCamera): the analysis
  /// size and lens it asked for, and who hears when the camera goes. It
  /// keeps the session up on its own, like the sensor leg, and frames go
  /// to the plugin natively. [_streamPlugin] is what the running stream
  /// was bound with.
  PluginCameraClaim? _plugin;
  PluginCameraClaim? _streamPlugin;
  void Function(String reason)? _pluginLost;

  /// A still for the ONVIF snapshot URI while no viewer is streaming. Set
  /// by the app container.
  Future<Uint8List> Function()? onvifStill;

  /// The barcode scanner has the camera (see [holdForScanner]): no
  /// session runs, whatever wants one.
  bool _scannerHeld = false;
  bool get scannerHeld => _scannerHeld;

  /// Run the camera for a plugin, or update what it runs with. Returns
  /// null when the claim stands, otherwise why it cannot: `disabled`
  /// with the Camera settings off, `busy` while the barcode scanner has
  /// the camera, `no_camera` without one. [lost] hears why a standing
  /// claim ended, unless [releaseForPlugin] ended it.
  String? claimForPlugin(
    PluginCameraClaim claim,
    void Function(String reason) lost,
  ) {
    if (Headless.active) return 'no_camera';
    if (!_settings.get(defs.cameraEnabled)) return 'disabled';
    if (_scannerHeld) return 'busy';
    _plugin = claim;
    _pluginLost = lost;
    log.info(
      name,
      'plugin camera ${claim.width}x${claim.height}'
      '${claim.facing == null ? '' : ' ${claim.facing}'}',
    );
    _sync();
    return null;
  }

  /// The plugin let the camera go.
  void releaseForPlugin() {
    if (_plugin == null) return;
    _plugin = null;
    _pluginLost = null;
    log.info(name, 'plugin camera released');
    _sync();
  }

  /// End the plugin's claim and tell it why. The caller syncs.
  void _losePlugin(String reason) {
    final lost = _pluginLost;
    if (_plugin == null) return;
    _plugin = null;
    _pluginLost = null;
    log.info(name, 'plugin camera ended ($reason)');
    lost?.call(reason);
  }

  /// Give the camera to the barcode scanner, which opens it through its
  /// own CameraX binding. That binding unbinds every other use case in
  /// the process, and a session bound while it runs would unbind the
  /// scanner's in turn, so nothing binds until [releaseScanner]. A plugin
  /// holding the camera loses it as `busy`. Returns once the native side
  /// has let go of the camera.
  Future<void> holdForScanner() async {
    _scannerHeld = true;
    _losePlugin('busy');
    _stop();
    try {
      await NativeMotion.release();
    } catch (e) {
      log.debug(name, 'release failed: $e');
    }
  }

  /// The scanner closed: the sessions that want the camera come back.
  void releaseScanner() {
    if (!_scannerHeld) return;
    _scannerHeld = false;
    _sync();
  }

  StreamSubscription<void>? _camera;
  bool _screensaverActive = false;
  bool _screenOn = true;
  bool _starting = false;

  /// Set when the camera was bound while the panel was off. Opening the
  /// camera under a dark panel is refused even where an already-open
  /// session survives it: One UI rejects the connect with "disabled by
  /// policy" and CameraX parks the session in PENDING_OPEN — no error, no
  /// frames, and nothing ever heals it, because no availability callback
  /// follows a policy reject (measured on a Tab S8 / Android 16 when a
  /// relaunch raced a screen-off). Older Android opens fine. Either way
  /// the session is suspect until a frame proves otherwise, so the wake
  /// listener restarts it and a motion tick clears the suspicion. The
  /// restart itself can be refused the same way when it races the app's
  /// own return to the foreground (One UI 11, issue #349), and that
  /// refusal is just as silent; the native frame watchdog catches it (no
  /// frames for ten seconds under a lit panel) and reports a stream
  /// error, which [_onCameraLost] answers with the backoff rebind.
  bool _boundBlind = false;

  /// Rebind backoff after the OS revokes the camera out from under a live
  /// session — the panel powering off does it within seconds on versions
  /// that revoke at all (see the class comment; the camera foreground
  /// service type is the exemption), and another app taking the sensor
  /// does it too. The native side reports the revocation as a stream
  /// error; this schedules the rebind.
  Timer? _retry;
  late Duration _retryDelay = _retryFloor;

  /// First rebind delay; doubles per consecutive failure up to the
  /// ceiling. Injectable for tests only.
  final Duration _retryFloor;
  static const _retryCeiling = Duration(seconds: 60);

  /// Consecutive starts that failed without delivering a single frame before
  /// retries pause until camera settings change.
  final int _maxStartFailures;
  int _startFailures = 0;
  bool _sessionFramed = false;

  /// True once the selected camera failed [_maxStartFailures] times in a row
  /// without delivering any frames. Shown in Camera settings and cleared when
  /// frames arrive or camera settings change.
  final cameraFailed = ValueNotifier<bool>(false);

  void _setCameraFailed(bool value) {
    if (cameraFailed.value == value) return;
    cameraFailed.value = value;
    bus.publish(const RemoteStatusChanged('camera-analysis'));
  }

  void _resetCameraFailure() {
    _startFailures = 0;
    _setCameraFailed(false);
  }

  /// A voice interaction is running (see the class comment). Mirrors the
  /// wake-word manager's suspended state, entered a beat earlier on the
  /// detection itself.
  bool _voiceTurn = false;
  Timer? _pauseTimer;

  /// The longest a turn may hold the camera idle. The wake-word manager
  /// self-heals a page that never resumes it, but only for turns it
  /// started; a page-suspended one that dies mid-turn would otherwise
  /// leave motion, faces and hands off until the next config push.
  /// Injectable for tests only.
  final Duration _pauseCeiling;

  /// The screensaver schedule's motion override, null when none holds.
  bool? _schedulePolicy;

  /// The same for the face override (issue #304).
  bool? _faceSchedulePolicy;

  /// Whether the face and hand runtimes can load here at all (issue
  /// #331: not on Android 7). Unknown reads as supported; the answer
  /// folds into [faceEnabled], [_postponeFaceEnabled] and [palmEnabled],
  /// so a device without a runtime never binds the camera for a leg
  /// that cannot see, and never prompts for the camera over it either.
  VisionSupport _vision = VisionSupport.unknown;

  /// Vision Match: a feature on Ground Control works here whether or not
  /// its on-device runtime can load.
  bool get _visionMatch =>
      _settings.get(defs.visionMatchEnabled) &&
      _settings.get(defs.groundControlEnabled);
  bool get _remoteFaces =>
      _visionMatch && _settings.get(defs.visionMatchFaceDetection);
  bool get _remoteHands =>
      _visionMatch && _settings.get(defs.visionMatchHandGestures);
  bool get _remoteAirSwipes =>
      _visionMatch && _settings.get(defs.visionMatchAirSwipes);

  /// Face Recognition: Ground Control names who is looking at the kiosk,
  /// for the Face sensor. It rides on the face looks, so with it on they
  /// also run whenever the screen is lit, still only after motion.
  bool get _recognize =>
      _remoteFaces &&
      _settings.get(defs.cameraEnabled) &&
      _settings.get(defs.visionMatchFaceRecognition);

  /// Vision Match > Face light: Ground Control says when a light would
  /// help name a dark face. [faceLight] turns it on.
  bool get _faceLightOn =>
      _recognize && _settings.get(defs.screensaverFaceLight);

  /// Look for faces in the dark: face looks go to Ground Control with
  /// nothing moving while the camera's frame is dark.
  bool get _darkLooks =>
      _remoteFaces && _settings.get(defs.screensaverFaceDarkLooks);

  /// The face light, set by the container. Null in tests without one.
  FaceLight? get faceLight => _faceLight;
  FaceLight? _faceLight;
  set faceLight(FaceLight? light) {
    _faceLight = light;
    // While the light is on the looks go on with nothing moving: its fade
    // is a change the motion gate rejects as lighting.
    light?.keepLooking = () => unawaited(_nudge(FaceLight.lookSpan));
  }

  /// How long a touch on a screensaver that waits for a face keeps the
  /// face looks going.
  static const touchLookSpan = Duration(seconds: 5);

  /// Vision Match > Presence sensors: face looks go to Ground Control
  /// after motion whatever the screen does, for the Presence and Looking at
  /// the kiosk sensors.
  bool get _presenceSensors =>
      _remoteFaces &&
      _settings.get(defs.cameraEnabled) &&
      _settings.get(defs.visionMatchPresenceSensors);

  late final _presence = VisionPresence((present, looking) {
    log.info(
      name,
      present
          ? 'someone is in front of the kiosk${looking ? ', looking at it' : ''}'
          : 'nobody is in front of the kiosk',
    );
    bus.publish(VisionPresenceChanged(present: present, looking: looking));
  });

  VisionSupport get _support => VisionSupport(
    faces: _remoteFaces || _vision.faces,
    hands: _remoteHands || _vision.hands,
    hint: _vision.hint,
  );

  /// What the running session was bound with: which looks go to Ground
  /// Control.
  bool _streamRemoteFaces = false;
  bool _streamRemoteHands = false;
  bool _streamRemoteAirSwipes = false;
  bool get _streamRemoteVision =>
      _streamRemoteFaces || _streamRemoteHands || _streamRemoteAirSwipes;

  /// When a postponed screensaver was last reported to Ground Control.
  DateTime? _postponeReported;

  /// Ground Control's address and this kiosk's ticket, from the control
  /// connection (null while it isn't connected or approved).
  String? _groundControlUrl;
  String? _groundControlTicket;

  /// The vision socket of the running session, and the timer that opens a
  /// new one after one went.
  VisionMatchSocket? _visionSocket;
  Timer? _visionRetry;
  int _visionRetrySeconds = 5;

  /// Said once per outage: looks are waiting for Ground Control.
  bool _visionDownSaid = false;
  bool _warnedFaces = false;
  bool _warnedHands = false;

  /// One log line per leg, the first time a setting asks for a leg the
  /// device cannot run: the switch is disabled on both settings
  /// surfaces, but a value written from Home Assistant or an import
  /// lands here with no UI to say so.
  void _warnUnsupported() {
    final hint = _vision.hint ?? 'Not available on this device.';
    final cameraOn = _settings.get(defs.cameraEnabled);
    if (!_support.faces &&
        !_warnedFaces &&
        cameraOn &&
        _settings.get(defs.screensaverDismissOnFace)) {
      _warnedFaces = true;
      log.warn(
        name,
        'face detection cannot run here ($hint) so Dismiss on face '
        'stays idle',
      );
    }
    if (!_support.hands &&
        !_warnedHands &&
        cameraOn &&
        hasFingersTrigger(
          decodeGestureMappings(_settings.get(defs.gestureMappings)),
        )) {
      _warnedHands = true;
      log.warn(
        name,
        'hand detection cannot run here ($hint) so Show fingers '
        'gestures stay idle',
      );
    }
  }

  @override
  Future<void> init() async {
    await _diagnostics.start();
    _tlsSubscription = bus.on<TlsIdentityChanged>().listen((_) {
      if (_rtspEnabled &&
          _settings.get(defs.cameraRtspTls) &&
          _settings.get(defs.cameraStreamingProtocol) == 'rtsp') {
        _configureRtsp(force: true);
      }
    });
    NativeRtsp.onDemand(
      (wanted) {
        if (_disposed) return;
        _rtspDemand = wanted && _rtspEnabled;
        _sync();
      },
      onAudioDemand: (wanted) => _rtspAudio.demand(
        wanted &&
            !_disposed &&
            _rtspEnabled &&
            _settings.get(defs.cameraRtspAudio),
      ),
      onSnapshot: () {
        final still = onvifStill;
        if (_disposed || still == null) {
          throw StateError('Snapshots are unavailable.');
        }
        return still();
      },
    );
    commands.register(
      Command(
        name: 'getRtspStatus',
        description:
            'RTSP listener, connected viewers, stream URLs and encoder status.',
        handler: (_) async {
          try {
            return CommandResult.ok({
              ...await NativeRtsp.status(),
              if (_rtspTlsError != null) 'error': _rtspTlsError,
              if (_rtspAudio.error != null) 'audioError': _rtspAudio.error,
              'audioSuspended': _rtspAudio.suspended,
            });
          } catch (_) {
            return const CommandResult.fail(
              'RTSP is unavailable while the Activity is detached.',
            );
          }
        },
      ),
    );
    // Asked once, at init: the bridge answers within the same tick, long
    // before the first bind. A bind that raced it restarts with fresh
    // flags below; the native detectors survive the runtime failing to
    // load in that window (FaceDetector.kt), so the race is a log line,
    // not a crash.
    // Headless there is no camera to run detectors on, and the probe loads
    // the native inference libraries on older Android.
    if (!Headless.active) {
      unawaited(
        VisionSupport.probe().then((v) {
          final changed = v.faces != _vision.faces || v.hands != _vision.hands;
          _vision = v;
          _warnUnsupported();
          if (changed) _sync();
        }),
      );
    }
    // Every branch below is the app relighting the room with its own
    // display: the change the camera is about to see is self-inflicted
    // (see _selfLightQuiet), the loop being a screensaver whose own dark
    // background reads as motion and dismisses it instantly.
    bus.on<GroundControlServiceChanged>().listen((e) {
      final changed =
          e.baseUrl != _groundControlUrl || e.ticket != _groundControlTicket;
      _groundControlUrl = e.baseUrl;
      _groundControlTicket = e.ticket;
      if (changed && _camera != null && _streamRemoteVision) _openVision();
    });
    bus.on<ScreensaverStateChanged>().listen((e) {
      _selfLit();
      _screensaverActive = e.active;
      _sync();
      _syncAirSwipeHeld();
    });
    bus.on<BrightnessChanged>().listen((_) => _selfLit());
    // A slideshow swapping to a very differently lit photo relights the
    // room mid-session just like the transitions above. The duty-cycle
    // cost is bounded: at the default slide interval the gate covers a
    // fraction of each hold, and touch dismissal is never gated.
    bus.on<ScreensaverSlideChanged>().listen((_) => _selfLit());
    // Session start publishes the policy before the active event above, and
    // boundary crossings mid-session publish on their own — either way the
    // camera starts or stops to match within a tick.
    bus.on<ScreensaverMotionPolicyChanged>().listen((e) {
      _schedulePolicy = e.dismissOnMotion;
      _faceSchedulePolicy = e.dismissOnFace;
      _sync();
    });
    // A face woke the screen: show what the camera saw, for the
    // configured span, on the session that saw it. Published ahead of
    // the screensaver's stop, so the hold is up before the stop's
    // ScreensaverStateChanged runs [_sync].
    bus.on<FaceEnrollRequested>().listen(_startFaceEnroll);
    // What a recognized face let through, for Ground Control's vision
    // session.
    bus.on<FacePinSkipped>().listen((e) {
      _visionSocket?.outcome(
        'pin_skipped',
        extra: {'mode': e.lockdown ? 'lockdown' : 'kiosk', 'name': e.name},
      );
    });
    bus.on<FaceLockdownChanged>().listen((e) {
      _visionSocket?.outcome(
        e.locked ? 'lockdown_on' : 'lockdown_off',
        extra: {'name': ?e.name},
      );
    });
    bus.on<FaceEnrollStopRequested>().listen((_) {
      if (_enrolling) {
        log.info(name, 'face capture stopped from Ground Control');
        stopFaceEnroll();
      }
    });
    // A touch on a screensaver only chosen people dismiss: someone is
    // there, so look for their face now.
    bus.on<FaceLockTouched>().listen((_) => unawaited(_touched()));
    bus.on<ActiveUserChanged>().listen((_) => _syncHandsHeld());
    bus.on<FaceDismissedScreensaver>().listen((_) {
      _showPreview();
      if (_streamRemoteFaces) _visionSocket?.outcome('screensaver_dismissed');
    });
    // What the kiosk did with Ground Control's looks, for its vision
    // session there. A postpone repeats with every face while someone
    // stays: once every 10 seconds is enough.
    bus.on<FacePostponedScreensaver>().listen((_) {
      if (!_streamRemoteFaces) return;
      final now = DateTime.now();
      final last = _postponeReported;
      if (last != null && now.difference(last) < const Duration(seconds: 10)) {
        return;
      }
      _postponeReported = now;
      _visionSocket?.outcome('screensaver_postponed');
    });
    bus.on<GestureDetected>().listen((e) {
      if (!_streamRemoteHands) return;
      final mapping = decodeGestureMappings(
        _settings.get(defs.gestureMappings),
      ).where((m) => m.id == e.id).firstOrNull;
      if (mapping == null || mapping.triggerType != 'fingers') return;
      _visionSocket?.outcome(
        'gesture',
        fingers: (mapping.trigger['fingers'] as num?)?.toInt() ?? 5,
        action: describeGestureAction(mapping.action),
      );
    });
    bus.on<AirSwipeActed>().listen((e) {
      _visionSocket?.outcome(
        'air_swipe',
        action: e.action,
        extra: {'direction': e.direction},
      );
    });
    // A voice interaction: idle the camera's analysis for its span. The
    // detection comes first (the page suspends wake detection a bridge
    // round trip later), the page's resume ends it.
    bus.on<IntercomCameraDemand>().listen((e) {
      _intercomVideo = e.config;
      _configureRtsp();
      _sync();
    });
    bus.on<WakeWordDetected>().listen((_) => _setVoiceTurn(true));
    bus.on<WakeWordStateChanged>().listen((e) => _setVoiceTurn(!e.active));
    // The native side is scoped to the Activity, and a new Activity
    // attaching to the cached engine evicts the old one with its camera
    // session: the restart alarm's clear-task launch landing after the
    // crash guard's relaunch, the HOME intent on a kiosk that is the
    // launcher, the OS re-creating the screen. The old session reports
    // itself detached on the way out (handled in [_onCameraLost]); this
    // is the moment a rebind can land on the new native side. A session
    // still held here is stale by definition: nothing native backs it.
    bus.on<ActivityAttached>().listen((_) {
      _configureRtsp(force: true);
      if (_camera != null) {
        log.info(name, 'the Activity was re-created; rebinding the camera');
        _stop();
      }
      _sync();
    });
    // The postpone leg follows the panel: a screen someone turned off has
    // no screensaver worth holding back, so the camera goes with it.
    bus.on<BatterySaverChanged>().listen((_) => _sync());
    bus.on<ScreenStateChanged>().listen((e) {
      _selfLit();
      _screenOn = e.on;
      if (e.on && _boundBlind) {
        _boundBlind = false;
        log.info(name, 'camera was bound under a dark panel; restarting it');
        _stop();
      }
      _sync();
    });
    // A tuning change (fps / sensitivity / the Camera section's camera pick)
    // restarts the stream so the native analyzer picks up the new arguments;
    // turning the feature on prompts for the camera up front so the first dim
    // can start it without a pause.
    bus.on<SettingChanged>().listen((e) {
      if (e.key.startsWith('camera.rtsp.') ||
          e.key == defs.cameraDevice.key ||
          e.key == defs.cameraSnapshotResolution.key ||
          e.key == defs.cameraOnvifPort.key ||
          e.key == defs.deviceName.key ||
          e.key == defs.cameraEnabled.key) {
        _configureRtsp();
      }
      // Face light only changes what the vision socket asks Ground Control
      // for: a new socket says it, the camera stays as it is.
      if (e.key == defs.screensaverFaceLight.key) {
        if (_camera != null && _streamRemoteVision) _openVision();
        return;
      }
      // Look for faces in the dark is a session option: a new session
      // takes it.
      if (e.key == defs.screensaverFaceDarkLooks.key) {
        if (_camera != null && _streamRemoteFaces) {
          _stop();
          _sync();
        }
        return;
      }
      final isGate =
          e.key == defs.screensaverDismissOnMotion.key ||
          e.key == defs.screensaverPostponeOnMotion.key ||
          e.key == defs.screensaverDismissOnFace.key ||
          e.key == defs.screensaverPostponeOnFace.key ||
          e.key == defs.screensaverFaceWho.key ||
          e.key == defs.screensaverFaceLock.key ||
          e.key == defs.motionSensor.key ||
          e.key == defs.motionUseEntity.key ||
          e.key == defs.screensaverEnabled.key ||
          e.key == defs.cameraEnabled.key ||
          // Vision Match moves the looks to Ground Control and back.
          e.key == defs.visionMatchEnabled.key ||
          e.key == defs.visionMatchFaceDetection.key ||
          e.key == defs.visionMatchFaceRecognition.key ||
          e.key == defs.visionMatchPresenceSensors.key ||
          e.key == defs.visionMatchHandGestures.key ||
          e.key == defs.visionMatchAirSwipes.key ||
          e.key == defs.groundControlEnabled.key ||
          // The hand leg's gates: the mappings themselves and the
          // gesture suppressions.
          e.key == defs.gestureMappings.key ||
          e.key == defs.navCompassAirSwipe.key ||
          e.key == defs.lockdownEnabled.key ||
          e.key == defs.kioskEnabled.key ||
          e.key == defs.usersDirectory.key ||
          e.key == defs.usersRoles.key;
      // The Presence sensors turned off or can't run: nobody is reported.
      if (isGate && !_presenceSensors) _presence.clear();
      // Entity-side only (the ESPHome sensor times its own clear): no
      // reason to restart the camera over it.
      if (e.key == defs.motionSensorOffDelay.key) return;
      // The entity is the motion entity manager's to follow; the camera
      // only cares whether the switch is on.
      if (e.key == defs.motionEntity.key) return;
      // The preview's look and span are read when a preview shows; only
      // the switch itself changes what the session is bound with.
      if (e.key == defs.facePreviewSeconds.key ||
          e.key == defs.facePreviewScale.key ||
          e.key == defs.facePreviewPosition.key) {
        return;
      }
      if (e.key == defs.navCompassAirSwipeSensitivity.key) {
        if (_camera != null && _streamAirSwipes) {
          final sens = _settings
              .get(defs.navCompassAirSwipeSensitivity)
              .toInt()
              .clamp(1, 100);
          unawaited(
            NativeMotion.setAirSwipeSensitivity(sens).catchError((Object _) {}),
          );
        }
        return;
      }
      if (e.key == defs.navCompassAirSwipeRequireLooking.key) {
        final req = _airSwipeRequireLooking;
        if (_camera != null && _streamAirSwipes) {
          unawaited(
            NativeMotion.setAirSwipeRequireLooking(
              req,
            ).catchError((Object _) {}),
          );
        }
        if (_remoteFaces) _sync();
        return;
      }
      if (!isGate &&
          !e.key.startsWith('motion.') &&
          !e.key.startsWith('face.') &&
          e.key != defs.cameraDevice.key &&
          e.key != defs.cameraRotation.key &&
          // The pre-bound snapshot capture is sized at bind time; a new
          // resolution needs a rebind to take effect mid-screensaver.
          e.key != defs.cameraSnapshotResolution.key) {
        return;
      }
      if (e.key == defs.cameraEnabled.key &&
          !_settings.get(defs.cameraEnabled)) {
        _losePlugin('disabled');
      }
      if (isGate &&
          (enabled ||
              _postponeEnabled ||
              _sensorEnabled ||
              faceEnabled ||
              _postponeFaceEnabled ||
              palmEnabled ||
              airSwipeEnabled)) {
        unawaited(_ensurePermission());
      }
      // The hand leg's gates only change whether palms are wanted, which
      // _sync's own check restarts the session for, or hold the hand looks,
      // which a running session takes live ([_syncHandsHeld]). Restarting
      // anyway cost a camera rebind and the names in view each time
      // Lockdown Mode went off for a face, so the screensaver under it
      // waited about 3 seconds for the next look.
      final handGate =
          e.key == defs.gestureMappings.key ||
          e.key == defs.navCompassAirSwipe.key ||
          e.key == defs.lockdownEnabled.key ||
          e.key == defs.kioskEnabled.key ||
          e.key == defs.usersDirectory.key ||
          e.key == defs.usersRoles.key;
      if (!handGate) {
        _resetCameraFailure();
        _stop();
      }
      _sync();
      _syncHandsHeld();
    });

    commands.register(
      Command(
        name: 'getCameraAnalysisStatus',
        description:
            'Whether the selected camera stopped retrying after failing to '
            'deliver detection frames.',
        handler: (_) async => CommandResult.ok({'failed': cameraFailed.value}),
      ),
    );

    commands.register(
      Command(
        name: 'getMotionEnabled',
        description: 'Whether camera motion detection is enabled',
        handler: (_) async => CommandResult.ok(enabled),
      ),
    );
    commands.register(
      Command(
        name: 'getFaceEnabled',
        description:
            'Whether camera face detection is enabled (off while Dismiss on '
            'motion takes precedence)',
        handler: (_) async => CommandResult.ok(faceEnabled),
      ),
    );

    if (enabled ||
        _postponeEnabled ||
        _sensorEnabled ||
        faceEnabled ||
        _postponeFaceEnabled ||
        palmEnabled ||
        airSwipeEnabled) {
      unawaited(_ensurePermission());
    }

    // Seed the panel state from reality (a device that boots with its
    // screen already off must not bind the camera) and let the postpone
    // leg start if it is due. Best-effort: a failure leaves the default
    // and the next ScreenStateChanged corrects it.
    final on = await commands.execute('isScreenOn', const {});
    if (on.ok && on.data is bool) _screenOn = on.data as bool;
    // Configuring RTSP also synchronizes camera demand. Do it after the
    // event subscriptions and initial screen state are ready.
    _configureRtsp();
    _sync();
  }

  /// Enter or leave the voice-interaction pause (see the class comment).
  /// The camera is not unbound: a rebind costs seconds and the turn is
  /// short, so the native side is told to idle instead. A tracked hand
  /// is reported gone so the gestures manager re-arms, and the hand has
  /// to come up again after the turn to count. Resuming counts as the
  /// app relighting the room: the turn's overlay leaving is a screen
  /// change the camera sees.
  void _setVoiceTurn(bool on) {
    if (on == _voiceTurn) return;
    _voiceTurn = on;
    _pauseTimer?.cancel();
    _pauseTimer = null;
    if (on) {
      // Nothing looks for faces during the turn, so the page is not left
      // following a position that stopped updating.
      _setFacePosition(null);
      _pauseTimer = Timer(_pauseCeiling, () {
        _pauseTimer = null;
        if (!_voiceTurn) return;
        log.warn(
          name,
          'voice interaction never ended after ${_pauseCeiling.inMinutes} '
          'minutes; resuming the camera',
        );
        _setVoiceTurn(false);
      });
    } else {
      _selfLit();
    }
    if (_camera != null) {
      log.info(name, on ? 'paused for a voice interaction' : 'resumed');
      unawaited(
        NativeMotion.setPaused(on).catchError((Object e) {
          log.debug(name, 'setPaused($on) failed: $e');
        }),
      );
      if (on && _streamPalms) {
        bus.publish(const PalmDetected(hands: 0, fingers: null));
      }
    }
  }

  /// Whether the camera should be running right now: dismiss-on-motion or
  /// dismiss-on-face wants it during a screensaver session, either
  /// postpone leg between them (screen on), the hand leg whenever the
  /// screen is on, and the sensor leg and a plugin holding the camera
  /// always. Nothing runs while the barcode scanner has the camera.
  bool get _shouldRun =>
      !_scannerHeld &&
      ((_rtspDemand && _rtspEnabled) ||
          (_intercomVideo != null && _settings.get(defs.cameraEnabled)) ||
          (!_settings.batterySaverState.pauseCamera &&
              (_plugin != null ||
                  _enrolling ||
                  _sensorEnabled ||
                  (_wantPalms && !_handsHeld) ||
                  (_wantAirSwipes && !_handsHeld) ||
                  _previewHolding ||
                  (_recognize && _screenOn) ||
                  _presenceSensors ||
                  (_screensaverActive
                      ? enabled || faceEnabled
                      : (_postponeEnabled || _postponeFaceEnabled) &&
                            _screenOn))));

  void _sync() {
    if (_disposed) return;
    _warnUnsupported();
    if (!_shouldRun) {
      _stop();
      return;
    }
    if (cameraFailed.value && _rtspDemand == false && _intercomVideo == null) {
      return;
    }
    // A preview in progress keeps the session it is drawn from as it
    // is; the hold's end runs this again and settles it.
    if (_previewHolding &&
        _camera != null &&
        _streamRtsp == _rtspDemand &&
        mapEquals(_streamIntercom, _intercomVideo) &&
        _streamPlugin == _plugin) {
      return;
    }
    // A session already up but asked for the wrong things restarts: the
    // native side takes its emission flags at bind time.
    if (_camera != null &&
        (_streamMotion != _wantMotion ||
            _streamFaces != _wantFaces ||
            _streamPalms != _wantPalms ||
            _streamAirSwipes != _wantAirSwipes ||
            _streamRemoteFaces != _wantRemoteFaces ||
            _streamRemoteHands != _wantRemoteHands ||
            _streamRemoteAirSwipes != _wantRemoteAirSwipes ||
            _streamPreview != _wantPreview ||
            _streamEnroll != _enrolling ||
            _streamRtsp != _rtspDemand ||
            !mapEquals(_streamIntercom, _intercomVideo) ||
            _streamPlugin != _plugin)) {
      log.info(
        name,
        'camera restarting (motion=$_wantMotion faces=$_wantFaces '
        'palms=$_wantPalms airSwipes=$_wantAirSwipes)',
      );
      _stop();
    }
    unawaited(_start());
  }

  Future<void> _start() async {
    if (_camera != null || _starting) return;
    _starting = true;
    try {
      if (!await _ensurePermission()) {
        log.warn(name, 'camera permission not granted; motion detection idle');
        _losePlugin('permission');
        return;
      }
      // State may have flipped while awaiting the permission check.
      if (_disposed || !_shouldRun || _camera != null) return;
      final fps = _settings.get(defs.motionFps).toDouble().clamp(0.5, 30.0);
      final sensitivity = _settings
          .get(defs.motionSensitivity)
          .toInt()
          .clamp(1, 100);
      // A plugin that asked for a lens gets it for as long as it holds
      // the camera, and every leg rides along on that lens meanwhile.
      final plugin = _plugin;
      final String camera =
          plugin?.facing ??
          _intercomVideo?['facing'] as String? ??
          _settings.get(defs.cameraDevice);
      final (snapW, snapH) = snapshotResolution(
        _settings.get(defs.cameraSnapshotResolution),
      );
      final startDelay = _settings
          .get(defs.motionStartDelay)
          .toInt()
          .clamp(0, 15);
      final motion = _wantMotion;
      final faces = _wantFaces;
      final palms = _wantPalms;
      final airSwipes = _wantAirSwipes;
      final airSens = _settings
          .get(defs.navCompassAirSwipeSensitivity)
          .toInt()
          .clamp(1, 100);
      final airRequireLooking = _airSwipeRequireLooking;
      final remoteFaces = _wantRemoteFaces;
      final remoteHands = palms && _remoteHands;
      final remoteAirSwipes = _wantRemoteAirSwipes;
      final preview = _wantPreview;
      final faceMinWidth = faceMinWidthFor(
        _settings.get(defs.faceSensitivity).toInt(),
      );
      _streamMotion = motion;
      _streamFaces = faces;
      _streamPalms = palms;
      _streamAirSwipes = airSwipes;
      _streamHandsHeld = _handsHeld;
      _streamAirSwipeHeld = _airSwipeHeld;
      _streamRemoteFaces = remoteFaces;
      _streamRemoteHands = remoteHands;
      _streamRemoteAirSwipes = remoteAirSwipes;
      _streamEnroll = _enrolling;
      _streamPreview = preview;
      _streamRtsp = _rtspDemand;
      _streamIntercom = _intercomVideo;
      _streamPlugin = plugin;
      _boundBlind = !_screenOn;
      _sessionFramed = false;
      log.info(
        name,
        'camera on (fps=$fps sensitivity=$sensitivity cam=$camera'
        '${startDelay > 0 ? ' delay=${startDelay}s' : ''}'
        '${faces ? ' faces>=${(faceMinWidth * 100).round()}%' : ''}'
        '${palms ? (_streamHandsHeld ? ' hands held' : ' hands') : ''}'
        '${airSwipes ? (_streamAirSwipeHeld ? ' airSwipes held' : ' airSwipes') : ''}'
        '${remoteFaces ? ' faces on Ground Control' : ''}'
        '${remoteHands ? ' hands on Ground Control' : ''}'
        '${remoteAirSwipes ? ' airSwipes on Ground Control' : ''}'
        '${remoteFaces && _darkLooks ? ' looks in the dark' : ''}'
        '${preview ? ' preview' : ''}'
        '${_streamEnroll ? ' face capture' : ''}'
        '${plugin == null ? '' : ' plugin ${plugin.width}x${plugin.height}'}'
        '${motion ? '' : ' motion off'}'
        '${_boundBlind ? ', panel off: restart on wake unless frames flow' : ''})',
      );
      _camera =
          NativeMotion.stream(
            fps: fps,
            sensitivity: sensitivity,
            camera: camera,
            rotation: defs.cameraRotationDegrees(
              _settings.get(defs.cameraRotation),
            ),
            snapshotWidth: snapW,
            snapshotHeight: snapH,
            startDelayMs: startDelay * 1000,
            motion: motion,
            faces: faces,
            faceMinWidth: faceMinWidth,
            fingers: palms,
            airSwipes: airSwipes,
            airSwipeSensitivity: airSens,
            airSwipeRequireLooking: airRequireLooking,
            remoteFaces: remoteFaces,
            enroll: _streamEnroll,
            remoteHands: remoteHands,
            remoteAirSwipes: remoteAirSwipes,
            darkLooks: remoteFaces && _darkLooks,
            paused: _voiceTurn,
            handsHeld: _streamHandsHeld,
            airSwipeHeld: _streamAirSwipeHeld,
            preview: preview,
            rtsp: _streamRtsp,
            intercom: _streamIntercom,
            plugin: plugin == null
                ? null
                : (width: plugin.width, height: plugin.height),
          ).listen(
            (tick) {
              // Frames flowing again: the session is healthy, forget any
              // accumulated rebind backoff and any blind-bind suspicion.
              _sessionFramed = true;
              _resetCameraFailure();
              _retryDelay = _retryFloor;
              _boundBlind = false;
              if (tick.isReady) return;
              // A frame for Ground Control (Vision Match): every look gets
              // an answer, a failed one during a voice turn.
              if (tick.isVision) {
                final look = tick.vision!;
                if (look.enroll) {
                  _sendEnrollFrame(look);
                } else {
                  _sendVision(look);
                }
                return;
              }
              // The native side emits nothing during a voice interaction;
              // this catches what was already on its way across.
              if (_voiceTurn) {
                log.debug(name, 'dropped (voice interaction)');
                return;
              }
              // A preview frame goes straight to the overlay, and only
              // while a preview is being shown: the native window and
              // the hold are armed together, but a frame already on its
              // way across when the hold ends is not worth drawing.
              if (tick.isPreview) {
                if (_previewHolding) facePreview.value = tick.preview;
                return;
              }
              if (tick.isFacePosition) {
                _setFacePosition(tick.facePosition);
                return;
              }
              // A face is not a lighting change, so the self-light quiet
              // window below does not apply to it.
              if (tick.isFace) {
                log.debug(
                  name,
                  'face (${(tick.faceWidth! * 100).round()}% of the frame)',
                );
                bus.publish(const FaceDetected());
                return;
              }
              if (tick.isAirSwipe) {
                log.info(name, 'air swipe: ${tick.airSwipe}');
                bus.publish(AirSwipeDetected(direction: tick.airSwipe!));
                return;
              }
              // Hands are not a lighting change either. A count of 0 is the
              // hand gone, which the gestures manager needs to re-arm.
              if (tick.isPalms) {
                if (tick.palms! > 0) {
                  log.debug(
                    name,
                    '${tick.palms} hand${tick.palms == 1 ? '' : 's'}, '
                    '${tick.fingers ?? '?'} finger(s)',
                  );
                }
                if (_handTesting) {
                  handTest.value = tick.palms! > 0
                      ? HandTestReading(
                          hands: tick.palms!,
                          fingers: tick.fingers,
                          fingersUp: tick.fingersUp,
                        )
                      : null;
                  return;
                }
                bus.publish(
                  PalmDetected(
                    hands: tick.palms!,
                    fingers: tick.fingers,
                    fingersUp: tick.fingersUp,
                  ),
                );
                return;
              }
              if (DateTime.now().isBefore(_quietUntil)) {
                log.debug(name, 'motion suppressed (own light change)');
                return;
              }
              log.debug(name, 'motion');
              bus.publish(const MotionDetected());
            },
            onError: (Object e) {
              // The session went with its Activity (see the
              // ActivityAttached listener): no backoff, the next Activity
              // attaching is the rebind.
              if (e is PlatformException && e.code == 'detached') {
                log.info(
                  name,
                  'camera session went with its Activity; rebinding when '
                  'the next one attaches',
                );
                _onCameraLost(detached: true);
                return;
              }
              log.warn(name, 'camera error: $e');
              if (_intercomVideo != null) {
                bus.publish(const IntercomCameraLost());
              }
              final details = e is PlatformException ? e.details : null;
              final transient = details is Map && details['transient'] == true;
              // The plugin hears it and decides whether to open again;
              // the other legs rebind on the backoff.
              _losePlugin('camera_failed');
              _onCameraLost(transient: transient);
            },
          );
      if (remoteFaces || remoteHands || remoteAirSwipes) _openVision();
    } finally {
      _starting = false;
    }
  }

  /// The stream died under us (the native side reported the OS revoking
  /// the camera). Tear the dead subscription down and rebind when a
  /// rebind can work: on a timer with backoff while the screen is on
  /// (another app may still hold the sensor), or on the next screen-on
  /// when the panel is off — rebinding under a dark panel is refused the
  /// same way the eviction happened, so the ScreenStateChanged listener
  /// owns that case.
  void _onCameraLost({bool detached = false, bool transient = false}) {
    final dead = _camera;
    final framed = _sessionFramed;
    _sessionFramed = false;
    if (dead == null) return;
    _camera = null;
    _setFacePosition(null);
    _closeVision();
    unawaited(dead.cancel());
    if (detached || !_shouldRun) return;
    if (!_screenOn) {
      log.info(name, 'camera revoked with the screen off; rebinding on wake');
      return;
    }
    if (framed) {
      _startFailures = 0;
    } else if (!transient) {
      _startFailures++;
      if (_startFailures >= _maxStartFailures) {
        _setCameraFailed(true);
        log.warn(
          name,
          'camera failed $_startFailures times in a row without delivering '
          'a frame; pausing retries until camera settings change',
        );
        return;
      }
    }
    final delay = _retryDelay;
    final doubled = _retryDelay * 2;
    _retryDelay = doubled > _retryCeiling ? _retryCeiling : doubled;
    log.info(name, 'rebinding the camera in ${delay.inSeconds}s');
    _retry?.cancel();
    _retry = Timer(delay, () {
      _retry = null;
      _sync();
    });
  }

  /// Vision Match: open the running session's vision socket. Without an
  /// address or a ticket yet, the control connection's next change opens
  /// it (see the GroundControlServiceChanged listener).
  void _openVision() {
    _visionRetry?.cancel();
    _visionRetry = null;
    unawaited(_visionSocket?.close());
    _visionSocket = null;
    final url = _groundControlUrl;
    if (url == null || url.isEmpty) return;
    final s = _settings;
    final deviceName = s.get(defs.deviceName).trim();
    double? swipesRate;
    var swipesSupported = false;
    late final VisionMatchSocket socket;
    socket = VisionMatchSocket.open(
      baseUrl: url,
      token: s.get(defs.haToken),
      ticket: _groundControlTicket,
      deviceId: defs.groundControlDeviceId(
        s.get(defs.deviceHostname),
        deviceName,
        s.get(defs.fleetId),
      ),
      deviceName: deviceName,
      want: [if (_streamRemoteFaces) 'face', if (_streamRemoteHands) 'hands'],
      swipes: _streamRemoteAirSwipes,
      recognize: _streamRemoteFaces && _recognize,
      onPerson: _inView,
      light: _streamRemoteFaces && _faceLightOn,
      onLight: () => unawaited(_lightFace(socket)),
      onSwipesReady: (rate, supported) {
        swipesRate = rate;
        swipesSupported = supported;
      },
      onReady: (face, hands) {
        _visionRetrySeconds = 5;
        if (_visionDownSaid) {
          log.info(name, 'Ground Control is answering vision looks again');
        }
        _visionDownSaid = false;
        log.info(
          name,
          'vision on Ground Control: $face face and $hands hand looks a '
          'second${swipesSupported ? ', $swipesRate air-swipe frames a second' : ''}',
        );
        unawaited(
          _native(
            () => NativeMotion.visionReady(
              face,
              hands,
              swipes: swipesRate,
              swipesSupported: swipesSupported,
              fallbackLocalSwipes: _streamRemoteAirSwipes && !swipesSupported,
            ),
          ),
        );
      },
      onResult: (answer) {
        if (_presenceSensors) _presence.look(answer);
        final faces = answer['faces'];
        if (faces is List) {
          faceLight?.look(
            facing: faces.any((f) => f is Map && f['frontal'] == true),
          );
        }
        unawaited(_native(() => NativeMotion.visionResult(answer)));
      },
      onLost: () {
        if (!identical(_visionSocket, socket)) return;
        _visionSocket = null;
        _inView(null);
        final swipesOnlyRejected =
            _streamRemoteAirSwipes &&
            !_streamRemoteFaces &&
            !_streamRemoteHands &&
            !socket.hadReady;
        unawaited(
          _native(
            () => NativeMotion.visionReady(
              null,
              null,
              fallbackLocalSwipes: swipesOnlyRejected,
            ),
          ),
        );
        if (swipesOnlyRejected) {
          log.info(
            name,
            'Ground Control closed the Air Swipes vision socket before ready; '
            'running Air Swipes on-device until Ground Control reconnects',
          );
          return;
        }
        _visionDown('the vision socket closed');
        if (_camera == null || !_streamRemoteVision) return;
        _visionRetry = Timer(Duration(seconds: _visionRetrySeconds), () {
          _visionRetry = null;
          if (_camera != null && _streamRemoteVision) _openVision();
        });
        _visionRetrySeconds = (_visionRetrySeconds * 2).clamp(5, 60);
      },
      log: (line) => log.info(name, line),
    );
    _visionSocket = socket;
  }

  /// Keep the face looks of the running session going for [span] with
  /// nothing moving. Answers the frame's average brightness out of 255, or
  /// null without a session that looks for faces.
  Future<int?> _nudge(Duration span) async {
    if (_camera == null || !_streamFaces) return null;
    try {
      return await NativeMotion.visionNudge(span);
    } on Object {
      return null;
    }
  }

  /// Someone touched a screensaver only chosen people dismiss. The motion
  /// gate needs a change a person standing in the dark does not make, so
  /// the looks start from the touch. In a dark room the face light comes
  /// on with them: a face the detector cannot see gets no look that finds
  /// it.
  Future<void> _touched() async {
    final mean = await _nudge(touchLookSpan);
    if (mean == null || mean >= NativeMotion.darkFrameMean) return;
    if (!_faceLightOn || !_streamRemoteFaces || _enrolling) return;
    final light = await faceLight?.touched();
    if (light == null) return;
    log.info(name, 'touched in the dark (frame $mean of 255): face light on');
    _visionSocket?.outcome('face_light', extra: {'light': light});
  }

  /// Ground Control says a light would help name the face looking at the
  /// kiosk: turn the face light on and tell Ground Control which light it
  /// was, for its vision session. A guided capture has its own hints and
  /// its own screen, so it gets no light.
  Future<void> _lightFace(VisionMatchSocket socket) async {
    if (_enrolling) return;
    final light = await faceLight?.wanted();
    if (light == null || !identical(_visionSocket, socket)) return;
    socket.outcome('face_light', extra: {'light': light});
  }

  // ── Face Recognition's guided capture ──────────────────────────────────

  void _startFaceEnroll(FaceEnrollRequested e) {
    if (_enrolling) {
      log.info(name, 'face capture for ${e.name} ignored: one is running');
      return;
    }
    _enrollClear?.cancel();
    final url = _groundControlUrl;
    final state = FaceEnrollState(
      phase: FaceEnrollPhase.starting,
      name: e.name,
      color: e.color,
    );
    if (url == null || url.isEmpty || !_recognize) {
      _endFaceEnroll(
        state.copyWith(phase: FaceEnrollPhase.failed, error: 'unavailable'),
      );
      return;
    }
    final s = _settings;
    final deviceName = s.get(defs.deviceName).trim();
    log.info(name, 'face capture for ${e.name} starting');
    faceEnrollment.value = state;
    _holdForEnroll(true);
    _enrollSocket = FaceEnrollSocket.open(
      baseUrl: url,
      token: s.get(defs.haToken),
      ticket: _groundControlTicket,
      deviceId: defs.groundControlDeviceId(
        s.get(defs.deviceHostname),
        deviceName,
        s.get(defs.fleetId),
      ),
      deviceName: deviceName,
      personId: e.personId,
      name: e.personId == null ? e.name : null,
      onEvent: _onEnrollEvent,
      onAnswered: (id) => unawaited(
        _native(() => NativeMotion.visionResult({'id': id, 'failed': true})),
      ),
      log: (line) => log.info(name, line),
    );
    _sync();
  }

  /// Stop the capture early. Ground Control keeps what it has when the
  /// first step was done.
  void stopFaceEnroll() {
    final socket = _enrollSocket;
    if (socket == null) {
      faceEnrollment.value = null;
      return;
    }
    socket.end();
  }

  void _sendEnrollFrame(VisionLook look) {
    final state = faceEnrollment.value;
    if (state != null && state.active) {
      faceEnrollment.value = state.copyWith(
        frame: look.jpeg,
        rotation: look.rotation,
        mirror: look.mirror,
      );
    }
    final sent =
        _enrollSocket?.send(
          id: look.id,
          rotation: look.rotation,
          jpeg: look.jpeg,
        ) ??
        false;
    if (!sent) {
      unawaited(
        _native(
          () => NativeMotion.visionResult({'id': look.id, 'failed': true}),
        ),
      );
    }
  }

  void _onEnrollEvent(Map<String, Object?> e) {
    final state = faceEnrollment.value;
    if (state == null) return;
    switch (e['type']) {
      case 'ready':
        faceEnrollment.value = state.copyWith(phase: FaceEnrollPhase.capturing);
      case 'progress':
        faceEnrollment.value = state.copyWith(
          phase: FaceEnrollPhase.capturing,
          step: e['step'] as String?,
          stepIndex: (e['step_index'] as num?)?.toInt(),
          steps: (e['steps'] as num?)?.toInt(),
          have: (e['have'] as num?)?.toInt(),
          need: (e['need'] as num?)?.toInt(),
          hint: e['hint'] as String?,
        );
      case 'saved':
        log.info(
          name,
          'face capture for ${state.name} saved: ${e['crops']} pictures',
        );
        _endFaceEnroll(
          state.copyWith(
            phase: FaceEnrollPhase.saved,
            crops: (e['crops'] as num?)?.toInt() ?? 0,
            complete: e['complete'] == true,
          ),
        );
      case 'error':
        if (e['id'] != null) return;
        log.warn(
          name,
          'face capture for ${state.name} not saved: ${e['code']} ${e['message'] ?? ''}',
        );
        _endFaceEnroll(
          state.copyWith(
            phase: FaceEnrollPhase.failed,
            error: '${e['code'] ?? 'lost'}',
          ),
        );
    }
  }

  /// The capture's screen covers the display and is read from a step
  /// away: the screensaver goes, and its dimmed brightness with it, and
  /// stays away until the capture ends. Only the idle clock stands still,
  /// so music and the wake word carry on.
  void _holdForEnroll(bool held) {
    unawaited(
      commands.execute('holdScreensaver', {
        'holder': 'face_enroll',
        'held': held,
      }),
    );
    if (!held || Headless.active) return;
    unawaited(() async {
      await commands.execute('stopScreensaver', const {});
      await commands.execute('bringToFront', const {});
    }());
  }

  void _endFaceEnroll(FaceEnrollState result) {
    final socket = _enrollSocket;
    _enrollSocket = null;
    if (socket != null) _holdForEnroll(false);
    unawaited(socket?.close());
    faceEnrollment.value = result;
    _enrollClear?.cancel();
    _enrollClear = Timer(const Duration(seconds: 6), () {
      if (!(faceEnrollment.value?.active ?? false)) faceEnrollment.value = null;
    });
    _sync();
  }

  void _closeVision() {
    _visionRetry?.cancel();
    _visionRetry = null;
    final hadSocket = _visionSocket != null;
    unawaited(_visionSocket?.close());
    _visionSocket = null;
    if (hadSocket) {
      unawaited(_native(() => NativeMotion.visionReady(null, null)));
    }
    _inView(null);
  }

  /// Face Recognition: who Ground Control sees, said when it changes.
  String _inViewKey = 'null|';

  /// Who Face Recognition says is at the kiosk, for the camera preview's
  /// name card. Null when nobody known is in view.
  final atKiosk = ValueNotifier<FaceInViewChanged?>(null);

  void _inView(
    Map<String, Object?>? person, [
    List<Map<String, Object?>> people = const [],
  ]) {
    final id = person?['id'] as String?;
    final everyone = [
      for (final p in people)
        if (p['id'] is String)
          (id: p['id'] as String, name: '${p['name'] ?? ''}'),
    ];
    final colors = <String, String>{
      for (final p in [...people, ?person])
        if (p['id'] is String && p['color'] is String)
          p['id'] as String: p['color'] as String,
    };
    final scores = <String, double>{
      for (final p in [...people, ?person])
        if (p['id'] is String && p['score'] is num)
          p['id'] as String: (p['score'] as num).toDouble(),
    };
    final key = '$id|${everyone.map((p) => p.id).join(',')}';
    if (key == _inViewKey) return;
    _inViewKey = key;
    if (person == null && everyone.isEmpty) {
      log.debug(name, 'nobody known in view');
      atKiosk.value = null;
      bus.publish(const FaceInViewChanged());
      return;
    }
    final others = [
      for (final p in everyone)
        if (p.id != id) p.name,
    ];
    if (person != null) {
      log.info(
        name,
        '${person['name']} is at the kiosk (${person['score']})'
        '${others.isEmpty ? '' : ', also in view: ${others.join(', ')}'}',
      );
    }
    final event = FaceInViewChanged(
      id: id,
      name: '${person?['name'] ?? ''}',
      score: (person?['score'] as num?)?.toDouble(),
      color: person?['color'] as String?,
      people: everyone,
      colors: colors,
      scores: scores,
    );
    atKiosk.value = id == null ? null : event;
    bus.publish(event);
  }

  /// One look off the analyzer: to Ground Control, or answered as failed
  /// right away when it can't go, so the analyzer can send the next one.
  void _sendVision(VisionLook look) {
    final socket = _visionSocket;
    final sent =
        !_voiceTurn &&
        socket != null &&
        socket.send(
          id: look.id,
          rotation: look.rotation,
          want: look.want,
          jpeg: look.jpeg,
          encodeMs: look.encodeMs,
          burstStart: look.burstStart,
          prewake: look.prewake,
          mirror: look.want.contains('swipes') ? look.mirror : null,
          sensitivity: look.sensitivity,
          requireLooking: look.requireLooking,
        );
    if (sent) return;
    if (!_voiceTurn) _visionDown('not connected to Ground Control');
    unawaited(
      _native(() => NativeMotion.visionResult({'id': look.id, 'failed': true})),
    );
  }

  /// Whether a face position was last reported, so a face gone is
  /// reported once and only after a face.
  bool _facePositionShown = false;

  /// Hand the largest face in view on to pages, or report it gone
  /// ([position] null).
  void _setFacePosition(FacePosition? position) {
    if (position == null && !_facePositionShown) return;
    _facePositionShown = position != null;
    bus.publish(FacePositionChanged(position));
  }

  /// Once per outage: no fallback to the models on this device, so the
  /// face and hand looks wait for Ground Control.
  void _visionDown(String why) {
    if (_visionDownSaid) return;
    _visionDownSaid = true;
    log.warn(
      name,
      'Ground Control is not answering vision looks ($why); face and hand '
      'looks wait for it',
    );
  }

  /// A native call that must never take the manager down (no plugin in
  /// tests, an Activity going away).
  Future<void> _native(Future<void> Function() call) async {
    try {
      await call();
    } catch (_) {}
  }

  void _stop() {
    _retry?.cancel();
    _retry = null;
    _retryDelay = _retryFloor;
    _boundBlind = false;
    _sessionFramed = false;
    // A session torn down under a preview (the camera switched off, a
    // tuning change) takes the preview with it: its frames are gone. So
    // does the tester's reading: the hand it described is unseen now.
    _endPreview();
    handTest.value = null;
    _closeVision();
    _setFacePosition(null);
    if (_camera == null) return;
    bus.publish(const PalmDetected(hands: 0, fingers: null));
    _camera!.cancel();
    _camera = null;
    log.info(name, 'camera off');
  }

  /// Show the camera preview (discussion #371) on the running session:
  /// hold the camera for the configured span, ask the native side to
  /// emit frames for it, and drop it all when the span ends.
  void _showPreview() {
    if (!_settings.get(defs.facePreview)) return;
    if (_camera == null || !_streamPreview) {
      // A face can only come off a session, so this is a session bound
      // before the switch was flipped (the flip restarts it, so once).
      log.debug(name, 'no preview: the session was not bound for one');
      return;
    }
    final span = Duration(
      seconds: _settings.get(defs.facePreviewSeconds).toInt().clamp(3, 10),
    );
    log.info(name, 'camera preview for ${span.inSeconds}s');
    _previewHold?.cancel();
    _previewHold = Timer(span, () {
      _previewHold = null;
      _previewOver();
      _sync();
    });
    previewComing.value = true;
    _previewWait?.cancel();
    _previewWait = Timer(previewFirstFrame, () {
      _previewWait = null;
      if (facePreview.value == null) previewComing.value = false;
    });
    unawaited(
      NativeMotion.showPreview(span).catchError((Object e) {
        log.debug(name, 'showPreview failed: $e');
      }),
    );
  }

  void _endPreview() {
    if (_previewHold == null) return;
    _previewHold!.cancel();
    _previewHold = null;
    _previewOver();
  }

  void _previewOver() {
    _previewWait?.cancel();
    _previewWait = null;
    facePreview.value = null;
    previewComing.value = false;
  }

  /// Open the hand gesture tester: see [handTest]. A session already up
  /// without hands restarts with them, the way a first mapping does.
  void startHandTest() {
    if (_handTesting) return;
    _handTesting = true;
    bus.publish(const PalmDetected(hands: 0, fingers: null));
    log.info(name, 'hand gesture tester open');
    _sync();
  }

  /// Close it: reports go back to the gestures manager, and a session
  /// that only the tester wanted ends.
  void stopHandTest() {
    if (!_handTesting) return;
    _handTesting = false;
    bus.publish(const PalmDetected(hands: 0, fingers: null));
    handTest.value = null;
    log.info(name, 'hand gesture tester closed');
    _sync();
  }

  Future<bool> _ensurePermission() async {
    if (await Permission.camera.isGranted) return true;
    return await ensureOsPermission(Permission.camera);
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _tlsSubscription?.cancel();
    await _diagnostics.dispose();
    NativeRtsp.onDemand(null);
    await _rtspAudio.dispose();
    await _rtspConfiguration;
    try {
      await NativeRtsp.configure({'enabled': false});
    } catch (_) {}
    _pauseTimer?.cancel();
    _stop();
    _previewWait?.cancel();
    facePreview.dispose();
    previewComing.dispose();
    handTest.dispose();
    cameraFailed.dispose();
    _presence.dispose();
  }
}

/// What a plugin holding the camera asked for: the analysis size and
/// `front` or `back`, or null for the Camera settings' lens.
typedef PluginCameraClaim = ({int width, int height, String? facing});

/// One reading for the hand gesture tester: hands in view and, for the
/// largest, the count and which digits are up (thumb, index, middle,
/// ring, pinky; the thumb only when it counts, on an open hand).
class HandTestReading {
  const HandTestReading({required this.hands, this.fingers, this.fingersUp});
  final int hands;
  final int? fingers;
  final List<bool>? fingersUp;
}
