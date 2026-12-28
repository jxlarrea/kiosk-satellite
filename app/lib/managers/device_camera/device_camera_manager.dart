import 'dart:async';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/headless.dart';
import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../../core/permissions.dart';
import '../settings/definitions.dart' as defs;
import '../motion/vision_support.dart';
import '../settings/settings_manager.dart';
import 'native_camera.dart';
import 'camera_resolutions.dart';

/// The device's own camera as a Home Assistant feature (discussion #72).
///
/// Deliberately granular: the master switch ([defs.cameraEnabled]) is the
/// whole feature's gate, so a kiosk that does not need the camera never
/// spends a CPU cycle or a degree of heat on it. With it on, this manager
/// captures stills — on demand (the `takeCameraSnapshot` command, reachable
/// from the ESPHome "Take snapshot" button and the remote admin) and on a timer
/// ([defs.cameraSnapshots]) — and publishes each as [CameraSnapshotTaken]
/// for the ESPHome camera entity to relay.
///
/// Nothing is held open between captures: the native side
/// (`DeviceCamera.kt`) opens the camera, takes one frame, and releases it —
/// or rides the motion detector's already-open session when the screensaver
/// has motion detection running. Livestreaming will grow out of this same
/// manager.
class DeviceCameraManager extends Manager {
  DeviceCameraManager(super.bus, super.commands, super.log, this._settings);

  final SettingsManager _settings;

  /// Whether the barcode scanner has the camera. Set by the app container.
  bool Function() scannerActive = _never;
  static bool _never() => false;

  @override
  String get name => 'device_camera';

  Timer? _timer;
  bool _capturing = false;
  bool _disposed = false;
  int _resolutionProbe = 0;
  Timer? _resolutionNormalization;

  Future<List<String>> refreshStreamResolutions() async {
    final probe = ++_resolutionProbe;
    final facing = _settings.get(defs.cameraDevice);
    final (snapshotWidth, snapshotHeight) = snapshotResolution(
      _settings.get(defs.cameraSnapshotResolution),
    );
    try {
      final capabilities = await NativeCamera.streamCapabilities({
        'camera': facing,
        'fps': _settings.get(defs.cameraRtspFps).toInt().clamp(5, 30),
        'bitrate':
            _settings.get(defs.cameraRtspBitrate).toInt().clamp(100, 8000) *
            1000,
        'snapshotWidth': snapshotWidth,
        'snapshotHeight': snapshotHeight,
      });
      if (_disposed ||
          probe != _resolutionProbe ||
          facing != _settings.get(defs.cameraDevice)) {
        return const [];
      }
      _settings.updateCameraStreamingCapabilities(capabilities);
      await _normalizeStreamResolution();
      return _settings.cameraStreamResolutions ?? const [];
    } catch (e) {
      log.debug(name, 'Camera resolutions unavailable: $e');
      return const [];
    }
  }

  Future<void> _normalizeStreamResolution() async {
    if (_disposed) return;
    // The sizes are another camera's while the USB camera picked is not
    // connected. The size saved for it stays.
    final picked = _settings.get(defs.cameraDevice);
    if (defs.cameraBaseFacing(picked) == 'external' &&
        _facings?.contains(picked) == false) {
      return;
    }
    // A backup can change the facing after the size. Wait for the whole batch.
    if (_settings.importing) {
      _resolutionNormalization?.cancel();
      _resolutionNormalization = Timer(const Duration(milliseconds: 1100), () {
        unawaited(_normalizeStreamResolution());
      });
      return;
    }
    final sizes = _settings.cameraStreamResolutions;
    if (sizes == null || sizes.isEmpty) return;
    final current = _settings.get(defs.cameraRtspResolution);
    final selected = closestCameraResolution(current, sizes);
    if (selected != current) {
      await _settings.set(defs.cameraRtspResolution, selected);
    }
  }

  /// The last motion tick (any tick, not just ones that shot): the gap
  /// since it is what defines a new motion session.
  DateTime? _lastMotionTick;

  /// Probed once, lazily. Null until the first ask.
  bool? _present;

  bool get enabled => _settings.get(defs.cameraEnabled);

