import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../flashlight/flashlight_manager.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';

/// The screen light while it shows: how opaque it gets and how long it
/// takes to get there.
@immutable
class FaceLightScreen {
  const FaceLightScreen({required this.opacity, required this.fade});

  final double opacity;
  final Duration fade;
}

/// Screensaver > Face Detection > Face light: a light for a face that is
/// too dark to recognize.
///
/// Ground Control decides when a light would help: a face looking at the
/// kiosk, close, dark and partly matching someone enrolled that still has
/// no name after a second (`light` on a face look's answer, see
/// VisionMatchSocket). Motion, someone passing by, a face far away, a face
/// turned away and a guest never ask for it. The motion manager passes
/// that on with [wanted] and every face look with [look].
///
/// The light is the screen light or the camera flashlight
/// ([defs.screensaverFaceLightSource]):
/// - The screen light is a white view over the screensaver that fades in
///   over [defs.screensaverFaceLightFade] up to
///   [defs.screensaverFaceLightBrightness] of the panel's brightness. It
///   only shows while a screensaver does: a dashboard on screen already
///   lights the face and must not be covered. The panel is raised to that
///   level for the light when it is under it (a Black screensaver holds it
///   at zero) and handed back after. A panel already brighter stays as it
///   is and the view stops at the opacity that gives the same light.
/// - The flashlight is borrowed from the flashlight manager and goes back
///   to what its setting says.
///
/// The light goes off when someone is named, when no face has looked at
/// the kiosk for [away], when the screensaver goes (screen light) and
/// after [maxOn] at the latest. It then stays off for [cooldown], so a
/// face that never gets a name does not make it blink.
///
/// A touch on a screensaver only chosen people dismiss turns it on as well
/// when the camera's frame is dark ([touched]): in a room that dark the
/// face detector may see no face at all, so Ground Control has nothing to
/// ask for a light for, and the touch says someone is there. That light
/// waits for its first face before [away] counts.
///
/// While the light is on, [keepLooking] keeps the camera's face looks
/// going every [lookSpan]: the light fading in is a change the motion gate
/// rejects as lighting, so without it no look would see the lit face.
///
/// The `faceLightPreview` command turns the light on as it is set for
/// [maxOn], to see its brightness and its fade without a dark face.
class FaceLight extends Manager {
  FaceLight(
    super.bus,
    super.commands,
    super.log,
    this._settings,
    this._flashlight,
  );

  final SettingsManager _settings;
  final FlashlightManager _flashlight;

  /// The longest the light stays on.
  static const maxOn = Duration(seconds: 8);

  /// The light goes off when no face has looked at the kiosk this long.
  static const away = Duration(milliseconds: 2500);

  /// How long the light stays off after it was on.
  static const cooldown = Duration(seconds: 60);

  /// How often the face looks are asked to go on while the light is on.
  static const lookSpan = Duration(seconds: 2);

  /// Asks the camera for [lookSpan] more of face looks with nothing
  /// moving. Set by the motion manager.
  void Function()? keepLooking;

  /// How long the screen light takes to fade out.
  static const fadeOut = Duration(milliseconds: 400);

  /// The lowest opacity the screen light is worth showing at.
  static const _minOpacity = 0.05;

  @override
  String get name => 'face_light';

  /// The screen light to draw, or null. FaceLightOverlay on the kiosk
  /// screen follows it.
  final screen = ValueNotifier<FaceLightScreen?>(null);

  /// The light that is on (`screen` or `flashlight`), or null.
  String? get source => _source;
  String? _source;

  /// Whether the light is in its [cooldown].
  bool get resting => _rest != null;

  bool _starting = false;
  bool _preview = false;
  bool _screensaver = false;
  bool _panelHeld = false;
  Timer? _off;
  Timer? _looks;
  Timer? _away;
  Timer? _rest;
  Timer? _release;
  final _subscriptions = <StreamSubscription<Object?>>[];

  @override
  Future<void> init() async {
    // No flash, no choice: the screen light is the light.
    if (!_flashlight.present) {
      defs.deviceHiddenKeys.add(defs.screensaverFaceLightSource.key);
    }
    commands.register(
      Command(
        name: 'faceLightPreview',
        description:
            'Turn the face light on as it is set for a few seconds, to see '
            'its brightness and its fade: the screen light or the flashlight.',
        handler: (_) async {
          final source = await _turnOn(preview: true);
          return source == null
              ? const CommandResult.fail(
                  'The face light is already on or an alarm holds the screen.',
                )
              : CommandResult.ok({'light': source});
        },
      ),
    );
    _subscriptions
      ..add(
        bus.on<FaceInViewChanged>().listen((e) {
          if (e.id != null) unawaited(_end('someone was recognized'));
        }),
      )
      ..add(
        bus.on<ScreensaverStateChanged>().listen((e) {
          _screensaver = e.active;
          if (!e.active && _source == 'screen' && !_preview) {
            unawaited(_end('the screensaver went'));
          }
        }),
      )
      ..add(
        bus.on<SettingChanged>().listen((e) {
          if (e.key == defs.screensaverFaceLight.key && e.value != true) {
            unawaited(_end('turned off'));
          }
        }),
      );
  }

