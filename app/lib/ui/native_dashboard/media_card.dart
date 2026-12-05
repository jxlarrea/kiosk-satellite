import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_media.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';

/// A Mini media player card's measures, which it draws by and the layout
/// sizes it with: the artwork beside the track, the progress under them
/// and a row of controls.
class MiniPlayerSizes {
  const MiniPlayerSizes(this.m);

  final DashboardMetrics m;

  double get pad => m.inset;
  double get art => (m.rowHeight * 1.3).roundToDouble();
  double get bar => 4;
  double get controls => m.featureHeight;

  double get height => 2 * pad + art + m.gap + bar + m.gap + controls;
}

/// The height a Mini media player card takes sized to its content.
double miniPlayerHeight(DashboardCard card, DashboardMetrics m) =>
    MiniPlayerSizes(m).height;

/// The kiosk's own player as a card, as the floating player shows it: the
/// artwork beside the title, the artist and the speaker it plays on, the
/// progress, previous, play or pause and next, the volume where the
/// player takes one (`show_volume`) and a button into the Music Library
/// (`show_library`). A tap on the artwork or the title opens the full
/// screen Now Playing view. With nothing playing it says so and keeps the
/// way into the library.
class MiniMediaPlayerCard extends StatefulWidget {
  const MiniMediaPlayerCard({
    super.key,
    required this.card,
    required this.scope,
  });

  final DashboardCard card;
  final CardScope scope;

  @override
  State<MiniMediaPlayerCard> createState() => _MiniMediaPlayerCardState();
}

class _MiniMediaPlayerCardState extends State<MiniMediaPlayerCard> {
  DashboardMedia? get _media => widget.scope.manager.media;

  Uint8List? _art;
  String _artUrl = '';
  Timer? _tick;
  bool _shown = true;

  /// The volume while a finger sets it, and a little after, until the
  /// player reports it back.
  double? _volume;
  Timer? _volumeSettle;
  DateTime _volumeSent = DateTime(0);

  @override
  void initState() {
    super.initState();
    _media?.nowPlaying.addListener(_follow);
    _follow();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.valuesOf(context).enabled;
    _follow();
  }

  @override
  void dispose() {
    _media?.nowPlaying.removeListener(_follow);
    _tick?.cancel();
    _volumeSettle?.cancel();
    super.dispose();
  }

  /// Fetches new artwork and moves the progress each second while it
  /// plays and shows.
  void _follow() {
    final now = _media?.nowPlaying.value;
    final url = '${now?['artworkUrl'] ?? ''}';
    if (url != _artUrl) {
      _artUrl = url;
      _art = null;
      if (url.isNotEmpty) {
        unawaited(
          _media!.artwork(url).then((bytes) {
            if (mounted && _artUrl == url) setState(() => _art = bytes);
          }),
        );
      }
    }
    final ticking =
        _shown &&
        now?['playing'] == true &&
        ((now?['durationMs'] as num?)?.toInt() ?? 0) > 0;
    if (ticking && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!ticking) {
      _tick?.cancel();
      _tick = null;
    }
    if (mounted) setState(() {});
  }

  /// How far the track has played, 0 to 1, moved on from the last report
  /// while it plays.
  double _progress(Map<String, Object?> now) {
    final duration = (now['durationMs'] as num?)?.toInt() ?? 0;
    if (duration <= 0) return 0;
    var position = (now['positionMs'] as num?)?.toInt() ?? 0;
    final at = (now['receivedAt'] as num?)?.toInt();
    if (now['playing'] == true && at != null) {
      position += DateTime.now().millisecondsSinceEpoch - at;
    }
    return (position / duration).clamp(0.0, 1.0);
  }