  bool get _detectionSnapshotsDisabled =>
      _settings.get(defs.cameraDisableDetectionSnapshots);

  /// Whether this device has a usable camera at all. Hardware whose ROM
  /// ships no camera HAL (LineageOS ports on Echo Shows) has none, and
  /// both settings surfaces warn instead of offering switches that can
  /// only fail. Unknown (no Activity attached) counts as present, so a
  /// probe hiccup never false-alarms.
  Future<bool> cameraPresent() async {
    if (_present != null) return _present!;
    try {
      return _present = await NativeCamera.hasCamera();
    } catch (_) {
      return true;
    }
  }

  /// True once the probe has answered "no camera". Synchronous, for UI
  /// code deciding what to render; false while the answer is unknown.
  bool get cameraKnownAbsent => _present == false;

  /// The lens facings this device actually has, or null before the probe
  /// answers. A single-camera device (Echo Show 5: front only) should not
  /// be offered a Front/Back picker.
  List<String>? _facings;
  List<String>? get knownFacings => _facings;

  Future<List<String>> cameraFacings() async {
    if (_facings != null) return _facings!;
    try {
      final listed = await NativeCamera.cameras();
      // A list the native side sent meanwhile is the newer one.
      if (_facings == null) {
        _setFacings(listed.facings, labels: listed.labels);
      }
      return _facings!;
    } catch (_) {
      return const [];
    }
  }

  void _setFacings(List<String> facings, {Map<String, String>? labels}) {
    _facings = facings;
    _settings.updateCameraFacings(facings, labels: labels);
  }

  /// How long the motion session gets to take the new camera before the
  /// streaming sizes are read.
  static const _camerasSettle = Duration(seconds: 2);
  Timer? _camerasSettled;

  /// How long the other features wait for a new camera to be measured.
  static const _measureLimit = Duration(seconds: 5);
  int _camerasRound = 0;

  /// The cameras that came or went and were not told about yet.
  final _changedCameras = <String>{};

  /// The native side read the cameras again (issue #2140).
  Future<void> _camerasListed(
    List<String> facings, {
    Map<String, String>? labels,
    bool unplugged = false,
    bool replugged = false,
    bool unsupported = false,
  }) async {
    if (_disposed || Headless.active) return;
    if (unsupported && !_settings.usbCameraUnsupported) {
      log.warn(
        name,
        'a USB camera is connected, but Android on this device does not '
        'support it',
      );
    }
    _settings.updateUsbCameraUnsupported(unsupported);
    final before = _facings;
    final known = before?.toSet() ?? const <String>{};
    final now = facings.toSet();
    // Fewer cameras without one unplugged is a camera service that is slow
    // or restarting, or a closed privacy shutter. A camera seen once stays.
    if (!unplugged && !now.containsAll(known)) return;
    final changed = {
      ...now.difference(known),
      ...known.difference(now),
      if (replugged) ...{
        'external',
        for (final f in facings)
          if (defs.cameraBaseFacing(f) == 'external') f,
      },
    };
    if (changed.isEmpty) {
      if (labels != null) {
        _settings.updateCameraFacings(_facings ?? facings, labels: labels);
      }
      return;
    }
    final wasPresent = _present;
    _present = facings.isNotEmpty;
    _setFacings(facings, labels: labels);
    // The first answer this run, and nobody was told there is no camera.
    if (before == null && wasPresent != false) return;
    log.info(
      name,
      facings.isEmpty
          ? 'no camera left'
          : 'cameras changed: ${facings.join(', ')}',
    );
    _changedCameras.addAll(changed);
    final event = CamerasChanged(
      facings: facings,
      changed: {..._changedCameras},
    );
    final affected =
        enabled &&
        facings.isNotEmpty &&
        event.affects(_settings.get(defs.cameraDevice));
    final round = ++_camerasRound;
    if (affected && (replugged || !known.containsAll(now))) {
      // A camera that was just connected is measured before motion or anything
      // else opens it. Measuring keeps a slow webcam busy for many seconds
      // once it is open.
      await refreshStreamResolutions().timeout(
        _measureLimit,
        onTimeout: () => const [],
      );
      // A newer list tells about these changes too.
      if (_disposed || round != _camerasRound) return;
    }
    _changedCameras.clear();
    bus.publish(event);
    if (!affected) return;
    _camerasSettled?.cancel();
    _camerasSettled = Timer(_camerasSettle, () {
      if (!_disposed) unawaited(refreshStreamResolutions());
    });
  }