  /// Ground Control says a light would help name the face looking at the
  /// kiosk. Answers the light that came on for it (`screen` or
  /// `flashlight`), or null when none did: one is on, it is resting, the
  /// setting is off or the screen light has no screensaver to show over.
  Future<String?> wanted() async {
    if (resting || !_settings.get(defs.screensaverFaceLight)) return null;
    return _turnOn();
  }

  /// Someone touched a screensaver only chosen people dismiss in a dark
  /// room. Answers the light that came on, as [wanted] does. A touch is
  /// asked for, so the rest after an earlier light does not hold it back.
  Future<String?> touched() async {
    if (!_settings.get(defs.screensaverFaceLight)) return null;
    return _turnOn(touch: true);
  }

  /// Turn the light on. A [preview] shows it whatever is on screen and
  /// with nobody looking, for [maxOn]. After a [touch] there may be no face
  /// in view yet: [away] counts from the first one.
  Future<String?> _turnOn({bool preview = false, bool touch = false}) async {
    if (_source != null || _starting) return null;
    final flashlight =
        _flashlight.present &&
        _settings.get(defs.screensaverFaceLightSource) == 'flashlight';
    if (!flashlight && !_screensaver && !preview) return null;
    _starting = true;
    try {
      final lit = flashlight
          ? await _flashlight.hold(true)
          : await _lightScreen();
      if (!lit) return null;
    } finally {
      _starting = false;
    }
    final source = flashlight ? 'flashlight' : 'screen';
    _source = source;
    _preview = preview;
    _off = Timer(maxOn, () => unawaited(_end('its time was up')));
    if (!preview && !touch) _away = Timer(away, _nobodyLooking);
    if (!preview) {
      keepLooking?.call();
      _looks = Timer.periodic(lookSpan, (_) => keepLooking?.call());
    }
    log.info(
      name,
      '${preview
          ? 'a preview'
          : touch
          ? 'touched in the dark'
          : 'a face is too dark to recognize'}: the '
      '${flashlight ? 'flashlight' : 'screen light'} is on',
    );
    return source;
  }

  /// A face look came back, with a face looking at the kiosk or without.
  void look({required bool facing}) {
    if (_source == null || !facing || _preview) return;
    _away?.cancel();
    _away = Timer(away, _nobodyLooking);
  }

  void _nobodyLooking() => unawaited(_end('nobody is looking at the kiosk'));

  Future<bool> _lightScreen() async {
    final target = _settings
        .get(defs.screensaverFaceLightBrightness)
        .toDouble()
        .clamp(0.05, 1.0);
    final fade = Duration(
      milliseconds: (_settings.get(defs.screensaverFaceLightFade) * 1000)
          .round(),
    );
    final read = await commands.execute('getBrightness', const {'panel': true});
    final panel = (read.data as num?)?.toDouble();
    var opacity = 1.0;
    if (panel != null && panel >= target) {
      // Bright enough already: the view stops where it gives the same
      // light as a full one at the brightness asked for.
      opacity = (target / panel).clamp(_minOpacity, 1.0);
    } else {
      _release?.cancel();
      _release = null;
      final held = await commands.execute('faceLightBrightness', {
        'level': target,
      });
      // An alarm has the panel: its sunrise is light enough.
      if (!held.ok) return false;
      _panelHeld = true;
    }
    screen.value = FaceLightScreen(opacity: opacity, fade: fade);
    return true;
  }

  Future<void> _end(String why) async {
    final source = _source;
    if (source == null) return;
    _source = null;
    _off?.cancel();
    _away?.cancel();
    _looks?.cancel();
    _off = _away = _looks = null;
    // A preview is not a use: the next dark face still gets its light.
    if (!_preview) {
      _rest?.cancel();
      _rest = Timer(cooldown, () => _rest = null);
    }
    _preview = false;
    log.info(name, 'the face light is off: $why');
    if (source == 'flashlight') {
      await _flashlight.hold(false);
      return;
    }
    screen.value = null;
    if (!_panelHeld) return;
    // The panel goes back once the view has faded, so the light does not
    // cut off.
    _release?.cancel();
    _release = Timer(fadeOut, () => unawaited(_releasePanel()));
  }

  Future<void> _releasePanel() async {
    _release = null;
    if (!_panelHeld) return;
    _panelHeld = false;
    await commands.execute('faceLightBrightness', const {'level': null});
  }

  @override
  Future<void> dispose() async {
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _off?.cancel();
    _away?.cancel();
    _looks?.cancel();
    _rest?.cancel();
    _release?.cancel();
    if (_source == 'flashlight') await _flashlight.hold(false);
    _source = null;
    screen.value = null;
    await _releasePanel();
  }
}