  /// Sends the volume at most every 150 ms while it moves, and the last.
  void _setVolume(double v, {bool last = false}) {
    setState(() => _volume = v);
    final now = DateTime.now();
    if (last || now.difference(_volumeSent).inMilliseconds >= 150) {
      _volumeSent = now;
      unawaited(_media?.setVolume(v.round()));
    }
    _volumeSettle?.cancel();
    if (last) {
      _volumeSettle = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _volume = null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, t = scope.theme, m = scope.metrics;
    final l = l10n(context);
    final z = MiniPlayerSizes(m);
    final media = _media;
    final now = media?.nowPlaying.value;
    final playing = now?['playing'] == true;
    final config = widget.card.config;
    final supported =
        (now?['supportedCommands'] as List?)?.map((e) => '$e').toSet() ??
        const <String>{};
    bool has(String command) =>
        now != null && (supported.isEmpty || supported.contains(command));
    final title = '${now?['title'] ?? ''}';
    final artist = [
      now?['artist'],
      now?['album'],
    ].where((v) => v != null && '$v'.isNotEmpty).join(' · ');
    final player = now == null ? '' : media?.playerName ?? '';
    final library =
        config['show_library'] != false && (media?.libraryAvailable ?? false);
    final volume =
        config['show_volume'] != false &&
        now != null &&
        (media?.volumeAvailable ?? false);
    final ctl = t.controls;
    final art = _art;
    // The artwork and the track open the full screen player.
    final open = now == null
        ? null
        : scope.tapped(() => unawaited(media!.showNowPlaying()));

    Widget button(
      IconData icon,
      String label,
      VoidCallback? onTap, {
      bool lit = false,
    }) {
      final size = Size.square(z.controls);
      return Semantics(
        button: true,
        label: label,
        child: SizedBox.fromSize(
          size: size,
          child: Material(
            color: ctl.fillFor(lit, t.primary),
            shape: ctl.shape(size, on: lit, accent: t.primary),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap == null ? null : scope.tapped(onTap),
              child: Icon(
                icon,
                size: z.controls * .55,
                color: onTap == null
                    ? ctl.mutedIcon.withValues(alpha: .4)
                    : lit
                    ? ctl.onIcon(t.primary)
                    : ctl.icon,
              ),
            ),
          ),
        ),
      );
    }

    return CardShell(
      scope: scope,
      child: Padding(
        padding: EdgeInsets.all(z.pad),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: z.art,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: open,
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(
                        (m.radius * .6).clamp(4, 14),
                      ),
                      child: SizedBox.square(
                        dimension: z.art,
                        child: art != null
                            ? Image.memory(
                                art,
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                                cacheWidth:
                                    (z.art *
                                            MediaQuery.devicePixelRatioOf(
                                              context,
                                            ))
                                        .round(),
                              )
                            : ColoredBox(
                                color: t.box,
                                child: Icon(
                                  Icons.music_note,
                                  size: z.art * .45,
                                  color: t.muted,
                                ),
                              ),
                      ),
                    ),
                    SizedBox(width: m.inset),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            now == null ? l.libraryNothingPlaying : title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: now == null
                                ? scope.bodyText.copyWith(color: t.muted)
                                : scope.titleText,
                          ),
                          if (artist.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: scope.secondaryText,
                            ),
                          ],
                          if (player.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Icon(
                                  Icons.speaker_outlined,
                                  size: m.state + 2,
                                  color: t.muted,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    player,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: scope.secondaryText,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: m.gap),
            // How far the track has played.
            SizedBox(
              height: z.bar,
              child: CustomPaint(
                painter: _ProgressBar(
                  value: now == null ? 0 : _progress(now),
                  track: ctl.track,
                  fill: ctl.sliderFill(t.primary),
                ),
              ),
            ),
            SizedBox(height: m.gap),
            SizedBox(
              height: z.controls,
              child: Row(
                children: [
                  button(
                    Icons.skip_previous,
                    l.mediaPreviousTrack,
                    has('previous')
                        ? () => unawaited(media!.control('previous'))
                        : null,
                  ),
                  SizedBox(width: m.gap),
                  button(
                    playing ? Icons.pause : Icons.play_arrow,
                    playing ? l.mediaPause : l.mediaPlay,
                    has(playing ? 'pause' : 'play')
                        ? () => unawaited(
                            media!.control(playing ? 'pause' : 'play'),
                          )
                        : null,
                    lit: now != null,
                  ),
                  SizedBox(width: m.gap),
                  button(
                    Icons.skip_next,
                    l.mediaNextTrack,
                    has('next')
                        ? () => unawaited(media!.control('next'))
                        : null,
                  ),
                  SizedBox(width: m.inset),
                  Expanded(
                    child: volume
                        ? _VolumeSlider(
                            value:
                                _volume ??
                                (media!.volumeLevel ?? 0).toDouble().clamp(
                                  0,
                                  100,
                                ),
                            theme: t,
                            label: l.mediaVolume,
                            onChanged: _setVolume,
                            onEnd: (v) => _setVolume(v, last: true),
                          )
                        : const SizedBox(),
                  ),
                  if (library) ...[
                    SizedBox(width: m.inset),
                    button(
                      Icons.library_music_outlined,
                      l.libraryTitle,
                      () => unawaited(
                        scope.manager.runAction(const {
                          'action': 'navigate',
                          'navigation_path': 'ks://music-library',
                        }),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The track's progress: a thin track filled to where it has played.
class _ProgressBar extends CustomPainter {
  const _ProgressBar({
    required this.value,
    required this.track,
    required this.fill,
  });

  final double value;
  final Color track;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, r),
      Paint()..color = track,
    );
    if (value <= 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & Size(size.width * value, size.height),
        r,
      ),
      Paint()..color = fill,
    );
  }

  @override
  bool shouldRepaint(_ProgressBar old) =>
      old.value != value || old.track != track || old.fill != fill;
}

/// The player's volume, 0 to 100: a slim track filled to the level with a
/// knob, set by a tap or a drag along it, in the theme's slider colors.
class _VolumeSlider extends StatelessWidget {
  const _VolumeSlider({
    required this.value,
    required this.theme,
    required this.label,
    required this.onChanged,
    required this.onEnd,
  });

  final double value;
  final DashboardTheme theme;
  final String label;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onEnd;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      double at(double x) => (x / box.maxWidth * 100).clamp(0, 100);
      var last = value;
      return Semantics(
        slider: true,
        label: label,
        value: '${value.round()}%',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => onEnd(at(d.localPosition.dx)),
          onHorizontalDragUpdate: (d) =>
              onChanged(last = at(d.localPosition.dx)),
          onHorizontalDragEnd: (_) => onEnd(last),
          child: CustomPaint(
            size: Size(box.maxWidth, box.maxHeight),
            painter: _VolumePainter(
              value: value / 100,
              track: theme.controls.track,
              fill: theme.controls.sliderFill(theme.primary),
              knob: theme.controls.knob(theme.primary),
            ),
          ),
        ),
      );
    },
  );
}

class _VolumePainter extends CustomPainter {
  const _VolumePainter({
    required this.value,
    required this.track,
    required this.fill,
    required this.knob,
  });

  final double value;
  final Color track;
  final Color fill;
  final Color knob;

  @override
  void paint(Canvas canvas, Size size) {
    const h = 6.0, k = 8.0;
    final y = size.height / 2;
    final left = k, right = size.width - k;
    final x = left + (right - left) * value;
    final r = const Radius.circular(h / 2);
    canvas
      ..drawRRect(
        RRect.fromLTRBR(left, y - h / 2, right, y + h / 2, r),
        Paint()..color = track,
      )
      ..drawRRect(
        RRect.fromLTRBR(left, y - h / 2, x, y + h / 2, r),
        Paint()..color = fill,
      )
      ..drawCircle(Offset(x, y), k, Paint()..color = knob);
  }

  @override
  bool shouldRepaint(_VolumePainter old) =>
      old.value != value ||
      old.track != track ||
      old.fill != fill ||
      old.knob != knob;
}
