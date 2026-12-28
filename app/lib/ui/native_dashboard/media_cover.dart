import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../resized_image.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'media_card.dart';

/// A Mini media player's `layout`: `cover` or `poster`, or null for the
/// standard one with its controls.
String? miniPlayerLayoutOf(Map<String, dynamic> card) =>
    switch (card['layout']) {
      'cover' => 'cover',
      'poster' => 'poster',
      _ => null,
    };

/// How many Mini media player cards wait for their artwork, which the
/// editor's picture of a view waits for as well.
int playerArtworkPending = 0;

/// [work] counted in [playerArtworkPending] until it is done.
Future<T> countedArtwork<T>(Future<T> work) {
  playerArtworkPending++;
  return work.whenComplete(() => playerArtworkPending--);
}

/// The measures of a Mini media player's Cover and Poster layouts.
class PlayerCoverSizes {
  const PlayerCoverSizes(this.m);

  final DashboardMetrics m;

  /// The room between a Poster's artwork and the title under it.
  static const posterGap = 14.0;

  double get title => m.name * 1.65;
  double get posterTitle => m.name * 1.45;
  double get artist => m.name;

  /// A line of words [size] tall in its strut, before the system's font size.
  static double line(double size) => size * 1.2;

  double get posterWords => line(posterTitle) + 3 + line(artist);

  /// The rows a card [width] wide takes sized to its content: three for a
  /// Cover, and as many as a Poster's artwork and its words fill.
  double height(String layout, double width) {
    double rows(int n) => n * m.rowHeight + (n - 1) * m.cardGap;
    if (layout != 'poster') return rows(3);
    final art = math.min(width - 2 * m.pad, m.rowHeight * 3.6);
    final all = 2 * m.pad + art + posterGap + posterWords;
    var n = 3;
    while (rows(n) < all && n < 12) {
      n++;
    }
    return rows(n);
  }
}

/// A track's artwork made ready for the Cover and Poster layouts, once for
/// each track: the artwork itself, a small blurred copy to stretch across
/// the card and the color of the ground under the words.
class PlayerArt {
  PlayerArt._(this.picture, this.backdrop, this.tone);

  final ui.Image picture;
  final ui.Image? backdrop;
  final Color tone;

  void dispose() {
    picture.dispose();
    backdrop?.dispose();
  }

  /// Decodes [art] with its short side at most [px] pixels. With [faded] it
  /// is cut square and fades in from its left side, drawn into the picture
  /// so the card needs no mask on every frame. Null when it does not decode.
  static Future<PlayerArt?> from(
    Uint8List art, {
    required int px,
    required bool faded,
  }) async {
    try {
      final (w, h) = await imageUprightSize(art);
      final scale = px / math.min(w, h);
      final codec = await instantiateResizedCodec(
        art,
        targetWidth: scale < 1 ? math.max(1, (w * scale).round()) : null,
        targetHeight: scale < 1 ? math.max(1, (h * scale).round()) : null,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      var picture = frame.image;
      final tone = await _toneOf(art, picture);
      if (faded) {
        final source = picture;
        picture = await _fade(source);
        source.dispose();
      }
      return PlayerArt._(picture, await blurredArtwork(art), tone);
    } catch (_) {
      return null;
    }
  }

  static Rect _square(ui.Image image) => Rect.fromCenter(
    center: Offset(image.width / 2, image.height / 2),
    width: math.min(image.width, image.height).toDouble(),
    height: math.min(image.width, image.height).toDouble(),
  );

  static Future<ui.Image> _fade(ui.Image source) async {
    final from = _square(source);
    final to = Offset.zero & from.size;
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..saveLayer(to, Paint())
      ..drawImageRect(source, from, to, Paint())
      ..drawRect(
        to,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            Offset.zero,
            to.topRight,
            const [Color(0x00000000), Color(0x59000000), Color(0xFF000000)],
            const [0, .22, .62],
          ),
      )
      ..restore();
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(to.width.round(), to.height.round());
    } finally {
      picture.dispose();
    }
  }

  static const _sample = 48;

  static Future<Color> _toneOf(Uint8List art, ui.Image image) async {
    final small = await cpuRgba(art, _sample, _sample);
    if (small != null) return artworkTone(small);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Offset.zero & const Size.square(_sample + 0.0),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    final scaled = await picture.toImage(_sample, _sample);
    picture.dispose();
    final data = await scaled.toByteData();
    scaled.dispose();
    return data == null
        ? groundTone(Colors.grey)
        : artworkTone(data.buffer.asUint8List());
  }
}

