import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../l10n/messages.dart';
import '../../managers/camera/kiosk_cameras.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../camera_player/camera_stream.dart';
import '../camera_player/camera_stream_picture.dart';
import '../resized_image.dart';
import '../video_surface.dart';
import 'dashboard_cards.dart';
import 'card_picture.dart';
import 'scrolling_cards.dart';

final _aspectRatioSep = RegExp(r'[:x/]');

/// The width over the height a Picture entity card keeps, from Home
/// Assistant's `aspect_ratio` ("16:9", "16x9", "4:3", or a height in
/// percent of the width such as "56.25%"), 16:9 when it has none.
double pictureAspectRatio(DashboardCard card) {
  final raw = '${card.config['aspect_ratio'] ?? ''}'.trim();
  if (raw.endsWith('%')) {
    final pct = double.tryParse(raw.substring(0, raw.length - 1));
    if (pct != null && pct > 0) return 100 / pct;
  }
  final parts = raw.split(_aspectRatioSep);
  if (parts.length == 2) {
    final w = double.tryParse(parts[0]), h = double.tryParse(parts[1]);
    if (w != null && h != null && w > 0 && h > 0) return w / h;
  }
  return 16 / 9;
}

/// A Picture entity card of a camera, as Home Assistant's, or of one of
/// the kiosk's own cameras from Settings > Cameras (`camera`, the camera's
/// id there). A kiosk camera plays through a [CameraStream], as in the
/// camera view: over WebRTC, Go2RTC's or Home Assistant's HLS, or Home
/// Assistant's MJPEG, in the order Settings > Cameras gives, with its still
/// picture until the first frame and while it is stopped.
/// A Home Assistant camera entity shows its picture, refreshed every ten
/// seconds, or with `camera_view: live` its video from Home Assistant's
/// HLS stream. `fit_mode` (cover, contain or fill) fits it to the card, a
/// footer shows the name and state unless `show_name` and `show_state` are
/// false, and `show_protocol` puts what it plays over in the top right
/// corner. The video stops while the dashboard is hidden (a screensaver
/// over it), out of view and in edit mode.
class CameraCard extends StatefulWidget {
  const CameraCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<CameraCard> createState() => _CameraCardState();
}

class _CameraCardState extends State<CameraCard> {
  /// A Home Assistant camera entity's HLS video.
  VideoPlayerController? _video;

  /// A kiosk camera playing.
  CameraStream? _stream;
  bool _streamLive = false;
  String? _streamProtocol;
  Timer? _refresh;
  Timer? _retry;
  int _frame = 0;
  int _ticks = 0;
  bool _shown = true;
  bool _starting = false;

  /// A kiosk camera's still picture, a link good for one fetch.
  String? _snapshot;

  // Scrolled into the view's viewport. A card out of it stops its video
  // a little after it leaves, so scrolling past does not restart it.
  bool _inView = true;
  List<ScrollableState> _scrollers = const [];
  List<ScrollPosition> _scrolls = const [];
  Timer? _leave;

  String? get _entity => widget.card.entity;
  KioskCameras? get _cameras => widget.scope.manager.cameras;

  /// The kiosk camera picked, while Settings > Cameras still has it: by
  /// its id on the kiosk that picked it, and by what it plays on the other
  /// kiosks of a fleet.
  String? get _cameraId => pickedCamera(
    _cameras,
    widget.card.config['camera'],
    widget.card.config['camera_source'],
  );

  bool get _kiosk => widget.card.config['camera'] is String;
  bool get _live => widget.card.config['camera_view'] == 'live';
  bool get _editing =>
      widget.scope.preview || widget.scope.manager.editor.value != null;
  bool get _playing =>
      (_stream?.live ?? false) || (_video?.value.isInitialized ?? false);

  bool get _animatedStill {
    if (_kiosk) return SizedImage.wasAnimated(_snapshot);
    final entity = _entity;
    if (entity == null) return false;
    final target = widget.scope.manager.cameraSnapshot?.call(entity);
    return SizedImage.wasAnimated(target?.uri.toString());
  }

  @override
  void initState() {
    super.initState();
    widget.scope.manager.editor.addListener(_follow);
    _freshPicture();
    _syncRefresh();
  }

