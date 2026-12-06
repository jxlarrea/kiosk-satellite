import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show RTCVideoValue;
import 'package:video_player/video_player.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_cameras.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../video_surface.dart';
import 'camera_peer.dart';
import 'dashboard_cards.dart';

/// The width over the height a Picture entity card keeps, from Home
/// Assistant's `aspect_ratio` ("16:9", "16x9", "4:3", or a height in
/// percent of the width such as "56.25%"), 16:9 when it has none.
double pictureAspectRatio(DashboardCard card) {
  final raw = '${card.config['aspect_ratio'] ?? ''}'.trim();
  if (raw.endsWith('%')) {
    final pct = double.tryParse(raw.substring(0, raw.length - 1));
    if (pct != null && pct > 0) return 100 / pct;
  }
  final parts = raw.split(RegExp(r'[:x/]'));
  if (parts.length == 2) {
    final w = double.tryParse(parts[0]), h = double.tryParse(parts[1]);
    if (w != null && h != null && w > 0 && h > 0) return w / h;
  }
  return 16 / 9;
}

/// A Picture entity card of a camera, as Home Assistant's, or of one of
/// the kiosk's own cameras from Settings > Cameras (`camera`, the camera's
/// id there). A kiosk camera plays natively over WebRTC, or over Home
/// Assistant's HLS for a Home Assistant camera whose stream has no WebRTC,
/// with its still picture until the first frame and while it is stopped.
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
  VideoPlayerController? _video;
  CameraPeer? _peer;

  /// What the video in hand plays over: `webrtc` or `hls`.
  String? _protocol;
  Timer? _refresh;
  Timer? _retry;
  int _frame = 0;
  bool _shown = true;
  bool _starting = false;

  /// A kiosk camera's still picture, a link good for one fetch.
  String? _snapshot;

  /// The kiosk camera's ways to play tried since it last played, so a
  /// failed one hands over to the next before the card waits.
  final _tried = <String>{};

  // Scrolled into the view's viewport. A card out of it stops its video
  // a little after it leaves, so scrolling past does not restart it.
  bool _inView = true;
  ScrollPosition? _scroll;
  Timer? _leave;

  String? get _entity => widget.card.entity;
  DashboardCameras? get _cameras => widget.scope.manager.cameras;

  /// The kiosk camera picked, while Settings > Cameras still has it.
  String? get _cameraId {
    final id = widget.card.config['camera'];
    if (id is! String || id.isEmpty) return null;
    return _cameras?.list.any((c) => c.id == id) == true ? id : null;
  }

  bool get _kiosk => widget.card.config['camera'] is String;
  bool get _live => widget.card.config['camera_view'] == 'live';
  bool get _editing =>
      widget.scope.preview || widget.scope.manager.editor.value != null;
  bool get _playing =>
      (_peer?.showing.value ?? false) || (_video?.value.isInitialized ?? false);

  @override
  void initState() {
    super.initState();
    // A fresh picture every ten seconds, as Home Assistant's own card.
    _refresh = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted && _shown && _inView && !_playing) _freshPicture();
    });
    widget.scope.manager.editor.addListener(_follow);
    _freshPicture();
  }

  /// A new picture: a new link for a kiosk camera, which fetches anew.
  void _freshPicture() {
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
    final scroll = Scrollable.maybeOf(context)?.position;
    if (scroll != _scroll) {
      _scroll?.removeListener(_checkView);
      _scroll = scroll?..addListener(_checkView);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkView());
    _follow();
  }

  /// Whether the card is in its scroll view's viewport: in, it plays at
  /// once, and out, it stops after 3 seconds.
  void _checkView() {
    if (!mounted) return;
    final box = context.findRenderObject();
    final port = Scrollable.maybeOf(context)?.context.findRenderObject();
    if (box is! RenderBox || port is! RenderBox || !box.attached) return;
    if (!port.attached) return;
    final top = box.localToGlobal(Offset.zero, ancestor: port).dy;
    final inView = top < port.size.height && top + box.size.height > 0;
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
      final picked = old.card.config['camera'] != widget.card.config['camera'];
      _stop();
      _tried.clear();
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
    _scroll?.removeListener(_checkView);
    _leave?.cancel();
    _refresh?.cancel();
    _retry?.cancel();
    _stop();
    super.dispose();
  }

  /// Plays the video while it should, and stops it otherwise.
  void _follow() {
    final source = _kiosk ? _cameraId : _entity;
    final want = _live && _shown && _inView && !_editing && source != null;
    if (!want) {
      _stop();
      return;
    }
    if (_video == null && _peer == null && !_starting) unawaited(_start());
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

  /// The kiosk camera over the first of its ways to play not tried yet.
  Future<void> _startKiosk(String id) async {
    final cameras = _cameras!;
    final ways = cameras.transports(id);
    final next = ways.where((w) => !_tried.contains(w)).firstOrNull;
    if (next == null) {
      // Every way failed: the picture stays, and a while later they are
      // tried again from the first.
      _tried.clear();
      _again(const Duration(seconds: 15));
      return;
    }
    _tried.add(next);
    _starting = true;
    try {
      if (next == 'hls') {
        final url = await cameras.hlsUrl(id);
        if (url == null) {
          _log('got no HLS stream for camera $id');
          _starting = false;
          return _startKiosk(id);
        }
        await _playHls(url, 'camera $id');
        return;
      }
      final peer = CameraPeer(
        cameras: cameras,
        cameraId: id,
        onFailed: (why) {
          _log('WebRTC for camera $id failed: $why');
          if (!mounted || _peer == null) return;
          _stop();
          unawaited(_startKiosk(id));
        },
      );
      peer.showing.addListener(() {
        if (!mounted || !peer.showing.value || _peer != peer) return;
        _tried.clear();
        setState(() {});
      });
      // Logged once the video's size is known, a moment after its first
      // frame.
      void sized() {
        final v = peer.renderer.value;
        if (v.width <= 0) return;
        peer.renderer.removeListener(sized);
        _log(
          'playing camera $id over WebRTC, '
          '${v.width.round()}x${v.height.round()}',
        );
      }

      peer.renderer.addListener(sized);
      setState(() {
        _peer = peer;
        _protocol = 'webrtc';
      });
      _starting = false;
      await peer.start();
    } finally {
      _starting = false;
    }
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
      _tried.clear();
      setState(() {
        _video = video;
        _protocol = 'hls';
      });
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
    final id = _cameraId;
    if (id != null && !_starting) {
      unawaited(_startKiosk(id));
    } else {
      _again(const Duration(seconds: 10));
    }
  }

  void _stop() {
    final video = _video, peer = _peer;
    _video = null;
    _peer = null;
    _protocol = null;
    if (video != null) {
      video.removeListener(_onVideo);
      unawaited(video.dispose());
    }
    if (peer != null) unawaited(peer.close());
    if ((video != null || peer != null) && mounted) {
      // A fresh picture under the next try.
      _freshPicture();
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, t = scope.theme, m = scope.metrics;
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
          : Image.network(
              url,
              fit: fit,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => off,
            );
    } else {
      final target = entity == null
          ? null
          : scope.manager.cameraSnapshot?.call(entity);
      picture = target == null
          ? off
          : Image.network(
              // A new address each refresh, so the picture is fetched anew.
              '${target.uri}?ks=$_frame',
              headers: {'Authorization': 'Bearer ${target.token}'},
              fit: fit,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => off,
            );
    }
    final video = _video, peer = _peer;
    final Widget? moving;
    if (peer != null && peer.showing.value) {
      moving = ValueListenableBuilder<RTCVideoValue>(
        valueListenable: peer.renderer,
        builder: (context, v, _) => FittedBox(
          fit: fit,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: 1000 * (v.aspectRatio > 0 ? v.aspectRatio : 16 / 9),
            height: 1000,
            child: Texture(
              textureId: peer.renderer.textureId!,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ),
      );
    } else if (video != null && video.value.isInitialized) {
      moving = FittedBox(
        fit: fit,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: video.value.size.width,
          height: video.value.size.height,
          child: VideoPlayer(video),
        ),
      );
    } else {
      moving = null;
    }
    final showName = config['show_name'] != false;
    // A kiosk camera has no state of its own to show.
    final showState = config['show_state'] != false && entity != null;
    final cameraName = _kiosk
        ? _cameras?.list
              .where((c) => c.id == config['camera'])
              .firstOrNull
              ?.name
        : null;
    return CardShell(
      scope: scope,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(m.radius),
        child: Material(
          color: Colors.black,
          child: InkWell(
            onTap: runCardAction(scope, tapAction(widget.card, entity), entity),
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
                    ),
                  ),
                if (config['show_protocol'] == true)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: _ProtocolLabel(
                      text: moving == null
                          ? l10n(context).nativeDashboardsSnapshot
                          : _protocol == 'webrtc'
                          ? 'WebRTC'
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
  });

  final DashboardCard card;
  final CardScope scope;

  /// The kiosk camera's name, for a card of one.
  final String? name;
  final bool showName;
  final bool showState;

  @override
  Widget build(BuildContext context) {
    final m = scope.metrics;
    final id = card.entity;
    return ValueListenableBuilder<EntityState?>(
      valueListenable: id == null
          ? ValueNotifier<EntityState?>(null)
          : scope.manager.entities.watch(id),
      builder: (context, s, _) => Container(
        color: const Color(0x4D000000),
        padding: EdgeInsets.symmetric(horizontal: m.inset, vertical: 10),
        child: DefaultTextStyle.merge(
          style: TextStyle(fontSize: m.name, color: Colors.white),
          child: Row(
            children: [
              if (showName)
                Expanded(
                  child: Text(
                    card.name ?? name ?? s?.friendlyName ?? id ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              if (showState) Text(s == null ? '' : stateText(scope, s)),
            ],
          ),
        ),
      ),
    );
  }
}