/// The ground of a card for artwork of these RGBA pixels: its strongest
/// color, dark enough for white words. A black and white cover gets a gray.
Color artworkTone(Uint8List rgba) {
  const buckets = 18;
  final weight = List.filled(buckets, 0.0);
  final red = List.filled(buckets, 0.0);
  final green = List.filled(buckets, 0.0);
  final blue = List.filled(buckets, 0.0);
  var total = 0.0, light = 0.0, seen = 0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
    final c = HSLColor.fromColor(Color.fromARGB(255, r, g, b));
    seen++;
    light += c.lightness;
    // Vivid colors count most. Pale ones are often only the background.
    final w =
        c.saturation *
        math.sqrt(1 - (2 * c.lightness - 1).abs()) *
        (c.lightness < .5 ? 1.6 : .25);
    if (w <= 0) continue;
    final at = (c.hue / 360 * buckets).floor() % buckets;
    weight[at] += w;
    red[at] += r * w;
    green[at] += g * w;
    blue[at] += b * w;
    total += w;
  }
  if (seen == 0 || total / seen < .03) {
    final l = seen == 0 ? .2 : (light / seen * .5).clamp(.12, .24);
    return HSLColor.fromAHSL(1, 0, 0, l).toColor();
  }
  var best = 0;
  for (var i = 1; i < buckets; i++) {
    if (weight[i] > weight[best]) best = i;
  }
  int channel(List<double> of) =>
      (of[best] / weight[best]).round().clamp(0, 255);
  return groundTone(
    Color.fromARGB(255, channel(red), channel(green), channel(blue)),
  );
}

/// [color] calm and dark enough to read white words on.
Color groundTone(Color color) {
  final from = HSLColor.fromColor(color.withValues(alpha: 1));
  var c = from
      .withSaturation(math.min(from.saturation, .55))
      .withLightness(from.lightness.clamp(.1, .34));
  bool reads(Color ground) {
    final words = Color.alphaBlend(_softInk, ground).computeLuminance();
    return (words + .05) / (ground.computeLuminance() + .05) >= 5.2;
  }

  while (c.lightness > .1 && !reads(c.toColor())) {
    c = c.withLightness(math.max(.1, c.lightness - .01));
  }
  return c.toColor();
}

/// The words on the artwork, and the quieter ones beside them.
const _ink = Colors.white;
const _softInk = Color(0xD6FFFFFF);

/// A Mini media player's Cover and Poster layouts: only the artwork and the
/// words, with no controls. A Cover lays the artwork over the whole card, at
/// the side of the words on a wide card and over them on a narrow or a tall
/// one. A Poster centers it over a blurred copy, the words under it. With
/// nothing playing it is the skin's own card, saying so.
class PlayerCover extends StatelessWidget {
  const PlayerCover({
    super.key,
    required this.scope,
    required this.layout,
    required this.size,
    required this.playing,
    required this.paused,
    required this.title,
    required this.artist,
    required this.album,
    required this.player,
    required this.art,
    required this.loading,
    required this.tv,
    required this.progress,
    required this.onTap,
    required this.onHold,
    this.buttons = const [],
  });

  final CardScope scope;
  final String layout;
  final Size size;

  /// Whether there is a track, paused or not.
  final bool playing;
  final bool paused;
  final String title;
  final String artist;
  final String album;
  final String player;
  final PlayerArt? art;

  /// Whether the track's artwork is still on its way.
  final bool loading;

  /// Whether the player is a TV, for the icon in place of an artwork.
  final bool tv;

  /// The progress along the bottom edge, or null for a track with no length.
  final Widget? progress;
  final VoidCallback? onTap;
  final VoidCallback? onHold;

  /// The round buttons in the top right corner, the power button last.
  final List<Widget> buttons;

  DashboardMetrics get m => scope.metrics;

  /// How wide [buttons] are, 0 with none.
  double get _buttonsWidth => buttons.isEmpty
      ? 0
      : buttons.length * MiniPlayerSizes(m).controls +
            (buttons.length - 1) * m.gap;

  /// Whether the icon in place of an artwork has room beside the words and
  /// [buttons]. It makes way for the words where two buttons are too wide.
  bool get _glyphFits =>
      buttons.length < 2 ||
      size.width - _buttonsWidth - size.height * .74 >= size.width * .4;

