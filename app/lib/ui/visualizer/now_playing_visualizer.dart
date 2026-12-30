import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../app_container.dart';
import '../../core/events.dart';
import '../../core/lifecycle.dart';
import '../../managers/sendspin/visualizer_manager.dart';
import '../../managers/settings/definitions.dart' as defs;
import 'halo.dart';
import 'palette.dart';
import 'plugin_visualizer.dart';
import 'ridge.dart';
import 'scene.dart';
import 'visualizer_marks.dart';

/// The model that draws a built-in visualizer.
VisualizerModel visualizerModel(String style) =>
    style == 'ridge' ? RidgeModel() : HaloModel();

/// The music visualizer behind Now Playing's words and buttons, over the
/// blurred album art. It fills the view and draws in the room the layout
/// marked in [marks].
class NowPlayingVisualizer extends StatefulWidget {
  const NowPlayingVisualizer({
    super.key,
    required this.container,
    required this.marks,
    required this.art,
    required this.layout,
    required this.panel,
  });

  final AppContainer container;
  final VisualizerMarks marks;

  /// The album art, null while there is none.
  final Uint8List? art;

  /// `vertical`, `horizontal` or `art_only`, and `lyrics`, `queue` or null,
  /// for a plugin that draws them differently.
  final String layout;
  final String? panel;

  @override
  State<NowPlayingVisualizer> createState() => _NowPlayingVisualizerState();
}

class _NowPlayingVisualizerState extends State<NowPlayingVisualizer>
    with WidgetsBindingObserver {
  AppContainer get c => widget.container;

  /// Where it draws now, null until the first layout.
  final _scene = ValueNotifier<VisualizerScene?>(null);

  /// Whether anyone can see it.
  final _shown = ValueNotifier<bool>(false);
  bool _screenOn = true;
  bool _attached = false;
  bool _measureQueued = false;
  BoxConstraints? _lastConstraints;
  final _subs = <StreamSubscription<Object?>>[];
  List<Color> _colors = defaultVisualizerColors;
  Uint8List? _colorsOf;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.marks.addListener(_scheduleMeasure);
    c.screensaver.renderPaused.addListener(_onShown);
    _subs
      ..add(
        c.bus.on<ScreenStateChanged>().listen((e) {
          _screenOn = e.on;
          _onShown();
        }),
      )
      ..add(
        c.bus.on<SettingChanged>().listen((e) {
          if (e.key == defs.sendspinVisualizerColors.key ||
              e.key == defs.sendspinVisualizerColor.key) {
            _colorsOf = null;
            unawaited(_readColors());
          } else if (e.key == defs.sendspinVisualizerIntensity.key) {
            _measure();
          }
        }),
      );
    _onShown();
    unawaited(_readColors());
    _scheduleMeasure();
  }

  @override
  void didUpdateWidget(NowPlayingVisualizer old) {
    super.didUpdateWidget(old);
    if (!identical(old.marks, widget.marks)) {
      old.marks.removeListener(_scheduleMeasure);
      widget.marks.addListener(_scheduleMeasure);
    }
    if (!identical(old.art, widget.art)) unawaited(_readColors());
    _scheduleMeasure();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.marks.removeListener(_scheduleMeasure);
    c.screensaver.renderPaused.removeListener(_onShown);
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    if (_attached) scheduleMicrotask(c.visualizer.detach);
    _scene.dispose();
    _shown.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _onShown();

  void _onShown() {
    _shown.value =
        _screenOn && Lifecycle.onScreen && !c.screensaver.renderPaused.value;
    if (_shown.value == _attached) return;
    _attached = _shown.value;
    // The manager may turn the visualizer off over it, which is no change
    // to make while the view is being built.
    scheduleMicrotask(_attached ? c.visualizer.attach : c.visualizer.detach);
  }

  Future<void> _readColors() async {
    if (c.settings.get(defs.sendspinVisualizerColors) == 'custom') {
      final parts = c.settings
          .get(defs.sendspinVisualizerColor)
          .split(',')
          .map((v) => int.tryParse(v.trim())?.clamp(0, 255) ?? 255)
          .toList();
      _setColors(
        parts.length == 3
            ? visualizerColorsFrom(
                Color.fromARGB(255, parts[0], parts[1], parts[2]),
              )
            : defaultVisualizerColors,
      );
      return;
    }
    final art = widget.art;
    if (art == null) return _setColors(defaultVisualizerColors);
    if (identical(art, _colorsOf)) return;
    _colorsOf = art;
    List<Color> colors;
    try {
      colors = await visualizerColorsOf(art);
    } catch (_) {
      colors = defaultVisualizerColors;
    }
    if (mounted && identical(art, _colorsOf)) _setColors(colors);
  }

  void _setColors(List<Color> colors) {
    _colors = colors;
    if (mounted) _measure();
  }

  /// Measures after layout whenever a mark, the view's size or Now Playing's
  /// state changes, avoiding a post-frame matrix walk on every audio frame.
  void _scheduleMeasure() {
    if (_measureQueued) return;
    _measureQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureQueued = false;
      if (mounted) _measure();
    });
  }

  void _measure() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || box.size.isEmpty) return;
    final bounds = Offset.zero & box.size;
    final focus = widget.marks.rectOf(VisualizerPlace.focus, box) ?? bounds;
    final cover = widget.marks.rectOf(VisualizerPlace.cover, box);
    final intensity =
        c.settings.get(defs.sendspinVisualizerIntensity).toDouble() / 100;
    final now = _scene.value;
    if (now != null &&
        now.bounds == bounds &&
        _near(now.focus, focus) &&
        _near(now.cover, cover) &&
        now.intensity == intensity &&
        identical(now.colors, _colors)) {
      return;
    }
    _scene.value = VisualizerScene(
      bounds: bounds,
      focus: focus,
      cover: cover,
      colors: _colors,
      intensity: intensity,
    );
  }

  static bool _near(Rect? a, Rect? b) =>
      a == b ||
      (a != null &&
          b != null &&
          (a.left - b.left).abs() < .25 &&
          (a.top - b.top).abs() < .25 &&
          (a.right - b.right).abs() < .25 &&
          (a.bottom - b.bottom).abs() < .25);

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints != _lastConstraints) {
            _lastConstraints = constraints;
            _scheduleMeasure();
          }
          return ValueListenableBuilder(
            valueListenable: c.visualizer.revision,
            builder: (context, _, _) {
              final style = c.visualizer.style;
              final plugin = c.visualizer.pluginStyle;
              return plugin == null
                  ? _BuiltIn(
                      key: ValueKey(style),
                      container: c,
                      model: () => visualizerModel(style),
                      scene: _scene,
                      shown: _shown,
                      pulse: widget.marks.pulse,
                    )
                  : PluginVisualizer(
                      key: ValueKey((
                        style,
                        plugin['session'],
                        plugin['generation'],
                      )),
                      container: c,
                      plugin: plugin,
                      scene: _scene,
                      shown: _shown,
                      art: widget.art,
                      layout: widget.layout,
                      panel: widget.panel,
                    );
            },
          );
        },
      ),
    ),
  );
}