  /// Arms the 10-second still-snapshot refresh timer only while visible and
  /// not actively streaming live video.
  void _syncRefresh() {
    final wantRefresh = mounted && _shown && _inView && !_playing;
    if (wantRefresh && _refresh == null) {
      // A fresh picture every ten seconds for a still camera or every minute
      // when the camera serves an animated image so a multi-frame loop plays
      // through without being cut short.
      _refresh = Timer.periodic(const Duration(seconds: 10), (_) {
        if (!mounted || !_shown || !_inView || _playing) return;
        _ticks++;
        if (_animatedStill && _ticks % 6 != 0) return;
        _freshPicture();
      });
    } else if (!wantRefresh && _refresh != null) {
      _refresh?.cancel();
      _refresh = null;
    }
  }

  /// A new picture: a new link for a kiosk camera, which fetches anew.
  void _freshPicture() {
    _ticks = 0;
    final id = _cameraId;
    if (id == null) {
      if (_kiosk) return;
      setState(() => _frame++);
      return;
    }
    unawaited(
      _cameras!.snapshotUrl(id).then((url) {
        if (mounted && url != null && _cameraId == id) {
          setState(() => _snapshot = url);
        }
      }),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Offstage under a screensaver, the dashboard's tickers stop: so does
    // the video.
    _shown = TickerMode.valuesOf(context).enabled;
    _unfollowScrolls();
    _scrollers = scrollersAround(context);
    _scrolls = [
      for (final s in _scrollers) s.position..addListener(_checkView),
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkView());
    _follow();
  }

  void _unfollowScrolls() {
    for (final s in _scrolls) {
      s.removeListener(_checkView);
    }
  }

  /// Whether the card is in the viewport of its view, and of a card that
  /// scrolls it: in, it plays at once, and out, it stops after 3 seconds.
  void _checkView() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || _scrollers.isEmpty) return;
    var inView = true;
    for (final s in _scrollers) {
      final port = s.mounted ? s.context.findRenderObject() : null;
      if (port is! RenderBox || !port.attached) return;
      final top = box.localToGlobal(Offset.zero, ancestor: port).dy;
      if (top >= port.size.height || top + box.size.height <= 0) inView = false;
    }
    if (inView) {
      _leave?.cancel();
      _leave = null;
      if (!_inView) {
        _inView = true;
        // A fresh picture until the video starts.
        _freshPicture();
        _follow();
      }
    } else if (_inView && _leave == null) {
      _leave = Timer(const Duration(seconds: 3), () {
        _leave = null;
        _inView = false;
        _follow();
      });
    }
  }

  @override
  void didUpdateWidget(CameraCard old) {
    super.didUpdateWidget(old);
    if (old.card.config != widget.card.config) {
      final picked =
          old.card.config['camera'] != widget.card.config['camera'] ||
          old.card.config['camera_source'] !=
              widget.card.config['camera_source'];
      _stop();
      if (picked) {
        _snapshot = null;
        _freshPicture();
      }
      _follow();
    }
  }

  @override
  void dispose() {
    widget.scope.manager.editor.removeListener(_follow);
    _unfollowScrolls();
    _leave?.cancel();
    _refresh?.cancel();
    _retry?.cancel();
    _stop(refresh: false);
    super.dispose();
  }

  /// Plays the video while it should, and stops it otherwise.
  void _follow() {
    final source = _kiosk ? _cameraId : _entity;
    final want = _live && _shown && _inView && !_editing && source != null;
    if (!want) {
      _stop();
      _syncRefresh();
      return;
    }
    if (_video == null && _stream == null && !_starting) unawaited(_start());
    _syncRefresh();
  }

  Future<void> _start() async {
    final id = _cameraId;
    if (id != null) return _startKiosk(id);
    final entity = _entity;
    final stream = widget.scope.manager.cameraStream;
    if (_kiosk || entity == null || stream == null) return;
    _starting = true;
    try {
      final url = await stream(entity);
      if (url == null) {
        _log('got no stream for $entity from Home Assistant');
        _again(const Duration(seconds: 30));
        return;
      }
      await _playHls(url, entity);
    } finally {
      _starting = false;
    }
  }

  /// The kiosk camera, through the camera view's own stream: it walks the
  /// camera's ways to play and tries again by itself.
  void _startKiosk(String id) {
    final stream = CameraStream(
      cameras: _cameras!,
      log: widget.scope.manager.log,
      cameraId: id,
      fullscreen: false,
      // The card keeps its own picture under the video.
      snapshots: false,
    );
    stream.addListener(() {
      if (!mounted || _stream != stream) return;
      // The picture follows the stream by itself. The card only redraws
      // for what it shows around it: playing or not, and over what.
      if (stream.live == _streamLive && stream.protocol == _streamProtocol) {
        return;
      }
      setState(() {
        _streamLive = stream.live;
        _streamProtocol = stream.protocol;
      });
      _syncRefresh();
    });
    setState(() => _stream = stream);
    stream.start();
  }

  Future<void> _playHls(String url, String what) async {
    try {
      // The app's way of opening video: Flutter's texture, or the native
      // surface where a decoder refuses the texture (the Echo Show 8's
      // MediaTek AVC decoder, issue #374) or a device draws it badly.
      final video = await openVideo(
        (viewType) => VideoPlayerController.networkUrl(
          Uri.parse(url),
          formatHint: VideoFormat.hls,
          videoPlayerOptions: mutedVideoOptions,
          viewType: viewType,
        ),
        onFallback: (e) => _log(
          'decoder refused the video surface, retrying on a platform view: '
          '$e',
        ),
      );
      if (!mounted || !(_live && _shown && _inView && !_editing)) {
        await video.dispose();
        return;
      }
      await video.setVolume(0);
      await video.play();
      video.addListener(_onVideo);
      _log(
        'playing $what over HLS, '
        '${video.value.size.width.round()}x${video.value.size.height.round()}',
      );
      setState(() => _video = video);
      _syncRefresh();
    } catch (e) {
      _log('could not play $what: $e');
      // The picture stays, and the video is tried again in a while.
      _again(const Duration(seconds: 30));
    }
  }

  void _again(Duration after) {
    _retry?.cancel();
    _retry = Timer(after, _follow);
  }

  void _log(String message) =>
      widget.scope.manager.log.info('dashboards', 'Camera card $message');

  void _onVideo() {
    final video = _video;
    if (video == null || !video.value.hasError) return;
    _stop();
    _again(const Duration(seconds: 10));
  }

  void _stop({bool refresh = true}) {
    final video = _video, stream = _stream;
    _video = null;
    _stream = null;
    _streamLive = false;
    _streamProtocol = null;
    if (video != null) {
      video.removeListener(_onVideo);
      unawaited(video.dispose());
    }
    stream?.dispose();
    if (refresh && (video != null || stream != null) && mounted) {
      // A fresh picture under the next try.
      _freshPicture();
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, t = scope.theme;
    final config = widget.card.config;
    final fit = switch (config['fit_mode']) {
      'contain' => BoxFit.contain,
      'fill' => BoxFit.fill,
      _ => BoxFit.cover,
    };
    final entity = _entity;
    final off = Center(
      child: Icon(Icons.videocam_off_outlined, color: t.muted, size: 40),
    );
    final Widget picture;
    if (_kiosk) {
      final url = _snapshot;
      picture = url == null || _cameraId == null
          ? off
          : CardPicture(url: url, fit: fit, errorBuilder: (_, _, _) => off);
    } else {
      final target = entity == null
          ? null
          : scope.manager.cameraSnapshot?.call(entity);
      picture = target == null
          ? off
          : CardPicture(
              // A new address each refresh, so the picture is fetched anew.
              url: '${target.uri}?ks=$_frame',
              headers: {'Authorization': 'Bearer ${target.token}'},
              fit: fit,
              errorBuilder: (_, _, _) => off,
            );
    }
    final video = _video, stream = _stream;
    final Widget? moving;
    if (stream != null && _streamLive) {
      moving = RepaintBoundary(
        child: CameraStreamPicture(stream: stream, fit: fit),
      );
    } else if (video != null && video.value.isInitialized) {
      moving = RepaintBoundary(
        child: FittedBox(
          fit: fit,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: video.value.size.width,
            height: video.value.size.height,
            child: VideoPlayer(video),
          ),
        ),
      );
    } else {
      moving = null;
    }
    final showName = config['show_name'] != false;
    // A kiosk camera has no state of its own to show.
    final showState = config['show_state'] != false && entity != null;
    final cameraId = _cameraId;
    final cameraName = cameraId == null
        ? null
        : _cameras?.list.where((c) => c.id == cameraId).firstOrNull?.name;
    // Full screen opens the camera view with this camera alone: with its
    // sound, pinch zoom and its full screen stream.
    final open = scope.manager.showCamera;
    final VoidCallback? openFull =
        open == null || _editing || (_kiosk ? cameraId == null : entity == null)
        ? null
        : () => unawaited(
            open(
              cameraId: cameraId,
              entityId: _kiosk ? null : entity,
              name:
                  widget.card.name ??
                  (entity == null
                      ? null
                      : scope.nameOf(scope.manager.entities[entity])),
            ),
          );
    final fullscreen = config['show_fullscreen'] == false ? null : openFull;
    // A tap opens full screen unless the card sets a tap action of its
    // own, with the button hidden too.
    final own = config['tap_action'];
    final VoidCallback? tap = own is Map
        ? runCardAction(scope, tapAction(widget.card, entity), entity)
        : openFull == null
        ? null
        : () {
            scope.feedback(TouchFeedback.tap);
            openFull();
          };
    return CardShell(
      scope: scope,
      // The picture is clipped to the card below.
      clip: false,
      child: CardClip(
        scope: scope,
        child: Material(
          // With no card the page shows beside a picture that does not fill
          // it.
          color: widget.card.bare ? Colors.transparent : Colors.black,
          child: InkWell(
            onTap: tap,
            onLongPress: runCardAction(
              scope,
              holdAction(widget.card, entity),
              entity,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                picture,
                ?moving,
                if (showName || showState)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _Footer(
                      card: widget.card,
                      scope: scope,
                      name: cameraName,
                      showName: showName,
                      showState: showState,
                      fullscreen: fullscreen,
                    ),
                  )
                else if (fullscreen != null)
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        color: Color(0x66000000),
                        shape: BoxShape.circle,
                      ),
                      child: _FullscreenButton(onTap: fullscreen),
                    ),
                  ),
                if (config['show_protocol'] == true)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: _ProtocolLabel(
                      text: moving == null
                          ? l10n(context).nativeDashboardsSnapshot
                          : stream != null
                          ? _streamProtocol ?? ''
                          : 'HLS',
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The button that opens a camera card's camera full screen.
class _FullscreenButton extends StatelessWidget {
  const _FullscreenButton({required this.onTap});

  final VoidCallback onTap;

  /// The room the button keeps around its icon.
  static const around = 5.0;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: l10n(context).nativeDashboardsFullScreen,
    child: InkResponse(
      onTap: onTap,
      radius: 22,
      child: const Padding(
        padding: EdgeInsets.all(around),
        child: Icon(Icons.fullscreen, color: Colors.white, size: 24),
      ),
    ),
  );
}

/// What a camera card plays over, in a small dark label.
class _ProtocolLabel extends StatelessWidget {
  const _ProtocolLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0x99000000),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          height: 1.2,
        ),
      ),
    ),
  );
}