  /// Whether the artwork stands at the side of the words at [size]: a card
  /// of three rows across a section, on a phone too.
  static bool wide(Size size) => size.width >= size.height * 1.7;

  /// The side of a Poster's artwork at [size], or null when the words leave
  /// it too little room and the card draws as a Cover.
  static double? posterSide(CardScope scope, Size size, TextScaler scaler) {
    final m = scope.metrics;
    final z = PlayerCoverSizes(m);
    final words =
        scaler.scale(PlayerCoverSizes.line(z.posterTitle)) +
        3 +
        scaler.scale(PlayerCoverSizes.line(z.artist));
    final side = math.min(
      size.width - 2 * m.pad,
      size.height - 2 * m.pad - PlayerCoverSizes.posterGap - words,
    );
    return side < m.rowHeight * 1.5 ? null : side;
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final side = layout == 'poster' ? posterSide(scope, size, scaler) : null;
    final content = !playing
        ? _empty(context, scaler, centered: side != null)
        : side != null
        ? _poster(scaler, side)
        : wide(size)
        ? _wide(scaler)
        : _tall(scaler);
    final edge = m.inset;
    return Stack(
      children: [
        Positioned.fill(child: RepaintBoundary(child: content)),
        if (playing && progress != null)
          Positioned(
            left: 0,
            right: 0,
            // On Notebook it lies on the ink, as on the standard card.
            bottom: scope.theme.sketch ? SketchBoxPainter.inset : 0,
            height: MiniPlayerSizes(m).bar,
            child: progress!,
          ),
        if (onTap != null || onHold != null)
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: onTap, onLongPress: onHold),
            ),
          ),
        if (buttons.isNotEmpty)
          Positioned(
            top: _oneRow
                ? (size.height - MiniPlayerSizes(m).controls) / 2
                : edge,
            right: edge,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: m.gap,
              children: buttons,
            ),
          ),
      ],
    );
  }

  bool get _oneRow => size.height < m.rowHeight * 1.6;

  /// Three rows and up, where the words have room to be large.
  double get _grown =>
      (size.height / (3 * m.rowHeight + 2 * m.cardGap)).clamp(1.0, 1.5);

  Color get _tone => art?.tone ?? groundTone(scope.theme.primary);

  Widget _words(
    String text,
    double fontSize, {
    required Color color,
    int lines = 1,
    bool strong = false,
    bool centered = false,
  }) => Text(
    text,
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    textAlign: centered ? TextAlign.center : null,
    // Every line as tall as planned, whatever script it is in.
    strutStyle: StrutStyle(
      fontSize: fontSize,
      height: PlayerCoverSizes.line(1),
      forceStrutHeight: true,
    ),
    style: (strong ? scope.titleText : scope.secondaryText).copyWith(
      fontSize: fontSize,
      height: PlayerCoverSizes.line(1),
      color: color,
      // Notebook's handwriting has one weight.
      fontWeight: strong && !scope.theme.sketch && !_oneRow
          ? FontWeight.w700
          : null,
    ),
  );

  /// [text] after [icon], such as the player after a speaker.
  Widget _marked(
    IconData? icon,
    String text,
    double fontSize,
    Color color, {
    bool centered = false,
  }) => icon == null
      ? _words(text, fontSize, color: color, centered: centered)
      : Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: fontSize * 1.2, color: color),
            const SizedBox(width: 5),
            Flexible(child: _words(text, fontSize, color: color)),
          ],
        );

  /// The artist, after a pause icon while the player is paused.
  Widget _by(
    String text,
    double fontSize, {
    bool mark = true,
    bool centered = false,
  }) => _marked(
    mark && paused ? Icons.pause_rounded : null,
    text,
    fontSize,
    _softInk,
    centered: centered,
  );

  /// The icon where the artwork would be.
  Widget _glyph(double glyph, Color color) =>
      Icon(tv ? Icons.tv : Icons.music_note, size: glyph, color: color);

  Widget _picture(ui.Image image, {double opacity = 1}) => RawImage(
    image: image,
    fit: BoxFit.cover,
    filterQuality: FilterQuality.medium,
    opacity: opacity == 1 ? null : AlwaysStoppedAnimation(opacity),
  );

  /// What fits [room] high of a title, its artist and its player: a title
  /// of two lines first gives up one, then the player goes and the artist
  /// last. The title shrinks only where even one line is too tall.
  ({double title, int lines, bool by, bool head}) _fit(
    TextScaler scaler,
    double room, {
    required double title,
    required double by,
    required double head,
    int lines = 2,
  }) {
    double line(double s) => scaler.scale(PlayerCoverSizes.line(s));
    var n = lines, showBy = by > 0, showHead = head > 0;
    double need() =>
        n * line(title) +
        (showBy ? 3 + line(by) : 0) +
        (showHead ? m.gap + line(head) : 0);
    while (n > 1 && need() > room) {
      n--;
    }
    if (need() > room) showHead = false;
    if (need() > room) showBy = false;
    return (
      title: need() > room ? title * math.max(0, room) / need() : title,
      lines: n,
      by: showBy,
      head: showHead,
    );
  }

  Widget _wide(TextScaler scaler) {
    final h = size.height;
    final z = PlayerCoverSizes(m);
    final low = h < m.rowHeight * 2.7;
    final by = [artist, album].where((v) => v.isNotEmpty).join(' · ');
    final top = _oneRow ? 4.0 : m.pad;
    final fit = _fit(
      scaler,
      h - 2 * top - MiniPlayerSizes(m).bar,
      title: _oneRow
          ? m.name
          : low
          ? m.name * 1.3
          : z.title * _grown * (size.width > h * 4.5 ? 1.17 : 1),
      by: by.isEmpty && !paused
          ? 0
          : _oneRow
          ? m.state
          : low
          ? m.name * .95
          : z.artist * _grown,
      head: _oneRow || player.isEmpty ? 0 : m.state,
    );
    final byText = _by(
      by,
      _oneRow
          ? m.state
          : low
          ? m.name * .95
          : z.artist * _grown,
      // The line above it shows the pause then.
      mark: !fit.head,
    );
    final tone = _tone;
    final art = this.art;
    return Stack(
      children: [
        Positioned.fill(child: ColoredBox(color: tone)),
        if (art?.backdrop case final backdrop?) ...[
          Positioned.fill(child: _picture(backdrop, opacity: .55)),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [tone, tone.withValues(alpha: .35)],
                  stops: const [.3, 1],
                ),
              ),
            ),
          ),
        ],
        if (art != null)
          Positioned(
            top: 0,
            right: 0,
            bottom: 0,
            width: h,
            child: _picture(art.picture),
          )
        else if (!loading && _glyphFits)
          Positioned(
            top: 0,
            // Beside the buttons rather than under them.
            right: _buttonsWidth,
            bottom: 0,
            width: h,
            child: Center(
              child: _glyph(h * .62, Colors.white.withValues(alpha: .2)),
            ),
          ),
        Positioned(
          left: m.pad,
          top: top,
          right: math.max(
            // The icon in place of an artwork makes way for the buttons.
            art != null
                ? h * .74
                : _glyphFits
                ? h * .74 + _buttonsWidth
                : 0,
            buttons.isEmpty ? 0 : _buttonsWidth + 2 * m.inset,
          ),
          bottom: top + MiniPlayerSizes(m).bar,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: _oneRow
                ? MainAxisAlignment.center
                : MainAxisAlignment.end,
            children: [
              if (fit.head) ...[
                _marked(
                  paused ? Icons.pause_rounded : Icons.speaker_outlined,
                  player,
                  m.state,
                  _softInk,
                ),
                const Spacer(),
              ],
              _words(
                title,
                fit.title,
                color: _ink,
                lines: fit.lines,
                strong: true,
              ),
              if (fit.by && (by.isNotEmpty || !fit.head)) ...[
                const SizedBox(height: 3),
                byText,
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _tall(TextScaler scaler) {
    final h = size.height;
    final large = h >= m.rowHeight * 4.8 && size.width >= m.rowHeight * 4.8;
    final by = artist.isNotEmpty ? artist : album;
    final bySize = large ? m.name * 1.1 : m.name * .9;
    final pad = large ? m.pad * 1.25 : m.pad * .75;
    final fit = _fit(
      scaler,
      h * .62 - pad,
      title: large ? m.name * 1.93 : m.name * 1.24,
      by: by.isEmpty && !paused ? 0 : bySize,
      head: 0,
      lines: h < m.rowHeight * 2.7 ? 1 : 2,
    );
    final tone = _tone;
    final art = this.art;
    return Stack(
      children: [
        Positioned.fill(child: ColoredBox(color: tone)),
        if (art != null)
          Positioned.fill(child: _picture(art.picture))
        else if (!loading)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: h * .6,
            child: Center(
              child: _glyph(
                math.min(size.width, h) * .42,
                Colors.white.withValues(alpha: .2),
              ),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  tone,
                  tone.withValues(alpha: .86),
                  tone.withValues(alpha: .4),
                  tone.withValues(alpha: 0),
                ],
                stops: const [.12, .46, .74, 1],
              ),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                pad,
                math.min(large ? 110 : 64, h * .35),
                pad,
                pad,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _words(
                    title,
                    fit.title,
                    color: _ink,
                    lines: fit.lines,
                    strong: true,
                  ),
                  if (fit.by) ...[const SizedBox(height: 3), _by(by, bySize)],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _poster(TextScaler scaler, double side) {
    final z = PlayerCoverSizes(m);
    final tone = _tone;
    final art = this.art;
    final by = [artist, album].where((v) => v.isNotEmpty).join(' · ');
    // A film's poster and a video's still keep their shape.
    var box = Size.square(side);
    if (art != null) {
      final aspect = art.picture.width / art.picture.height;
      final w = math.min(size.width - 2 * m.pad, side * aspect);
      box = Size(w, w / aspect);
    }
    final corners = BorderRadius.circular((m.radius * .6).clamp(4, 14));
    return Stack(
      children: [
        Positioned.fill(child: ColoredBox(color: tone)),
        if (art?.backdrop case final backdrop?)
          Positioned.fill(child: _picture(backdrop, opacity: .26)),
        Positioned.fill(
          child: Padding(
            padding: EdgeInsets.all(m.pad),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  height: side,
                  child: Center(
                    child: SizedBox.fromSize(
                      size: box,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: corners,
                          color: art == null
                              ? Colors.white.withValues(alpha: .1)
                              : null,
                          boxShadow: art == null
                              ? null
                              : const [
                                  BoxShadow(
                                    color: Color(0x66000000),
                                    offset: Offset(0, 8),
                                    blurRadius: 24,
                                  ),
                                ],
                        ),
                        child: art != null
                            ? ClipRRect(
                                borderRadius: corners,
                                child: _picture(art.picture),
                              )
                            : loading
                            ? null
                            : _glyph(
                                side * .45,
                                Colors.white.withValues(alpha: .4),
                              ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: PlayerCoverSizes.posterGap),
                _words(
                  title,
                  z.posterTitle,
                  color: _ink,
                  strong: true,
                  centered: true,
                ),
                if (by.isNotEmpty || paused) ...[
                  const SizedBox(height: 3),
                  _by(by, z.artist, centered: true),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _empty(
    BuildContext context,
    TextScaler scaler, {
    required bool centered,
  }) {
    final t = scope.theme, h = size.height;
    final nothing = l10n(context).libraryNothingPlaying;
    final faded = t.muted.withValues(alpha: t.muted.a * .3);
    final top = _oneRow ? 4.0 : m.pad;
    final across = wide(size) && !centered;
    final fit = _fit(
      scaler,
      across ? h - 2 * top : h * .5 - top,
      title: _oneRow ? m.name : m.name * 1.24,
      by: 0,
      head: player.isEmpty || _oneRow && !across ? 0 : m.state,
      lines: 1,
    );
    // Some languages need more than the width of a narrow card.
    final words = FittedBox(
      fit: BoxFit.scaleDown,
      child: _words(nothing, fit.title, color: t.text, strong: true),
    );
    final head = _marked(Icons.speaker_outlined, player, m.state, t.muted);
    if (across) {
      // Beside the buttons rather than under them.
      final right = h * .12 + (buttons.isEmpty ? 0 : _buttonsWidth + m.inset);
      final glyph = _glyphFits ? h * .62 : 0.0;
      return Stack(
        children: [
          if (_glyphFits)
            Positioned(
              top: 0,
              bottom: 0,
              right: right,
              child: Center(child: _glyph(glyph, faded)),
            ),
          Positioned(
            left: m.pad,
            top: top,
            right: right + glyph + m.gap,
            bottom: top,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: _oneRow
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.end,
              children: [
                if (fit.head) ...[
                  head,
                  _oneRow ? const SizedBox(height: 3) : const Spacer(),
                ],
                words,
              ],
            ),
          ),
        ],
      );
    }
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: m.pad, vertical: top),
      child: Column(
        crossAxisAlignment: centered
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Center(
              child: LayoutBuilder(
                builder: (_, box) =>
                    _glyph(math.min(box.maxWidth, box.maxHeight) * .75, faded),
              ),
            ),
          ),
          if (fit.head) ...[head, const SizedBox(height: 3)],
          words,
        ],
      ),
    );
  }
}