/// Halo or Ridge, moved by the frames that arrive. With no sound left it
/// settles and then draws nothing new.
class _BuiltIn extends StatefulWidget {
  const _BuiltIn({
    super.key,
    required this.container,
    required this.model,
    required this.scene,
    required this.shown,
    required this.pulse,
  });

  final AppContainer container;
  final VisualizerModel Function() model;
  final ValueListenable<VisualizerScene?> scene;
  final ValueListenable<bool> shown;
  final ValueNotifier<double> pulse;

  @override
  State<_BuiltIn> createState() => _BuiltInState();
}

class _BuiltInState extends State<_BuiltIn> {
  late final VisualizerModel _model = widget.model();
  final _drawn = _Repaint();
  late final Listenable _repaint = Listenable.merge([_drawn, widget.scene]);
  late final _ModelPainter _painter = _ModelPainter(
    _model,
    widget.scene,
    _repaint,
  );
  VisualizerSound? _sound;
  final _clock = Stopwatch()..start();
  Duration _last = Duration.zero;
  Duration _heard = Duration.zero;
  Timer? _watch;
  Timer? _settling;
  bool _active = false;
  final _pace = FramePace();

  @override
  void initState() {
    super.initState();
    widget.shown.addListener(_onShown);
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    _onShown();
  }

  @override
  void dispose() {
    widget.shown.removeListener(_onShown);
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _sound?.close();
    _watch?.cancel();
    _settling?.cancel();
    _drawn.dispose();
    // The cover goes back to its size once this build is over.
    final pulse = widget.pulse;
    scheduleMicrotask(() {
      try {
        pulse.value = 1;
      } catch (_) {
        // Gone with the view.
      }
    });
    super.dispose();
  }