  /// The camera master switch as the rest of the app should read it: on
  /// AND backed by real hardware. A stored "on" on a camera-less device
  /// counts as off everywhere.
  bool get effectiveEnabled => enabled && _present != false;

  /// Whether the vision runtimes behind face detection and the Show
  /// fingers gesture can load on this device (issue #331: not on Android
  /// 7). Null until the bridge has answered; the sync getters below are
  /// for UI code and read false until then, so a row is never disabled
  /// on a guess.
  VisionSupport? _vision;

  Future<VisionSupport> visionSupport() async {
    final probed = _vision ??= await VisionSupport.probe();
    return VisionSupport(
      faces: _remoteFaces || probed.faces,
      hands: _remoteHands || probed.hands,
      hint: probed.hint,
    );
  }

  /// Vision Match: a feature on Ground Control works here whether or not
  /// its runtime can load.
  bool get _visionMatch =>
      _settings.get(defs.visionMatchEnabled) &&
      _settings.get(defs.groundControlEnabled);
  bool get _remoteFaces =>
      _visionMatch && _settings.get(defs.visionMatchFaceDetection);
  bool get _remoteHands =>
      _visionMatch && _settings.get(defs.visionMatchHandGestures);

  bool get facesKnownUnsupported => !_remoteFaces && _vision?.faces == false;
  bool get handsKnownUnsupported => !_remoteHands && _vision?.hands == false;

  /// The reason to show under a disabled face or hand row.
  String? get visionHint => _vision?.hint;

