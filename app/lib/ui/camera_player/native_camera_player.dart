import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:video_player/video_player.dart';

import '../../app_container.dart';
import '../../l10n/messages.dart';
import '../../managers/camera/models.dart';
import '../../managers/settings/definitions.dart' as defs;
import '../camera_grid_layout.dart';
import '../camera_view_overlay.dart' show CameraPlayer;
import '../compass/compass_center.dart';
import '../compass/compass_touch_claims.dart';
import 'camera_stream.dart';

/// The cameras of a camera view, played natively with no WebView: one
/// [CameraStream] per tile, laid out on the view's grid.
///
/// Interactive by default, which is what an opened camera view is: a tap
/// expands a camera of a grid, a double tap or a swipe in from the left
/// edge goes back to the grid or closes the view, and two fingers zoom a
/// camera that fills the view. The screensaver builds the same player
/// with [interactive] off, where the grid is scenery and any touch wakes
/// the kiosk instead.
///
/// A camera's sound plays natively too (Settings > Cameras, one camera on
/// screen). A camera the device cannot decode natively plays in the WebView
/// player, in its own tile.
class NativeCameraPlayer extends StatefulWidget {
  const NativeCameraPlayer({
    super.key,
    required this.container,
    required this.view,
    this.interactive = true,
    this.onDismiss,
    this.onPlaying,
    this.closing = false,
    this.paused,
  });

  final AppContainer container;
  final CameraViewConfig view;
  final bool interactive;

  /// Called for a touch while [interactive] is false.
  final VoidCallback? onDismiss;

  /// Called each time a camera in the view starts showing frames. The
  /// camera screensaver times its dwell from the first one.
  final VoidCallback? onPlaying;

  /// The view is on its way out: the streams stop now.
  final bool closing;

  /// While true the sound is silenced, and after ten seconds the streams
  /// stop: the camera screensaver under the native voice overlay, which
  /// shows a still of it.
  final ValueListenable<bool>? paused;

  @override
  State<NativeCameraPlayer> createState() => _NativeCameraPlayerState();
}