  void _onShown() {
    if (widget.shown.value) {
      _sound ??= widget.container.visualizer.listen(
        (data) => _onSound(data as SoundFrame),
        fps: _pace.fps,
      );
    } else {
      _sound?.close();
      _sound = null;
      _stopTimers();
    }
  }

  void _stopTimers() {
    _active = false;
    _watch?.cancel();
    _watch = null;
    _settling?.cancel();
    _settling = null;
  }

  void _onSound(SoundFrame frame) {
    if (!mounted) return;
    _heard = _clock.elapsed;
    _active = true;
    if (_settling != null) {
      _settling!.cancel();
      _settling = null;
    }
    _advance(frame);
    _watch ??= Timer.periodic(const Duration(milliseconds: 200), _checkSilence);
  }

  void _checkSilence(Timer timer) {
    if (!mounted || !_active) {
      timer.cancel();
      _watch = null;
      return;
    }
    if (_clock.elapsed - _heard < const Duration(milliseconds: 200)) return;
    timer.cancel();
    _watch = null;
    _settling ??= Timer.periodic(const Duration(milliseconds: 33), _settle);
  }

  void _advance(SoundFrame frame) {
    final now = _clock.elapsed;
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, .1);
    _last = now;
    _model.advance(dt, frame);
    final nextPulse = _model.pulse;
    final curPulse = widget.pulse.value;
    if ((nextPulse - curPulse).abs() >= .0015 ||
        (nextPulse == 1 && curPulse != 1)) {
      widget.pulse.value = nextPulse;
    }
    _drawn.now();
  }

  /// The sound stopped arriving: what is on screen still comes to rest.
  void _settle(Timer timer) {
    if (_clock.elapsed - _heard < const Duration(milliseconds: 200)) return;
    if (_model.atRest) {
      _stopTimers();
      if (widget.pulse.value != 1) widget.pulse.value = 1;
      return;
    }
    _advance(SoundFrame.silent());
  }

  void _onTimings(List<FrameTiming> timings) {
    if (_sound == null || !_active) return;
    for (final t in timings) {
      if (_pace.add(t.buildDuration, t.rasterDuration)) {
        _sound?.setRate(_pace.fps);
      }
    }
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(size: Size.infinite, painter: _painter),
  );
}

class _Repaint extends ChangeNotifier {
  void now() => notifyListeners();
}

class _ModelPainter extends CustomPainter {
  _ModelPainter(this.model, this.scene, Listenable repaint)
    : super(repaint: repaint);

  final VisualizerModel model;
  final ValueListenable<VisualizerScene?> scene;

  @override
  void paint(Canvas canvas, Size size) {
    final scene = this.scene.value;
    if (scene == null) return;
    canvas.clipRect(Offset.zero & size);
    model.paint(canvas, scene);
  }

  @override
  bool shouldRepaint(_ModelPainter old) =>
      old.model != model || old.scene != scene;
}

/// How many frames a second the device draws with time to spare: 60, 30 or
/// 20. It goes by the typical frame, so a cover that loads or a view that
/// fades in does not count. After a steady stretch it tries a faster one
/// again. Each time that fails it waits twice as long: a visualizer that
/// keeps switching looks worse than a slower one.
class FramePace {
  static const _sample = 45;
  int fps = 60;
  final _spent = <int>[];
  int _slow = 0;
  double _steady = 0;
  double _patience = 5;

  /// Whether [fps] changed with this frame.
  bool add(Duration build, Duration raster) {
    _spent.add(max(build.inMicroseconds, raster.inMicroseconds));
    if (_spent.length < _sample) return false;
    _spent.sort();
    final each = _spent[_sample ~/ 2] / 1000;
    _spent.clear();
    final fits = each > 22
        ? 20
        : each > 10
        ? 30
        : 60;
    if (fits < fps) {
      _steady = 0;
      if (++_slow < 2) return false;
      _slow = 0;
      fps = fits;
      _patience *= 2;
      return true;
    }
    _slow = 0;
    if (fits == fps) {
      _steady = 0;
      return false;
    }
    _steady += _sample / fps;
    if (_steady < _patience) return false;
    _steady = 0;
    fps = fps == 20 ? 30 : 60;
    return true;
  }
}