  @override
  Future<void> init() async {
    await _migrateLegacyMotionCamera();

    // A device without a screen has no camera features, so it is treated
    // as having no camera, and the probes stay off: the vision probe alone
    // loads two native inference libraries on older Android.
    if (Headless.active) {
      _present = false;
      _facings = const [];
    } else {
      // Probe early so the settings surfaces and the ESPHome catalog have
      // the answer by the time they ask. Unawaited: with no Activity yet
      // the probe simply resolves later, on the first ask that finds one.
      NativeCamera.onCamerasListed(_camerasListed);
      unawaited(cameraPresent());
      unawaited(cameraFacings());
      unawaited(visionSupport());
    }

    // The sizes only feed the streaming rows under the camera switch, and
    // turning the camera on probes them, so a device with the camera off
    // never touches it.
    bus.on<ActivityAttached>().listen((_) {
      if (!_disposed && enabled) unawaited(refreshStreamResolutions());
    });

    bus.on<SettingChanged>().listen((e) {
      if (_disposed) return;
      if (!e.key.startsWith('camera.')) return;
      if (e.key == defs.cameraDevice.key ||
          e.key == defs.cameraRtspFps.key ||
          e.key == defs.cameraRtspBitrate.key ||
          e.key == defs.cameraSnapshotResolution.key) {
        _settings.updateCameraStreamingCapabilities(null);
        unawaited(refreshStreamResolutions());
      } else if (e.key == defs.cameraRtspAnalysis.key) {
        _settings.refreshCameraStreamingMode();
        unawaited(_normalizeStreamResolution());
      } else if (e.key == defs.cameraRtspResolution.key) {
        unawaited(_normalizeStreamResolution());
      } else if (e.key == defs.cameraEnabled.key && e.value == true) {
        unawaited(refreshStreamResolutions());
      }
      // This switch only gates detection captures. Changing it must not
      // restart the continuous timer and take an immediate snapshot.
      if (e.key == defs.cameraDisableDetectionSnapshots.key) return;
      // Turning the feature on asks for the camera up front, like motion
      // detection used to, so the first capture does not stall on a prompt.
      if (e.key == defs.cameraEnabled.key && e.value == true) {
        unawaited(_ensurePermission());
      }
      // The facing flipped (settings UI, remote admin, the HA select):
      // refresh the retained frame so the camera entity shows what the
      // new camera sees, not the last frame from the old one (issue
      // #296). Settled, not immediate: motion detection restarts on this
      // same change, and a capture fired into that rebind loses the race.
      if (e.key == defs.cameraDevice.key && enabled) {
        unawaited(_settledSnapshot('facing-change'));
      }
      _syncTimer();
    });

    // Motion refreshes the picture: the tick that wakes the screensaver is
    // someone stepping up to the kiosk, which is exactly the moment worth
    // having on the Home Assistant camera. One snapshot per motion session,
    // mirroring the motion sensor entity: a tick only counts as an arrival if
    // the sensor's Clear after window has passed without motion. Someone
    // staying in frame keeps the sensor on Detected and updates nothing —
    // without the session gate, the always-on sensor leg turned sustained
    // motion into a JPEG hose.
    bus.on<MotionDetected>().listen((_) {
      if (!enabled || _detectionSnapshotsDisabled) return;
      final now = DateTime.now();
      final last = _lastMotionTick;
      _lastMotionTick = now;
      final clear = Duration(
        seconds: _settings.get(defs.motionSensorOffDelay).toInt().clamp(1, 300),
      );
      if (last != null && now.difference(last) < clear) return;
      unawaited(_settledSnapshot('motion', detection: true));
    });

    commands.register(
      Command(
        name: 'hasDeviceCamera',
        description: 'Whether this device has a usable camera.',
        handler: (_) async => CommandResult.ok(await cameraPresent()),
      ),
    );

    commands.register(
      Command(
        name: 'getCameraFacings',
        description:
            "The camera facings this device has, e.g. ['front'] on "
            'single-camera hardware. A USB camera is external. The remote '
            'admin hides the picker when there is no choice to make.',
        handler: (_) async => CommandResult.ok(await cameraFacings()),
      ),
    );

    commands.register(
      Command(
        name: 'getCameraStreamResolutions',
        description:
            'Streaming sizes supported by the camera, encoder and selected analysis mode.',
        handler: (_) async =>
            CommandResult.ok(await refreshStreamResolutions()),
      ),
    );

    commands.register(
      Command(
        name: 'getVisionSupport',
        description:
            'Whether face detection and hand gestures can run on this '
            'device ({faces, hands, hint}); the remote admin disables '
            'their rows with the hint where they cannot.',
        handler: (_) async =>
            CommandResult.ok((await visionSupport()).toJson()),
      ),
    );

    commands.register(
      Command(
        name: 'takeCameraSnapshot',
        description:
            'Capture a still from the device camera and publish it to the '
            'Home Assistant camera entity.',
        handler: (_) => _snapshot(),
      ),
    );

    if (!Headless.active && enabled) await refreshStreamResolutions();
    _syncTimer();
  }

  /// One-time carry-over from before the Camera section existed: motion
  /// detection used to own the camera choice, so a device that had it on
  /// keeps working after the update (camera enabled, same camera) instead
  /// of silently going dark.
  Future<void> _migrateLegacyMotionCamera() async {
    if (_settings.internal('camera.migrated').isNotEmpty) return;
    if (_settings.get(defs.screensaverDismissOnMotion)) {
      await _settings.set(defs.cameraEnabled, true);
      final legacy = _settings.get(defs.motionCamera);
      if (legacy != _settings.get(defs.cameraDevice)) {
        await _settings.set(defs.cameraDevice, legacy);
      }
      log.info(
        name,
        'migrated motion detection to the Camera section '
        '(camera on, $legacy)',
      );
    }
    await _settings.setInternal('camera.migrated', '1');
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = null;
    if (!enabled || !_settings.get(defs.cameraSnapshots)) return;
    final seconds = _settings
        .get(defs.cameraSnapshotInterval)
        .toInt()
        .clamp(5, 300);
    log.info(name, 'continuous snapshots every ${seconds}s');
    _timer = Timer.periodic(
      Duration(seconds: seconds),
      (_) => unawaited(_snapshot()),
    );
    // The first frame should not be a whole interval away.
    unawaited(_snapshot());
  }