class _NativeCameraPlayerState extends State<NativeCameraPlayer>
    with WidgetsBindingObserver {
  static const _doubleTap = Duration(milliseconds: 350);
  static const _hintFor = Duration(seconds: 3);
  static const _gridHintFor = Duration(seconds: 2);

  /// A passing drawer or dialog must not cost a full renegotiation round.
  static const _awayStop = Duration(seconds: 10);
  static const _zoomMax = 5.0;

  /// How far a gesture travels before its lift is a pan rather than a tap.
  static const _slop = 8.0;
  static const _gap = 2.0;

  final _streams = <String, CameraStream>{};

  /// Cameras played by the WebView player because every native way to
  /// play them decoded nothing.
  final _webView = <String>{};

  String? _focus;
  bool _background = false;
  bool _away = false;
  bool _stopped = false;

  /// Bumped when the streams start again after stopping, for a fresh
  /// WebView tile.
  int _webEpoch = 0;
  Timer? _awayTimer;

  // Pinch to zoom (issue #286).
  double _scale = 1;
  Offset _offset = Offset.zero;
  final _points = <int, Offset>{};
  ({double distance, Offset center, double scale, Offset offset})? _pinch;
  double _travel = 0;
  bool _multi = false;
  Offset? _swipeStart;

  // Taps.
  Object? _lastTapSlot;
  DateTime? _lastTapAt;
  Timer? _tapTimer;

  // "Double tap to close" (issue #1686).
  bool _hint = false;
  Timer? _hintTimer;

  /// Where each slot is drawn, for finding the tile under a tap, by slot
  /// with the camera it holds.
  var _slots = <({Rect rect, String? id})>[];

  AppContainer get c => widget.container;

  List<CameraSource> get _cameras {
    final byId = {
      for (final camera in c.camera.config.cameras) camera.id: camera,
    };
    return [for (final id in widget.view.cameraIds) ?byId[id]];
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.interactive) {
      _focus = c.camera.focusedCameraId.value;
      c.camera.focusedCameraId.addListener(_followFocus);
    }
    widget.paused?.addListener(_syncAway);
    _syncAway();
    _sync();
    _gridHint();
  }

  @override
  void didUpdateWidget(NativeCameraPlayer old) {
    super.didUpdateWidget(old);
    if (old.paused != widget.paused) {
      old.paused?.removeListener(_syncAway);
      widget.paused?.addListener(_syncAway);
      _syncAway();
    }
    if (widget.closing != old.closing) _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.interactive) {
      c.camera.focusedCameraId.removeListener(_followFocus);
    }
    widget.paused?.removeListener(_syncAway);
    _awayTimer?.cancel();
    _tapTimer?.cancel();
    _hintTimer?.cancel();
    for (final pointer in _points.keys) {
      CompassTouchClaims.release(pointer);
    }
    for (final stream in _streams.values) {
      stream.dispose();
    }
    _streams.clear();
    super.dispose();
  }

  // ── Which cameras play, and how ───────────────────────────────────────

  /// Sound is opt in and only ever for one camera at a time: one alone on
  /// screen, a one camera view or the expanded tile (issue #235). The
  /// screensaver's grid has its own mute over it.
  bool _audioFor(String id, int count) {
    final sound =
        c.settings.get(defs.cameraSingleAudio) &&
        (widget.interactive || !c.settings.get(defs.screensaverCameraMute));
    return sound && (count == 1 || _focus == id);
  }

  bool _inWebView(String id) => _webView.contains(id);

  bool get _playing => !widget.closing && !_stopped;

  bool _wanted(String id) => _playing && (_focus == null || _focus == id);

  /// Starts what should play and stops what should not. Expanding a camera
  /// that has a separate full screen stream starts it over on that stream.
  void _sync() {
    final cameras = _cameras;
    final ids = {for (final camera in cameras) camera.id};
    for (final id in _streams.keys.toList()) {
      if (!ids.contains(id)) _streams.remove(id)?.dispose();
    }
    for (final camera in cameras) {
      final id = camera.id;
      final native = _wanted(id) && !_inWebView(id);
      final existing = _streams[id];
      if (!native) {
        _streams.remove(id)?.dispose();
        continue;
      }
      final fullscreen = _focus == id;
      final audio = _audioFor(id, cameras.length);
      // Expanding a camera, or going back to the grid, changes whether its
      // sound is negotiated, which takes a new connection.
      if (existing != null &&
          existing.audio == audio &&
          (existing.fullscreen == fullscreen || !_hasFullscreen(camera))) {
        continue;
      }
      existing?.dispose();
      final stream = CameraStream(
        manager: c.camera,
        cameras: c.kioskCameras,
        log: c.log,
        cameraId: id,
        fullscreen: fullscreen,
        snapshots:
            c.settings.get(defs.cameraSnapshotWhileConnecting) &&
            camera.hasSnapshot,
        audio: audio,
        onPlaying: widget.onPlaying,
      );
      stream.muteSound(widget.paused?.value ?? false);
      stream.addListener(() => _onStream(stream));
      _streams[id] = stream;
      stream.start();
    }
    if (mounted) setState(() {});
  }

  bool _hasFullscreen(CameraSource camera) {
    final full = camera.fullscreenStreamName;
    return full != null && full.isNotEmpty && full != camera.streamName;
  }

  /// A camera no native way decodes goes to the WebView player.
  void _onStream(CameraStream stream) {
    if (!stream.undecodable || _streams[stream.cameraId] != stream) return;
    c.log.info(
      'camera',
      '${stream.cameraId}: nothing decoded natively, '
          'playing it in the WebView player',
    );
    _webView.add(stream.cameraId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync();
    });
  }

  // ── Away: behind another app, the screen off, under the voice overlay ─

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _background =
        state != AppLifecycleState.resumed &&
        state != AppLifecycleState.inactive;
    _syncAway();
  }

  /// A view left open when the panel times off keeps every decoder
  /// running for nothing. The streams stop once it has been away long
  /// enough to mean it, and start again on the way back.
  void _syncAway() {
    // Under the voice overlay the camera's sound goes quiet at once, as the
    // paused WebView player's did.
    final paused = widget.paused?.value ?? false;
    for (final stream in _streams.values) {
      stream.muteSound(paused);
    }
    final away = _background || paused;
    if (away == _away) return;
    _away = away;
    if (away) {
      // Fingers the view will never see lifted are forgotten, or the next
      // single touch arrives as the second half of a pinch.
      _points.clear();
      _pinch = null;
      _awayTimer?.cancel();
      _awayTimer = Timer(_awayStop, () {
        _awayTimer = null;
        c.log.debug('camera', 'away: releasing camera streams');
        _stopped = true;
        _sync();
      });
    } else {
      _awayTimer?.cancel();
      _awayTimer = null;
      if (_stopped) {
        _stopped = false;
        _webEpoch++;
        _sync();
      }
    }
  }

  // ── Focus, hints and closing ──────────────────────────────────────────

  void _followFocus() {
    final id = c.camera.focusedCameraId.value;
    if (id != _focus) _setFocus(id, notify: false);
  }

  void _setFocus(String? id, {required bool notify}) {
    final previous = _focus;
    _focus = id;
    _resetZoom();
    _sync();
    if (notify) c.camera.focusCamera(id);
    // The manager echoes a focus change the view made, which changes
    // nothing.
    if (id == previous) return;
    if (id != null) {
      _hideHint();
    } else {
      _gridHint();
    }
  }

  void _showHint([Duration duration = _hintFor]) {
    _hintTimer?.cancel();
    if (mounted) setState(() => _hint = true);
    _hintTimer = Timer(duration, _hideHint);
  }

  /// A grid says on its own for a moment whenever it shows that a double
  /// tap closes it, where a tap expands a camera instead.
  void _gridHint() {
    if (!widget.interactive || _cameras.length < 2 || _focus != null) return;
    _showHint(_gridHintFor);
  }

  void _hideHint() {
    _hintTimer?.cancel();
    _hintTimer = null;
    if (mounted && _hint) setState(() => _hint = false);
  }

  /// The view slides out still playing, and its streams stop once it is
  /// gone ([NativeCameraPlayer.closing]).
  void _closeView() {
    _clearPendingTap();
    _hideHint();
    compassClose(c, 'camera', c.camera.hideView);
  }

  // ── Touch ─────────────────────────────────────────────────────────────

  /// The camera zooming applies to: the expanded one, or the only one,
  /// and none while several share the screen or on the screensaver.
  String? get _zoomId {
    if (!widget.interactive || !c.settings.get(defs.cameraPinchZoom)) {
      return null;
    }
    final cameras = _cameras;
    return _focus ?? (cameras.length == 1 ? cameras.first.id : null);
  }

  Rect? get _zoomRect {
    final id = _zoomId;
    if (id == null) return null;
    for (final slot in _slots) {
      if (slot.id == id) return slot.rect;
    }
    return null;
  }

  void _clearPendingTap() {
    _tapTimer?.cancel();
    _tapTimer = null;
    _lastTapSlot = null;
    _lastTapAt = null;
  }

  void _resetZoom() {
    _scale = 1;
    _offset = Offset.zero;
  }

  /// Keeps the picture's own edges inside its tile: a picture of another
  /// shape than its tile is letterboxed, and panning over the bars is
  /// panning into nothing.
  void _clampZoom() {
    final rect = _zoomRect;
    if (rect == null) return;
    final media = _streams[_zoomId]?.mediaSize;
    var shown = rect.size;
    if (media != null && media.width > 0 && media.height > 0) {
      final fit = math.min(
        rect.width / media.width,
        rect.height / media.height,
      );
      shown = media * fit;
    }
    final maxX = math.max(0.0, (shown.width * _scale - rect.width) / 2);
    final maxY = math.max(0.0, (shown.height * _scale - rect.height) / 2);
    _offset = Offset(
      _offset.dx.clamp(-maxX, maxX),
      _offset.dy.clamp(-maxY, maxY),
    );
  }

  ({double distance, Offset center}) _pinchPoints() {
    final points = _points.values.take(2).toList();
    return (
      distance: math.max(1, (points[0] - points[1]).distance),
      center: (points[0] + points[1]) / 2,
    );
  }

  void _onDown(PointerDownEvent e) {
    if (!widget.interactive) return;
    if (_points.isEmpty) {
      _travel = 0;
      _multi = false;
    }
    _points[e.pointer] = e.localPosition;
    if (_points.length > 1) _multi = true;
    // Panning a zoomed picture is not a Compass swipe.
    if (_zoomId != null && _scale > 1) CompassTouchClaims.claim(e.pointer);
    if (_points.length == 2 && _zoomId != null) {
      final start = _pinchPoints();
      _pinch = (
        distance: start.distance,
        center: start.center,
        scale: _scale,
        offset: _offset,
      );
      _clearPendingTap();
    }
    // A finger that lands to pinch or to pan is not the start of an edge
    // swipe: dragging a zoomed picture rightwards must not close the view.
    _swipeStart = _points.length == 1 && _scale == 1 && e.localPosition.dx <= 36
        ? e.localPosition
        : null;
  }

  void _onMove(PointerMoveEvent e) {
    final point = _points[e.pointer];
    if (point == null) return;
    final delta = e.localPosition - point;
    _points[e.pointer] = e.localPosition;
    final rect = _zoomRect;
    if (rect == null) return;
    final pinch = _pinch;
    if (pinch != null && _points.length >= 2) {
      final now = _pinchPoints();
      final center = rect.center;
      final scale = (pinch.scale * (now.distance / pinch.distance)).clamp(
        1.0,
        _zoomMax,
      );
      // Whatever lies between the fingers holds still while the scale
      // changes, so the zoom goes where the fingers are, and the pair
      // dragging moves the picture with it.
      final ratio = scale / pinch.scale;
      _scale = scale;
      _offset =
          now.center - center - (pinch.center - center - pinch.offset) * ratio;
    } else if (_points.length == 1 && _scale > 1) {
      _offset += delta;
    } else {
      return;
    }
    _travel += delta.dx.abs() + delta.dy.abs();
    _clampZoom();
    setState(() {});
  }

  void _onUp(PointerUpEvent e) {
    CompassTouchClaims.release(e.pointer);
    if (!widget.interactive) {
      widget.onDismiss?.call();
      return;
    }
    _points.remove(e.pointer);
    if (_points.length < 2) _pinch = null;
    final swipe = _swipeStart;
    _swipeStart = null;
    if (swipe != null) {
      final dx = e.localPosition.dx - swipe.dx;
      final dy = (e.localPosition.dy - swipe.dy).abs();
      if (dx >= 80 && dx > dy) {
        _clearPendingTap();
        if (_focus != null) {
          _setFocus(null, notify: true);
        } else {
          _closeView();
        }
        return;
      }
    }
    if (_points.isNotEmpty || _multi || _travel > _slop) return;
    _tap(e.localPosition);
  }

  void _onCancel(PointerCancelEvent e) {
    CompassTouchClaims.release(e.pointer);
    _points.remove(e.pointer);
    if (_points.length < 2) _pinch = null;
    _swipeStart = null;
  }

  void _tap(Offset at) {
    final index = _slots.indexWhere((slot) => slot.rect.contains(at));
    if (index < 0) return;
    final id = _slots[index].id;
    // An empty slot is a tile too: a double tap there closes the view.
    final key = id ?? index;
    final now = DateTime.now();
    final last = _lastTapAt;
    if (last != null &&
        _lastTapSlot == key &&
        now.difference(last) <= _doubleTap) {
      _clearPendingTap();
      // A zoomed picture is what a double tap most likely aims at: it
      // takes the zoom off first, and the next one leaves the view.
      if (_scale > 1) {
        setState(_resetZoom);
      } else if (_focus != null) {
        _setFocus(null, notify: true);
      } else {
        _closeView();
      }
      return;
    }
    _clearPendingTap();
    _lastTapSlot = key;
    _lastTapAt = now;
    final cameras = _cameras;
    final camera = cameras.where((item) => item.id == id).firstOrNull;
    final canFocus =
        _focus == null &&
        cameras.length > 1 &&
        camera != null &&
        !camera.missing;
    _tapTimer = Timer(_doubleTap, () {
      _tapTimer = null;
      _lastTapSlot = null;
      _lastTapAt = null;
      if (!mounted) return;
      if (canFocus && _focus == null) {
        _setFocus(id, notify: true);
      } else if (_scale == 1) {
        // A double tap closes the view, or takes an expanded camera back
        // to the grid. On a zoomed picture it resets the zoom instead.
        _showHint();
      }
    });
  }

  // ── Drawing ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: _onDown,
    onPointerMove: _onMove,
    onPointerUp: _onUp,
    onPointerCancel: _onCancel,
    child: ColoredBox(
      color: const Color(0xFF111111),
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          fit: StackFit.expand,
          children: [
            ..._tiles(box.biggest),
            Positioned(
              left: 12,
              right: 12,
              bottom: 48,
              child: IgnorePointer(
                child: Center(
                  child: AnimatedOpacity(
                    opacity: _hint ? 1 : 0,
                    duration: const Duration(milliseconds: 250),
                    child: _Pill(
                      text: l10n(context).cameraViewerDoubleTapHint,
                      fontSize: 16,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      radius: 18,
                      opacity: 0.7,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  List<Widget> _tiles(Size size) {
    final cameras = _cameras;
    final names = widget.view.showCameraNames;
    final focused = cameras.where((item) => item.id == _focus).firstOrNull;
    if (focused != null) {
      _slots = [(rect: Offset.zero & size, id: focused.id)];
      return [
        Positioned.fill(
          child: _tile(focused, cameras.length, names, size.width),
        ),
      ];
    }
    final slots = math.max(
      1,
      math.max(cameras.length, widget.view.effectiveGrid),
    );
    final layout = CameraGridLayout(slots, portrait: size.width < size.height);
    // The n-th camera lives in the n-th largest slot.
    final cameraAt = <int, CameraSource>{};
    for (var rank = 0; rank < layout.priority.length; rank++) {
      if (rank < cameras.length) {
        cameraAt[layout.priority[rank]] = cameras[rank];
      }
    }
    final cellWidth =
        (size.width - _gap * (layout.columns - 1)) / layout.columns;
    final cellHeight = (size.height - _gap * (layout.rows - 1)) / layout.rows;
    final slotsDrawn = <({Rect rect, String? id})>[];
    final tiles = <Widget>[];
    for (final (index, tile) in layout.tiles.indexed) {
      final (column, row, columnSpan, rowSpan) = tile;
      final rect = Rect.fromLTWH(
        column * (cellWidth + _gap),
        row * (cellHeight + _gap),
        columnSpan * cellWidth + (columnSpan - 1) * _gap,
        rowSpan * cellHeight + (rowSpan - 1) * _gap,
      );
      final camera = cameraAt[index];
      slotsDrawn.add((rect: rect, id: camera?.id));
      tiles.add(
        Positioned.fromRect(
          rect: rect,
          child: camera == null
              ? const ColoredBox(color: Colors.black)
              : _tile(camera, cameras.length, names, rect.width),
        ),
      );
    }
    _slots = slotsDrawn;
    return tiles;
  }

  Widget _tile(CameraSource camera, int count, bool names, double width) {
    final zoomed = camera.id == _zoomId && _scale > 1;
    final transform = zoomed
        ? (Matrix4.translationValues(_offset.dx, _offset.dy, 0)
            ..scaleByDouble(_scale, _scale, 1, 1))
        : null;
    final Widget body;
    if (_inWebView(camera.id)) {
      // Told to stop rather than dropped, which its teardown needs (see
      // ClosingCameraPlayer). Coming back takes a fresh one.
      body = _WebViewTile(
        key: ValueKey('web-${camera.id}-$_webEpoch'),
        container: c,
        camera: camera,
        audio: _audioFor(camera.id, count),
        closing: !_playing,
        onPlaying: widget.onPlaying,
        transform: transform,
      );
    } else {
      final stream = _streams[camera.id];
      body = stream == null
          ? const ColoredBox(color: Colors.black)
          : _StreamTile(
              key: ObjectKey(stream),
              stream: stream,
              transform: transform,
            );
    }
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          body,
          if (names)
            Positioned(
              left: 12,
              bottom: 10,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: math.max(0, width * 0.75),
                ),
                child: IgnorePointer(
                  child: _Pill(
                    text: camera.name,
                    fontSize: 14,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    radius: 7,
                    opacity: 0.58,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One camera played natively: its still picture until the first frame,
/// the picture itself and what it is doing.
class _StreamTile extends StatelessWidget {
  const _StreamTile({super.key, required this.stream, this.transform});

  final CameraStream stream;
  final Matrix4? transform;

  Widget _zoomed(Widget child) {
    final t = transform;
    return t == null
        ? child
        : Transform(transform: t, alignment: Alignment.center, child: child);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: stream,
    builder: (context, _) {
      final media = _media();
      final snapshot = stream.live ? null : stream.snapshot;
      final status = stream.status?.call(l10n(context));
      return Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Colors.black),
          if (media != null) _zoomed(media),
          // Over the video, framed the same way, so the live picture
          // replaces it in place (issue #1663).
          if (snapshot != null)
            _zoomed(
              Image.network(
                snapshot,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          if (status != null && status.isNotEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: snapshot != null
                    ? _Pill(
                        text: status,
                        fontSize: 15,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        radius: 8,
                        opacity: 0.58,
                        color: const Color(0xFFDDDDDD),
                        maxLines: 3,
                      )
                    : Text(
                        status,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFFAAAAAA),
                          fontSize: 15,
                        ),
                      ),
              ),
            ),
        ],
      );
    },
  );

  Widget? _media() {
    final peer = stream.peer;
    if (peer != null && peer.showing.value) {
      return RTCVideoView(peer.renderer, filterQuality: FilterQuality.medium);
    }
    final video = stream.video;
    if (video != null && video.value.isInitialized) {
      final size = video.value.size;
      return FittedBox(
        fit: BoxFit.contain,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: size.width > 0 ? size.width : 16,
          height: size.height > 0 ? size.height : 9,
          child: VideoPlayer(video),
        ),
      );
    }
    final mjpeg = stream.mjpeg;
    if (mjpeg != null) {
      return ValueListenableBuilder(
        valueListenable: mjpeg.frame,
        builder: (context, image, _) => image == null
            ? const SizedBox.shrink()
            : RawImage(
                image: image,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
              ),
      );
    }
    return null;
  }
}

/// One camera in the WebView player: for its sound, or for a stream no
/// native way decodes. The tile takes no touches; the view handles them.
class _WebViewTile extends StatelessWidget {
  const _WebViewTile({
    super.key,
    required this.container,
    required this.camera,
    required this.audio,
    required this.closing,
    this.onPlaying,
    this.transform,
  });

  final AppContainer container;
  final CameraSource camera;
  final bool audio;
  final bool closing;
  final VoidCallback? onPlaying;
  final Matrix4? transform;

  @override
  Widget build(BuildContext context) {
    final t = transform;
    final Widget player = IgnorePointer(
      child: CameraPlayer(
        key: ValueKey('${camera.id}-$audio'),
        container: container,
        view: CameraViewConfig(
          id: 'tile-${camera.id}',
          name: camera.name,
          cameraIds: [camera.id],
          showCameraNames: false,
          grid: 1,
        ),
        interactive: false,
        tileAudio: audio,
        closing: closing,
        onPlaying: onPlaying,
      ),
    );
    return t == null
        ? player
        : Transform(transform: t, alignment: Alignment.center, child: player);
  }
}

/// Text on a dark rounded backing, readable over any picture.
class _Pill extends StatelessWidget {
  const _Pill({
    required this.text,
    required this.fontSize,
    required this.padding,
    required this.radius,
    required this.opacity,
    this.color = Colors.white,
    this.maxLines = 1,
  });

  final String text;
  final double fontSize;
  final EdgeInsets padding;
  final double radius;
  final double opacity;
  final Color color;
  final int maxLines;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: opacity),
      borderRadius: BorderRadius.circular(radius),
    ),
    child: Padding(
      padding: padding,
      child: Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          height: 1.25,
          decoration: TextDecoration.none,
          fontWeight: FontWeight.normal,
        ),
      ),
    ),
  );
}
