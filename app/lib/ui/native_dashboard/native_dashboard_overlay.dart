import 'dart:async';

import 'dashboard_skins.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../app_container.dart';
import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_editing.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../../l10n/messages.dart';
import '../compass/compass_touch_claims.dart';
import '../theme.dart';
import '../toast.dart';
import 'dashboard_cards.dart';
import 'dashboard_editor.dart';
import 'dashboard_layout.dart';
import 'dock_widgets.dart';
import 'dashboard_theme.dart';
import 'glass_material.dart';
import 'holder_cards.dart';
import 'skins_worn.dart';
import 'texture_view.dart';

export '../../managers/native_dashboards/native_dashboard_manager.dart'
    show screensaverHidesDashboard;

/// A native dashboard over the kiosk, shown while
/// [NativeDashboardManager.current] holds one. Opened by a `ks://dashboard`
/// link or the `openNativeDashboard` command.
///
/// Under Compass, dashboards placed in the layout stay mounted offstage (up
/// to [compassWarmLimit]) once visited, with their tickers off, so swiping
/// away and back keeps their built cards, skin textures and live entity
/// subscriptions intact.
class NativeDashboardOverlay extends StatefulWidget {
  const NativeDashboardOverlay({super.key, required this.container});

  final AppContainer container;

  @override
  State<NativeDashboardOverlay> createState() => _NativeDashboardOverlayState();
}

class _WarmDashboard {
  _WarmDashboard({
    required this.id,
    required this.dashboard,
    required String? initialView,
    required this.onLocalViewChanged,
  }) : viewPath = ValueNotifier<String?>(initialView) {
    viewPath.addListener(_changed);
  }

  final String id;
  NativeDashboard dashboard;
  final ValueNotifier<String?> viewPath;
  final void Function(String id, String? path) onLocalViewChanged;

  void _changed() => onLocalViewChanged(id, viewPath.value);

  void dispose() {
    viewPath.removeListener(_changed);
    viewPath.dispose();
  }
}

class _NativeDashboardOverlayState extends State<NativeDashboardOverlay> {
  NativeDashboardManager get _m => widget.container.nativeDashboards;

  final List<_WarmDashboard> _entries = [];
  late final Listenable _watched = Listenable.merge([
    _m.current,
    _m.viewPath,
    _m.dashboards,
    _m.editor,
    _m.compassPath,
    _m.compassKeptPaths,
  ]);

  int get _warmLimit => _m.smallDevice ? 1 : 2;

