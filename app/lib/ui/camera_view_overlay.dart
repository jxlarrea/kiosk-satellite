import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../app_container.dart';
import '../managers/camera/models.dart';
import 'camera_player/native_camera_player.dart';

class CameraViewOverlay extends StatefulWidget {
  const CameraViewOverlay({super.key, required this.container});

  final AppContainer container;

  @override
  State<CameraViewOverlay> createState() => _CameraViewOverlayState();
}

class _CameraViewOverlayState extends State<CameraViewOverlay> {
  final _paused = ValueNotifier<bool>(false);
  late Listenable _inputs;

  AppContainer get _c => widget.container;

  bool get _underDlna =>
      _c.camera.showingCompassView && _c.dlna.coversScreen;

  Listenable _buildInputs(AppContainer c) => Listenable.merge([
    c.camera.activeViewId,
    c.camera.compassViewId,
    c.dlna.media,
    c.dlna.transportState,
    c.dlna.pending,
    c.voice.covers,
  ]);

  @override
  void initState() {
    super.initState();
    _inputs = _buildInputs(_c)..addListener(_sync);
    _sync();
  }

  @override
  void didUpdateWidget(CameraViewOverlay old) {
    super.didUpdateWidget(old);
    if (old.container != widget.container) {
      _inputs.removeListener(_sync);
      _inputs = _buildInputs(_c)..addListener(_sync);
      _sync();
    }
  }

  @override
  void dispose() {
    _inputs.removeListener(_sync);
    _paused.dispose();
    super.dispose();
  }

  void _sync() {
    _paused.value = _underDlna || _c.voice.covers.value;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final viewId = _c.camera.activeViewId.value;
    // A saved view or the view of one camera a dashboard card opened.
    final view = viewId == null ? null : _c.camera.activeView;
    // As a Compass view it steps aside under DLNA like a native dashboard.
    // Another view opened over it (such as a doorbell) stays on top.
    final off = _underDlna;
    return Positioned.fill(
      child: Offstage(
        offstage: off,
        child: TickerMode(
          enabled: !off,
          child: ClosingCameraPlayer(
            container: _c,
            view: view,
            paused: _paused,
          ),
        ),
      ),
    );
  }
}

/// Renders [view], and when it goes away keeps the player mounted offstage
/// for a moment while it shuts its streams down.
///
/// The player stops its streams the moment it is told the view is closing
/// ([NativeCameraPlayer.closing]), and closing a connection takes a few
/// asynchronous platform calls. The camera screensaver waits out the same
/// moment between two views, so the next grid's streams never start on
/// top of the last one's teardown.
class ClosingCameraPlayer extends StatefulWidget {
  const ClosingCameraPlayer({
    super.key,
    required this.container,
    required this.view,
    this.interactive = true,
    this.onDismiss,
    this.onPlaying,
    this.paused,
  });

  final AppContainer container;
  final CameraViewConfig? view;

  /// While true the player pauses; see [NativeCameraPlayer.paused].
  final ValueListenable<bool>? paused;
  final bool interactive;
  final VoidCallback? onDismiss;

  /// Called each time a camera in the mounted view starts decoding; see
  /// [NativeCameraPlayer.onPlaying].
  final VoidCallback? onPlaying;

  /// How long a closing player stays mounted offstage for its streams to
  /// stop before it is dropped. Public for the camera screensaver, which
  /// waits it out between two views so the next grid never overlaps the
  /// last one's teardown.
  static const shutdownGrace = Duration(milliseconds: 600);

  @override
  State<ClosingCameraPlayer> createState() => _ClosingCameraPlayerState();
}