/// The band across a picture's foot with the camera's name and state, as
/// Home Assistant's Picture entity card shows them.
class _Footer extends StatelessWidget {
  const _Footer({
    required this.card,
    required this.scope,
    required this.name,
    required this.showName,
    required this.showState,
    required this.fullscreen,
  });

  final DashboardCard card;
  final CardScope scope;

  /// Opens the camera full screen, or null for no button.
  final VoidCallback? fullscreen;

  /// The kiosk camera's name, for a card of one.
  final String? name;
  final bool showName;
  final bool showState;

  @override
  Widget build(BuildContext context) {
    final m = scope.metrics;
    final id = card.entity;
    Widget bar(EntityState? s) => Container(
      color: const Color(0x4D000000),
      // The name and the button's icon stand where a card's words do:
      // the button keeps room of its own around its icon.
      padding: EdgeInsets.fromLTRB(
        m.pad,
        fullscreen == null ? 10 : 4,
        fullscreen == null ? m.pad : m.pad - _FullscreenButton.around,
        fullscreen == null ? 10 : 4,
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(fontSize: m.name, color: Colors.white),
        child: Row(
          children: [
            if (showName)
              Expanded(
                child: Text(
                  card.name ?? name ?? scope.nameOf(s) ?? id ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            if (!showName) const Spacer(),
            if (showState) Text(s == null ? '' : stateText(scope, s)),
            if (fullscreen != null) ...[
              const SizedBox(width: 4),
              _FullscreenButton(onTap: fullscreen!),
            ],
          ],
        ),
      ),
    );
    if (id == null) return bar(null);
    return ValueListenableBuilder<EntityState?>(
      valueListenable: scope.manager.entities.watch(id),
      builder: (context, s, _) => bar(s),
    );
  }
}
