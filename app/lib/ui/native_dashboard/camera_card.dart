import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../video_surface.dart';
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

/// A Picture entity card of a camera, as Home Assistant's: the camera's
/// picture, refreshed every ten seconds, or with `camera_view: live` its
/// video, played from Home Assistant's HLS stream by the platform's own
/// player, the picture showing until the first frame. `fit_mode` (cover,
/// contain or fill) fits it to the card, and a footer shows the name and
/// state unless `show_name` and `show_state` are false. The video stops
/// while the dashboard is hidden (a screensaver over it) and in edit mode.
class CameraCard extends StatefulWidget {
  const CameraCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<CameraCard> createState() => _CameraCardState();
}

class _CameraCardState extends State<CameraCard> {
  VideoPlayerController? _video;
  Timer? _refresh;
  Timer? _retry;
  int _frame = 0;
  bool _shown = true;
  bool _starting = false;

  // Scrolled into the view's viewport. A card out of it stops its video
  // a little after it leaves, so scrolling past does not restart it.
  bool _inView = true;
  ScrollPosition? _scroll;
  Timer? _leave;

  String? get _entity => widget.card.entity;
  bool get _live => widget.card.config['camera_view'] == 'live';
  bool get _editing =>
      widget.scope.preview || widget.scope.manager.editor.value != null;

  @override
  void initState() {
    super.initState();
    // A fresh picture every ten seconds, as Home Assistant's own card.
    _refresh = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted && _shown && _inView && _video == null) {
        setState(() => _frame++);
      }
    });
    widget.scope.manager.editor.addListener(_follow);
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
        setState(() => _frame++);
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
      _stop();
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
    final want = _live && _shown && _inView && !_editing && _entity != null;
    if (!want) {
      _stop();
      return;
    }
    if (_video == null && !_starting) unawaited(_start());
  }

  Future<void> _start() async {
    final entity = _entity;
    final stream = widget.scope.manager.cameraStream;
    if (entity == null || stream == null) return;
    _starting = true;
    try {
      final url = await stream(entity);
      if (url == null) {
        widget.scope.manager.log.warn(
          'dashboards',
          'Camera card got no stream for $entity from Home Assistant',
        );
        _retry?.cancel();
        _retry = Timer(const Duration(seconds: 30), _follow);
        return;
      }
      if (!mounted) return;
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
        onFallback: (e) => widget.scope.manager.log.warn(
          'dashboards',
          'Camera card decoder refused the video surface, retrying on a '
              'platform view: $e',
        ),
      );
      if (!mounted || !(_live && _shown && _inView && !_editing)) {
        await video.dispose();
        return;
      }
      await video.setVolume(0);
      await video.play();
      video.addListener(_onVideo);
      widget.scope.manager.log.info(
        'dashboards',
        'Camera card playing $entity, ${video.value.size.width.round()}x${video.value.size.height.round()}',
      );
      setState(() => _video = video);
    } catch (e) {
      widget.scope.manager.log.warn(
        'dashboards',
        'Camera card could not play $entity: $e',
      );
      // The picture stays, and the video is tried again in a while.
      _retry?.cancel();
      _retry = Timer(const Duration(seconds: 30), _follow);
    } finally {
      _starting = false;
    }
  }

  void _onVideo() {
    final video = _video;
    if (video == null || !video.value.hasError) return;
    _stop();
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 10), _follow);
  }

  void _stop() {
    final video = _video;
    _video = null;
    if (video != null) {
      video.removeListener(_onVideo);
      unawaited(video.dispose());
      if (mounted) setState(() {});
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
    final target = entity == null
        ? null
        : scope.manager.cameraSnapshot?.call(entity);
    final video = _video;
    final picture = target == null
        ? Center(
            child: Icon(Icons.videocam_off_outlined, color: t.muted, size: 40),
          )
        : Image.network(
            // A new address each refresh, so the picture is fetched anew.
            '${target.uri}?ks=$_frame',
            headers: {'Authorization': 'Bearer ${target.token}'},
            fit: fit,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => Center(
              child: Icon(
                Icons.videocam_off_outlined,
                color: t.muted,
                size: 40,
              ),
            ),
          );
    final playing = video != null && video.value.isInitialized;
    final showName = config['show_name'] != false;
    final showState = config['show_state'] != false;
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
                if (playing)
                  FittedBox(
                    fit: fit,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: video.value.size.width,
                      height: video.value.size.height,
                      child: VideoPlayer(video),
                    ),
                  ),
                if (showName || showState)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _Footer(
                      card: widget.card,
                      scope: scope,
                      showName: showName,
                      showState: showState,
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

/// The band across a picture's foot with the camera's name and state, as
/// Home Assistant's Picture entity card shows them.
class _Footer extends StatelessWidget {
  const _Footer({
    required this.card,
    required this.scope,
    required this.showName,
    required this.showState,
  });

  final DashboardCard card;
  final CardScope scope;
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
                    card.name ?? s?.friendlyName ?? id ?? '',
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