class _ClosingCameraPlayerState extends State<ClosingCameraPlayer>
    with SingleTickerProviderStateMixin {
  /// The view still mounted, which lags [widget.view] while one closes.
  CameraViewConfig? _mounted;
  bool _closing = false;
  Timer? _drop;

  /// Bumped when the same view is re-shown after its exit already tore the
  /// player down: the torn-down player (dead page, [_CameraPlayerState]
  /// with its teardown latched) can only be replaced, and the key is what
  /// replaces it.
  int _generation = 0;

  /// The opened camera view rises from the bottom edge and leaves the same
  /// way, like every other page brought up over the dashboard.
  ///
  /// Only the opened view. The screensaver builds the same grid as its own
  /// content ([ClosingCameraPlayer.interactive] off), where it is scenery
  /// the screensaver fades in on its own terms — sliding it would make the
  /// panel appear to move by itself.
  late final AnimationController _slide;

  late final Animation<Offset> _slideOffset =
      Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
        CurvedAnimation(
          parent: _slide,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
      );

  @override
  void initState() {
    super.initState();
    // Create the ticker while mounted, even if no camera view ever opens.
    // Lazy initialization in dispose would look up a deactivated ancestor.
    _slide = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      reverseDuration: const Duration(milliseconds: 220),
      value: widget.interactive && widget.view != null ? 0 : 1,
    )..addStatusListener(_onSlideStatus);
    _mounted = widget.view;
    // A view already open when this mounts (the overlay is built with one,
    // or the app restored into one) still gets its entrance.
    if (widget.interactive && widget.view != null) _slide.forward();
  }

  @override
  void didUpdateWidget(ClosingCameraPlayer old) {
    super.didUpdateWidget(old);
    // Compass moved here or away with its own swipe: no slide on top.
    // Only the opened view's player answers it: the screensaver's grid is
    // the same widget and never slides.
    final camera = widget.container.camera;
    final instant = widget.interactive && camera.instantNextChange;
    if (widget.interactive) camera.instantNextChange = false;
    final next = widget.view;
    if (next?.id == _mounted?.id && (next == null) == (_mounted == null)) {
      // The same view re-shown while it is on its way out. Without this,
      // the exit keeps running underneath the "open" view and finishes
      // with the player mounted but off screen: a black panel with every
      // stream still decoding behind it, which no later close can reach
      // (reversing an already-dismissed animation fires no status).
      if (next != null) {
        _drop?.cancel();
        _drop = null;
        if (_closing) {
          // The exit already tore this player down; only a fresh player
          // can bring the view back.
          setState(() {
            _closing = false;
            _generation++;
          });
          if (widget.interactive) _slide.forward(from: 0);
        } else if (widget.interactive &&
            (_slide.status == AnimationStatus.reverse ||
                _slide.status == AnimationStatus.dismissed)) {
          // Caught mid-exit before the teardown: play it back in.
          _slide.forward(from: _slide.value);
        }
      }
      return;
    }
    _drop?.cancel();
    if (next == null) {
      if (_mounted == null) return;
      if (!widget.interactive || instant) {
        // The screensaver's grid, or a view Compass swiped away from:
        // hide it now, let it shut down, drop it shortly after.
        setState(() => _closing = true);
        _startDropTimer();
      } else {
        // The opened view slides out first, still playing — the teardown
        // and the offstage hide wait for [_onSlideStatus], so what leaves
        // the screen is the grid rather than a black rectangle.
        _slide.reverse();
      }
    } else {
      final wasOpen = _mounted != null;
      setState(() {
        _mounted = next;
        _closing = false;
      });
      // From the bottom edge when a view is opening, from wherever it has
      // got to when one is caught on its way out, and with no movement at
      // all when a view simply replaces another already on screen.
      if (instant) {
        _slide.value = 1;
      } else if (widget.interactive) {
        _slide.forward(from: wasOpen ? _slide.value : 0);
      }
    }
  }

  /// The exit finished: shut the streams down from a still-mounted widget
  /// (the whole point of this wrapper) and let the grace period run.
  void _onSlideStatus(AnimationStatus status) {
    _syncCover();
    if (status != AnimationStatus.dismissed || !mounted) return;
    if (widget.view != null || _mounted == null) return;
    setState(() => _closing = true);
    _startDropTimer();
  }

  /// Whether the opened view fills the screen right now: all the way in,
  /// playing, and not asked to leave.
  bool get _covers =>
      widget.interactive &&
      widget.view != null &&
      _mounted != null &&
      !_closing &&
      _slide.status == AnimationStatus.completed;

  /// Tells the kiosk screen whether the view covers it
  /// ([CameraManager.viewCovers]). What listens rebuilds, and this runs
  /// from builds and from the slide's ticks alike, so the word goes out
  /// between frames. Coming back is asked for the moment the view starts
  /// to leave: the dashboard is drawn again before the slide uncovers any
  /// of it.
  void _syncCover() {
    if (!widget.interactive) return;
    final covers = widget.container.camera.viewCovers;
    if (covers.value == _covers) return;
    void apply() {
      if (!mounted) return;
      covers.value = _covers;
    }

    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle) {
      apply();
    } else {
      scheduleMicrotask(apply);
    }
  }

  void _startDropTimer() {
    _drop?.cancel();
    _drop = Timer(ClosingCameraPlayer.shutdownGrace, () {
      if (mounted) setState(() => _mounted = null);
    });
  }

  @override
  void dispose() {
    _drop?.cancel();
    _slide.dispose();
    if (widget.interactive) {
      // Between frames, like [_syncCover]: this runs while the tree is
      // being torn down.
      final covers = widget.container.camera.viewCovers;
      scheduleMicrotask(() => covers.value = false);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _syncCover();
    final view = _mounted;
    if (view == null) return const SizedBox.shrink();
    return Offstage(
      offstage: _closing,
      child: IgnorePointer(
        // On its way out it is scenery, not a view: a touch belongs to what
        // is coming back underneath.
        ignoring: widget.interactive && widget.view == null,
        child: SlideTransition(
          position: _slideOffset,
          child: NativeCameraPlayer(
            key: ValueKey('${view.id}-${widget.interactive}-$_generation'),
            container: widget.container,
            view: view,
            interactive: widget.interactive,
            onDismiss: widget.onDismiss,
            onPlaying: widget.onPlaying,
            closing: _closing,
            paused: widget.paused,
          ),
        ),
      ),
    );
  }
}