  /// One capture after a second's grace, for triggers that race a camera
  /// session teardown. The motion tick that triggers a snapshot also
  /// dismisses the screensaver, which tears the motion camera session down
  /// within milliseconds — a capture fired immediately always loses that
  /// race ("Camera is closed"). So wait the teardown out and take one
  /// clean frame on the idle open-capture-close path; whoever tripped the
  /// motion is still in front of the kiosk a second later. A facing change
  /// rides the same grace: motion detection rebinds onto the new camera at
  /// the same moment.
  Future<void> _settledSnapshot(String why, {bool detection = false}) async {
    await Future<void>.delayed(const Duration(seconds: 1));
    if (detection && _detectionSnapshotsDisabled) return;
    final result = await _snapshot(detection: detection);
    if (!result.ok) log.warn(name, '$why snapshot failed: ${result.error}');
  }

  Future<CommandResult> _snapshot({bool detection = false}) async {
    final (jpeg, failure) = await _capture(detection: detection);
    if (jpeg == null) return failure!;
    bus.publish(CameraSnapshotTaken(jpeg: jpeg));
    return CommandResult.ok({'bytes': jpeg.length});
  }

  /// A still for the ONVIF snapshot URI while no viewer is streaming
  /// (issue #1506). It goes through the same checks as every other capture
  /// and leaves the Home Assistant camera entity alone.
  Future<Uint8List> onvifStill() async {
    final (jpeg, failure) = await _capture();
    if (jpeg == null) throw StateError(failure?.error ?? 'Capture failed.');
    return jpeg;
  }

  /// One frame, or why there is none.
  Future<(Uint8List?, CommandResult?)> _capture({
    bool detection = false,
  }) async {
    CommandResult fail(String error) => CommandResult.fail(error);
    if (!enabled) {
      return (null, fail('The camera is disabled in the Camera settings.'));
    }
    if (scannerActive()) {
      return (null, fail('The camera is busy with a barcode scan.'));
    }
    // Timer ticks and entity button presses can overlap a capture still in
    // flight; the native side would refuse anyway, this keeps it quiet.
    if (_capturing) {
      return (null, fail('A snapshot is already in progress.'));
    }
    if (!await Permission.camera.isGranted) {
      log.warn(name, 'camera permission not granted; snapshot skipped');
      return (null, fail('Camera permission not granted.'));
    }
    // The setting can change while permission or the native camera is
    // answering. Check before capture and before publishing its result.
    if (detection && _detectionSnapshotsDisabled) {
      return (null, fail('Detection snapshots are disabled.'));
    }
    _capturing = true;
    try {
      final (width, height) = snapshotResolution(
        _settings.get(defs.cameraSnapshotResolution),
      );
      // The native side carries its own watchdog; this one backstops it so
      // a wedged platform call can never pin _capturing until app restart.
      final jpeg = await NativeCamera.snapshot(
        camera: _settings.get(defs.cameraDevice),
        rotation: defs.cameraRotationDegrees(
          _settings.get(defs.cameraRotation),
        ),
        width: width,
        height: height,
      ).timeout(const Duration(seconds: 30));
      if (jpeg == null || jpeg.isEmpty) {
        return (null, fail('The camera returned no image.'));
      }
      if (detection && _detectionSnapshotsDisabled) {
        return (null, fail('Detection snapshots are disabled.'));
      }
      return (jpeg, null);
    } on TimeoutException {
      log.warn(name, 'snapshot timed out');
      return (null, fail('The camera did not answer in time.'));
    } on PlatformException catch (e) {
      log.warn(name, 'snapshot failed: ${e.message}');
      return (null, fail('Snapshot failed: ${e.message}'));
    } on MissingPluginException {
      // The cached engine outlives the Activity; without one there is no
      // camera to open (and no screen anybody is pointing it at).
      log.warn(name, 'snapshot unavailable: no Activity attached');
      return (
        null,
        fail('The camera is unavailable while the app is in the background.'),
      );
    } finally {
      _capturing = false;
    }
  }

  Future<bool> _ensurePermission() async {
    if (await Permission.camera.isGranted) return true;
    return await ensureOsPermission(Permission.camera);
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    NativeCamera.onCamerasListed(null);
    _camerasSettled?.cancel();
    _resolutionNormalization?.cancel();
    _timer?.cancel();
    _timer = null;
  }
}