  @override
  void initState() {
    super.initState();
    _syncEntries();
    _watched.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(NativeDashboardOverlay old) {
    super.didUpdateWidget(old);
    if (old.container != widget.container) {
      _watched.removeListener(_onChanged);
      for (final e in _entries) {
        e.dispose();
      }
      _entries.clear();
      _syncEntries();
      _watched.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    _watched.removeListener(_onChanged);
    for (final e in _entries) {
      e.dispose();
    }
    _entries.clear();
    super.dispose();
  }

  void _onLocalViewChanged(String id, String? path) {
    if (_m.current.value?.id == id && _m.viewPath.value != path) {
      _m.viewPath.value = path;
    }
  }

  void _onChanged() {
    _syncEntries();
    if (mounted) setState(() {});
  }

  void _syncEntries() {
    final stored = _m.dashboards.value;
    final active = _m.current.value;
    final keptPaths = _m.compassKeptPaths.value;
    final keptSet = keptPaths.toSet();
    final centerPath = keptPaths.isEmpty ? null : keptPaths.first;

    // Refresh stored definitions and drop deleted or unkept offstage entries.
    for (var i = _entries.length - 1; i >= 0; i--) {
      final entry = _entries[i];
      final latest = active?.id == entry.id ? active! : stored[entry.id];
      if (latest == null ||
          (active?.id != entry.id && !keptSet.contains(latest.path))) {
        _entries.removeAt(i).dispose();
      } else {
        entry.dashboard = latest;
      }
    }

    if (active != null) {
      final existingIndex = _entries.indexWhere((e) => e.id == active.id);
      if (existingIndex >= 0) {
        final entry = _entries.removeAt(existingIndex);
        entry.dashboard = active;
        entry.viewPath.value = _m.viewPath.value;
        _entries.add(entry);
      } else {
        _entries.add(
          _WarmDashboard(
            id: active.id,
            dashboard: active,
            initialView: _m.viewPath.value,
            onLocalViewChanged: _onLocalViewChanged,
          ),
        );
      }
    }

    // Trim offstage warm entries to the device memory budget, keeping the
    // Compass center dashboard ahead of side dashboards when possible.
    final maxEntries = active != null && !keptSet.contains(active.path)
        ? _warmLimit + 1
        : _warmLimit;
    while (_entries.length > maxEntries) {
      var dropIndex = _entries.indexWhere(
        (e) => e.id != active?.id && e.dashboard.path != centerPath,
      );
      if (dropIndex < 0) {
        dropIndex = _entries.indexWhere((e) => e.id != active?.id);
      }
      if (dropIndex < 0) break;
      _entries.removeAt(dropIndex).dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_entries.isEmpty) return const SizedBox.shrink();
    final active = _m.current.value;
    return Positioned.fill(
      child: IgnorePointer(
        ignoring: active == null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            for (final entry in _entries)
              Builder(
                key: ValueKey(entry.id),
                builder: (context) {
                  final on = active?.id == entry.id;
                  return Offstage(
                    offstage: !on,
                    child: TickerMode(
                      enabled: on,
                      child: DashboardUiScale(
                        manager: _m,
                        dashboard: entry.dashboard,
                        viewPath: entry.viewPath,
                        child: NativeDashboardScreen(
                          manager: _m,
                          dashboard: entry.dashboard,
                          viewPath: entry.viewPath,
                          carousel: true,
                          // As a Compass view it is left with a swipe. Another
                          // one opened over that view blocks the swipe, so it
                          // keeps its close button.
                          onClose:
                              on && entry.dashboard.path != _m.compassPath.value
                              ? _m.close
                              : null,
                          editor: on ? _m.editor.value : null,
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// The start dashboard, drawn where the page would be when the start URL is
/// a `ks://dashboard` link, so the kiosk makes no WebView for it. It has no
/// close button: it is the kiosk's home.
class NativeDashboardHome extends StatelessWidget {
  const NativeDashboardHome({super.key, required this.manager});

  final NativeDashboardManager manager;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      manager.home,
      manager.current,
      manager.editor,
    ]),
    builder: (context, _) {
      final dashboard = manager.home.value;
      if (dashboard == null) {
        if (!manager.homeMissing) return const SizedBox.shrink();
        // The link names no stored dashboard: say so rather than show
        // a blank screen.
        final scheme = Theme.of(context).colorScheme;
        return ColoredBox(
          color: scheme.surface,
          child: Center(
            child: Icon(
              Icons.dashboard_outlined,
              size: 48,
              color: scheme.onSurfaceVariant,
            ),
          ),
        );
      }
      // Edit mode on the start dashboard draws here, where it is.
      final editor = manager.editingHome ? manager.editor.value : null;
      return DashboardUiScale(
        manager: manager,
        dashboard: dashboard,
        viewPath: manager.homeViewPath,
        child: NativeDashboardScreen(
          manager: manager,
          dashboard: dashboard,
          viewPath: manager.homeViewPath,
          carousel: true,
          editor: editor?.dashboard.id == dashboard.id ? editor : null,
        ),
      );
    },
  );
}

/// [child] at the UI scale of the view it shows: the view's own, else the
/// one under Settings > Native Dashboards. It is laid out as on a screen
/// that many times smaller, so the columns and the docks follow, and drawn
/// that many times larger, touches included.
class DashboardUiScale extends StatefulWidget {
  const DashboardUiScale({
    super.key,
    required this.manager,
    required this.child,
    this.dashboard,
    this.viewPath,
  });

  final NativeDashboardManager manager;
  final Widget child;

  /// The dashboard [child] draws and the path of its view on screen. Left
  /// out by what lies over a dashboard, a popup, a more info dialog and a
  /// question, which take the scale of the view on screen
  /// ([NativeDashboardManager.viewOnScreen]).
  final NativeDashboard? dashboard;
  final ValueListenable<String?>? viewPath;

  @override
  State<DashboardUiScale> createState() => _DashboardUiScaleState();
}

class _DashboardUiScaleState extends State<DashboardUiScale> {
  late double _scale = _read();

  /// Keeps [DashboardUiScale.child] as built when a view switch moves it
  /// into or out of the box that scales it, so the dashboard's kept views
  /// and an open settings panel stay.
  final _child = GlobalKey();

  double _read() {
    final m = widget.manager;
    return m.uiScaleOf(
      widget.dashboard == null
          ? m.viewOnScreen
          : m.shownView(widget.dashboard, widget.viewPath),
    );
  }

  void _moved() {
    if (!mounted || _read() == _scale) return;
    // Heard while the frame builds, as when a screensaver sets its view:
    // taken once the frame is done.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _moved());
      return;
    }
    setState(() => _scale = _read());
  }

  @override
  void initState() {
    super.initState();
    widget.manager.scaleChanges.addListener(_moved);
  }

  @override
  void didUpdateWidget(DashboardUiScale old) {
    super.didUpdateWidget(old);
    if (old.manager != widget.manager) {
      old.manager.scaleChanges.removeListener(_moved);
      widget.manager.scaleChanges.addListener(_moved);
    }
    _scale = _read();
  }

  @override
  void dispose() {
    widget.manager.scaleChanges.removeListener(_moved);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = _scale;
    final child = KeyedSubtree(key: _child, child: widget.child);
    if (scale == 1) return DashboardScaleScope(scale: 1, child: child);
    final mq = MediaQuery.of(context);
    return DashboardScaleScope(
      scale: scale,
      child: LayoutBuilder(
        builder: (context, box) => FittedBox(
          fit: BoxFit.fill,
          alignment: Alignment.topLeft,
          clipBehavior: Clip.hardEdge,
          child: SizedBox.fromSize(
            size: box.biggest / scale,
            child: MediaQuery(
              data: mq.copyWith(
                size: mq.size / scale,
                padding: mq.padding / scale,
                viewPadding: mq.viewPadding / scale,
                viewInsets: mq.viewInsets / scale,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class NativeDashboardScreen extends StatefulWidget {
  const NativeDashboardScreen({
    super.key,
    required this.manager,
    required this.dashboard,
    required this.viewPath,
    this.onClose,
    this.editor,
    this.carousel = false,
  });

  final NativeDashboardManager manager;
  final NativeDashboard dashboard;

  /// Whether a swipe slides it to its next or previous view while the
  /// Dashboard carousel setting is on. For a dashboard someone uses: the
  /// one opened over the kiosk and the start dashboard. The screensaver's
  /// dashboard takes no swipes.
  final bool carousel;

  /// The working copy while the dashboard is in edit mode, which it then
  /// draws with the edit bar and its cards picked by a tap.
  final DashboardEditor? editor;

  /// The view on screen: the opened dashboard's or the start dashboard's.
  final ValueNotifier<String?> viewPath;

  /// Closes it. Null for the start dashboard, which has no close button.
  /// A dashboard with [NativeDashboard.closeButton] off draws none either.
  final VoidCallback? onClose;

  @override
  State<NativeDashboardScreen> createState() => _NativeDashboardScreenState();
}

class _NativeDashboardScreenState extends State<NativeDashboardScreen>
    with SingleTickerProviderStateMixin {
  final _canvas = GlobalKey<DashboardEditCanvasState>();

  // ── The dashboard carousel ──────────────────────────────────────────
  // With the setting on, a drag along its direction slides the view on
  // screen away with the finger and the next or previous view in beside
  // it, as pages turn. Both are the views themselves, kept built, so the
  // slide starts with the drag and costs no snapshot. Letting go past
  // [_carouselCommit] of the way lands on the other view, as does a
  // flick. A shorter drag slides back.

  /// How far the slide is, in view sizes: toward the next view above 0,
  /// toward the previous one below, 0 at rest. The views are moved by it
  /// as they are painted and never built again while it changes.
  final _slide = ValueNotifier<double>(0);

  /// The view sliding in beside the one on screen, null at rest.
  String? _beside;

  /// Runs the slide to its end once the finger lifts. Made in initState,
  /// never lazily: a first use in dispose would look up a deactivated
  /// ancestor.
  late final AnimationController _settle;

  /// The view on screen slides in from where the finger came, after a
  /// swipe to a view that could not slide in beside the one before it: a
  /// view at a UI scale or a Text scale of its own is only built at that
  /// size, which the screen takes once it shows.
  bool _entering = false;

  /// A finger holds the slide.
  bool _dragging = false;

  /// The dashboard and view on screen and the size of the room the views
  /// have, as last built.
  NativeDashboard? _shown;
  DashboardView? _shownView;
  Size _room = Size.zero;

  static const _carouselCommit = 0.3;
  static const _carouselFlick = 500.0;

  bool get _carouselOn =>
      widget.carousel && widget.editor == null && widget.manager.carousel.value;

  bool get _vertical => widget.manager.carouselVertical.value;

  DashboardView? _neighbor(bool forward) {
    final d = _shown, view = _shownView;
    if (d == null || view == null) return null;
    return widget.manager.carouselNeighbor(d, view.path, forward: forward);
  }

  /// Whether [view] can slide in beside the one on screen: it is drawn at
  /// the same scales.
  bool _slidesBeside(DashboardView view) {
    final now = _shownView;
    return now != null && _scalesOf(view) == _scalesOf(now);
  }

  void _dragStart(DragStartDetails _) {
    if (!_carouselOn || CompassSwipe.active) return;
    // A drag that starts while the last one still settles: that one ends
    // where it was going first.
    if (_settle.isAnimating) {
      _settle.stop();
      final done = _settleDone;
      _settleDone = null;
      if (_settleTo case final to?) _slide.value = to;
      done?.call();
      // A view that slides in after it landed is simply there.
      if (_settle.isAnimating) {
        _settle.stop();
        _rest();
      }
    }
    _dragging = true;
  }

  void _dragUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    // Compass took this finger for a swipe of its own.
    if (CompassSwipe.active) {
      _dragCancel();
      return;
    }
    final extent = _vertical ? _room.height : _room.width;
    if (extent <= 0) return;
    // The finger going left or up asks for the next view.
    var next = _slide.value - (details.primaryDelta ?? 0) / extent;
    final toward = next > 0
        ? _neighbor(true)
        : next < 0
        ? _neighbor(false)
        : null;
    // No view that way: the dashboard stays put.
    if (toward == null) next = 0;
    final beside = toward != null && _slidesBeside(toward) ? toward.path : null;
    if (beside != _beside) setState(() => _beside = beside);
    _slideTo = toward?.path;
    _slide.value = next.clamp(-1.0, 1.0);
  }

  /// The view the slide leads to, which is [_beside] when it can show
  /// beside the one on screen.
  String? _slideTo;

  void _dragEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final at = _slide.value;
    if (at == 0 || _slideTo == null) {
      _rest();
      return;
    }
    // The speed along the way the slide goes.
    final speed = -(details.primaryVelocity ?? 0) * at.sign;
    final lands =
        at.abs() > _carouselCommit ||
        (speed > _carouselFlick && at.abs() > .04);
    _run(from: at, to: lands ? at.sign : 0, onDone: lands ? _land : _rest);
  }

  void _dragCancel() {
    if (!_dragging) return;
    _dragging = false;
    final at = _slide.value;
    if (at == 0) {
      _rest();
    } else {
      _run(from: at, to: 0, onDone: _rest);
    }
  }

  VoidCallback? _settleTick;

  /// Slides from [from] to [to], for a time that follows how far that is.
  void _run({
    required double from,
    required double to,
    required VoidCallback onDone,
  }) {
    _settle.stop();
    if (_settleTick case final tick?) _settle.removeListener(tick);
    void tick() {
      final t = Curves.easeOutCubic.transform(_settle.value);
      _slide.value = from + (to - from) * t;
    }

    _settleTick = tick;
    _settleTo = to;
    _settle
      ..duration = Duration(
        milliseconds: (120 + 140 * (to - from).abs()).round(),
      )
      ..addListener(tick);
    _settleDone = onDone;
    _settle.forward(from: 0).whenComplete(() {
      if (!mounted || _settleDone != onDone) return;
      _settleDone = null;
      _slide.value = to;
      onDone();
    });
  }

  /// What the settling slide does when it ends, null when none runs, and
  /// where it is going.
  VoidCallback? _settleDone;
  double? _settleTo;

  /// The slide reached the other view: the dashboard is on it now.
  void _land() {
    final to = _slideTo;
    final at = _slide.value;
    _settleDone = null;
    if (to == null || at.abs() < 1 || _shown == null) {
      _rest();
      return;
    }
    final beside = _beside == to;
    _landing = true;
    widget.manager.carouselShow(_shown!.path, to);
    _landing = false;
    if (beside) {
      _rest();
      return;
    }
    // It could not show beside the view before it: it slides in now, from
    // the side the finger came from.
    setState(() {
      _beside = null;
      _slideTo = null;
      _entering = true;
    });
    _slide.value = -at.sign;
    _run(from: -at.sign, to: 0, onDone: _rest);
  }

  /// This screen is moving the dashboard to the view a slide landed on.
  bool _landing = false;

  void _rest() {
    _settleDone = null;
    _slideTo = null;
    _slide.value = 0;
    if (_beside != null || _entering) {
      setState(() {
        _beside = null;
        _entering = false;
      });
    }
  }

  /// The view changed under a slide, from a Navigation button, a link or
  /// the idle return: the slide is over.
  void _viewMoved() {
    if (_landing) return;
    if (_slide.value == 0 && _beside == null && !_entering) return;
    _settle.stop();
    _dragging = false;
    _rest();
  }

  /// How far [path] is drawn from its place, in view sizes along the way
  /// the views lie.
  double _offsetOf(String path) {
    final slide = _slide.value;
    if (slide == 0) return 0;
    if (path == _shownView?.path) return -slide;
    if (path == _beside) return slide.sign - slide;
    return 0;
  }

  /// [child], a view, moved by the slide. The same widgets wrap every
  /// view at rest too, so a slide never builds a view again.
  Widget _slid(String path, Widget child) => ListenableBuilder(
    listenable: _slide,
    child: child,
    builder: (context, child) {
      final at = _offsetOf(path);
      return FractionalTranslation(
        translation: _vertical ? Offset(0, at) : Offset(at, 0),
        child: child,
      );
    },
  );

  /// [child], the room the views have, with the carousel's drag read over
  /// it. Sliders, dials, maps and Swipe cards mark their touches
  /// ([CompassTouchClaims]) and keep them. A card that scrolls the same
  /// way is deeper in the tree and wins the drag as any nested scroller
  /// does.
  Widget _carouselDrags(Widget child) {
    if (!_carouselOn) return child;
    final vertical = _vertical;
    // The slop the cards' taps have here (withTapSlop), so a tap that
    // slides a little stays a tap.
    final own = MediaQuery.maybeGestureSettingsOf(context)?.touchSlop ?? 0;
    final settings = DeviceGestureSettings(
      touchSlop: own > kTouchSlop ? own : kTouchSlop,
    );
    void set(DragGestureRecognizer r) => r
      ..onStart = _dragStart
      ..onUpdate = _dragUpdate
      ..onEnd = _dragEnd
      ..onCancel = _dragCancel
      // Won by default, as on bare background, it still waits for a real
      // drag before the view moves.
      ..onlyAcceptDragOnThreshold = true
      ..gestureSettings = settings;
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        if (vertical)
          _CarouselVerticalDrag:
              GestureRecognizerFactoryWithHandlers<_CarouselVerticalDrag>(
                _CarouselVerticalDrag.new,
                set,
              )
        else
          _CarouselHorizontalDrag:
              GestureRecognizerFactoryWithHandlers<_CarouselHorizontalDrag>(
                _CarouselHorizontalDrag.new,
                set,
              ),
      },
      child: child,
    );
  }

  /// [child], the cards of a view inside its scroller, with the drag that
  /// moves on from the view's top or bottom when the views lie one under
  /// the other. The scroller would win every drag along its own way, so
  /// this one sits under it and takes only the drag it cannot use: down
  /// at its top with a view before this one, up at its bottom with a view
  /// after it.
  Widget _carouselEdgeDrags(Widget child) {
    if (!_carouselOn || !_vertical) return child;
    return Builder(
      builder: (context) {
        final settings = MediaQuery.maybeGestureSettingsOf(context);
        return RawGestureDetector(
          behavior: HitTestBehavior.translucent,
          gestures: {
            _CarouselVerticalDrag:
                GestureRecognizerFactoryWithHandlers<_CarouselVerticalDrag>(
                  _CarouselVerticalDrag.new,
                  (r) => r
                    ..onStart = _dragStart
                    ..onUpdate = _dragUpdate
                    ..onEnd = _dragEnd
                    ..onCancel = _dragCancel
                    ..gestureSettings = settings
                    ..takes = (moved) {
                      final position = Scrollable.maybeOf(context)?.position;
                      if (position == null || !position.hasContentDimensions) {
                        return false;
                      }
                      // The finger going down shows the view before.
                      return moved > 0
                          ? position.pixels <= position.minScrollExtent &&
                                _neighbor(false) != null
                          : position.pixels >= position.maxScrollExtent &&
                                _neighbor(true) != null;
                    },
                ),
          },
          child: child,
        );
      },
    );
  }

  /// The views kept built, the one on screen last: a switch to one of them
  /// shows it at once, its cards as they were, with nothing to load again.
  final _kept = <String>[];
  bool _warmed = false;

  /// Each kept view's cards as last built, and what they were built from.
  /// A view switch reuses them as they are, so Flutter rebuilds none of
  /// their cards: only which view is offstage changes.
  final _bodies = <String, (Object, Widget, NativeDashboard)>{};

  /// The UI scale and the Text scale [view] is drawn at.
  (double, double) _scalesOf(DashboardView view) =>
      (widget.manager.uiScaleOf(view), widget.manager.textScaleOf(view));

  /// The scales of the view last on screen, and whether the views kept
  /// built at the scales of the one that just took its place wait a frame
  /// to be built.
  (double, double)? _scales;
  bool _settling = false;

  /// The skin the screen is drawn in: its dashboard's own, else the one of
  /// Settings. Counted among the skins worn while the screen is up, so
  /// what the skin keeps in memory stays for it and goes after it.
  late String _skin = _skinNow;

  String get _skinNow =>
      (widget.editor?.dashboard ?? widget.dashboard).skin ??
      widget.manager.themeId.value;

  /// Follows a change of the skin of Settings or of the dashboard's own,
  /// as it is picked in the editor too.
  void _reskin() {
    final next = _skinNow;
    if (next == _skin) return;
    skinsWorn
      ..wear(next)
      ..shed(_skin);
    _skin = next;
    if (mounted) setState(() {});
  }

  /// The views to keep built with [current] on screen: the ones visited,
  /// and after the first frame the others in the dashboard's order, as
  /// many as the device's memory allows
  /// ([NativeDashboardManager.viewsToKeep]).
  List<String> _keep(NativeDashboard d, String current) {
    final limit = widget.manager.viewsToKeep.clamp(1, 8);
    final paths = {for (final v in d.views) v.path};
    _kept
      ..removeWhere((p) => !paths.contains(p) || p == current)
      ..add(current);
    // With the dashboard carousel on, the views either side of the one on
    // screen are the ones a swipe slides in: they are the last to go, and
    // one not built yet is built after this frame, ahead of the swipe.
    final beside = !_carouselOn
        ? const <String>[]
        : [
            for (final forward in const [false, true])
              ?widget.manager
                  .carouselNeighbor(d, current, forward: forward)
                  ?.path,
          ];
    for (final p in beside) {
      if (_kept.remove(p)) _kept.insert(_kept.length - 1, p);
    }
    while (_kept.length > limit) {
      _kept.removeAt(0);
    }
    // Only while there is room for one more of them beside the view on
    // screen. Without room this would ask for it again every frame.
    final room = limit - 1 - beside.where(_kept.contains).length;
    if (_warmed && room > 0 && beside.any((p) => !_kept.contains(p))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || d.view(widget.viewPath.value).path != current) return;
        setState(() {
          for (final p in beside) {
            if (!_kept.contains(p)) _kept.insert(_kept.length - 1, p);
          }
          while (_kept.length > limit) {
            _kept.removeAt(0);
          }
        });
      });
    }
    if (!_warmed) {
      _warmed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          for (final v in d.views) {
            if (_kept.length >= limit) break;
            if (!_kept.contains(v.path)) _kept.insert(0, v.path);
          }
        });
      });
    }
    final kept = {..._kept};
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.manager.keepViews(d.id, kept);
    });
    return List.of(_kept);
  }

  @override
  void didUpdateWidget(NativeDashboardScreen old) {
    super.didUpdateWidget(old);
    if (old.manager != widget.manager) {
      old.manager.themeId.removeListener(_reskin);
      widget.manager.themeId.addListener(_reskin);
      old.manager.carousel.removeListener(_carouselSet);
      old.manager.carouselVertical.removeListener(_carouselSet);
      widget.manager.carousel.addListener(_carouselSet);
      widget.manager.carouselVertical.addListener(_carouselSet);
    }
    if (old.viewPath != widget.viewPath) {
      old.viewPath.removeListener(_viewMoved);
      widget.viewPath.addListener(_viewMoved);
    }
    if (old.editor != widget.editor) {
      old.editor?.removeListener(_reskin);
      widget.editor?.addListener(_reskin);
    }
    // Another dashboard, or the same one saved with another skin.
    final skin = _skinNow;
    if (skin != _skin) {
      skinsWorn
        ..wear(skin)
        ..shed(_skin);
      _skin = skin;
    }
    // Another dashboard: its own views, warmed again.
    if (old.dashboard.id != widget.dashboard.id) {
      widget.manager.forgetViews(old.dashboard.id);
      _kept.clear();
      _bodies.clear();
      _warmed = false;
      _scales = null;
    }
  }

  @override
  void dispose() {
    measuredCardHeights.removeListener(_measured);
    widget.manager.themeId.removeListener(_reskin);
    widget.editor?.removeListener(_reskin);
    widget.viewPath.removeListener(_viewMoved);
    widget.manager.carousel.removeListener(_carouselSet);
    widget.manager.carouselVertical.removeListener(_carouselSet);
    _settle.dispose();
    _slide.dispose();
    skinsWorn.shed(_skin);
    widget.manager.forgetViews(widget.dashboard.id);
    super.dispose();
  }

  /// The Dashboard carousel setting or its direction changed: a slide
  /// under way is over and the views take or drop the drag.
  void _carouselSet() {
    if (!mounted) return;
    _settle.stop();
    _dragging = false;
    _settleDone = null;
    _slideTo = null;
    _slide.value = 0;
    setState(() {
      _beside = null;
      _entering = false;
    });
  }

  /// A card sized by what it shows measured a new height: the views lay
  /// out again around it, or wait until the screen is back onstage.
  bool _measuredOffstage = false;

  void _measured() {
    if (!mounted) return;
    if (!TickerMode.valuesOf(context).enabled) {
      _measuredOffstage = true;
      return;
    }
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_measuredOffstage && TickerMode.valuesOf(context).enabled) {
      _measuredOffstage = false;
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    _settle = AnimationController(vsync: this);
    measuredCardHeights.addListener(_measured);
    skinsWorn.wear(_skin);
    widget.manager.themeId.addListener(_reskin);
    widget.editor?.addListener(_reskin);
    widget.viewPath.addListener(_viewMoved);
    widget.manager.carousel.addListener(_carouselSet);
    widget.manager.carouselVertical.addListener(_carouselSet);
    // How long the open took to reach the screen, for the baseline.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final opened = widget.manager.openedAt;
      if (opened == null) return;
      final painted = widget.manager.entities.states.length;
      widget.manager.log.info(
        'dashboards',
        'First frame of ${widget.dashboard.title} ${opened.elapsedMilliseconds} ms after it opened, $painted states ready',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final screen = screenClassOf(size);
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.manager.themeId,
        // A plugin skin that loads, changes or goes.
        dashboardSkins,
        widget.manager.textScale,
      ]),
      builder: (context, _) {
        final theme = DashboardTheme.of(context, id: _skin);
        // A theme can round its cards its own way (Home Assistant's
        // ha-card radius).
        final cardRadius = theme.cardRadius;
        final page = Material(
          // The backdrop under it draws the background.
          color: Colors.transparent,
          // On glass every text carries a faint shadow, so it reads on every
          // part of the gradient.
          textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: theme.text,
            shadows: theme.textShadows,
            fontFamily: theme.fontFamily,
          ),
          child: SafeArea(
            // Home Assistant's words and display precisions come after the
            // states, and the words change with the app's language: every
            // card reads them.
            child: ListenableBuilder(
              listenable: Listenable.merge([
                widget.viewPath,
                widget.manager.words,
                widget.manager.precisions,
                ?widget.editor,
              ]),
              builder: (context, _) {
                final editor = widget.editor;
                final dashboard = editor?.dashboard ?? widget.dashboard;
                final path = widget.viewPath.value;
                final view = dashboard.view(path);
                // The text at the view's own Text scale, else the one of
                // Settings.
                final m = DashboardMetrics.of(
                  screen,
                ).withTextScale(widget.manager.textScaleOf(view));
                final scope = CardScope(
                  widget.manager,
                  theme,
                  m.forTheme(theme),
                ).on(dashboard, widget.viewPath);
                // Visibility conditions re-check only when one of their
                // boolean outcomes flips.
                final visConditions = [
                  for (final v in dashboard.views) ...[
                    v.raw['visibility'],
                    ...v.visibilityLists,
                  ],
                  ...dashboard.dockVisibilityLists,
                ];
                return VisibilityGate(
                  manager: widget.manager,
                  conditions: visConditions,
                  watchKey: (dashboard, view.path),
                  width: size.width,
                  enabled: true,
                  builder: (context, visInputs) {
                    final inputs =
                        visInputs ??
                        widget.manager.visibilityInputs(size.width);
                    bool shows(Object? visibility) =>
                        visibilityMet(visibility, inputs);
                    // A theme can keep the page's left edge clear (Notebook's
                    // margin), and the cards lay out in what is left.
                    // The dashboard's top is its own, with no bar: a title
                    // is a Heading card, and views open from links.
                    final column = Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: editor != null
                              ? DashboardEditCanvas(
                                  key: _canvas,
                                  editor: editor,
                                  manager: widget.manager,
                                  view: view,
                                  viewPath: widget.viewPath,
                                  scope: scope,
                                  shows: shows,
                                )
                              : LayoutBuilder(
                                  builder: (context, outer) {
                                    // The docks take their edges first, and
                                    // the view gets the room left.
                                    final docks = layoutDocks(
                                      dashboard.docks,
                                      outer.biggest,
                                      screen,
                                      scope.metrics,
                                      dashboard: dashboard,
                                      shows: shows,
                                    );
                                    final box = BoxConstraints.tight(
                                      docks.free.size,
                                    );
                                    // What the carousel's drag reads.
                                    _shown = dashboard;
                                    _shownView = view;
                                    _room = docks.free.size;
                                    final carousel = _carouselOn;
                                    final vertical = _vertical;
                                    Widget docked(Widget child) => Stack(
                                      children: [
                                        Positioned.fromRect(
                                          rect: docks.free,
                                          child: child,
                                        ),
                                        // Docks that do not fit, behind More
                                        // on the last one.
                                        for (final d in docks.docks)
                                          if (d.more case final r?)
                                            Positioned.fromRect(
                                              rect: r,
                                              child: DockMoreButton(
                                                scope: scope.forDock(
                                                  d.dock,
                                                  vertical: d.vertical,
                                                ),
                                                onTap: () => unawaited(
                                                  showFoldedDocks(
                                                    context,
                                                    folded: [
                                                      for (final i
                                                          in docks.folded)
                                                        dashboard.docks[i],
                                                    ],
                                                    scope: scope,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        for (final d in docks.docks)
                                          for (final c in d.cards)
                                            Positioned.fromRect(
                                              key: ValueKey(
                                                'dock-${d.dock.id}-${c.card}',
                                              ),
                                              rect: c.rect,
                                              // Nothing scrolls in a dock,
                                              // so its taps forgive more.
                                              child: withTapSlop(
                                                context,
                                                24,
                                                DashboardCardView(
                                                  card: d.dock.cards[c.card],
                                                  scope: scope.forDock(
                                                    d.dock,
                                                    vertical: d.vertical,
                                                  ),
                                                ),
                                              ),
                                            ),
                                      ],
                                    );
                                    // A view first shown at scales of
                                    // its own builds alone: the others at
                                    // its scales come a frame later.
                                    final scales = _scalesOf(view);
                                    if (_scales != null &&
                                        _scales != scales &&
                                        !_settling) {
                                      _settling = true;
                                      WidgetsBinding.instance
                                          .addPostFrameCallback((_) {
                                            if (!mounted) return;
                                            setState(() => _settling = false);
                                          });
                                    }
                                    _scales = scales;
                                    // No fade at the edges: the cards end
                                    // where the screen does.
                                    Widget body(DashboardView v) {
                                      final kept = _bodies[v.path];
                                      if (v.path != view.path) {
                                        // A view at other scales than the
                                        // one on screen is laid out and
                                        // built at its own size, so only
                                        // while it shows. Until then it
                                        // keeps the cards it last showed.
                                        if (_scalesOf(v) != scales) {
                                          if (kept != null &&
                                              identical(kept.$3, dashboard)) {
                                            return kept.$2;
                                          }
                                          _bodies.remove(v.path);
                                          return const SizedBox.shrink();
                                        }
                                        if (kept == null && _settling) {
                                          return const SizedBox.shrink();
                                        }
                                      }
                                      // The view's own room between
                                      // cards and between sections, else
                                      // its dashboard's.
                                      final own = scope.forView(v);
                                      final layout = layoutView(
                                        v,
                                        box.maxWidth,
                                        own.metrics,
                                        shows: shows,
                                      );
                                      // The same dashboard, theme, words,
                                      // width and cards in the same places:
                                      // the cards as they were built.
                                      final made = (
                                        dashboard,
                                        _skin,
                                        dashboardSkins.version,
                                        Theme.of(context).brightness,
                                        cardRadius,
                                        m.name,
                                        own.metrics.cardGap,
                                        widget.manager.words.value,
                                        widget.manager.precisions.value,
                                        box.maxWidth,
                                        layout.height,
                                        _Placements(layout.cards),
                                        // The drag at a view's top and
                                        // bottom is built into it.
                                        carousel && vertical,
                                      );
                                      if (kept != null && kept.$1 == made) {
                                        return kept.$2;
                                      }
                                      final built = SingleChildScrollView(
                                        key: PageStorageKey(
                                          'native-dashboard-${dashboard.id}-${v.path}',
                                        ),
                                        padding: EdgeInsets.only(
                                          top: m.edge(v, 'top'),
                                        ),
                                        // Moved as one painted layer while
                                        // it scrolls.
                                        child: _carouselEdgeDrags(
                                          RepaintBoundary(
                                            child: SizedBox(
                                              height: layout.height,
                                              child: PageDotsHost(
                                                child: Stack(
                                                  children: [
                                                    for (final p
                                                        in layout.cards)
                                                      Positioned.fromRect(
                                                        rect: p.rect,
                                                        child:
                                                            DashboardCardView(
                                                              key: ValueKey(
                                                                p.card.id,
                                                              ),
                                                              card: p.drawn,
                                                              scope: own
                                                                  .forSection(
                                                                    p.section,
                                                                  ),
                                                            ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                      _bodies[v.path] = (
                                        made,
                                        built,
                                        dashboard,
                                      );
                                      return built;
                                    }

                                    // Flutter's own tap tolerance, not
                                    // Android's 8 dp, past which a tap
                                    // that slid a little lit its button
                                    // and did nothing. The views kept
                                    // built wait offstage, still and with
                                    // their video stopped.
                                    final keep = _keep(dashboard, view.path);
                                    // The view a carousel swipe slides in
                                    // shows beside the one on screen, built
                                    // now if it was not kept.
                                    final beside =
                                        carousel &&
                                            dashboard.views.any(
                                              (v) => v.path == _beside,
                                            )
                                        ? _beside
                                        : null;
                                    if (beside != null &&
                                        !keep.contains(beside)) {
                                      keep.insert(0, beside);
                                    }
                                    _bodies.removeWhere(
                                      (p, _) => !keep.contains(p),
                                    );
                                    return withTapSlop(
                                      context,
                                      kTouchSlop,
                                      docked(
                                        // A view on its way in or out stays
                                        // inside the room the docks leave.
                                        ListenableBuilder(
                                          listenable: _slide,
                                          child: _carouselDrags(
                                            Stack(
                                              fit: StackFit.expand,
                                              children: [
                                                for (final p in keep)
                                                  KeyedSubtree(
                                                    key: ValueKey('view-$p'),
                                                    child: Offstage(
                                                      offstage:
                                                          p != view.path &&
                                                          p != beside,
                                                      child: _slid(
                                                        p,
                                                        TickerMode(
                                                          enabled:
                                                              p == view.path,
                                                          child: body(
                                                            dashboard.view(p),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          builder: (context, child) => ClipRect(
                                            clipBehavior:
                                                carousel &&
                                                    (_slide.value != 0 ||
                                                        beside != null)
                                                ? Clip.hardEdge
                                                : Clip.none,
                                            child: child,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    );
                    // A dashboard opened over the kiosk: a small close button
                    // in the corner rather than a bar, unless its settings
                    // turn the button off.
                    final page =
                        editor == null &&
                            widget.onClose != null &&
                            dashboard.closeButton
                        ? Stack(
                            children: [
                              Positioned.fill(child: column),
                              Positioned(
                                top: 6,
                                right: 8,
                                child: _CloseButton(
                                  scope: scope,
                                  onClose: widget.onClose!,
                                ),
                              ),
                            ],
                          )
                        : column;
                    final inset = theme.pageInset(size.width);
                    return inset == 0
                        ? page
                        : Padding(
                            padding: EdgeInsets.only(left: inset),
                            child: page,
                          );
                  },
                );
              },
            ),
          ),
        );
        // Glass cards look through pictures of the backdrop, and the more
        // info dialog's glass through a picture of all of it.
        final layers = GlassStillSource(
          enabled: theme.glass,
          child: GlassScene(
            enabled: theme.glass,
            child: Stack(
              fit: StackFit.expand,
              children: [
                GlassSource(
                  // The view on screen can have a background of its own,
                  // and so can its dashboard, as it is being edited too.
                  child: ListenableBuilder(
                    listenable: Listenable.merge([
                      widget.viewPath,
                      widget.manager.background,
                      widget.manager.backgroundFetch,
                      ?widget.editor,
                    ]),
                    builder: (context, _) {
                      final dashboard =
                          widget.editor?.dashboard ?? widget.dashboard;
                      return DashboardBackdrop.of(
                        theme: theme,
                        dashboard: dashboard,
                        view: dashboard.view(widget.viewPath.value),
                        settings: widget.manager.background.value,
                        fetch: widget.manager.backgroundFetch.value,
                        image: widget.manager.haImage,
                      );
                    },
                  ),
                ),
                page,
                if (widget.editor == null)
                  HaUnreachablePill(
                    manager: widget.manager,
                    // Opened over the kiosk, it covers the kiosk's own network
                    // pill, so it says when the network is gone too.
                    network:
                        widget.manager.current.value?.id == widget.dashboard.id,
                  ),
              ],
            ),
          ),
        );
        // Glass's switches take their dark look so they read
        // on its background.
        return Theme(
          data: dashboardMaterialTheme(
            theme.glass ? buildTheme(Brightness.dark) : Theme.of(context),
            theme,
          ),
          child: layers,
        );
      },
    );
  }
}

/// A pill over the bottom of a native dashboard while Home Assistant
/// cannot be reached, as Home Assistant's own dashboards show one: the
/// states on screen are the last ones it sent and taps reach nothing. With
/// [network], it also says when the network itself is gone, for a
/// dashboard that covers the kiosk's own network pill. Both follow
/// Settings' Network status toasts.
class HaUnreachablePill extends StatelessWidget {
  const HaUnreachablePill({
    super.key,
    required this.manager,
    this.network = false,
  });

  final NativeDashboardManager manager;
  final bool network;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([manager.haUnreachable, manager.networkUp]),
    builder: (context, _) {
      final offline = !manager.networkUp.value;
      final shown =
          toastShown('network') &&
          (offline ? network : manager.haUnreachable.value);
      final colors = Theme.of(context).colorScheme;
      return IgnorePointer(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: AnimatedSlide(
            offset: shown ? Offset.zero : const Offset(0, 1.6),
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: shown ? 1 : 0,
              duration: const Duration(milliseconds: 250),
              child: Padding(
                padding: const EdgeInsets.all(Ks.inset),
                child: Material(
                  color: colors.inverseSurface,
                  elevation: 6,
                  borderRadius: BorderRadius.circular(Ks.radiusControl),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          offline ? Icons.wifi_off : Icons.cloud_off_outlined,
                          size: 18,
                          color: colors.onInverseSurface,
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            offline
                                ? l10n(context).offlineLost
                                : l10n(context).nativeDashboardsHaUnreachable,
                            style: TextStyle(
                              fontSize: 15,
                              color: colors.onInverseSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The close button of a one view dashboard opened over the kiosk, on a
/// disc of the theme's card color so it reads over whatever is under it.
class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.scope, required this.onClose});

  final CardScope scope;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    return Material(
      color: t.card.withValues(alpha: .85),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: IconButton(
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        color: t.muted,
        onPressed: onClose,
        icon: const Icon(Icons.close),
      ),
    );
  }
}

/// [child] with taps that keep counting until the finger slides [slop]
/// logical pixels, or the platform's own tolerance where that is more.
/// Android's is about 8 dp, so a quick tap that slides a little lit its
/// button and went nowhere.
Widget withTapSlop(BuildContext context, double slop, Widget child) {
  final media = MediaQuery.of(context);
  final own = media.gestureSettings.touchSlop ?? 0;
  if (own >= slop) return child;
  return MediaQuery(
    data: media.copyWith(
      gestureSettings: DeviceGestureSettings(touchSlop: slop),
    ),
    child: child,
  );
}

/// A view's cards and where they go, equal when every card is the same
/// card in the same place: a view whose layout did not change keeps its
/// built cards.
class _Placements {
  const _Placements(this.cards);

  final List<CardPlacement> cards;

  @override
  bool operator ==(Object other) {
    if (other is! _Placements || other.cards.length != cards.length) {
      return false;
    }
    for (var i = 0; i < cards.length; i++) {
      final a = cards[i], b = other.cards[i];
      if (!identical(a.drawn, b.drawn) || a.rect != b.rect) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll([
    for (final c in cards) Object.hash(identityHashCode(c.drawn), c.rect),
  ]);
}

/// The dashboard carousel's drag where the views lie side by side. A touch
/// a card marked as its own, a slider's or a dial's, is left to the card.
class _CarouselHorizontalDrag extends HorizontalDragGestureRecognizer {
  @override
  bool isPointerAllowed(PointerEvent event) =>
      !CompassTouchClaims.claimed(event.pointer) &&
      super.isPointerAllowed(event);
}

/// The same where the views lie one under the other. With [takes], it
/// wants only the drags that says it does, by how far the finger went
/// down the screen (up below 0): the one under a view's scroller, which
/// leaves every other drag to the scroller.
class _CarouselVerticalDrag extends VerticalDragGestureRecognizer {
  bool Function(double moved)? takes;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      !CompassTouchClaims.claimed(event.pointer) &&
      super.isPointerAllowed(event);

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      ) &&
      (takes?.call(globalDistanceMoved) ?? true);
}
